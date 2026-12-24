import Foundation

/// The query field is one line. Pasted line breaks are shown as visible
/// symbols of the same length (one UTF-16 unit each), so the cursor and
/// selection stay where they were, and turned back into the original
/// characters before the text is used.
enum QueryText {
    static let newlineSymbol: Character = "\u{23CE}"        // ⏎
    static let carriageReturnSymbol: Character = "\u{240D}" // ␍

    /// What the field shows for `value`.
    static func display(_ value: String) -> String {
        guard value.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) else { return value }
        var out = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\n": out.append(newlineSymbol)
            case "\r": out.append(carriageReturnSymbol)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// The value behind what the field shows.
    static func value(_ display: String) -> String {
        guard display.contains(newlineSymbol) || display.contains(carriageReturnSymbol) else { return display }
        var out = ""
        for scalar in display.unicodeScalars {
            switch Character(scalar) {
            case newlineSymbol: out.append("\n")
            case carriageReturnSymbol: out.unicodeScalars.append("\r")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func hasLineBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
    }
}
