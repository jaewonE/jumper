import XCTest

final class ManifestTests: XCTestCase {
    // D6
    func testOnlyNameRunnerEntryAreRequired() throws {
        let tmp = TempDir()
        tmp.write("actions/min/action.json", #"{"name":"min","runner":"bash","entry":"main.sh"}"#)
        tmp.write("actions/min/main.sh", "echo hi")
        tmp.write("actions/odd/action.json", #"{"name":"odd","runner":"bash","entry":"main.sh","input":"bogus","timeout":"x"}"#)
        let store = ActionStore(configDirectory: tmp.url)
        let names = store.actions.map(\.name)
        XCTAssertEqual(names, ["min", "odd"])
        let min = store.actions[0].manifest
        XCTAssertEqual(min.input, .optional)
        XCTAssertEqual(min.schema, 1)
        XCTAssertNil(min.timeout)
        XCTAssertEqual(store.actions[0].timeout, 30)
        XCTAssertEqual(store.actions[1].manifest.input, .optional)
        XCTAssertEqual(store.problems, [])
    }

    // D6
    func testHiddenFoldersAreReportedWithReasons() {
        let tmp = TempDir()
        tmp.write("actions/a-first/action.json", #"{"name":"Dup","runner":"bash","entry":"main.sh"}"#)
        tmp.write("actions/b-second/action.json", #"{"name":"dup","runner":"bash","entry":"main.sh"}"#)
        tmp.write("actions/norunner/action.json", #"{"name":"x","entry":"main.sh"}"#)
        tmp.write("actions/badrunner/action.json", #"{"name":"y","runner":"ruby","entry":"main.sh"}"#)
        tmp.write("actions/truncated/action.json", #"{"name":"z","run"#)
        tmp.write("actions/empty/action.json", "")
        tmp.write("actions/nojson/readme.txt", "hi")
        tmp.write("actions/reserved/action.json", #"{"name":"MAKE","runner":"bash","entry":"main.sh"}"#)
        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions.map(\.id), ["a-first"])
        let byFolder = Dictionary(uniqueKeysWithValues: store.problems.map { ($0.folder.lastPathComponent, $0.reason) })
        XCTAssertEqual(Set(byFolder.keys), ["b-second", "norunner", "badrunner", "truncated", "empty", "nojson", "reserved"])
        XCTAssertTrue(byFolder["b-second"]!.contains("a-first"), byFolder["b-second"]!)
        XCTAssertTrue(byFolder["norunner"]!.contains("runner"), byFolder["norunner"]!)
        XCTAssertTrue(byFolder["badrunner"]!.contains("runner"), byFolder["badrunner"]!)
    }

    // D6
    func testUnknownFieldsSurviveAnEdit() throws {
        let tmp = TempDir()
        tmp.write("actions/k/action.json",
                  #"{"name":"k","runner":"bash","entry":"main.sh","myNote":"keep me","tags":["a","b"],"description":"old"}"#)
        let store = ActionStore(configDirectory: tmp.url)
        var m = store.actions[0].manifest
        m.name = "k2"
        m.description = nil
        try store.update(store.actions[0], with: m)
        let data = try Data(contentsOf: tmp.url.appendingPathComponent("actions/k/action.json"))
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["myNote"] as? String, "keep me")
        XCTAssertEqual(obj["tags"] as? [String], ["a", "b"])
        XCTAssertEqual(obj["name"] as? String, "k2")
        XCTAssertNil(obj["description"], "a cleared known field is removed, not kept from the old file")
    }

    // Two makes finishing together with the same name.
    func testConcurrentAddsGetDistinctNames() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let group = DispatchGroup()
        let lock = NSLock()
        var names: [String] = []
        var errors: [Error] = []
        for _ in 0..<8 {
            DispatchQueue.global().async(group: group) {
                do {
                    let a = try store.addUnique(
                        ActionManifest(name: "clock", runner: .bash, entry: "main.sh"), script: "date")
                    lock.lock(); names.append(a.name); lock.unlock()
                } catch {
                    lock.lock(); errors.append(error); lock.unlock()
                }
            }
        }
        group.wait()
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertEqual(Set(names), ["clock", "clock-2", "clock-3", "clock-4", "clock-5", "clock-6", "clock-7", "clock-8"])
        XCTAssertEqual(ActionStore(configDirectory: tmp.url).actions.count, 8)
    }

    func testConcurrentMakesWithTheSameName() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let draft = ActionMaker.Draft(name: "now", description: "", icon: "", color: nil, input: .none,
                                      language: .bash, script: "date", finalAnswer: "")
        async let a = Task.detached { try ActionMaker(store: store, config: JumperConfig()).register(draft, prompt: "a", provider: .claude) }.value
        async let b = Task.detached { try ActionMaker(store: store, config: JumperConfig()).register(draft, prompt: "b", provider: .claude) }.value
        let names = try await Set([a.name, b.name])
        XCTAssertEqual(names, ["now", "now-2"])
    }

    func testEnabledFieldSortingLauncherFilterAndRoundTrip() throws {
        let tmp = TempDir()
        tmp.write("actions/zeta/action.json", #"{"name":"zeta","runner":"bash","entry":"main.sh","customKey":"keep"}"#)
        tmp.write("actions/alpha/action.json", #"{"name":"alpha","runner":"bash","entry":"main.sh","enabled":false,"customKey":"stay"}"#)
        tmp.write("actions/beta/action.json", #"{"name":"beta","runner":"bash","entry":"main.sh","enabled":"not-a-bool"}"#)
        tmp.write("actions/delta/action.json", #"{"name":"delta","runner":"bash","entry":"main.sh","enabled":false}"#)

        let store = ActionStore(configDirectory: tmp.url)
        // Enabled first (name order), disabled last (name order).
        XCTAssertEqual(store.actions.map(\.name), ["beta", "zeta", "alpha", "delta"])
        XCTAssertTrue(store.actions[0].isEnabled)
        XCTAssertNil(store.actions[0].manifest.enabled)
        XCTAssertTrue(store.actions[1].isEnabled)
        XCTAssertNil(store.actions[1].manifest.enabled)
        XCTAssertFalse(store.actions[2].isEnabled)
        XCTAssertEqual(store.actions[2].manifest.enabled, false)
        XCTAssertFalse(store.actions[3].isEnabled)

        // Launcher list excludes disabled actions; lookup and uniqueness include them.
        XCTAssertEqual(store.launcherActions.map(\.name), ["make", "beta", "zeta"])
        XCTAssertNotNil(store.action(named: "alpha"))
        XCTAssertTrue(store.isNameTaken("ALPHA"))
        XCTAssertThrowsError(try store.add(ActionManifest(name: "alpha", runner: .bash, entry: "main.sh"), script: "true"))

        // Disabling writes `"enabled": false` and preserves unknown keys.
        let zeta = try XCTUnwrap(store.action(named: "zeta"))
        var mZeta = zeta.manifest
        mZeta.enabled = false
        try store.update(zeta, with: mZeta)
        let zetaObj = try JSONSerialization.jsonObject(
            with: Data(contentsOf: tmp.url.appendingPathComponent("actions/zeta/action.json"))
        ) as! [String: Any]
        XCTAssertEqual(zetaObj["enabled"] as? Bool, false)
        XCTAssertEqual(zetaObj["customKey"] as? String, "keep")
        XCTAssertEqual(store.actions.map(\.name), ["beta", "alpha", "delta", "zeta"])
        XCTAssertEqual(store.launcherActions.map(\.name), ["make", "beta"])

        // Re-enabling sets `enabled = nil` and removes the key from disk while preserving unknown keys.
        let alpha = try XCTUnwrap(store.action(named: "alpha"))
        var mAlpha = alpha.manifest
        mAlpha.enabled = nil
        try store.update(alpha, with: mAlpha)
        let alphaObj = try JSONSerialization.jsonObject(
            with: Data(contentsOf: tmp.url.appendingPathComponent("actions/alpha/action.json"))
        ) as! [String: Any]
        XCTAssertNil(alphaObj["enabled"])
        XCTAssertEqual(alphaObj["customKey"] as? String, "stay")
        XCTAssertEqual(store.actions.map(\.name), ["alpha", "beta", "delta", "zeta"])
        XCTAssertEqual(store.launcherActions.map(\.name), ["make", "alpha", "beta"])
    }

    // MARK: - Aliases

    func testAliasesShareOneNamespaceWithEveryName() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        func manifest(_ name: String, _ aliases: [String]? = nil) -> ActionManifest {
            ActionManifest(name: name, runner: .bash, entry: "main.sh", aliases: aliases)
        }
        var youtube = try store.add(manifest("youtube", [" tube ", "TUBE", "", "YouTube", "yt"]), script: "true")
        XCTAssertEqual(youtube.aliases, ["tube", "yt"], "Trimmed, without empty, repeated or own names")
        let fx = try store.add(manifest("fx"), kind: .routine, script: "true")

        // Another item's name or alias, and make, are refused, across actions and routines.
        for bad in ["Tube", "youtube", "make"] {
            var m = fx.manifest
            m.aliases = [bad]
            XCTAssertThrowsError(try store.update(fx, with: m), bad)
        }
        XCTAssertThrowsError(try store.add(manifest("yt"), script: "true"))
        XCTAssertThrowsError(try store.add(manifest("new", ["fx"]), script: "true"))

        // New names step around aliases.
        XCTAssertEqual(store.resolveUniqueName("tube", kind: .action).name, "tube-2")
        XCTAssertEqual(store.resolveUniqueName("tube", kind: .routine).name, "tube-routine")

        // Renaming to one's own alias is fine and uses it up.
        var m = youtube.manifest
        m.name = "tube"
        try store.update(youtube, with: m)
        youtube = try XCTUnwrap(store.item(id: youtube.id))
        XCTAssertEqual(youtube.searchNames, ["tube", "yt"])

        // Clearing them removes the key and frees the names.
        m.aliases = []
        try store.update(youtube, with: m)
        let file = try XCTUnwrap(youtube.directory).appendingPathComponent("action.json")
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("aliases"))
        XCTAssertFalse(store.isNameTaken("yt"))
        XCTAssertEqual(ActionManifest.aliases(from: "tube, 유튜브，yt"), ["tube", " 유튜브", "yt"])
    }

    func testAliasCollisionsOnDiskKeepTheNameAndReportTheAlias() {
        let tmp = TempDir()
        tmp.write("actions/a/action.json", #"{"name":"a","runner":"bash","entry":"main.sh","aliases":["zed","same","make"]}"#)
        tmp.write("actions/b/action.json", #"{"name":"b","runner":"bash","entry":"main.sh","aliases":"wrong type"}"#)
        tmp.write("routines/zed/routine.json", #"{"name":"zed","runner":"bash","entry":"main.sh","aliases":["SAME","ok"]}"#)
        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions.map(\.searchNames), [["a", "same"], ["b"]])
        XCTAssertEqual(store.routines.map(\.searchNames), [["zed", "ok"]])
        XCTAssertEqual(store.problems(for: .action).count, 2)
        XCTAssertEqual(store.problems(for: .routine).count, 1)
        XCTAssertFalse(store.reload(), "Reloading the same files changes nothing")
    }

    // MARK: - Default action

    func testDefaultActionFallsBackToMakeAndIsPinnedByTab() throws {
        let tmp = TempDir()
        tmp.write("actions/yt/action.json", #"{"name":"youtube","runner":"bash","entry":"main.sh"}"#)
        tmp.write("routines/fx/routine.json", #"{"name":"fx","runner":"bash","entry":"main.sh"}"#)
        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.defaultAction(id: nil), .make)
        XCTAssertEqual(store.defaultAction(id: "gone"), .make)
        XCTAssertEqual(store.defaultAction(id: "routine/fx"), .make, "Only actions")

        // Kept by ID, so a rename does not lose it; disabling falls back.
        var m = store.defaultAction(id: "yt").manifest
        m.name = "tube"
        try store.update(store.defaultAction(id: "yt"), with: m)
        let tube = store.defaultAction(id: "yt")
        XCTAssertEqual(tube.name, "tube")

        var s = LauncherState(search: { _ in [] }, actions: { [] })
        s.updateFirstScreen(tabAction: tube)
        XCTAssertEqual(s.handle(.tab), [])
        XCTAssertEqual(s.pinned, tube)

        m.enabled = false
        try store.update(tube, with: m)
        XCTAssertEqual(store.defaultAction(id: "yt"), .make)

        var c = JumperConfig()
        XCTAssertNil(c.defaultAction)
        c.defaultAction = "yt"
        c.save(to: tmp.url)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).defaultAction, "yt")
    }
}
