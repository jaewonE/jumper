import Foundation

/// The language of Jumper's own text. English is the default whatever the
/// system language is.
enum AppLanguage: String, Codable, CaseIterable {
    case english = "en"
    case korean = "ko"

    /// Always written in its own language, never translated.
    var displayName: String {
        switch self {
        case .english: return "English"
        case .korean: return "한국어"
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var chosen = AppLanguage.english
    nonisolated(unsafe) private static var koreanBundle: Bundle?
    private final class BundleToken {}

    /// The language `L()` uses. Read from any thread.
    static var current: AppLanguage {
        get { lock.withLock { chosen } }
        set {
            lock.withLock {
                chosen = newValue
                if newValue == .korean, koreanBundle == nil {
                    let path = Bundle.main.path(forResource: "ko", ofType: "lproj")
                        ?? Bundle(for: BundleToken.self).path(forResource: "ko", ofType: "lproj")
                    koreanBundle = path.flatMap(Bundle.init(path:))
                }
            }
        }
    }

    /// The bundle holding the translations, or nil for English.
    fileprivate static var translations: Bundle? {
        lock.withLock { chosen == .korean ? koreanBundle : nil }
    }
}

/// Looks up a UI string in the chosen language. Keys are the English text,
/// so English returns the key as it is; `ko.lproj` holds the Korean text.
func L(_ key: String) -> String {
    guard let bundle = AppLanguage.translations else { return key }
    return bundle.localizedString(forKey: key, value: key, table: nil)
}

/// A localized format string, filled in with `arguments`.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), arguments: arguments)
}
