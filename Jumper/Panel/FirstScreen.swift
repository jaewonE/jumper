import AppKit
import SwiftUI

/// The empty first screen below the query bar: optional routine alert banner,
/// horizontal action chip strip, and optional all-apps grid.
struct FirstScreen: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState

    private var alert: RoutineAlert? { state.visibleAlert }
    private var actions: [Action] { state.firstScreen.actions }
    private var apps: [AppEntry] { state.firstScreen.visibleApps }

    static func hasContent(for state: LauncherState) -> Bool {
        state.visibleAlert != nil || !state.firstScreen.actions.isEmpty || !state.firstScreen.visibleApps.isEmpty
    }

    private var selectedActionIndex: Int? {
        if case .action(let i) = state.focus { return i }
        return nil
    }

    private var selectedAppIndex: Int? {
        if case .app(let i) = state.focus { return i }
        return nil
    }

    /// Vertical space left for the app grid after subtracting the alert and action strip.
    private var gridAvailableHeight: CGFloat {
        var used: CGFloat = 0
        if alert != nil { used += Metrics.alertHeight + Metrics.firstScreenSectionGap }
        if !actions.isEmpty { used += Metrics.actionStripHeight + Metrics.firstScreenSectionGap }
        if alert != nil || !actions.isEmpty { used += Metrics.gutter }
        return max(0, controller.availableBodyHeight - used)
    }

    var body: some View {
        VStack(spacing: Metrics.firstScreenSectionGap) {
            if let alert {
                AlertBanner(
                    alert: alert,
                    selected: state.focus == .alert,
                    onOpen: { controller.clickAlertBody() },
                    onDismiss: { controller.clickAlertDismiss() }
                )
            }
            if !actions.isEmpty {
                ActionStrip(
                    actions: actions,
                    selectedIndex: selectedActionIndex,
                    onActivate: { controller.clickActionChip($0) }
                )
            }
            if !apps.isEmpty {
                AppGrid(
                    controller: controller,
                    apps: apps,
                    selectedIndex: selectedAppIndex,
                    availableHeight: gridAvailableHeight
                )
            }
        }
        .padding(.top, (alert != nil || !actions.isEmpty) ? Metrics.gutter : 0)
        .padding(.bottom, apps.isEmpty ? Metrics.gutter : 0)
    }
}

// MARK: - Alert banner

/// Routine failure (soft red, with X) or success (soft blue) banner.
/// Used on the first screen and above search results for failure alerts.
struct AlertBanner: View {
    let alert: RoutineAlert
    let selected: Bool
    let onOpen: () -> Void
    let onDismiss: () -> Void

    @State private var bodyHovered = false
    @State private var dismissHovered = false

    private var isFailure: Bool { alert.kind == .failure }

    private var fillColor: Color {
        Color(nsColor: isFailure ? Tint.alertFailureFill : Tint.alertSuccessFill)
    }

    private var borderColor: Color {
        if selected {
            return Color(nsColor: isFailure ? Tint.alertFailureFocus : Tint.alertSuccessFocus)
        }
        return Color(nsColor: isFailure ? Tint.alertFailureEdge : Tint.alertSuccessEdge)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
        HStack(spacing: 4) {
            if isFailure {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(dismissHovered ? .primary : .secondary)
                        .frame(width: 24, height: 24)
                        .background(dismissHovered ? Color.primary.opacity(0.08) : .clear, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .onHover { dismissHovered = $0 }
                .help(L("Dismiss"))
                .accessibilityLabel(L("Dismiss"))
            }

            Button(action: onOpen) {
                HStack(spacing: 8) {
                    Text(alert.message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(bodyHovered ? .secondary : .tertiary)
                }
                .padding(.leading, isFailure ? 2 : 6)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { bodyHovered = $0 }
            .accessibilityLabel(alert.message)
        }
        .padding(.horizontal, 8)
        .frame(height: Metrics.alertHeight)
        .background(shape.fill(fillColor))
        .overlay(shape.strokeBorder(borderColor, lineWidth: selected ? 1.5 : 0.5))
        .padding(.horizontal, Metrics.gutter)
    }
}

// MARK: - Action strip

/// Horizontally scrolling strip of enabled actions, ordered by 90-day run count.
private struct ActionStrip: View {
    let actions: [Action]
    let selectedIndex: Int?
    let onActivate: (Action) -> Void

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(actions.indices, id: \.self) { i in
                        ActionStripChip(
                            action: actions[i],
                            selected: selectedIndex == i,
                            onActivate: { onActivate(actions[i]) }
                        )
                        .id(i)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
                .background(HorizontalWheelForwarder())
            }
            .frame(height: Metrics.actionStripHeight)
            .onChange(of: selectedIndex) { _, target in
                if let target {
                    scroller.scrollTo(target)
                }
            }
        }
    }
}

private struct ActionStripChip: View {
    let action: Action
    let selected: Bool
    let onActivate: () -> Void
    @State private var hovered = false

    var body: some View {
        let tint = Tint.icon(for: action)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: onActivate) {
            PinnedChip(action: action, showMissingWarning: true)
                .overlay(
                    shape.strokeBorder(
                        selected ? tint.opacity(0.9) : (hovered ? tint.opacity(0.55) : .clear),
                        lineWidth: selected ? 1.5 : 1
                    )
                )
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .help(action.manifest.description ?? action.name)
        .accessibilityLabel("\(action.name), \(L("Action"))")
    }
}

/// Translates plain vertical mouse-wheel scrolling over the action strip into
/// horizontal scrolling so both trackpads and standard mice work smoothly.
private struct HorizontalWheelForwarder: NSViewRepresentable {
    func makeNSView(context: Context) -> WheelForwardingView {
        WheelForwardingView()
    }

    func updateNSView(_ nsView: WheelForwardingView, context: Context) {}

    final class WheelForwardingView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.handleScroll(event) else { return event }
                return nil
            }
        }

        deinit { removeMonitor() }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handleScroll(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            // Leave trackpad gestures and horizontal wheels to AppKit's native scroll view.
            guard !event.hasPreciseScrollingDeltas,
                  abs(event.scrollingDeltaX) < 0.01,
                  abs(event.scrollingDeltaY) > 0.01 else { return false }
            guard let scrollView = enclosingScrollView else { return false }
            let localPoint = scrollView.convert(event.locationInWindow, from: nil)
            guard scrollView.bounds.contains(localPoint) else { return false }
            let docWidth = scrollView.documentView?.bounds.width ?? 0
            let clipWidth = scrollView.contentView.bounds.width
            guard docWidth > clipWidth else { return false }

            let currentX = scrollView.contentView.bounds.origin.x
            let maxX = max(0, docWidth - clipWidth)
            let delta = -event.scrollingDeltaY * 24
            let targetX = min(max(0, currentX + delta), maxX)
            scrollView.contentView.scroll(to: NSPoint(x: targetX, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return true
        }
    }
}

// MARK: - App grid

private struct AppGrid: View {
    @ObservedObject var controller: LauncherController
    let apps: [AppEntry]
    let selectedIndex: Int?
    let availableHeight: CGFloat

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: Metrics.gridColumnGap),
        count: Metrics.gridColumns
    )

    var body: some View {
        let totalRows = (apps.count + Metrics.gridColumns - 1) / Metrics.gridColumns
        let visibleRows = Metrics.fittingGridRows(totalRows: totalRows, availableHeight: availableHeight)
        let height = Metrics.gridHeight(rows: visibleRows)
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVGrid(columns: Self.columns, spacing: Metrics.gridRowGap) {
                    ForEach(apps.indices, id: \.self) { i in
                        AppGridTile(
                            name: apps[i].displayName,
                            icon: controller.icon(for: apps[i]),
                            selected: selectedIndex == i,
                            onOpen: { controller.openApp(apps[i]) }
                        )
                        .id(i)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
            }
            .contentMargins(.vertical, Metrics.gutter, for: .scrollContent)
            .clippedToGutter()
            .frame(height: height)
            .onChange(of: controller.gridResetID) { _, _ in
                if !apps.isEmpty {
                    scroller.scrollTo(0, anchor: .top)
                }
            }
            .onChange(of: selectedIndex) { _, target in
                if let target {
                    scroller.scrollTo(target)
                }
            }
        }
    }
}

private struct AppGridTile: View {
    let name: String
    let icon: NSImage
    let selected: Bool
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 6) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Metrics.gridIconSize, height: Metrics.gridIconSize)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.gridRow)
            .background(selected || hovered ? RowHighlight() : nil)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}
