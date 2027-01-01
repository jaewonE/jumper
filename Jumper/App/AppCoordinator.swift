import AppKit
import Combine
import SwiftUI

/// Owns the long-lived pieces (launcher, shortcut, menu bar item, Settings)
/// and connects them.
@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    private var controller: LauncherController!
    private var panel: LauncherPanel!
    private var shortcut: GlobalShortcut!
    private var statusMenu: StatusMenu!
    private var settings: SettingsWindow?
    private var accessGuide: FullDiskAccessGuide!
    private var configWatch: AnyCancellable?
    private var languageWatch: AnyCancellable?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var notificationObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        applyDebugAppearance()
        // Jumper sits waiting for its shortcut; macOS must not quit it.
        ProcessInfo.processInfo.automaticTerminationSupportEnabled = false
        ProcessInfo.processInfo.disableAutomaticTermination("Waiting for the launcher shortcut")

        controller = LauncherController()
        controller.installDefaultActions()
        controller.scheduler.start()
        observeSchedulerTriggers()
        panel = LauncherPanel(controller: controller)
        controller.openSettings = { [weak self] in self?.showSettings(section: nil) }
        controller.openAISettings = { [weak self] in self?.showSettings(section: .ai) }
        controller.openRoutineSettings = { [weak self] id in self?.showSettings(section: .routines, routineID: id) }

        accessGuide = FullDiskAccessGuide(controller: controller)
        controller.openFullDiskAccessGuide = { [weak self] id in
            self?.panel.hidePanel()
            self?.accessGuide.present(routineID: id)
        }

        shortcut = GlobalShortcut(title: controller.config.hotkey) { [weak self] in self?.panel.toggle() }
        statusMenu = StatusMenu(handlers: .init(
            openLauncher: { [weak self] in self?.panel.showPanel() },
            openSettings: { [weak self] in self?.showSettings(section: nil) },
            changeShortcut: { [weak self] title in self?.changeShortcut(to: title) },
            currentShortcut: { [weak self] in self?.shortcut.current.title ?? "" }
        ))
        statusMenu.setVisible(controller.config.showMenuBarIcon)
        configWatch = controller.$config
            .map(\.showMenuBarIcon)
            .removeDuplicates()
            .sink { [weak self] visible in self?.statusMenu?.setVisible(visible) }
        // Published values arrive before they are stored; wait for the new language to be in place.
        languageWatch = controller.$config
            .map(\.language)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.statusMenu?.relocalize()
                self?.settings?.relocalize()
            }

        accessGuide.resumeIfInterrupted()
        SelfTest.startIfRequested(panel: panel, controller: controller)
    }

    /// Opening Jumper again (from Finder, Launchpad or `open`) shows
    /// Settings: with the menu bar item hidden, this is one way back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(section: nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if panel?.isVisible == true { panel.rememberPosition() }
        accessGuide?.willQuit()
        controller?.scheduler.stop()
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        for token in notificationObservers {
            NotificationCenter.default.removeObserver(token)
        }
        workspaceObservers.removeAll()
        notificationObservers.removeAll()
    }

    private func observeSchedulerTriggers() {
        let wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.controller?.scheduler.handleSystemWake()
            }
        }
        workspaceObservers.append(wake)

        let clock = NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.controller?.scheduler.recalculate()
            }
        }
        let tz = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.controller?.scheduler.recalculate()
            }
        }
        notificationObservers.append(contentsOf: [clock, tz])
    }

    func changeShortcut(to title: String) {
        guard shortcut.change(to: title) else { return }
        controller.updateConfig { $0.hotkey = title }
    }

    var currentShortcutTitle: String { shortcut.current.title }

    func showSettings(section: SettingsSection?, routineID: String? = nil) {
        panel.hidePanel()
        if settings == nil { settings = SettingsWindow(controller: controller, coordinator: self) }
        settings?.present(section: section, routineID: routineID)
    }

    private func applyDebugAppearance() {
        #if DEBUG
        // Light or dark for checks, without touching the system setting.
        let names: [String: NSAppearance.Name] = ["dark": .darkAqua, "light": .aqua]
        if let name = ProcessInfo.processInfo.environment["JUMPER_APPEARANCE"].flatMap({ names[$0] }) {
            NSApp.appearance = NSAppearance(named: name)
        }
        #endif
    }
}
