import XCTest

final class QueryTextTests: XCTestCase {
    // D5
    func testLineBreaksRoundTrip() {
        for value in ["a\nb", "a\r\nb\rc", "\n", "plain", "한글\n줄"] {
            let shown = QueryText.display(value)
            XCTAssertFalse(QueryText.hasLineBreak(shown), value)
            XCTAssertEqual((shown as NSString).length, (value as NSString).length, "same length keeps the cursor")
            XCTAssertEqual(QueryText.value(shown), value)
        }
    }

    // D5: the script gets the line breaks as they were.
    func testMultilineInputReachesScriptIntact() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let out = tmp.url.appendingPathComponent("arg.bin").path
        let a = try store.add(ActionManifest(name: "dump", runner: .bash, entry: "main.sh"),
                              script: "printf '%s' \"$1\" > '\(out)'; echo \"$#\"")
        let input = QueryText.value(QueryText.display("line 1\nline 2\r\nline 3"))
        let r = await ActionRunner().run(a, input: input)
        XCTAssertEqual(r.lines, ["1"])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: out)), Data("line 1\nline 2\r\nline 3".utf8))
    }
}

final class BusyFieldTests: XCTestCase {
    // D7
    func testQueryIsReadOnlyWhileBusy() {
        let make = Action.make
        var s = LauncherState(search: { _ in [] }, actions: { [make] })
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("prompt")
        _ = s.handle(.enter)
        s.setQuery("promp")
        XCTAssertEqual(s.query, "prompt")
        XCTAssertEqual(s.handle(.escape), [.cancel])
    }
}
