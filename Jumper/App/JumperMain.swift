import AppKit

/// Starts AppKit with AppCoordinator as the application delegate. Jumper is
/// a menu bar app, so there is no SwiftUI `App` and no main window.
@main
@MainActor
enum JumperMain {
    /// NSApplication keeps only a weak reference to its delegate.
    private static let coordinator = AppCoordinator()

    static func main() {
        NSApplication.shared.delegate = coordinator
        NSApplication.shared.run()
    }
}
