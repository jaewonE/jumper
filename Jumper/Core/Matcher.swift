import Foundation

/// Decides whether a typed query fits a name, and how well (DESIGN 5.1).
///
/// Hangul is compared as jamo wherever whole-word matching is done, so a
/// syllable still being composed keeps its results: 곗 (ㄱㅖㅅ) is on the
/// way to 계산기 (ㄱㅖㅅㅏㄴㄱㅣ).
enum Matcher {
    /// The groups results are listed in. Lower comes first.
    enum Tier: Int, Comparable {
        /// The whole name.
        case exact = 0
        /// The start of the name, its initials (`vsc`), or a part of it.
        case meaningful = 1
        /// Only the letters, spread out: `cat` in ChatGPT.
        case scattered = 2

        static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    /// What kind of fit it is, from best to worst.
    enum Kind: Int, Comparable {
        case whole, start, initials, inside, spread

        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }

        var tier: Tier {
            switch self {
            case .whole: return .exact
            case .start, .initials, .inside: return .meaningful
            case .spread: return .scattered
            }
        }
    }

    struct Match: Equatable {
        let kind: Kind
        /// 0…1: how much of the name the query covers, or for spread
        /// letters how close together they are. Breaks ties last.
        let closeness: Double

        var tier: Tier { kind.tier }

        /// Better first: by kind, then closeness.
        static func isBetter(_ a: Match, than b: Match) -> Bool {
            a.kind != b.kind ? a.kind < b.kind : a.closeness > b.closeness
        }
    }

    static func match(_ query: String, _ name: String) -> Match? {
        let q = fold(query)
        let n = fold(name)
        guard !q.isEmpty, !n.isEmpty else { return nil }
        let qj = Hangul.jamo(q), nj = Hangul.jamo(n)
        let coverage = min(1, Double(qj.count) / Double(nj.count))

        if qj == nj { return Match(kind: .whole, closeness: 1) }
        if nj.hasPrefix(qj) { return Match(kind: .start, closeness: coverage) }
        if initialsFit(q, name) { return Match(kind: .initials, closeness: coverage) }
        if Hangul.containsAtCharacterStart(n, jamo: qj) { return Match(kind: .inside, closeness: coverage) }
        // Spread letters are matched as whole characters: spread jamo
        // would tie unrelated Hangul names together.
        if let tightness = spread(Array(q), in: Array(n)) {
            return Match(kind: .spread, closeness: tightness)
        }
        return nil
    }

    /// Composed and lowercased, so decomposed file names compare equal.
    static func fold(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.lowercased()
    }

    // MARK: - Initials

    /// The letters that start a word in `name`: the first one, any after a
    /// space, `-`, `_` or `.`, and a capital after a small letter
    /// ("OrbStack" → O S, "Visual Studio Code" → V S C).
    static func initials(of name: String) -> [Character] {
        var out: [Character] = []
        var previous: Character?
        for c in name {
            defer { previous = c }
            guard c.isLetter || c.isNumber else { continue }
            guard let p = previous else { out.append(c); continue }
            let afterBreak = p == " " || p == "-" || p == "_" || p == "."
            let camelHump = c.isUppercase && p.isLowercase
            if afterBreak || camelHump { out.append(c) }
        }
        return out
    }

    /// The query's letters appear, in order, among the name's initials.
    private static func initialsFit(_ foldedQuery: String, _ name: String) -> Bool {
        let heads = initials(of: name).map { Character($0.lowercased()) }
        return inOrder(Array(foldedQuery), within: heads) != nil
    }

    // MARK: - Spread letters

    /// How tightly `query` sits inside `name` when its characters appear in
    /// order with gaps: the query's length over the span it takes.
    static func spread(_ query: [Character], in name: [Character]) -> Double? {
        guard let (first, last) = inOrder(query, within: name) else { return nil }
        return Double(query.count) / Double(last - first + 1)
    }

    /// The first and last index used when `needle` is found in order in
    /// `hay`, or nil when it is not.
    private static func inOrder(_ needle: [Character], within hay: [Character]) -> (Int, Int)? {
        guard !needle.isEmpty else { return nil }
        var k = 0
        var start = -1
        for (i, c) in hay.enumerated() where c == needle[k] {
            if start < 0 { start = i }
            k += 1
            if k == needle.count { return (start, i) }
        }
        return nil
    }
}
