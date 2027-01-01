import Foundation

/// What Tab does with the query (DESIGN 6.4).
enum TabResolution: Equatable {
    /// Pin this action.
    case pin(Action)
    /// Replace the query with this and show the candidates.
    case complete(String, candidates: [Action])
    /// Leave the query; show these candidates.
    case list([Action])
    /// Nothing to complete.
    case none
}

enum ActionResolver {
    static let separators: Set<Character> = ["-", "_", " "]

    /// - Parameters:
    ///   - chosen: an action the user picked with the arrow keys.
    ///   - highlighted: the action highlighted in the list, if any; pinned
    ///     when several candidates have nothing more in common.
    static func resolve(
        query: String,
        actions: [Action],
        chosen: Action? = nil,
        highlighted: Action? = nil
    ) -> TabResolution {
        if let chosen { return .pin(chosen) }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return .none }
        let qJamo = Hangul.jamo(q)

        // Names come before aliases, and a start before a part: with the
        // alias `tube` on youtube, `tu` is youtube unless a name starts with it.
        if let exact = actions.first(where: { Hangul.jamo($0.name) == qJamo })
            ?? actions.first(where: { $0.aliases.contains { Hangul.jamo($0) == qJamo } }) {
            return .pin(exact)
        }

        for names in [{ [$0.name] }, { $0.aliases }] as [(Action) -> [String]] {
            let prefixed = actions.compactMap { action -> (action: Action, name: String)? in
                names(action).first { Hangul.jamo($0).hasPrefix(qJamo) }.map { (action, $0) }
            }
            if prefixed.count == 1 { return .pin(prefixed[0].action) }
            if prefixed.count > 1 {
                let candidates = prefixed.map(\.action)
                let common = commonPrefix(prefixed.map(\.name))
                if Hangul.jamo(common).count > qJamo.count {
                    return .complete(common, candidates: candidates)
                }
                let pick = highlighted.flatMap { h in candidates.first { $0.id == h.id } } ?? candidates[0]
                return .pin(pick)
            }
        }

        let containing = actions.filter { action in
            action.searchNames.contains { Hangul.containsAtCharacterStart($0, jamo: qJamo) }
        }
        if containing.count == 1 { return .pin(containing[0]) }
        if containing.count > 1 { return .list(containing) }
        return .none
    }

    /// The common start of `names`, ignoring case, in the first name's
    /// spelling, cut right after its last separator if it has one:
    /// `uuid-v3` and `uuid-v4` give `uuid-`, not `uuid-v`. Without a
    /// separator it is the common characters.
    static func commonPrefix(_ names: [String]) -> String {
        guard let first = names.first else { return "" }
        var common = Array(first)
        for name in names.dropFirst() {
            let chars = Array(name)
            var i = 0
            while i < common.count, i < chars.count,
                  String(common[i]).lowercased() == String(chars[i]).lowercased() {
                i += 1
            }
            common = Array(common.prefix(i))
        }
        if let lastSep = common.lastIndex(where: { separators.contains($0) }) {
            return String(common[..<(lastSep + 1)])
        }
        return String(common)
    }
}
