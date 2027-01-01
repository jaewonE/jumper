import XCTest

final class BrokenFileTests: XCTestCase {
    private func brokenCopies(in dir: URL, prefix: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix + ".broken-") }
    }

    func testLanguageDefaultsToEnglishAndRoundTrips() {
        XCTAssertEqual(JumperConfig().language, .english)
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": "⌘ Space"}"#)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).language, .english)
        var c = JumperConfig()
        c.language = .korean
        c.save(to: tmp.url)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).language, .korean)
    }

    func testWrongLanguageFallsBackToEnglishAndIsKept() throws {
        let tmp = TempDir()
        tmp.write("config.json", #"{"language": "fr", "searchURL": "https://x.test/?q={query}"}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.language, .english)
        XCTAssertEqual(c.searchURL, "https://x.test/?q={query}")
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"language": "fr"}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"language": 3}"#.utf8)))
        XCTAssertTrue(JumperConfig.isFullyReadable(Data(#"{"language": "ko"}"#.utf8)))
    }

    func testShowAppGridDefaultsToTrueAndRoundTrips() {
        XCTAssertTrue(JumperConfig().showAppGrid)
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": "⌘ Space"}"#)
        XCTAssertTrue(JumperConfig.load(from: tmp.url).showAppGrid)
        var c = JumperConfig()
        c.showAppGrid = false
        c.save(to: tmp.url)
        XCTAssertFalse(JumperConfig.load(from: tmp.url).showAppGrid)
        c.showAppGrid = true
        c.save(to: tmp.url)
        XCTAssertTrue(JumperConfig.load(from: tmp.url).showAppGrid)
    }

    func testWrongShowAppGridFallsBackToTrueAndIsKept() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"showAppGrid": "no", "searchURL": "https://x.test/?q={query}"}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertTrue(c.showAppGrid)
        XCTAssertEqual(c.searchURL, "https://x.test/?q={query}")
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"showAppGrid": "no"}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"showAppGrid": 1}"#.utf8)))
        XCTAssertTrue(JumperConfig.isFullyReadable(Data(#"{"showAppGrid": false}"#.utf8)))
        c.save(to: tmp.url)
        XCTAssertEqual(brokenCopies(in: tmp.url, prefix: "config.json").count, 1)
    }

    func testPanelPlacementDefaultsToTopCenterAndRoundTrips() {
        XCTAssertEqual(JumperConfig().panelPlacement, .topCenter)
        XCTAssertNil(JumperConfig().lastPanelPosition)
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": "⌘ Space"}"#)
        let loaded = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(loaded.panelPlacement, .topCenter)
        XCTAssertNil(loaded.lastPanelPosition)

        var c = JumperConfig()
        c.panelPlacement = .lastPosition
        c.lastPanelPosition = PanelPosition(x: 240, top: 720)
        c.save(to: tmp.url)
        let again = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(again.panelPlacement, .lastPosition)
        XCTAssertEqual(again.lastPanelPosition, PanelPosition(x: 240, top: 720))
    }

    func testWrongPanelPlacementAndPositionFallBackAndAreKept() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"panelPlacement": "bottom", "lastPanelPosition": {"x": "bad", "top": 500}, "searchURL": "https://x.test/?q={query}"}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.panelPlacement, .topCenter)
        XCTAssertNil(c.lastPanelPosition)
        XCTAssertEqual(c.searchURL, "https://x.test/?q={query}")

        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"panelPlacement": "bottom"}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"panelPlacement": 1}"#.utf8)))
        XCTAssertTrue(JumperConfig.isFullyReadable(Data(#"{"panelPlacement": "lastPosition"}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"lastPanelPosition": "bad"}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"lastPanelPosition": {"x": 100}}"#.utf8)))
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"lastPanelPosition": {"x": true, "top": 100}}"#.utf8)))
        XCTAssertTrue(JumperConfig.isFullyReadable(Data(#"{"lastPanelPosition": {"x": 100, "top": 500}}"#.utf8)))

        c.save(to: tmp.url)
        XCTAssertEqual(brokenCopies(in: tmp.url, prefix: "config.json").count, 1)
    }

    func testTopCenterPlacementSplitsFreeHeightOneToTwo() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let pos = PanelPosition.topCenter(in: screen, panelWidth: 680, panelHeight: 540)
        XCTAssertEqual(pos.x, 380, accuracy: 0.001)
        XCTAssertEqual(pos.top, 780, accuracy: 0.001)
    }

    func testTopCenterKeepsTheSameRatioOnAnyScreen() {
        for height in [700.0, 870, 1050, 1410, 1890] {
            for panel in [96.0, 546] {
                let screen = CGRect(x: 0, y: 40, width: 1080, height: height)
                let top = PanelPosition.topCenter(in: screen, panelWidth: 680, panelHeight: panel).top
                let above = screen.maxY - top, below = top - panel - screen.minY
                XCTAssertEqual(below, above * 2, accuracy: 0.001, "\(height) \(panel)")
            }
        }
        // Too short for the whole launcher: it starts at the top and the grid shrinks.
        let short = CGRect(x: 0, y: 0, width: 1024, height: 500)
        XCTAssertEqual(PanelPosition.topCenter(in: short, panelWidth: 680, panelHeight: 546).top, 500)
    }

    func testTopCenterAccountsForMenuBarAndDock() {
        // 1440x900 screen with 25pt menu bar at top and 65pt Dock at bottom -> visible height 810.
        let bottomDock = CGRect(x: 0, y: 65, width: 1440, height: 810)
        let p1 = PanelPosition.topCenter(in: bottomDock, panelWidth: 680, panelHeight: 540)
        XCTAssertEqual(p1.x, 380, accuracy: 0.001)
        XCTAssertEqual(p1.top, 875 - 90, accuracy: 0.001)

        // 1440x900 screen with 25pt menu bar and 70pt Dock on the left -> visible width 1370.
        let leftDock = CGRect(x: 70, y: 0, width: 1370, height: 875)
        let p2 = PanelPosition.topCenter(in: leftDock, panelWidth: 680, panelHeight: 540)
        XCTAssertEqual(p2.x, 70 + 1370.0 / 2 - 340, accuracy: 0.001)
        XCTAssertEqual(p2.top, 875 - 335.0 / 3, accuracy: 0.001)
    }

    func testPlacementOnSecondDisplay() {
        let primary = CGRect(x: 0, y: 60, width: 1440, height: 815)
        let right = CGRect(x: 1440, y: 0, width: 1920, height: 1050)
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1050)

        let onRight = PanelPosition.resolve(
            placement: .topCenter, saved: nil,
            activeVisibleFrame: right, visibleFrames: [primary, right],
            panelWidth: 680, panelHeight: 540, barHeight: 52
        )
        XCTAssertEqual(onRight.x, 1440 + 960 - 340, accuracy: 0.001)
        XCTAssertEqual(onRight.top, 1050 - 170, accuracy: 0.001)

        let onLeft = PanelPosition.resolve(
            placement: .topCenter, saved: nil,
            activeVisibleFrame: left, visibleFrames: [primary, left],
            panelWidth: 680, panelHeight: 540, barHeight: 52
        )
        XCTAssertEqual(onLeft.x, -1920 + 960 - 340, accuracy: 0.001)
        XCTAssertEqual(onLeft.top, 1050 - 170, accuracy: 0.001)

        // Last position on a connected second display is preserved even when the mouse is on primary.
        let savedOnRight = PanelPosition(x: 1600, top: 800)
        let resolved = PanelPosition.resolve(
            placement: .lastPosition, saved: savedOnRight,
            activeVisibleFrame: primary, visibleFrames: [primary, right],
            panelWidth: 680, panelHeight: 540, barHeight: 52
        )
        XCTAssertEqual(resolved, savedOnRight)
    }

    func testLastPositionFallsBackToTopCenterWhenOffScreenOrMissing() {
        let primary = CGRect(x: 0, y: 60, width: 1440, height: 810)
        let fallback = PanelPosition.topCenter(in: primary, panelWidth: 680, panelHeight: 540)

        // Missing saved position.
        XCTAssertEqual(
            PanelPosition.resolve(placement: .lastPosition, saved: nil, activeVisibleFrame: primary, visibleFrames: [primary], panelWidth: 680, panelHeight: 540, barHeight: 52),
            fallback
        )

        // Valid saved position inside screen is kept in lastPosition mode, ignored in topCenter mode.
        let valid = PanelPosition(x: 120, top: 700)
        XCTAssertEqual(
            PanelPosition.resolve(placement: .lastPosition, saved: valid, activeVisibleFrame: primary, visibleFrames: [primary], panelWidth: 680, panelHeight: 540, barHeight: 52),
            valid
        )
        XCTAssertEqual(
            PanelPosition.resolve(placement: .topCenter, saved: valid, activeVisibleFrame: primary, visibleFrames: [primary], panelWidth: 680, panelHeight: 540, barHeight: 52),
            fallback
        )

        // Off-screen or partially clipped query bar falls back to top-center.
        let badPositions = [
            PanelPosition(x: 2000, top: 700),    // disconnected right display
            PanelPosition(x: -10, top: 700),     // left edge clipped
            PanelPosition(x: 800, top: 700),     // right edge past 1440 (800 + 680 = 1480)
            PanelPosition(x: 100, top: 871),     // top edge inside menu bar (> 870)
            PanelPosition(x: 100, top: 100),     // bottom of query bar inside Dock (100 - 52 = 48 < 60)
        ]
        for bad in badPositions {
            XCTAssertEqual(
                PanelPosition.resolve(placement: .lastPosition, saved: bad, activeVisibleFrame: primary, visibleFrames: [primary], panelWidth: 680, panelHeight: 540, barHeight: 52),
                fallback,
                "Expected fallback for \(bad)"
            )
        }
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
