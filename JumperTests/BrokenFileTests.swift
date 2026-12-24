import XCTest

final class BrokenFileTests: XCTestCase {
    private func brokenCopies(in dir: URL, prefix: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix + ".broken-") }
    }

    // D3
    func testConfigKeepsGoodKeysWhenOneIsWrong() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": 5, "searchURL": "https://x.test/?q={query}", "claudeModel": "opus"}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.hotkey, JumperConfig().hotkey)
        XCTAssertEqual(c.searchURL, "https://x.test/?q={query}")
        XCTAssertEqual(c.settings(for: .claude).family, "opus")
    }

    // D3
    func testUnreadableConfigIsKeptBeforeSaving() throws {
        let tmp = TempDir()
        let original = #"{"searchURL": "https://mine.test/?q={query}", "claudeModel": "op"#
        tmp.write("config.json", original)
        var c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.searchURL, JumperConfig.defaultSearchURL)
        c.autoRunAfterMake = false
        c.save(to: tmp.url)
        let copies = brokenCopies(in: tmp.url, prefix: "config.json")
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try String(contentsOf: copies[0], encoding: .utf8), original)
        XCTAssertFalse(JumperConfig.load(from: tmp.url).autoRunAfterMake)
    }

    // D3: a file with one wrong key is also kept, since saving drops that value.
    func testPartlyWrongConfigIsKeptBeforeSaving() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": 5, "searchURL": "https://x.test/?q={query}"}"#)
        let c = JumperConfig.load(from: tmp.url)
        c.save(to: tmp.url)
        XCTAssertEqual(brokenCopies(in: tmp.url, prefix: "config.json").count, 1)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).searchURL, "https://x.test/?q={query}")
    }

    func testGoodConfigIsNotCopied() {
        let tmp = TempDir()
        var c = JumperConfig()
        c.setSettings(ProviderSettings(family: "opus"), for: .claude)
        c.save(to: tmp.url)
        c.autoRunAfterMake = false
        c.save(to: tmp.url)
        XCTAssertEqual(brokenCopies(in: tmp.url, prefix: "config.json").count, 0)
        XCTAssertTrue(JumperConfig.isFullyReadable(try! Data(contentsOf: tmp.url.appendingPathComponent("config.json"))))
    }

    // D2
    func testUnreadableUsageIsKeptBeforeSaving() throws {
        let tmp = TempDir()
        let original = #"{"app:com.x": {"days": ["2026-12-01"], "last": "garbage"}}"#
        tmp.write("usage.json", original)
        let store = UsageStore(directory: tmp.url)
        store.record("action:good")
        let copies = brokenCopies(in: tmp.url, prefix: "usage.json")
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try String(contentsOf: copies[0], encoding: .utf8), original)
        XCTAssertEqual(UsageStore(directory: tmp.url).stats(for: "action:good").days.count, 1)
        // Later saves leave the copy alone and make no more.
        store.record("action:other")
        XCTAssertEqual(brokenCopies(in: tmp.url, prefix: "usage.json").count, 1)
    }

    func testBrokenNamesDoNotCollide() {
        let tmp = TempDir()
        let url = tmp.write("x.json", "1")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let a = BrokenFile.preserveIfUnreadable(url, now: now) { _ in false }
        tmp.write("x.json", "2")
        let b = BrokenFile.preserveIfUnreadable(url, now: now) { _ in false }
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a, b)
    }
}
