import XCTest

final class ActionMakerTests: XCTestCase {
    var tmp: TempDir!
    var store: ActionStore!

    override func setUp() {
        tmp = TempDir()
        store = ActionStore(configDirectory: tmp.url)
    }

    private func envelope(_ draft: [String: Any]) -> String {
        let obj: [String: Any] = [
            "type": "result", "subtype": "success", "is_error": false,
            "result": String(data: try! JSONSerialization.data(withJSONObject: draft), encoding: .utf8)!,
            "structured_output": draft,
        ]
        return String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
    }

    private func draft(name: String = "uuid-v4", language: String = "bash",
                       script: String = "uuidgen | tr A-Z a-z", input: String = "none",
                       color: Any = "#34c759") -> [String: Any] {
        [
            "name": name, "description": "UUID v4", "icon": "number", "color": color, "input": input,
            "language": language, "script": script,
            "final_answer": "uuid-v4 액션을 만들었습니다.",
        ]
    }

    /// A stand-in for `claude` that prints the given responses in turn and
    /// records its arguments.
    private func fakeClaude(_ responses: [String], exitCode: Int = 0) -> String {
        for (i, r) in responses.enumerated() { tmp.write("resp\(i).json", r) }
        let script = """
        #!/bin/bash
        dir='\(tmp.url.path)'
        n=$(cat "$dir/count" 2>/dev/null || echo 0)
        echo $((n + 1)) > "$dir/count"
        printf '%s\\n' "$@" > "$dir/args$n.txt"
        cat "$dir/resp$n.json"
        exit \(exitCode)
        """
        return tmp.write("claude", script, executable: true).path
    }

    private var claudeConfig: JumperConfig {
        var c = JumperConfig()
        c.aiProvider = .claude
        c.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        return c
    }

    private func maker(_ claude: String, config: JumperConfig? = nil) -> ActionMaker {
        ActionMaker(store: store, config: config ?? claudeConfig, executable: claude)
    }

    private func parse(_ stdout: String, stderr: String = "", ending: ProcessResult.Ending = .exited(0)) throws -> ActionMaker.Draft {
        let answer = try AIClient.parse(provider: .claude, stdout: stdout, stderr: stderr, ending: ending)
        return try ActionMaker.draft(from: answer, provider: .claude)
    }

    func testParseNormalResponse() throws {
        let d = try parse(envelope(draft()))
        XCTAssertEqual(d.name, "uuid-v4")
        XCTAssertEqual(d.input, .none)
        XCTAssertEqual(d.language, .bash)
        XCTAssertEqual(d.color, "#34C759")
        XCTAssertEqual(d.finalAnswer, "uuid-v4 액션을 만들었습니다.")
    }

    func testBadColorIsDropped() throws {
        XCTAssertNil(try parse(envelope(draft(color: "blue"))).color)
        XCTAssertNil(try parse(envelope(draft(color: 5))).color)
    }

    func testParseFallsBackToResultText() throws {
        let text = String(data: try JSONSerialization.data(withJSONObject: draft()), encoding: .utf8)!
        let obj: [String: Any] = ["type": "result", "subtype": "success", "is_error": false, "result": text]
        let json = String(data: try JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
        XCTAssertEqual(try parse(json).name, "uuid-v4")
    }

    func testParseRejectsGarbage() {
        XCTAssertThrowsError(try parse("not json")) { e in
            guard case AIError.invalidResponse = e else { return XCTFail("\(e)") }
        }
        XCTAssertThrowsError(try parse(#"{"is_error":false,"subtype":"success","structured_output":{"name":"x"}}"#))
    }

    func testErrorsAreTold() {
        func err(_ result: String, status: Int? = nil) -> AIError? {
            var obj: [String: Any] = ["type": "result", "subtype": "success", "is_error": true, "result": result]
            if let status { obj["api_error_status"] = status }
            let json = String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
            do { _ = try parse(json); return nil } catch { return error as? AIError }
        }
        if case .notLoggedIn = err("Not logged in · Please run /login") {} else { XCTFail() }
        if case .notLoggedIn = err("Invalid API key · Please run /login") {} else { XCTFail() }
        if case .usageLimit = err("Claude AI usage limit reached|1767000000") {} else { XCTFail() }
        if case .usageLimit = err("You've hit your limit · resets 5pm") {} else { XCTFail() }
        if case .usageLimit = err("Request failed", status: 429) {} else { XCTFail() }
        if case .modelUnavailable = err("There's an issue with the selected model (claude-x). It may not exist or you may not have access to it.") {} else { XCTFail() }
        if case .failed = err("API Error: 500 Internal server error") {} else { XCTFail() }
        // Plain text on stderr with a failing exit, as when not logged in.
        XCTAssertThrowsError(try parse("", stderr: "Not logged in. Please run /login", ending: .exited(1))) { e in
            guard case AIError.notLoggedIn = e else { return XCTFail("\(e)") }
        }
    }

    func testMakeRegistersAndPassesFlags() async throws {
        let claude = fakeClaude([envelope(draft())])
        let result = try await maker(claude).make(prompt: "uuid v4 생성")
        XCTAssertEqual(result.action.name, "uuid-v4")
        XCTAssertEqual(result.finalAnswer, "uuid-v4 액션을 만들었습니다.")
        XCTAssertEqual(result.modelID, "sonnet")
        XCTAssertEqual(result.action.manifest.origin, "claude")
        XCTAssertEqual(result.action.manifest.prompt, "uuid v4 생성")
        XCTAssertEqual(result.action.manifest.runner, .bash)
        XCTAssertEqual(result.action.manifest.icon, "number")
        XCTAssertEqual(result.action.manifest.color, "#34C759")
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.action.entryURL!.path))

        let args = try String(contentsOf: tmp.url.appendingPathComponent("args0.txt"), encoding: .utf8)
            .components(separatedBy: "\n")
        XCTAssertEqual(Array(args.prefix(2)), ["-p", "uuid v4 생성"])
        for flag in ["--safe-mode", "--no-session-persistence", "--json-schema", "--system-prompt"] {
            XCTAssertTrue(args.contains(flag), flag)
        }
        XCTAssertEqual(args[args.firstIndex(of: "--model")! + 1], "sonnet")
        XCTAssertEqual(args[args.firstIndex(of: "--effort")! + 1], "medium")
        XCTAssertEqual(args[args.firstIndex(of: "--tools")! + 1], "")
        XCTAssertEqual(args[args.firstIndex(of: "--output-format")! + 1], "json")
        XCTAssertFalse(args.contains { $0.contains("dangerously") || $0.contains("skip-permissions") })

        let run = await ActionRunner().run(result.action, input: nil)
        XCTAssertEqual(run.lines.first?.count, 36)
    }

    func testChosenFamilyAndEffortArePassed() async throws {
        let claude = fakeClaude([envelope(draft())])
        var c = claudeConfig
        c.setSettings(ProviderSettings(family: "opus", effort: "high", modelID: "opus"), for: .claude)
        _ = try await maker(claude, config: c).make(prompt: "x")
        let args = try String(contentsOf: tmp.url.appendingPathComponent("args0.txt"), encoding: .utf8)
            .components(separatedBy: "\n")
        XCTAssertEqual(args[args.firstIndex(of: "--model")! + 1], "opus")
        XCTAssertEqual(args[args.firstIndex(of: "--effort")! + 1], "high")
    }

    func testDuplicateNameGetsSuffix() async throws {
        try store.add(ActionManifest(name: "uuid-v4", runner: .bash, entry: "main.sh"), script: "true")
        let claude = fakeClaude([envelope(draft())])
        let result = try await maker(claude).make(prompt: "uuid")
        XCTAssertEqual(result.action.name, "uuid-v4-2")
        XCTAssertEqual(store.actions.count, 2)
    }

    func testBadNameIsCleaned() {
        XCTAssertEqual(ActionMaker.cleanName("My Action!"), "My-Action")
        XCTAssertEqual(ActionMaker.cleanName("유튜브"), "action")
        XCTAssertEqual(ActionMaker.cleanName(String(repeating: "x", count: 40)).count, 24)
    }

    func testSyntaxErrorRetriesOnce() async throws {
        let claude = fakeClaude([
            envelope(draft(script: "if then fi (")),
            envelope(draft(script: "echo fixed")),
        ])
        var stages: [ActionMaker.Stage] = []
        let result = try await maker(claude).make(prompt: "x") { stages.append($0) }
        XCTAssertEqual(stages, [.generating, .checking, .retrying, .checking, .registering])
        let script = try String(contentsOf: result.action.entryURL!, encoding: .utf8)
        XCTAssertEqual(script, "echo fixed")
        let retryArgs = try String(contentsOf: tmp.url.appendingPathComponent("args1.txt"), encoding: .utf8)
        XCTAssertTrue(retryArgs.contains("syntax check"))
    }

    func testPythonSyntaxErrorTwiceFails() async throws {
        guard ExecutableSearch.find("python3") != nil else { throw XCTSkip("no python3") }
        let bad = envelope(draft(language: "python", script: "def f(:\n  pass"))
        let claude = fakeClaude([bad, bad])
        do {
            _ = try await maker(claude).make(prompt: "x")
            XCTFail("expected a syntax error")
        } catch AIError.syntax(let detail) {
            XCTAssertTrue(detail.contains("SyntaxError") || detail.contains("invalid syntax"), detail)
        }
        XCTAssertEqual(store.actions.count, 0)
    }

    func testMissingExecutable() async {
        var c = claudeConfig
        c.setSettings(ProviderSettings(path: "/nonexistent/claude", family: "sonnet"), for: .claude)
        let missing = ActionMaker(store: store, config: c)
        do {
            _ = try await missing.make(prompt: "x")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? AIError, .executableNotFound(.claude))
        }
    }

    func testNoProviderDoesNotRun() async {
        let claude = fakeClaude([envelope(draft())])
        do {
            _ = try await ActionMaker(store: store, config: JumperConfig(), executable: claude).make(prompt: "x")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? AIError, .notConfigured)
            XCTAssertTrue((error as! AIError).suggestsSettings)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.url.appendingPathComponent("count").path))
    }

    func testFailureExit() async throws {
        let claude = fakeClaude([#"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#], exitCode: 1)
        do {
            _ = try await maker(claude).make(prompt: "x")
            XCTFail()
        } catch AIError.notLoggedIn(let p, _) {
            XCTAssertEqual(p, .claude)
        }
    }

    func testTimeout() async throws {
        let claude = tmp.write("slowclaude", "#!/bin/bash\nsleep 30\n", executable: true).path
        let m = maker(claude)
        m.timeout = 0.5
        do {
            _ = try await m.make(prompt: "x")
            XCTFail()
        } catch {
            XCTAssertEqual(error as? AIError, .timedOut(.claude, 0))
        }
    }

    func testCancelStopsTheChildren() async throws {
        let marker = tmp.url.appendingPathComponent("child-alive").path
        let claude = tmp.write("slowclaude", "#!/bin/bash\n(sleep 2; touch '\(marker)') &\nsleep 30\n", executable: true).path
        let m = maker(claude)
        let task = Task { try await m.make(prompt: "x") }
        try await Task.sleep(nanoseconds: 300_000_000)
        m.cancel()
        do {
            _ = try await task.value
            XCTFail()
        } catch {
            XCTAssertEqual(error as? AIError, .cancelled)
        }
        try await Task.sleep(nanoseconds: 2_500_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker), "a child outlived the cancel")
    }

    func testScratchFoldersAreRemoved() async throws {
        let before = scratchFolders()
        let claude = fakeClaude([envelope(draft())])
        _ = try await maker(claude).make(prompt: "x")
        XCTAssertEqual(scratchFolders(), before)
    }

    func testMakeProviderActionForAllProviders() async throws {
        let scriptBody = "#!/bin/bash\necho answer\n"
        let responseDraft = draft(
            name: "ignored-name",
            language: "bash",
            script: scriptBody,
            input: "none",
            color: "#112233"
        )
        let responseJSON = String(data: try JSONSerialization.data(withJSONObject: responseDraft), encoding: .utf8)!

        // 1. Claude (default executable name)
        do {
            let localTmp = TempDir()
            let localStore = ActionStore(configDirectory: localTmp.url)
            let argsFile = localTmp.url.appendingPathComponent("claude.args").path
            localTmp.write("resp.json", envelope(responseDraft))
            let fakeExe = localTmp.write("claude", """
            #!/bin/bash
            printf '%s\\n' "$@" > '\(argsFile)'
            cat '\(localTmp.url.path)/resp.json'
            """, executable: true).path

            var cfg = JumperConfig()
            cfg.aiProvider = .claude
            cfg.setSettings(ProviderSettings(family: "opus", effort: "high", modelID: "opus"), for: .claude)

            let result = try await ActionMaker(store: localStore, config: cfg, executable: fakeExe).makeProviderAction()
            XCTAssertEqual(result.action.name, "Claude")
            XCTAssertEqual(result.action.manifest.color, AIProvider.claude.brandColor)
            XCTAssertEqual(result.action.manifest.input, .required)
            XCTAssertEqual(result.action.manifest.timeout, 120)
            XCTAssertEqual(result.action.manifest.origin, "claude")
            XCTAssertEqual(result.action.manifest.prompt, L("Create an action that asks %@ and shows the answer.", "Claude"))
            XCTAssertEqual(try String(contentsOf: result.action.entryURL!, encoding: .utf8), scriptBody)

            let args = try String(contentsOfFile: argsFile, encoding: .utf8)
            XCTAssertTrue(args.contains("--model opus"))
            XCTAssertTrue(args.contains("--effort high"))
            XCTAssertTrue(args.contains("claude -p"))
        }

        // 2. Codex (custom path)
        do {
            let localTmp = TempDir()
            let localStore = ActionStore(configDirectory: localTmp.url)
            let argsFile = localTmp.url.appendingPathComponent("codex.args").path
            localTmp.write("resp.json", responseJSON)
            let fakeExe = localTmp.write("codex", """
            #!/bin/bash
            printf '%s\\n' "$@" > '\(argsFile)'
            while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; esac; shift; done
            cp '\(localTmp.url.path)/resp.json' "$out"
            """, executable: true).path

            var cfg = JumperConfig()
            cfg.aiProvider = .codex
            cfg.setSettings(
                ProviderSettings(path: "/custom/bin/codex", family: "sol", effort: "xhigh", modelID: "gpt-6.2-sol"),
                for: .codex
            )

            let result = try await ActionMaker(store: localStore, config: cfg, executable: fakeExe,
                                               families: { throw ModelCatalog.ListError.failed("skip") }).makeProviderAction()
            XCTAssertEqual(result.action.name, "ChatGPT")
            XCTAssertEqual(result.action.manifest.color, AIProvider.codex.brandColor)
            XCTAssertEqual(result.action.manifest.input, .required)
            XCTAssertEqual(result.action.manifest.timeout, 120)
            XCTAssertEqual(result.action.manifest.origin, "codex")
            XCTAssertEqual(result.action.manifest.prompt, L("Create an action that asks %@ and shows the answer.", "ChatGPT"))
            XCTAssertEqual(try String(contentsOf: result.action.entryURL!, encoding: .utf8), scriptBody)

            let args = try String(contentsOfFile: argsFile, encoding: .utf8)
            XCTAssertTrue(args.contains("/custom/bin/codex"))
            XCTAssertTrue(args.contains("gpt-6.2-sol"))
            XCTAssertTrue(args.contains("model_reasoning_effort=xhigh"))
        }

        // 3. Gemini (agy)
        do {
            let localTmp = TempDir()
            let localStore = ActionStore(configDirectory: localTmp.url)
            let argsFile = localTmp.url.appendingPathComponent("agy.args").path
            let gemEnvelope = String(data: try JSONSerialization.data(withJSONObject: [
                "status": "SUCCESS", "response": "", "structured_output": responseDraft,
            ]), encoding: .utf8)!
            localTmp.write("resp.json", gemEnvelope)
            let fakeExe = localTmp.write("agy", """
            #!/bin/bash
            printf '%s\\n' "$@" > '\(argsFile)'
            cat '\(localTmp.url.path)/resp.json'
            """, executable: true).path

            var cfg = JumperConfig()
            cfg.aiProvider = .gemini
            cfg.setSettings(
                ProviderSettings(family: "neon", effort: "high", modelID: "gemini-4-neon-high"),
                for: .gemini
            )

            let result = try await ActionMaker(store: localStore, config: cfg, executable: fakeExe,
                                               families: { throw ModelCatalog.ListError.failed("skip") }).makeProviderAction()
            XCTAssertEqual(result.action.name, "Gemini")
            XCTAssertEqual(result.action.manifest.color, AIProvider.gemini.brandColor)
            XCTAssertEqual(result.action.manifest.input, .required)
            XCTAssertEqual(result.action.manifest.timeout, 120)
            XCTAssertEqual(result.action.manifest.origin, "gemini")
            XCTAssertEqual(result.action.manifest.prompt, L("Create an action that asks %@ and shows the answer.", "Gemini"))
            XCTAssertEqual(try String(contentsOf: result.action.entryURL!, encoding: .utf8), scriptBody)

            let args = try String(contentsOfFile: argsFile, encoding: .utf8)
            XCTAssertTrue(args.contains("agy -p"))
            XCTAssertTrue(args.contains("gemini-4-neon-high"))
            XCTAssertTrue(args.contains("high"))
        }
    }

    func testMakeProviderActionFailsWhenNameExists() async throws {
        var existing = ActionManifest(name: "claude", runner: .bash, entry: "main.sh")
        existing.enabled = false
        try store.add(existing, script: "true")
        let claude = fakeClaude([envelope(draft())])
        do {
            _ = try await maker(claude).makeProviderAction()
            XCTFail("expected nameTaken")
        } catch let e as ActionStore.StoreError {
            if case .nameTaken(let name) = e {
                XCTAssertEqual(name, "Claude")
            } else {
                XCTFail("\(e)")
            }
        }
        XCTAssertEqual(store.actions.count, 1)
    }

    func testMakeProviderActionCancelledDoesNotRegister() async throws {
        let slow = tmp.write("slowclaude", "#!/bin/bash\nsleep 30\n", executable: true).path
        let m = maker(slow)
        let task = Task { try await m.makeProviderAction() }
        try await Task.sleep(nanoseconds: 250_000_000)
        m.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancelled")
        } catch {
            XCTAssertEqual(error as? AIError, .cancelled)
        }
        XCTAssertEqual(store.actions.count, 0)
    }

    private func scratchFolders() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix("jumper-ai-") })
    }
}
