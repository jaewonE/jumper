import Foundation

/// Whether macOS lets Jumper (and so the scripts it runs) read other apps'
/// data, and whether a script failed because it does not.
enum FullDiskAccess {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    /// There is no API to ask. This file exists on every Mac and can be opened
    /// only with the permission; opening it never brings up a macOS prompt.
    private static let probePath = "/Library/Application Support/com.apple.TCC/TCC.db"

    static func isGranted() -> Bool {
        var path = probePath
        #if DEBUG
        // Lets the guide be tried without touching the real permission.
        if let other = ProcessInfo.processInfo.environment["JUMPER_FDA_PROBE"] { path = other }
        #endif
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    /// Scripts that name the permission, whether or not they exit cleanly.
    private static let named = ["full disk access", "전체 디스크 접근"]
    /// What system calls and SQLite say; only meaningful when the run failed.
    private static let denied = ["operation not permitted", "authorization denied"]
    /// Messages come at the end; a 1 MB output is not searched whole.
    private static let searchedTail = 4000

    /// True when a run's text says it was stopped by the missing permission.
    static func isBlamed(in texts: [String], failed: Bool) -> Bool {
        let signs = failed ? named + denied : named
        return texts.contains { text in
            let tail = String(text.suffix(searchedTail)).precomposedStringWithCanonicalMapping.lowercased()
            return signs.contains { tail.contains($0) }
        }
    }

    static func isBlamed(for outcome: ActionOutcome) -> Bool {
        let failed: Bool
        switch outcome.kind {
        case .success: failed = false
        case .failure: failed = true
        case .cancelled: return false
        }
        return isBlamed(in: [outcome.output, outcome.errorOutput], failed: failed)
    }
}
