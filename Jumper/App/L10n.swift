import Foundation

/// Looks up a UI string. Keys are the English text; `ko.lproj` holds the
/// Korean translations, and macOS picks one from the system language.
func L(_ key: String) -> String {
    NSLocalizedString(key, bundle: .main, comment: "")
}

/// A localized format string, filled in with `arguments`.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), arguments: arguments)
}
