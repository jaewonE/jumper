import AppKit

/// Jumper's item in the menu bar. It can be hidden in Settings → General;
/// Settings is then reached with F3 in the panel or by opening Jumper again
/// from Finder.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    struct Handlers {
        var openLauncher: () -> Void
        var openSettings: () -> Void
        var changeShortcut: (String) -> Void
        var currentShortcut: () -> String
    }

    private let handlers: Handlers
    private var item: NSStatusItem?
    private let shortcutMenu = NSMenu()

    init(handlers: Handlers) {
        self.handlers = handlers
        super.init()
        for choice in ShortcutChoice.all {
            let entry = NSMenuItem(title: choice.title, action: #selector(pickShortcut(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = choice.title
            shortcutMenu.addItem(entry)
        }
    }

    var isVisible: Bool { item != nil }

    /// Adds or removes the item; takes effect at once.
    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let symbol = NSImage(systemSymbolName: "arrow.up.forward.square", accessibilityDescription: "Jumper")
            symbol?.isTemplate = true
            status.button?.image = symbol
            status.button?.setAccessibilityLabel("Jumper")
            status.menu = buildMenu()
            item = status
        } else if !visible, let status = item {
            NSStatusBar.system.removeStatusItem(status)
            item = nil
        }
    }

    /// Writes the menu again in the current language.
    func relocalize() {
        // The shortcut submenu is reused, and a menu can have only one parent.
        item?.menu?.items.forEach { if $0.submenu === shortcutMenu { $0.submenu = nil } }
        item?.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(entry(L("Open Jumper"), #selector(openLauncher)))
        let shortcuts = NSMenuItem(title: L("Hotkey"), action: nil, keyEquivalent: "")
        shortcuts.submenu = shortcutMenu
        menu.addItem(shortcuts)
        menu.addItem(.separator())
        menu.addItem(entry(L("Settings…"), #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Quit Jumper"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func entry(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let e = NSMenuItem(title: title, action: action, keyEquivalent: key)
        e.target = self
        return e
    }

    @objc private func openLauncher() { handlers.openLauncher() }
    @objc private func openSettings() { handlers.openSettings() }

    @objc private func pickShortcut(_ sender: NSMenuItem) {
        if let title = sender.representedObject as? String { handlers.changeShortcut(title) }
    }

    func menuWillOpen(_ menu: NSMenu) {
        let current = handlers.currentShortcut()
        for e in shortcutMenu.items {
            e.state = (e.representedObject as? String) == current ? .on : .off
        }
    }
}
