import AppKit
import SwiftUI

/// The small window that stays beside System Settings while the user allows
/// Full Disk Access. macOS does not put Jumper in that list by itself, so the
/// window offers Jumper's icon to drag in, and notices when access is allowed.
@MainActor
final class FullDiskAccessGuide: NSObject, NSWindowDelegate {
    private let controller: LauncherController
    private let model = FullDiskAccessGuideModel()
    private var window: NSPanel?
    private var timer: Timer?
    private var placed = false
    private var quitting = false

    init(controller: LauncherController) {
        self.controller = controller
        super.init()
        model.openSystemSettings = { [weak self] in self?.openSystemSettings() }
        model.reopenJumper = { [weak self] in self?.reopenJumper() }
        model.runRoutine = { [weak self] in self?.runRoutine() }
        model.close = { [weak self] in self?.window?.close() }
    }

    /// `routineID`: the routine that was stopped, offered again at the end.
    func present(routineID: String?, openingSystemSettings: Bool = true) {
        model.routine = routineID.flatMap { controller.store.routine(id: $0) }
        controller.refreshFullDiskAccess()
        model.granted = controller.hasFullDiskAccess
        model.dropped = false
        model.problem = nil
        if !model.granted { FullDiskAccessResume.save(routineID: routineID) }

        let window = self.window ?? makeWindow()
        self.window = window
        window.title = L("Full Disk Access")
        placed = false
        window.center()
        window.orderFrontRegardless()
        if !model.granted && openingSystemSettings { openSystemSettings() }
        startWatching()
    }

    /// Goes on after macOS's own “Quit & Reopen”, or Jumper's.
    func resumeIfInterrupted() {
        guard let pending = FullDiskAccessResume.take() else { return }
        present(routineID: pending.routineID, openingSystemSettings: false)
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: FullDiskAccessGuideView.width, height: 320),
                            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        // System Settings is the active app meanwhile; stay above it.
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        let host = NSHostingController(rootView: FullDiskAccessGuideView(model: model))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        return panel
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        if !quitting { FullDiskAccessResume.clear() }
    }

    /// Quitting closes the window too, but is no reason to forget the guide:
    /// macOS quits Jumper to apply the permission.
    func willQuit() {
        quitting = true
    }

    private func startWatching() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.check() }
        }
    }

    private func check() {
        if !placed { placeBesideSystemSettings() }
        guard !model.granted else { return }
        controller.refreshFullDiskAccess()
        guard controller.hasFullDiskAccess else { return }
        model.granted = true
        FullDiskAccessResume.clear()
        window?.orderFrontRegardless()
    }

    private func openSystemSettings() {
        placed = false
        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
    }

    /// Puts the guide next to the System Settings window, once it is there.
    private func placeBesideSystemSettings() {
        guard let window,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let bounds = list.first(where: {
                  $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0
              })?[kCGWindowBounds as String] as? NSDictionary,
              let flipped = CGRect(dictionaryRepresentation: bounds),
              let primary = NSScreen.screens.first
        else { return }
        let target = NSRect(x: flipped.minX, y: primary.frame.maxY - flipped.maxY, width: flipped.width, height: flipped.height)
        guard target.height > 200,
              let screen = NSScreen.screens.max(by: { $0.frame.intersection(target).area < $1.frame.intersection(target).area })
        else { return }
        window.setFrameOrigin(Self.origin(size: window.frame.size, beside: target, in: screen.visibleFrame))
        placed = true
    }

    /// Right of `target`, else left of it, else over its lower right corner.
    static func origin(size: NSSize, beside target: NSRect, in visible: NSRect) -> NSPoint {
        let gap: CGFloat = 12
        let y = min(max(target.maxY - size.height, visible.minY), visible.maxY - size.height)
        if target.maxX + gap + size.width <= visible.maxX { return NSPoint(x: target.maxX + gap, y: y) }
        if target.minX - gap - size.width >= visible.minX { return NSPoint(x: target.minX - gap - size.width, y: y) }
        return NSPoint(x: visible.maxX - size.width - gap, y: visible.minY + gap)
    }

    private func reopenJumper() {
        FullDiskAccessResume.save(routineID: model.routine?.id)
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Waits for this copy to quit; `open` would otherwise just bring it forward.
        helper.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\"", "sh",
                            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do {
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            model.problem = error.localizedDescription
        }
    }

    private func runRoutine() {
        guard let routine = model.routine else { return }
        window?.close()
        controller.runAfterFullDiskAccess(routine)
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// Remembers, across a restart of Jumper, that the guide was open.
enum FullDiskAccessResume {
    struct Pending { var routineID: String? }

    private static let dateKey = "fullDiskAccessGuideDate"
    private static let routineKey = "fullDiskAccessGuideRoutine"
    /// Later than this the user has moved on.
    private static let limit: TimeInterval = 30 * 60

    static func save(routineID: String?) {
        UserDefaults.standard.set(Date(), forKey: dateKey)
        UserDefaults.standard.set(routineID, forKey: routineKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: dateKey)
        UserDefaults.standard.removeObject(forKey: routineKey)
    }

    /// The routine ID is nil when the guide was opened from Settings.
    static func take() -> Pending? {
        defer { clear() }
        guard let date = UserDefaults.standard.object(forKey: dateKey) as? Date,
              abs(date.timeIntervalSinceNow) < limit else { return nil }
        return Pending(routineID: UserDefaults.standard.string(forKey: routineKey))
    }
}

@MainActor
final class FullDiskAccessGuideModel: ObservableObject {
    @Published var granted = false
    @Published var routine: Action?
    @Published var dropped = false
    @Published var problem: String?
    var openSystemSettings: () -> Void = {}
    var reopenJumper: () -> Void = {}
    var runRoutine: () -> Void = {}
    var close: () -> Void = {}
}

private struct FullDiskAccessGuideView: View {
    static let width: CGFloat = 320
    @ObservedObject var model: FullDiskAccessGuideModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.granted { done } else { steps }
        }
        .padding(18)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var steps: some View {
        Text(L("Drag this icon into the list in System Settings"))
            .font(.system(size: 15, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 6) {
            AppDragSource { model.dropped = true }
                .frame(width: 84, height: 84)
                .accessibilityLabel(L("Jumper icon to drag"))
            Text(verbatim: "Jumper").font(.system(size: 12, weight: .medium))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
        Footnote(text: L("Confirm with your password or Touch ID, and check that the switch beside Jumper is on. If Jumper was already in the list, select it, remove it with −, then drag it in again."))
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L("Waiting for access…")).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        if model.dropped {
            FixableWarning(text: L("Switched on, but still waiting? Reopen Jumper to apply it."),
                           buttonTitle: L("Reopen"), fix: model.reopenJumper)
        }
        if let problem = model.problem { Footnote(text: problem, color: Tint.settingsError) }
        HStack {
            Button(L("Open System Settings"), action: model.openSystemSettings)
            Spacer()
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
        }
        .controlSize(.small)
        Footnote(text: L("This lets every action and routine you run in Jumper read all files on this Mac. You can turn it off in the same list."))
    }

    @ViewBuilder private var done: some View {
        Label {
            Text(L("Full Disk Access is on")).font(.system(size: 15, weight: .semibold))
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
        if let routine = model.routine {
            Text(L("“%@” can run now.", routine.name)).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        HStack {
            Spacer()
            Button(L("Close"), action: model.close)
            if let routine = model.routine {
                // Says so when it also starts the schedule `make` left paused.
                Button(routine.manifest.schedule != nil && !routine.isEnabled ? L("Run and turn on schedule") : L("Run now"),
                       action: model.runRoutine)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// Jumper's icon as a draggable app file, as if dragged from Finder.
private struct AppDragSource: NSViewRepresentable {
    let onDropped: () -> Void

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.onDropped = onDropped }

    final class DragView: NSView, NSDraggingSource {
        var onDropped: () -> Void = {}
        private let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func draw(_ dirtyRect: NSRect) { icon.draw(in: bounds) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        // The press itself does nothing; only a drag does.
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            // Never `.move`: a drop on a folder or the Dock must not move the app.
            context == .outsideApplication ? [.copy, .link, .generic] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            if operation != [] { onDropped() }
        }
    }
}
