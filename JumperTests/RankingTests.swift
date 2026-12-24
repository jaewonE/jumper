import XCTest

final class RankingTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }()
    private lazy var now = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12))!

    private func daysAgo(_ n: Int) -> Date { cal.date(byAdding: .day, value: -n, to: now)! }

    private func usage(_ ago: [Int]) -> UsageStats {
        UsageStats.from(dates: ago.map(daysAgo), calendar: cal)
    }

    func testRecentDaysCountsDistinctDaysInNinety() {
        var dates = [daysAgo(0), daysAgo(0), daysAgo(1), daysAgo(89), daysAgo(90), daysAgo(200)]
        dates.append(daysAgo(0).addingTimeInterval(-3600))
        let stats = UsageStats.from(dates: dates, calendar: cal)
        XCTAssertEqual(stats.recentDays(now: now, calendar: cal), 3)
        XCTAssertEqual(stats.last, daysAgo(0))
    }

    func testMergeUnionsDays() {
        let a = usage([0, 1])
        let b = usage([1, 2])
        XCTAssertEqual(a.merged(with: b).recentDays(now: now, calendar: cal), 3)
    }

    func testMostUsedWithinTierFirst() {
        let candidates = [
            SearchCandidate(item: "Catalog", names: ["Catalog"], usage: usage([0])),
            SearchCandidate(item: "Cathode", names: ["Cathode"], usage: usage([0, 1, 2, 3])),
            SearchCandidate(item: "ChatGPT", names: ["ChatGPT"], usage: usage(Array(0..<60))),
        ]
        let ranked = SearchRanker.rank("cat", candidates, now: now).map(\.item)
        // ChatGPT is used most, but only matches scattered; meaningful matches win.
        XCTAssertEqual(ranked, ["Cathode", "Catalog", "ChatGPT"])
    }

    func testOldUsageDoesNotCount() {
        let candidates = [
            SearchCandidate(item: "Old", names: ["Notes Old"], usage: usage([100, 120, 150, 200])),
            SearchCandidate(item: "New", names: ["Notes New"], usage: usage([3])),
        ]
        XCTAssertEqual(SearchRanker.rank("notes", candidates, now: now).map(\.item), ["New", "Old"])
    }

    func testTieBrokenByRecencyThenScore() {
        let candidates = [
            SearchCandidate(item: "A", names: ["Mail Alpha"], usage: usage([5, 6])),
            SearchCandidate(item: "B", names: ["Mail Beta"], usage: usage([1, 7])),
            SearchCandidate(item: "C", names: ["Xmail"], usage: UsageStats()),
            SearchCandidate(item: "D", names: ["Mailbox"], usage: UsageStats()),
        ]
        XCTAssertEqual(SearchRanker.rank("mail", candidates, now: now).map(\.item), ["B", "A", "D", "C"])
    }

    func testExactNameAlwaysFirst() {
        let candidates = [
            SearchCandidate(item: "Mailspring", names: ["Mailspring"], usage: usage(Array(0..<30))),
            SearchCandidate(item: "Mail", names: ["Mail", "메일"], usage: UsageStats()),
        ]
        XCTAssertEqual(SearchRanker.rank("mail", candidates, now: now).first?.item, "Mail")
        XCTAssertEqual(SearchRanker.rank("메일", candidates, now: now).first?.item, "Mail")
    }

    func testKoreanAndEnglishNamesBothFind() {
        let calc = SearchCandidate(item: "calc", names: ["Calculator", "계산기"], usage: UsageStats())
        XCTAssertEqual(SearchRanker.rank("calculator", [calc], now: now).count, 1)
        XCTAssertEqual(SearchRanker.rank("계산ㄱ", [calc], now: now).count, 1)
    }

    func testUsageStoreRecordsAndPrunes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = UsageStore(directory: dir)
        store.record("action:x", at: daysAgo(120), calendar: cal)
        store.record("action:x", at: daysAgo(2), calendar: cal)
        store.record("action:x", at: daysAgo(2), calendar: cal)
        store.record("action:x", at: daysAgo(0), calendar: cal)
        let reloaded = UsageStore(directory: dir)
        let stats = reloaded.stats(for: "action:x")
        XCTAssertEqual(stats.days.count, 2)
        XCTAssertEqual(stats.recentDays(now: now, calendar: cal), 2)
    }
}
