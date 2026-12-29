import Foundation

/// How often something was used: the local calendar days it was used on,
/// per-day run counts, and the last time.
struct UsageStats: Equatable {
    var days: Set<String> = []
    /// Per-day run counts (`yyyy-MM-dd` -> count). Days missing here (from 1.2.0) count as 1.
    var counts: [String: Int] = [:]
    var last: Date?

    static let window = 90

    /// Days used within the last 90 days, today included.
    func recentDays(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let cutoff = UsageStats.dayKey(
            calendar.date(byAdding: .day, value: -(UsageStats.window - 1), to: now) ?? now,
            calendar: calendar
        )
        return days.reduce(0) { $0 + ($1 >= cutoff ? 1 : 0) }
    }

    /// Total runs within the last 90 days, today included. Older records
    /// without per-day counts count as 1 per recorded day.
    func recentCount(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let cutoff = UsageStats.dayKey(
            calendar.date(byAdding: .day, value: -(UsageStats.window - 1), to: now) ?? now,
            calendar: calendar
        )
        var total = 0
        for day in days where day >= cutoff {
            total += max(1, counts[day] ?? 1)
        }
        for (day, count) in counts where day >= cutoff && !days.contains(day) && count > 0 {
            total += count
        }
        return total
    }

    func merged(with other: UsageStats) -> UsageStats {
        let last: Date? = switch (self.last, other.last) {
        case let (a?, b?): max(a, b)
        case let (a?, nil): a
        case let (nil, b?): b
        default: nil
        }
        var mergedCounts = counts
        for (day, count) in other.counts {
            mergedCounts[day] = (mergedCounts[day] ?? 0) + count
        }
        return UsageStats(days: days.union(other.days), counts: mergedCounts, last: last)
    }

    static func from(dates: [Date], calendar: Calendar = .current) -> UsageStats {
        var counts: [String: Int] = [:]
        for d in dates {
            let key = dayKey(d, calendar: calendar)
            counts[key, default: 0] += 1
        }
        return UsageStats(days: Set(counts.keys), counts: counts, last: dates.max())
    }

    /// `yyyy-MM-dd` in the local calendar. Sorts the same way as dates.
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Launches made from Jumper, kept in `usage.json`. Apps also get the dates
/// macOS records for them; actions only have these.
final class UsageStore {
    private struct Entry: Codable {
        var days: [String]
        var counts: [String: Int]?
        var last: Date?
    }

    private let url: URL
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    init(directory: URL = Paths.configDirectory) {
        url = directory.appendingPathComponent("usage.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? Self.decoder.decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    static func appKey(bundleID: String?, path: String) -> String { "app:" + (bundleID ?? path) }
    static func actionKey(_ name: String) -> String { "action:" + name.lowercased() }

    func stats(for key: String) -> UsageStats {
        lock.lock(); defer { lock.unlock() }
        guard let e = entries[key] else { return UsageStats() }
        return UsageStats(days: Set(e.days), counts: e.counts ?? [:], last: e.last)
    }

    /// Orders actions by run count in the last 90 days, then most recently used, then name.
    func sortedActions(_ actions: [Action], now: Date = Date(), calendar: Calendar = .current) -> [Action] {
        let keyed = actions.map { action -> (action: Action, count: Int, last: Date) in
            let s = stats(for: UsageStore.actionKey(action.name))
            return (action, s.recentCount(now: now, calendar: calendar), s.last ?? .distantPast)
        }
        return keyed.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            if a.last != b.last { return a.last > b.last }
            return a.action.name.localizedStandardCompare(b.action.name) == .orderedAscending
        }.map(\.action)
    }

    func record(_ key: String, at date: Date = Date(), calendar: Calendar = .current) {
        lock.lock()
        var entry = entries[key] ?? Entry(days: [], counts: nil, last: nil)
        let today = UsageStats.dayKey(date, calendar: calendar)
        var counts = entry.counts ?? [:]
        // Preserve 1.2.0 entries as 1 run per recorded day before incrementing.
        for day in entry.days where counts[day] == nil {
            counts[day] = 1
        }
        if !entry.days.contains(today) { entry.days.append(today) }
        counts[today, default: 0] += 1
        let cutoff = UsageStats.dayKey(
            calendar.date(byAdding: .day, value: -(UsageStats.window - 1), to: date) ?? date,
            calendar: calendar
        )
        entry.days = entry.days.filter { $0 >= cutoff }.sorted()
        entry.counts = counts.filter { $0.key >= cutoff && $0.value > 0 }
        entry.last = date
        entries[key] = entry
        let snapshot = entries
        lock.unlock()
        save(snapshot)
    }

    func rename(_ oldKey: String, to newKey: String) {
        lock.lock()
        if let e = entries.removeValue(forKey: oldKey) { entries[newKey] = e }
        let snapshot = entries
        lock.unlock()
        save(snapshot)
    }

    private func save(_ snapshot: [String: Entry]) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A usage.json that could not be read is kept, not written over.
        BrokenFile.preserveIfUnreadable(url) { data in
            (try? Self.decoder.decode([String: Entry].self, from: data)) != nil
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
