import Foundation

/// Hangul syllables to jamo, so text can be compared while it is still being
/// typed: "곗" (ㄱㅖㅅ) is on the way to "계산기" (ㄱㅖㅅㅏㄴㄱㅣ), even though
/// neither syllable equals the other.
enum Hangul {
    private static let choseong: [String] = [
        "ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ", "ㅅ",
        "ㅆ", "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ",
    ]
    // Compound vowels are already split: ㅘ → ㅗㅏ.
    private static let jungseong: [String] = [
        "ㅏ", "ㅐ", "ㅑ", "ㅒ", "ㅓ", "ㅔ", "ㅕ", "ㅖ", "ㅗ", "ㅗㅏ",
        "ㅗㅐ", "ㅗㅣ", "ㅛ", "ㅜ", "ㅜㅓ", "ㅜㅔ", "ㅜㅣ", "ㅠ", "ㅡ", "ㅡㅣ", "ㅣ",
    ]
    // Compound finals are already split: ㄳ → ㄱㅅ.
    private static let jongseong: [String] = [
        "", "ㄱ", "ㄲ", "ㄱㅅ", "ㄴ", "ㄴㅈ", "ㄴㅎ", "ㄷ", "ㄹ", "ㄹㄱ",
        "ㄹㅁ", "ㄹㅂ", "ㄹㅅ", "ㄹㅌ", "ㄹㅍ", "ㄹㅎ", "ㅁ", "ㅂ", "ㅂㅅ", "ㅅ",
        "ㅆ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ",
    ]
    /// Compound jamo typed on their own (compatibility jamo), split the same way.
    private static let compoundJamo: [Character: String] = [
        "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ",
        "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅅ", "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ",
        "ㅘ": "ㅗㅏ", "ㅙ": "ㅗㅐ", "ㅚ": "ㅗㅣ", "ㅝ": "ㅜㅓ", "ㅞ": "ㅜㅔ", "ㅟ": "ㅜㅣ", "ㅢ": "ㅡㅣ",
    ]

    static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xAC00...0xD7A3, 0x1100...0x11FF, 0x3130...0x318F: return true
        default: return false
        }
    }

    static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isHangul)
    }

    /// Lowercased, composed (NFC) text with every Hangul syllable and
    /// compound jamo spelled out as single jamo. File names can carry
    /// decomposed (NFD) Hangul, so the text is composed first.
    /// Whether `query` (already jamo) occurs in `text` starting at the start
    /// of a character: 산 is in 계산기, but ㄱ is not in 카카오톡 just because
    /// 톡 ends in ㄱ.
    static func containsAtCharacterStart(_ text: String, jamo query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let composed = text.precomposedStringWithCanonicalMapping.lowercased()
        let full = jamo(composed)
        var offset = full.startIndex
        for ch in composed {
            let piece = jamo(String(ch))
            if full[offset...].hasPrefix(query) { return true }
            offset = full.index(offset, offsetBy: piece.count, limitedBy: full.endIndex) ?? full.endIndex
            if offset == full.endIndex { break }
        }
        return false
    }

    static func jamo(_ text: String) -> String {
        let composed = text.precomposedStringWithCanonicalMapping.lowercased()
        var out = ""
        out.reserveCapacity(composed.unicodeScalars.count * 3)
        for scalar in composed.unicodeScalars {
            let v = scalar.value
            if (0xAC00...0xD7A3).contains(v) {
                let index = Int(v - 0xAC00)
                out += choseong[index / (21 * 28)]
                out += jungseong[(index % (21 * 28)) / 28]
                out += jongseong[index % 28]
            } else if let split = compoundJamo[Character(scalar)] {
                out += split
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
