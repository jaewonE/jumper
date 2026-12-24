@preconcurrency import HotKey
import AppKit

/// The key combinations the launcher can be opened with. The raw value is
/// both what Settings shows and what `config.json` stores.
enum ShortcutChoice: String, CaseIterable, Sendable {
    /// For people installing Jumper fresh: Spotlight keeps ⌘ Space.
    case commandShiftSpace = "⌘ ⇧ Space"
    case commandSpace = "⌘ Space"
    case optionSpace = "⌥ Space"
    case controlSpace = "⌃ Space"
    case commandShiftK = "⌘ ⇧ K"
    case optionShiftSpace = "⌥ ⇧ Space"

    static let standard = ShortcutChoice.commandShiftSpace
    static var all: [ShortcutChoice] { allCases }

    static func named(_ title: String) -> ShortcutChoice? { ShortcutChoice(rawValue: title) }

    var title: String { rawValue }

    /// The keycaps to draw: "⌘ ⇧ Space" → ["⌘", "⇧", "Space"].
    var keycaps: [String] { rawValue.components(separatedBy: " ") }

    /// The last keycap is the key, the ones before it are modifiers.
    var key: Key { keycaps.last == "K" ? .k : .space }

    var modifiers: NSEvent.ModifierFlags {
        let symbols: [String: NSEvent.ModifierFlags] = ["⌘": .command, "⇧": .shift, "⌥": .option, "⌃": .control]
        return keycaps.dropLast().reduce(into: []) { flags, cap in flags.formUnion(symbols[cap] ?? []) }
    }
}

/// The system-wide shortcut that opens and closes the launcher. It acts as
/// the keys go down, not when they are released.
@MainActor
final class GlobalShortcut {
    private var registration: HotKey?
    private let action: @MainActor () -> Void
    private(set) var current: ShortcutChoice = .standard

    init(title: String, action: @escaping @MainActor () -> Void) {
        self.action = action
        use(ShortcutChoice.named(title) ?? .standard)
    }

    /// Switches to `title`. False (and nothing changes) for an unknown one.
    @discardableResult
    func change(to title: String) -> Bool {
        guard let choice = ShortcutChoice.named(title) else { return false }
        use(choice)
        return true
    }

    private func use(_ choice: ShortcutChoice) {
        registration = nil
        let hotKey = HotKey(key: choice.key, modifiers: choice.modifiers)
        hotKey.keyDownHandler = { [weak self] in
            MainActor.assumeIsolated { self?.action() }
        }
        registration = hotKey
        current = choice
    }
}

/// Spotlight's own ⌘ Space, which Jumper cannot take while it is on.
enum SpotlightShortcut {
    /// Symbolic hotkey 64 is "Show Spotlight search".
    static var isOn: Bool {
        let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        guard let entry = hotkeys?["64"] as? [String: Any], let enabled = entry["enabled"] as? Bool else { return true }
        return enabled
    }

    /// System Settings → Keyboard, where Keyboard Shortcuts → Spotlight is.
    static func openKeyboardSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
