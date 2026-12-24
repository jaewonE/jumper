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
}
