import XCTest

final class ActionRunnerTests: XCTestCase {
    var tmp: TempDir!
    var store: ActionStore!

    override func setUp() {
        tmp = TempDir()
        store = ActionStore(configDirectory: tmp.url)
    }

    private func add(_ name: String, _ script: String, runner: ActionManifest.Runner = .bash,
                     input: ActionManifest.Input = .optional, timeout: Int? = nil) throws -> Action {
        let entry = runner == .python ? "main.py" : "main.sh"
        return try store.add(
            ActionManifest(name: name, input: input, runner: runner, entry: entry, timeout: timeout),
            script: script
        )
    }

    func testSpecialCharactersArriveAsOneArgument() async throws {
        let a = try add("echo", #"printf '%s\n' "$#" "$1""#)
        let input = #"a "b" 'c'; echo pwned $(id) `x` & | > /tmp/x \ 한글"#
        let out = await ActionRunner().run(a, input: input)
        XCTAssertEqual(out.kind, .success)
        XCTAssertEqual(out.lines, ["1", input])
    }

    func testEmptyInputMeansNoArgument() async throws {
        let a = try add("count", #"echo "$#""#)
        let out = await ActionRunner().run(a, input: "")
        XCTAssertEqual(out.lines, ["0"])
        let none = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(none.lines, ["0"])
    }

    func testInputNoneDropsArgument() async throws {
        let a = try add("noinput", #"echo "$#""#, input: .none)
        let out = await ActionRunner().run(a, input: "ignored")
        XCTAssertEqual(out.lines, ["0"])
    }

    func testWorkingDirectoryAndPath() async throws {
        let a = try add("where", #"pwd; echo "$PATH""#)
        let out = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(
            URL(fileURLWithPath: out.lines[0]).resolvingSymlinksInPath().path,
            a.directory!.resolvingSymlinksInPath().path
        )
        XCTAssertTrue(out.lines[1].contains("/opt/homebrew/bin"))
        XCTAssertTrue(out.lines[1].contains("/.local/bin"))
    }

    func testNoOutput() async throws {
        let a = try add("quiet", "true")
        let out = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(out.kind, .success)
        XCTAssertEqual(out.lines, [])
    }

    func testErrorExitKeepsStderr() async throws {
        let a = try add("fail", "echo partial; echo 'bad thing' >&2; exit 3")
        let out = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(out.kind, .failure(L("Exited with code %d.", 3)))
        XCTAssertEqual(out.errorOutput.trimmingCharacters(in: .newlines), "bad thing")
        XCTAssertEqual(out.lines, ["partial"])
    }

    func testTimeoutKillsTheWholeGroup() async throws {
        let pidFile = tmp.url.appendingPathComponent("child.pid").path
        let a = try add("slow", "sleep 30 & echo $! > '\(pidFile)'; wait", timeout: 1)
        let start = Date()
        let out = await ActionRunner().run(a, input: nil)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(out.kind, .failure(L("Timed out after %d seconds.", 1)))
        let pid = Int32(try String(contentsOfFile: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines))!
        usleep(200_000)
        XCTAssertEqual(kill(pid, 0), -1, "the background sleep should be gone")
    }

    func testCancel() async throws {
        let pidFile = tmp.url.appendingPathComponent("child.pid").path
        let a = try add("forever", "sleep 60 & echo $! > '\(pidFile)'; wait")
        let processRunner = ProcessRunner()
        let task = Task { await ActionRunner().run(a, input: nil, runner: processRunner) }
        try await Task.sleep(nanoseconds: 400_000_000)
        let start = Date()
        processRunner.cancel()
        let out = await task.value
        XCTAssertEqual(out.kind, .cancelled)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        let pid = Int32(try String(contentsOfFile: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines))!
        usleep(200_000)
        XCTAssertEqual(kill(pid, 0), -1)
    }

    func testTaskCancellationStopsTheRun() async throws {
        let a = try add("forever2", "sleep 60")
        let task = Task { await ActionRunner().run(a, input: nil) }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        let out = await task.value
        XCTAssertEqual(out.kind, .cancelled)
    }

    func testOutputLimit() throws {
        let r = ProcessRunner().runSync(ProcessRunner.Request(
            executable: "/bin/bash", arguments: ["-c", "yes 0123456789abcdef"], timeout: 10, outputLimit: 1 << 20
        ))
        XCTAssertEqual(r.ending, .outputLimit)
        XCTAssertLessThanOrEqual(r.stdout.utf8.count, 1 << 20)
    }

    func testBackgroundChildDoesNotHoldTheResult() async throws {
        // The script exits at once but leaves a child holding stdout.
        let a = try add("detach", "echo done; sleep 5 &")
        let start = Date()
        let out = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(out.lines, ["done"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testPythonRunner() async throws {
        guard ExecutableSearch.find("python3") != nil else { throw XCTSkip("no python3") }
        let a = try add("py", "import sys\nprint(len(sys.argv) - 1)\nprint(sys.argv[1] if len(sys.argv) > 1 else '-')",
                        runner: .python)
        let out = await ActionRunner().run(a, input: "한글 \"q\"")
        XCTAssertEqual(out.lines, ["1", "한글 \"q\""])
    }

    func testExecutableWithoutPermissionIsReported() async throws {
        let file = tmp.write("tool", "#!/bin/sh\necho hi\n")
        let a = try store.add(ActionManifest(name: "tool", runner: .executable, entry: file.path))
        let out = await ActionRunner().run(a, input: nil)
        guard case .failure(let message) = out.kind else { return XCTFail("\(out)") }
        XCTAssertTrue(message.contains(file.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let ok = await ActionRunner().run(a, input: nil)
        XCTAssertEqual(ok.lines, ["hi"])
    }

    func testMissingEntry() async throws {
        let a = try store.add(ActionManifest(name: "gone", runner: .bash, entry: "/nonexistent/x.sh"))
        XCTAssertFalse(a.entryExists)
        let out = await ActionRunner().run(a, input: nil)
        guard case .failure = out.kind else { return XCTFail() }
    }
}

final class ActionStoreTests: XCTestCase {
    func testNamesAreUniqueIgnoringCase() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        try store.add(ActionManifest(name: "YouTube", runner: .bash, entry: "main.sh"), script: "true")
        XCTAssertThrowsError(try store.add(ActionManifest(name: "youtube", runner: .bash, entry: "main.sh"), script: "true"))
        XCTAssertThrowsError(try store.add(ActionManifest(name: "MAKE", runner: .bash, entry: "main.sh"), script: "true"))
        XCTAssertEqual(store.uniqueName("youtube"), "youtube-2")
        XCTAssertEqual(store.uniqueName("make"), "make-2")
        XCTAssertEqual(store.launcherActions.map(\.name), ["make", "YouTube"])

        let reloaded = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(reloaded.actions.first?.manifest.runner, .bash)
        try reloaded.delete(reloaded.actions[0])
        XCTAssertEqual(reloaded.actions, [])
    }

    func testUniqueNameKeepsLength() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let long = String(repeating: "a", count: 24)
        try store.add(ActionManifest(name: long, runner: .bash, entry: "main.sh"), script: "true")
        let unique = store.uniqueName(long)
        XCTAssertEqual(unique.count, 24)
        XCTAssertTrue(unique.hasSuffix("-2"))
    }

    func testConfigDirectoryFromEnvironment() {
        setenv("JUMPER_CONFIG_DIR", "/tmp/jumper-env-test", 1)
        defer { unsetenv("JUMPER_CONFIG_DIR") }
        XCTAssertEqual(Paths.configDirectory.path, "/tmp/jumper-env-test")
    }

    func testConfigDefaultsAndSearchURL() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey": "⌥ Space"}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.hotkey, "⌥ Space")
        XCTAssertTrue(c.autoRunAfterMake)
        XCTAssertEqual(c.webSearchURL(for: "a&b c")?.absoluteString, "https://www.google.com/search?q=a%26b%20c")
        XCTAssertEqual(c.webSearchURL(for: "고양이")?.absoluteString,
                       "https://www.google.com/search?q=%EA%B3%A0%EC%96%91%EC%9D%B4")
    }
}
