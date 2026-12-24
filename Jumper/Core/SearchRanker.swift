import Foundation

/// Anything the search list can show: an app or an action.
struct SearchCandidate<Item> {
    let item: Item
    /// Every name it can be found by (English, Korean, …).
    let names: [String]
    let usage: UsageStats
}

struct RankedResult<Item> {
    let item: Item
    let match: Matcher.Match
    let recentDays: Int
    let last: Date?
}

/// Orders matches as in DESIGN 5.1: exact names, then meaningful matches,
/// then scattered ones. Inside a group, the most days used in the last 90
/// days comes first, then the most recently used, then the closer match.
enum SearchRanker {
    static func rank<Item>(
        _ query: String,
        _ candidates: [SearchCandidate<Item>],
        now: Date = Date()
    ) -> [RankedResult<Item>] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        var results: [(RankedResult<Item>, String)] = []
        for c in candidates {
            var best: Matcher.Match?
            var bestName = ""
            for name in c.names {
                guard let m = Matcher.match(trimmed, name) else { continue }
                if best.map({ Matcher.Match.isBetter(m, than: $0) }) ?? true {
                    best = m
                    bestName = name
                }
            }
            if let best {
                results.append((RankedResult(
                    item: c.item, match: best,
                    recentDays: c.usage.recentDays(now: now), last: c.usage.last
                ), bestName))
            }
        }
        results.sort { a, b in
            let (x, y) = (a.0, b.0)
            if x.match.tier != y.match.tier { return x.match.tier < y.match.tier }
            if x.recentDays != y.recentDays { return x.recentDays > y.recentDays }
            if x.last != y.last { return (x.last ?? .distantPast) > (y.last ?? .distantPast) }
            if x.match.kind != y.match.kind { return x.match.kind < y.match.kind }
            if x.match.closeness != y.match.closeness { return x.match.closeness > y.match.closeness }
            return a.1.localizedStandardCompare(b.1) == .orderedAscending
        }
        return results.map(\.0)
    }
}
