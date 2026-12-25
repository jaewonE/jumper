import XCTest

/// Icon colours, the symbol list, and the YouTube action.
final class ActionColorTests: XCTestCase {
    func testHexIsCheckedAndNormalized() {
        XCTAssertEqual(ActionColor.normalized("#ff3b30"), "#FF3B30")
        XCTAssertEqual(ActionColor.normalized(" #00AAFF "), "#00AAFF")
        for bad in ["", "#FFF", "FF3B30", "#GG0000", "#FF3B3000", "red", "#ff3b3"] {
            XCTAssertNil(ActionColor.normalized(bad), bad)
        }
        XCTAssertEqual(ActionColor.parse("#FF0000"), RGB(1, 0, 0))
        XCTAssertNil(ActionColor.parse(nil))
        XCTAssertEqual(ActionColor.hex(RGB(1, 0.5, 0)), "#FF8000")
    }

    func testEveryColorIsVisibleInBothAppearances() {
        let samples = ["#FFFFFF", "#000000", "#FFFFE0", "#FFFF00", "#808080", "#FF0000", "#0000FF", "#00FF00"]
            + ActionColor.suggestions
        for hex in samples {
            let c = ActionColor.parse(hex)!
            for dark in [false, true] {
                let shown = ActionColor.forDisplay(c, dark: dark)
                for bg in dark ? ActionColor.darkBackgrounds : ActionColor.lightBackgrounds {
                    XCTAssertGreaterThanOrEqual(ActionColor.contrast(shown, on: bg), 3 - 0.0001, "\(hex) dark=\(dark)")
                }
            }
        }
    }

    func testVisibleColorsAreLeftAlone() {
        let blue = ActionColor.parse("#0040C0")!
        XCTAssertEqual(ActionColor.forDisplay(blue, dark: false), blue)
        let yellow = ActionColor.parse("#FFD60A")!
        XCTAssertEqual(ActionColor.forDisplay(yellow, dark: true), yellow)
    }

    func testHSBRoundTrip() {
        for hex in ["#FF0000", "#00FF00", "#0000FF", "#336699", "#FFCC00", "#808080", "#000000", "#FFFFFF"] {
            let c = ActionColor.parse(hex)!
            XCTAssertEqual(ActionColor.hex(HSB(c).rgb), hex)
        }
        XCTAssertEqual(HSB(RGB(1, 0, 0)).h, 0, accuracy: 0.0001)
        XCTAssertEqual(HSB(RGB(0, 0, 1)).h, 2.0 / 3, accuracy: 0.0001)
    }

    func testManifestColorIsOptionalAndKept() throws {
        let tmp = TempDir()
        tmp.write("actions/old/action.json", #"{"name":"old","runner":"bash","entry":"main.sh"}"#)
        tmp.write("actions/bad/action.json", #"{"name":"bad","runner":"bash","entry":"main.sh","color":"pink","icon":"no.such.symbol.xyz"}"#)
        tmp.write("actions/num/action.json", #"{"name":"num","runner":"bash","entry":"main.sh","color":12}"#)
        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions.map(\.name), ["bad", "num", "old"])
        XCTAssertNil(store.actions[2].manifest.color)
        XCTAssertNil(ActionColor.parse(store.actions[0].manifest.color))
        XCTAssertNil(store.actions[1].manifest.color)
        // Nothing is rewritten by loading.
        XCTAssertEqual(try String(contentsOf: tmp.url.appendingPathComponent("actions/bad/action.json"), encoding: .utf8),
                       #"{"name":"bad","runner":"bash","entry":"main.sh","color":"pink","icon":"no.such.symbol.xyz"}"#)
        var m = store.actions[2].manifest
        m.color = "#123456"
        try store.update(store.actions[2], with: m)
        XCTAssertEqual(ActionStore(configDirectory: tmp.url).actions.first { $0.name == "old" }?.manifest.color, "#123456")
    }
}

final class SymbolCatalogTests: XCTestCase {
    private func writeFiles(_ dir: TempDir, count: Int) {
        var availability: [String: String] = [:]
        for i in 0..<count { availability["sym\(i).fill"] = "2019" }
        availability["play.rectangle"] = "2019"
        availability["music.note"] = "2019"
        availability["iphone.restricted"] = "2019"
        availability["text.alignleft.rtl"] = "2019"
        availability["future.symbol"] = "2030"
        let files: [String: Any] = [
            "name_availability.plist": ["symbols": availability],
            "symbol_order.plist": ["music.note", "play.rectangle"],
            "symbol_search.plist": ["play.rectangle": ["youtube", "video"], "music.note": ["song"]],
            "symbol_restrictions.strings": ["iphone.restricted": "Apple only"],
        ]
        for (name, value) in files {
            let data = try! PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
            try! data.write(to: dir.url.appendingPathComponent(name))
        }
    }

    func testLoadsSystemFilesInOrderAndFilters() {
        let dir = TempDir()
        writeFiles(dir, count: 600)
        let c = SymbolCatalog.load(from: dir.url) { $0 != "future.symbol" }
        XCTAssertTrue(c.isFromSystem)
        XCTAssertEqual(Array(c.names.prefix(2)), ["music.note", "play.rectangle"])
        XCTAssertFalse(c.names.contains("iphone.restricted"))
        XCTAssertFalse(c.names.contains("future.symbol"))
        XCTAssertFalse(c.names.contains("text.alignleft.rtl"))
        XCTAssertEqual(c.names.count, 602)
        XCTAssertEqual(c.search("slide"), [])
        XCTAssertEqual(c.search("youtube"), ["play.rectangle"])
        XCTAssertEqual(c.search("song"), ["music.note"])
        XCTAssertEqual(c.search("music"), ["music.note"])
        XCTAssertEqual(c.search("").count, 602)
    }

    func testMissingOrOddFilesFallBackToTheBuiltInList() {
        let empty = TempDir()
        let a = SymbolCatalog.load(from: empty.url) { _ in true }
        XCTAssertFalse(a.isFromSystem)
        XCTAssertEqual(a.names, SymbolCatalog.builtIn)
        XCTAssertGreaterThanOrEqual(SymbolCatalog.builtIn.count, 180)
        XCTAssertEqual(Set(SymbolCatalog.builtIn).count, SymbolCatalog.builtIn.count)

        let odd = TempDir()
        try! Data(#"{"symbols": 5}"#.utf8).write(to: odd.url.appendingPathComponent("name_availability.plist"))
        XCTAssertFalse(SymbolCatalog.load(from: odd.url) { _ in true }.isFromSystem)

        let small = TempDir()
        writeFiles(small, count: 10)
        XCTAssertFalse(SymbolCatalog.load(from: small.url) { _ in true }.isFromSystem)
    }

    func testKoreanSearch() {
        let c = SymbolCatalog.fallback { _ in true }
        XCTAssertTrue(c.search("영상").contains("video"))
        XCTAssertTrue(c.search("음악").contains("music.note"))
        XCTAssertTrue(c.search("폴더").contains("folder"))
        XCTAssertTrue(c.search("날씨").contains("cloud"))
        XCTAssertTrue(c.search("검색").contains("magnifyingglass"))
        // While composing: 영ㅅ and 여 are on the way to 영상.
        XCTAssertTrue(c.search("영ㅅ").contains("video"))
        XCTAssertTrue(c.search("음").contains("music.note"))
        XCTAssertEqual(c.search("뷁뷁"), [])
        XCTAssertGreaterThanOrEqual(SymbolCatalog.koreanTerms.count, 150)
    }

    func testEnglishWordsMustAllMatch() {
        let c = SymbolCatalog.fallback { _ in true }
        XCTAssertEqual(c.search("play rectangle").first, "play.rectangle")
        XCTAssertFalse(c.search("play rectangle").contains("play"))
    }

    func testRealSystemCatalog() throws {
        let c = SymbolCatalog.load { _ in true }
        guard c.isFromSystem else { throw XCTSkip("CoreGlyphs metadata not readable here") }
        XCTAssertGreaterThan(c.names.count, 5000)
        XCTAssertTrue(c.search("slideshow").isEmpty == false)
    }
}

final class DefaultActionsTests: XCTestCase {
    func testYouTubeIsInstalledOnceAndNotRevived() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        var installed = DefaultActions.installMissing(into: store, installed: [])
        XCTAssertEqual(installed, ["youtube"])
        let yt = try XCTUnwrap(store.action(named: "youtube"))
        XCTAssertEqual(yt.manifest.runner, .python)
        XCTAssertEqual(yt.manifest.entry, "main.py")
        XCTAssertEqual(yt.manifest.input, .optional)
        XCTAssertEqual(yt.manifest.icon, "play.rectangle.fill")
        XCTAssertEqual(yt.manifest.color, "#FF0000")
        XCTAssertEqual(yt.manifest.origin, "jumper")
        XCTAssertEqual(yt.id, "youtube")

        try store.delete(yt)
        installed = DefaultActions.installMissing(into: store, installed: installed)
        XCTAssertNil(store.action(named: "youtube"))
        XCTAssertEqual(installed, ["youtube"])
    }

    func testExistingActionOfTheSameNameIsUntouched() throws {
        for (folder, name) in [("youtube", "Mine"), ("my-yt", "YouTube")] {
            let tmp = TempDir()
            let json = #"{"name":"\#(name)","runner":"python","entry":"main.py"}"#
            tmp.write("actions/\(folder)/action.json", json)
            tmp.write("actions/\(folder)/main.py", "print('mine')")
            let store = ActionStore(configDirectory: tmp.url)
            let installed = DefaultActions.installMissing(into: store, installed: [])
            XCTAssertEqual(installed, ["youtube"])
            XCTAssertEqual(try String(contentsOf: tmp.url.appendingPathComponent("actions/\(folder)/action.json"), encoding: .utf8), json)
            XCTAssertEqual(try String(contentsOf: tmp.url.appendingPathComponent("actions/\(folder)/main.py"), encoding: .utf8), "print('mine')")
            XCTAssertEqual(store.actions.count, 1)
        }
    }

    /// The script, with `open` replaced by a fake that records the address.
    func testYouTubeAddresses() async throws {
        guard PythonProbe.autodetect() != nil else { throw XCTSkip("no python3") }
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        _ = DefaultActions.installMissing(into: store, installed: [])
        let yt = try XCTUnwrap(store.action(named: "youtube"))
        let log = tmp.url.appendingPathComponent("open.log").path
        tmp.write("bin/open", "#!/bin/bash\nprintf '%s\\n' \"$@\" >> '\(log)'\n", executable: true)
        let marker = tmp.url.appendingPathComponent("pwned").path

        func address(for input: String?) async throws -> String {
            try? FileManager.default.removeItem(atPath: log)
            var req = try ActionRunner().request(for: yt, input: input)
            req.environment["PATH"] = tmp.url.appendingPathComponent("bin").path + ":" + (req.environment["PATH"] ?? "")
            let r = await ProcessRunner().run(req)
            XCTAssertTrue(r.succeeded, r.stderr)
            return try String(contentsOfFile: log, encoding: .utf8).trimmingCharacters(in: .newlines)
        }

        func decodedQuery(from urlString: String) -> String? {
            let prefix = "https://www.youtube.com/results?search_query="
            guard urlString.hasPrefix(prefix) else { return nil }
            return String(urlString.dropFirst(prefix.count))
                .replacingOccurrences(of: "+", with: "%20")
                .removingPercentEncoding
        }

        let home = try await address(for: nil)
        XCTAssertEqual(home, "https://www.youtube.com/")
        let blank = try await address(for: "   ")
        XCTAssertEqual(blank, "https://www.youtube.com/")
        let lofi = try await address(for: "lofi")
        XCTAssertEqual(lofi, "https://www.youtube.com/results?search_query=lofi")
        let korean = try await address(for: "로파이 & 재즈 100%")
        XCTAssertEqual(decodedQuery(from: korean), "로파이 & 재즈 100%")
        XCTAssertFalse(korean.contains(" "))
        let hostile = "\"quote\" 'single' $(touch \(marker)) `touch \(marker)` 🎧"
        let tricky = try await address(for: hostile)
        XCTAssertEqual(decodedQuery(from: tricky), hostile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker))
    }
}
