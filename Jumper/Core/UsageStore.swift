import Foundation

/// How often something was used: the local calendar days it was used on, and
/// the last time.
struct UsageStats: Equatable {
    var days: Set<String> = []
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

    func merged(with other: UsageStats) -> UsageStats {
        let last: Date? = switch (self.last, other.last) {
        case let (a?, b?): max(a, b)
        case let (a?, nil): a
        case let (nil, b?): b
        default: nil
        }
        return UsageStats(days: days.union(other.days), last: last)
    }

    static func from(dates: [Date], calendar: Calendar = .current) -> UsageStats {
        UsageStats(days: Set(dates.map { dayKey($0, calendar: calendar) }), last: dates.max())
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
        return UsageStats(days: Set(e.days), last: e.last)
    }

    func record(_ key: String, at date: Date = Date(), calendar: Calendar = .current) {
        lock.lock()
        var entry = entries[key] ?? Entry(days: [], last: nil)
        let today = UsageStats.dayKey(date, calendar: calendar)
        if !entry.days.contains(today) { entry.days.append(today) }
        let cutoff = UsageStats.dayKey(
            calendar.date(byAdding: .day, value: -(UsageStats.window - 1), to: date) ?? date,
            calendar: calendar
        )
        entry.days = entry.days.filter { $0 >= cutoff }.sorted()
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
