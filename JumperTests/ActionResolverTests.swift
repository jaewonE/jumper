import XCTest

final class ActionResolverTests: XCTestCase {
    let youtube = testAction("YouTube")
    let uuid3 = testAction("uuid-v3")
    let uuid4 = testAction("uuid-v4")
    let makeQR = testAction("make-qr")
    var all: [Action] { [Action.make, youtube, uuid3, uuid4, makeQR] }

    func testSingleCandidatePins() {
        XCTAssertEqual(ActionResolver.resolve(query: "you", actions: all), .pin(youtube))
        XCTAssertEqual(ActionResolver.resolve(query: "YOU", actions: all), .pin(youtube))
    }

    func testCommonPrefixStopsAtSeparator() {
        XCTAssertEqual(ActionResolver.resolve(query: "uu", actions: all),
                       .complete("uuid-", candidates: [uuid3, uuid4]))
        XCTAssertEqual(ActionResolver.commonPrefix(["uuid-v3", "uuid-v4"]), "uuid-")
    }

    func testWithoutSeparatorUsesCharacters() {
        XCTAssertEqual(ActionResolver.commonPrefix(["foobar", "foobaz"]), "fooba")
        XCTAssertEqual(ActionResolver.commonPrefix(["new tab", "new_window"]), "new")
    }

    /// Once the query is the cut common part, there is nothing more to fill:
    /// Tab pins the highlighted action, or the first candidate.
    func testTabAfterCutCommonPartPins() {
        XCTAssertEqual(ActionResolver.resolve(query: "uuid-", actions: all), .pin(uuid3))
        XCTAssertEqual(ActionResolver.resolve(query: "uuid-", actions: all, highlighted: uuid4), .pin(uuid4))
        // A highlighted item that is not a candidate falls back to the first.
        XCTAssertEqual(ActionResolver.resolve(query: "uuid-", actions: all, highlighted: youtube), .pin(uuid3))
    }

    func testNothingMoreToFillPinsHighlighted() {
        XCTAssertEqual(ActionResolver.resolve(query: "uuid-v", actions: all), .pin(uuid3))
        XCTAssertEqual(ActionResolver.resolve(query: "uuid-v", actions: all, highlighted: uuid4), .pin(uuid4))
    }

    func testExactNameWinsOverLongerNames() {
        XCTAssertEqual(ActionResolver.resolve(query: "make", actions: all), .pin(Action.make))
        XCTAssertEqual(ActionResolver.resolve(query: "Make", actions: all), .pin(Action.make))
    }

    func testChosenWithArrowsPins() {
        XCTAssertEqual(ActionResolver.resolve(query: "uu", actions: all, chosen: uuid4), .pin(uuid4))
    }

    func testAliasPrefixPinsUnlessANameStartsWithIt() {
        func aliased(_ name: String, _ aliases: [String]) -> Action {
            var a = testAction(name)
            a.manifest.aliases = aliases
            return a
        }
        let tube = aliased("youtube", ["tube", "tuber"])
        let virtual = testAction("virtual-tuner")
        // `tuner` also contains `tu`, and two aliases of one action are one candidate.
        XCTAssertEqual(ActionResolver.resolve(query: "tu", actions: [virtual, tube]), .pin(tube))
        // A name that starts with it comes first; the whole alias comes before that.
        let tunnel = testAction("tunnel")
        let tubes = testAction("tubes")
        XCTAssertEqual(ActionResolver.resolve(query: "tu", actions: [tube, tunnel]), .pin(tunnel))
        XCTAssertEqual(ActionResolver.resolve(query: "TUBE", actions: [tubes, tube]), .pin(tube))
        // Aliases of several actions complete like names do; a part of an alias is enough.
        let other = aliased("video", ["tv-box"])
        let radio = aliased("radio", ["tv-fm"])
        XCTAssertEqual(ActionResolver.resolve(query: "t", actions: [other, radio]), .complete("tv-", candidates: [other, radio]))
        XCTAssertEqual(ActionResolver.resolve(query: "fm", actions: [other, radio]), .pin(radio))
        XCTAssertEqual(ActionResolver.resolve(query: "유", actions: [aliased("youtube", ["유튜브"])]).pinnedName, "youtube")
    }

    func testContainsFallback() {
        XCTAssertEqual(ActionResolver.resolve(query: "tube", actions: all), .pin(youtube))
        XCTAssertEqual(ActionResolver.resolve(query: "-v", actions: all), .list([uuid3, uuid4]))
        XCTAssertEqual(ActionResolver.resolve(query: "zzz", actions: all), .none)
        XCTAssertEqual(ActionResolver.resolve(query: "", actions: all), .none)
    }

    func testHangulNamesComplete() {
        let a = testAction("번역-영어")
        let b = testAction("번역-일본어")
        let c = testAction("날씨")
        let list = [a, b, c]
        // Typed mid-syllable (날 is on the way to 날씨 as 나 → 날).
        XCTAssertEqual(ActionResolver.resolve(query: "날", actions: list), .pin(c))
        XCTAssertEqual(ActionResolver.resolve(query: "나", actions: list), .pin(c))
        XCTAssertEqual(ActionResolver.resolve(query: "버", actions: list), .complete("번역-", candidates: [a, b]))
    }
}

private extension TabResolution {
    var pinnedName: String? {
        if case .pin(let a) = self { return a.name }
        return nil
    }
}
