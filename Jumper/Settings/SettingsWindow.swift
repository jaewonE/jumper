import AppKit
import SwiftUI

/// The Settings window, made once and brought back each time.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let title = "Jumper Settings"
    private let window: NSWindow
    private let navigation: SettingsNavigation
    private var occlusionObserver: NSObjectProtocol?

    init(controller: LauncherController, coordinator: AppCoordinator) {
        navigation = SettingsNavigation(section: SettingsNavigation.debugStartSection ?? .general)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsShell.size.width, height: SettingsShell.size.height),
                          styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L(Self.title)
        // Kept after closing, so it opens again where it was.
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        // The glass reaches under a title bar that shows no title.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.delegate = self

        let glass = SettingsGlass()
        let host = NSHostingView(rootView: SettingsShell(controller: controller, coordinator: coordinator, navigation: navigation))
        host.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            host.topAnchor.constraint(equalTo: glass.topAnchor),
            host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        window.backgroundColor = .clear
        window.contentView = glass
        window.center()
        window.isMovableByWindowBackground = true

        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncWindowVisibility()
            }
        }
    }

    deinit {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
    }

    func relocalize() {
        window.title = L(Self.title)
    }

    func present(section: SettingsSection?, routineID: String? = nil) {
        if let routineID { navigation.openRoutineID = routineID }
        if let section { navigation.section = section }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        navigation.isWindowVisible = true
    }

    func windowWillClose(_ notification: Notification) {
        window.makeFirstResponder(nil)
        navigation.isWindowVisible = false
        navigation.closeCount += 1
    }

    func windowDidMiniaturize(_ notification: Notification) {
        navigation.isWindowVisible = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        syncWindowVisibility()
    }

    private func syncWindowVisibility() {
        let visible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        if navigation.isWindowVisible != visible {
            navigation.isWindowVisible = visible
        }
    }
}

/// Which page Settings shows, shared so F3 or an error can open a page.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsSection
    /// Routine ID to expand when opening Settings → Routines (used by alerts).
    @Published var openRoutineID: String?
    /// True only while the Settings window is on screen and not hidden/occluded.
    @Published var isWindowVisible = false
    /// Incremented whenever the Settings window closes so editors discard rejected drafts.
    @Published var closeCount = 0

    init(section: SettingsSection) { self.section = section }

    /// Debug: `JUMPER_SETTINGS_SECTION` opens Settings on that page.
    static var debugStartSection: SettingsSection? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["JUMPER_SETTINGS_SECTION"].flatMap(SettingsSection.init(rawValue:))
        #else
        return nil
        #endif
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, actions, routines, ai, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("General")
        case .actions: return L("Actions")
        case .routines: return L("Routines")
        case .ai: return L("AI")
        case .about: return L("About")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .actions: return "bolt"
        case .routines: return "arrow.triangle.2.circlepath"
        case .ai: return "sparkle"
        case .about: return "info.circle"
        }
    }
}
