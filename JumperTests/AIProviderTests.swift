import XCTest

/// Model lists, the newest-model choice, each provider's call and answer,
/// errors, and the connection check.
final class ModelCatalogTests: XCTestCase {
    private func codexList(_ models: [[String: Any]]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["models": models])
    }

    private func codexModel(_ slug: String, visibility: String = "list", levels: [String] = ["low", "medium", "high"]) -> [String: Any] {
        ["slug": slug, "visibility": visibility,
         "supported_reasoning_levels": levels.map { ["effort": $0, "description": "x"] }]
    }

    func testVersionsCompareByNumber() {
        XCTAssertGreaterThan(ModelVersion("6.10"), ModelVersion("6.9"))
        XCTAssertGreaterThan(ModelVersion("6.1"), ModelVersion("6"))
        XCTAssertEqual(ModelVersion("6"), ModelVersion("6.0"))
        XCTAssertGreaterThan(ModelVersion("1"), ModelVersion(nil))
        XCTAssertLessThan(ModelVersion(""), ModelVersion("0.1"))
    }

    func testCodexFamiliesTakeTheNewestListedVersion() throws {
        let data = codexList([
            codexModel("gpt-6.9-sol"),
            codexModel("gpt-6.3-astra", levels: ["low", "medium", "high", "xhigh"]),
            codexModel("gpt-6.10-sol", levels: ["low", "medium"]),
            codexModel("gpt-7-sol", visibility: "hide"),
            codexModel("gpt-reserve"),
            codexModel("codex-auto-review"),
            codexModel("gpt-6-luna"),
            codexModel("gpt-5.6-luna"),
            codexModel("gpt-6.2-nova"),
        ])
        let families = try ModelCatalog.parseCodex(data)
        XCTAssertEqual(families.map(\.key), ["sol", "astra", "luna", "nova"])
        XCTAssertEqual(families.map(\.title), ["Sol", "Astra", "Luna", "Nova"])
        let sol = families[0]
        XCTAssertEqual(sol.modelID(effort: "medium"), "gpt-6.10-sol")
        XCTAssertEqual(sol.efforts, ["low", "medium"])
        XCTAssertEqual(families[1].efforts, ["low", "medium", "high", "xhigh"])
        XCTAssertEqual(families[2].modelID(effort: "medium"), "gpt-6-luna")
        // No version in any title.
        XCTAssertFalse(families.contains { $0.title.contains(where: \.isNumber) })
    }

    func testCodexRealListShape() throws {
        // The shape `codex debug models` printed on this Mac (trimmed).
        let data = codexList([
            codexModel("gpt-6.3-astra"), codexModel("gpt-6.2-astra"), codexModel("gpt-6.2-sol"),
            codexModel("gpt-reserve", visibility: "hide"), codexModel("gpt-6.1-terra"), codexModel("gpt-6.1-sol"),
            codexModel("gpt-6-astra"), codexModel("gpt-6-sol"), codexModel("gpt-6-luna"),
            codexModel("gpt-5.6-sol", visibility: "hide"), codexModel("gpt-5.6-terra", visibility: "hide"),
            codexModel("gpt-5.6-luna"), codexModel("codex-auto-review", visibility: "hide"),
        ])
        let families = try ModelCatalog.parseCodex(data)
        XCTAssertEqual(families.map(\.title), ["Astra", "Sol", "Terra", "Luna"])
        XCTAssertEqual(families.map { $0.modelID(effort: "medium")! },
                       ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"])
    }

    func testCodexBrokenOutput() {
        XCTAssertThrowsError(try ModelCatalog.parseCodex(Data("Error: not logged in".utf8)))
        XCTAssertThrowsError(try ModelCatalog.parseCodex(Data(#"{"data":[]}"#.utf8)))
        XCTAssertEqual(try ModelCatalog.parseCodex(Data(#"{"models":[{"slug":5}]}"#.utf8)), [])
    }

    func testGeminiFamiliesAndEfforts() {
        let text = """
        Fetching available models...
        gemini-4-neon-high\tGemini Neon (High)
        gemini-4-neon-xhigh\tGemini Neon (XHigh)
        gemini-4-neon-medium\tGemini Neon (Medium)
        gemini-4-neon-low\tGemini Neon (Low)
        gemini-4-carbon-medium\tGemini Carbon (Medium)
        gemini-4-carbon-high\tGemini Carbon (High)
        gemini-4-carbon-low\tGemini Carbon (Low)
        gemini-helium-high\tGemini Helium (High)
        gemini-helium-medium\tGemini Helium (Medium)
        gemini-4-hydrogen-low\tGemini Hydrogen (Low)
        gemini-pro-orchestrator-neon\tOrchestrator (Neon)
        gemini-pro-orchestrator\tOrchestrator (Carbon)
        claude-opus-5-5-low\tClaude Opus 5.5 (Low)
        """
        let families = ModelCatalog.parseGemini(text)
        XCTAssertEqual(families.map(\.title), ["Neon", "Carbon", "Helium", "Hydrogen"])
        XCTAssertEqual(families[0].efforts, ["low", "medium", "high", "xhigh"])
        XCTAssertEqual(families[0].modelID(effort: "xhigh"), "gemini-4-neon-xhigh")
        XCTAssertEqual(families[1].efforts, ["low", "medium", "high"])
        XCTAssertEqual(families[2].modelID(effort: "medium"), "gemini-helium-medium")
        XCTAssertNil(families[3].modelID(effort: "high"))
    }

    func testGeminiNewestVersionAndNewFamily() {
        let text = """
        gemini-4-neon-medium\tx
        gemini-4.10-neon-medium\tx
        gemini-4.9-neon-medium\tx
        gemini-neon-medium\tx
        gemini-5-argon-low\tx
        gemini-5-argon-medium\tx
        garbage line
        """
        let families = ModelCatalog.parseGemini(text)
        XCTAssertEqual(families.map(\.key), ["neon", "argon"])
        XCTAssertEqual(families[0].modelID(effort: "medium"), "gemini-4.10-neon-medium")
        XCTAssertEqual(families[1].defaultEffort, "medium")
        XCTAssertEqual(ModelCatalog.parseGemini("not a list"), [])
    }

    func testClaudeAliasesAndLegacyModels() {
        XCTAssertEqual(ModelCatalog.claudeFamilies.map(\.title), ["Fable", "Opus", "Sonnet", "Haiku"])
        XCTAssertEqual(ModelCatalog.claudeFamilies[2].modelID(effort: "high"), "sonnet")
        XCTAssertEqual(ModelCatalog.claudeFamily(fromLegacyModel: "opus"), "opus")
        XCTAssertEqual(ModelCatalog.claudeFamily(fromLegacyModel: "claude-haiku-5-5"), "haiku")
        XCTAssertEqual(ModelCatalog.claudeFamily(fromLegacyModel: ""), "sonnet")
    }

    func testResolveUsesListThenLastKnownID() {
        let families = ModelCatalog.parseGemini("gemini-4-neon-low\tx\ngemini-4-neon-medium\tx\n")
        var s = ProviderSettings(family: "neon", effort: "medium", modelID: "gemini-3-neon-medium")
        XCTAssertEqual(try ModelCatalog.resolve(provider: .gemini, settings: s, families: families).get(), "gemini-4-neon-medium")
        // The list could not be read: the last ID that worked.
        XCTAssertEqual(try ModelCatalog.resolve(provider: .gemini, settings: s, families: nil).get(), "gemini-3-neon-medium")
        // The family is gone: an error, never another family.
        s.family = "carbon"
        guard case .failure(.modelUnavailable) = ModelCatalog.resolve(provider: .gemini, settings: s, families: families) else {
            return XCTFail()
        }
        // The effort is gone.
        s.family = "neon"; s.effort = "xhigh"
        guard case .failure(.modelUnavailable) = ModelCatalog.resolve(provider: .gemini, settings: s, families: families) else {
            return XCTFail()
        }
    }
}

final class AIClientTests: XCTestCase {
    var tmp: TempDir!
    override func setUp() { tmp = TempDir() }

    private let request = AIRequest(rules: "RULES", prompt: "PROMPT", schema: #"{"type":"object"}"#)

    private func files() -> AIClient.Files { AIClient.Files(folder: tmp.url.appendingPathComponent("w")) }

    func testClaudeArguments() {
        let c = AIClient(provider: .claude, executable: "/x/claude", modelID: "opus", effort: "high")
        let a = c.arguments(for: request, files: files())
        XCTAssertEqual(Array(a.prefix(2)), ["-p", "PROMPT"])
        XCTAssertEqual(a[a.firstIndex(of: "--model")! + 1], "opus")
        XCTAssertEqual(a[a.firstIndex(of: "--effort")! + 1], "high")
        XCTAssertEqual(a[a.firstIndex(of: "--system-prompt")! + 1], "RULES")
        XCTAssertEqual(a[a.firstIndex(of: "--tools")! + 1], "")
        XCTAssertTrue(a.contains("--safe-mode"))
    }

    func testCodexArguments() {
        let c = AIClient(provider: .codex, executable: "/x/codex", modelID: "gpt-6.2-sol", effort: "medium")
        let f = files()
        let a = c.arguments(for: request, files: f)
        XCTAssertEqual(a.first, "exec")
        for flag in ["--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--ignore-rules"] {
            XCTAssertTrue(a.contains(flag), flag)
        }
        XCTAssertEqual(a[a.firstIndex(of: "-s")! + 1], "read-only")
        XCTAssertEqual(a[a.firstIndex(of: "-m")! + 1], "gpt-6.2-sol")
        XCTAssertEqual(a[a.firstIndex(of: "-c")! + 1], "model_reasoning_effort=medium")
        XCTAssertEqual(a[a.firstIndex(of: "--output-schema")! + 1], f.schema.path)
        XCTAssertEqual(a[a.firstIndex(of: "-o")! + 1], f.answer.path)
        XCTAssertTrue(a.last!.hasPrefix("RULES") && a.last!.hasSuffix("PROMPT"))
        XCTAssertFalse(a.contains { $0.contains("dangerously") || $0 == "--yolo" || $0 == "--approve-for-me" })
    }

    func testGeminiArguments() {
        let c = AIClient(provider: .gemini, executable: "/x/agy", modelID: "gemini-4-neon-medium", effort: "medium")
        let a = c.arguments(for: request, files: files())
        XCTAssertEqual(a.first, "-p")
        XCTAssertTrue(a[1].hasPrefix("RULES") && a[1].hasSuffix("PROMPT"))
        XCTAssertEqual(a[a.firstIndex(of: "--model")! + 1], "gemini-4-neon-medium")
        XCTAssertEqual(a[a.firstIndex(of: "--output-format")! + 1], "json")
        XCTAssertEqual(a[a.firstIndex(of: "--json-schema")! + 1], request.schema)
        XCTAssertFalse(a.contains { $0.contains("dangerously") })
    }

    func testCodexAnswerAndErrors() throws {
        let ok = try AIClient.parse(provider: .codex, stdout: "", stderr: "tokens used", ending: .exited(0),
                                    answerFile: #"{"reply":"PONG"}"#)
        XCTAssertEqual(ok["reply"] as? String, "PONG")
        let fenced = try AIClient.parse(provider: .codex, stdout: "", stderr: "", ending: .exited(0),
                                        answerFile: "```json\n{\"reply\":\"x\"}\n```")
        XCTAssertEqual(fenced["reply"] as? String, "x")

        func error(_ stderr: String, exit: Int32 = 1, answer: String? = nil) -> AIError? {
            do { _ = try AIClient.parse(provider: .codex, stdout: "", stderr: stderr, ending: .exited(exit), answerFile: answer); return nil }
            catch { return error as? AIError }
        }
        if case .modelUnavailable(.codex, _) = error("ERROR: The 'gpt-9' model is not supported when using Codex with a ChatGPT account.") {} else { XCTFail() }
        if case .usageLimit(.codex, _) = error("ERROR: You've hit your usage limit. Try again later.") {} else { XCTFail() }
        if case .notLoggedIn(.codex, _) = error("ERROR: Not logged in. Run codex login.") {} else { XCTFail() }
        if case .failed(.codex, _) = error("ERROR: stream disconnected") {} else { XCTFail() }
        if case .invalidResponse(.codex, _) = error("", exit: 0, answer: "sure, here you go") {} else { XCTFail() }
    }

    func testGeminiAnswerAndErrors() throws {
        let ok = try AIClient.parse(provider: .gemini, stdout: #"{"status":"SUCCESS","response":"{\"reply\":\"A\"}\n{\"reply\":\"B\"}\n","structured_output":{"reply":"B"}}"#,
                                    stderr: "", ending: .exited(0))
        XCTAssertEqual(ok["reply"] as? String, "B")
        let fromText = try AIClient.parse(provider: .gemini, stdout: #"{"status":"SUCCESS","response":"{\"reply\":\"A\"}\n{\"reply\":\"B\"}\n"}"#,
                                          stderr: "", ending: .exited(0))
        XCTAssertEqual(fromText["reply"] as? String, "B")

        func error(_ message: String) -> AIError? {
            let stdout = String(data: try! JSONSerialization.data(withJSONObject: ["status": "ERROR", "response": "", "error": message]), encoding: .utf8)!
            do { _ = try AIClient.parse(provider: .gemini, stdout: stdout, stderr: "error: " + message, ending: .exited(1)); return nil }
            catch { return error as? AIError }
        }
        if case .modelUnavailable(.gemini, _) = error("invalid model selection (--model \"x\"): model x is not recognized as a known model or custom model in settings") {} else { XCTFail() }
        if case .usageLimit(.gemini, _) = error("RESOURCE_EXHAUSTED: quota exceeded") {} else { XCTFail() }
        if case .notLoggedIn(.gemini, _) = error("You are not logged in. Run agy login.") {} else { XCTFail() }
        if case .failed(.gemini, _) = error("internal error") {} else { XCTFail() }
    }

    /// The fakes print what each CLI printed on this Mac and log their arguments.
    private func fake(_ name: String, _ body: String) -> String {
        tmp.write(name, "#!/bin/bash\nprintf '%s\\n' \"$@\" > '\(tmp.url.path)/\(name).args'\npwd > '\(tmp.url.path)/\(name).cwd'\n" + body, executable: true).path
    }

    func testCodexEndToEndWithFake() async throws {
        // Writes the answer where -o says, after reading the schema file.
        let codex = fake("codex", """
        while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; --output-schema) schema="$2"; shift;; esac; shift; done
        test -s "$schema" || exit 3
        printf '{"reply":"PONG"}' > "$out"
        """)
        let c = AIClient(provider: .codex, executable: codex, modelID: "gpt-6.2-sol", effort: "low")
        try await ConnectionCheck.run(c)
        let cwd = try String(contentsOf: tmp.url.appendingPathComponent("codex.cwd"), encoding: .utf8)
        XCTAssertTrue(cwd.contains("jumper-ai-"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cwd.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    func testGeminiEndToEndWithFake() async throws {
        let agy = fake("agy", #"echo '{"status":"SUCCESS","response":"","structured_output":{"reply":"PONG"}}'"#)
        try await ConnectionCheck.run(AIClient(provider: .gemini, executable: agy, modelID: "gemini-4-neon-low", effort: "low"))
        let bad = fake("agy2", #"echo '{"status":"SUCCESS","structured_output":{"other":1}}'"#)
        do {
            try await ConnectionCheck.run(AIClient(provider: .gemini, executable: bad, modelID: "m", effort: "low"))
            XCTFail()
        } catch AIError.invalidResponse {}
    }

    func testStdinIsClosed() async throws {
        // A CLI that waits for stdin would hang; it must see end of file.
        let codex = fake("codex", """
        while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; esac; shift; done
        input=$(cat)
        printf '{"reply":"%s"}' "${#input}" > "$out"
        """)
        let c = AIClient(provider: .codex, executable: codex, modelID: "m", effort: "low", timeout: 5)
        let answer = try await c.send(ConnectionCheck.request)
        XCTAssertEqual(answer["reply"] as? String, "0")
    }
}

final class AISetupTests: XCTestCase {
    func testFailedCheckKeepsThePreviousSettings() async throws {
        let tmp = TempDir()
        var old = JumperConfig()
        old.aiProvider = .claude
        old.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        old.save(to: tmp.url)
        let before = try Data(contentsOf: tmp.url.appendingPathComponent("config.json"))

        let choice = AISetup.Choice(provider: .codex, settings: ProviderSettings(family: "sol", effort: "high", modelID: "gpt-6.2-sol"))
        for failure in [AIError.usageLimit(.codex, "limit"), .notLoggedIn(.codex, ""), .cancelled, .timedOut(.codex, 120)] {
            let r = await AISetup.connect(choice, into: { old }, directory: tmp.url) { throw failure }
            guard case .failure(let e) = r else { return XCTFail() }
            XCTAssertEqual(e, failure)
            XCTAssertEqual(try Data(contentsOf: tmp.url.appendingPathComponent("config.json")), before)
        }

        let ok = await AISetup.connect(choice, into: { old }, directory: tmp.url) {}
        guard case .success(let saved) = ok else { return XCTFail() }
        XCTAssertEqual(saved.aiProvider, .codex)
        let reloaded = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(reloaded.aiProvider, .codex)
        XCTAssertEqual(reloaded.settings(for: .codex).family, "sol")
        // The other provider's settings stay for switching back.
        XCTAssertEqual(reloaded.settings(for: .claude).family, "sonnet")
    }

    func testEffortOnlyChangeAlsoNeedsTheCheck() async {
        let tmp = TempDir()
        var old = JumperConfig()
        old.aiProvider = .claude
        old.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        old.save(to: tmp.url)
        let choice = AISetup.Choice(provider: .claude, settings: ProviderSettings(family: "sonnet", effort: "max", modelID: "sonnet"))
        _ = await AISetup.connect(choice, into: { old }, directory: tmp.url) { throw AIError.failed(.claude, "x") }
        XCTAssertEqual(JumperConfig.load(from: tmp.url).settings(for: .claude).effort, "medium")
    }

    func testCardDismissedResetsOnlyOnProviderChange() async throws {
        let tmp = TempDir()
        var cfg = JumperConfig()
        cfg.aiProvider = .claude
        cfg.aiCardDismissed = true
        cfg.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        cfg.save(to: tmp.url)

        // Same provider, different effort: stays dismissed.
        let sameProvider = AISetup.Choice(provider: .claude, settings: ProviderSettings(family: "opus", effort: "high", modelID: "opus"))
        let r1 = await AISetup.connect(sameProvider, into: { cfg }, directory: tmp.url) {}
        cfg = try r1.get()
        XCTAssertTrue(cfg.aiCardDismissed)
        XCTAssertTrue(JumperConfig.load(from: tmp.url).aiCardDismissed)

        // Failed connection to another provider: stays dismissed.
        let codexChoice = AISetup.Choice(provider: .codex, settings: ProviderSettings(family: "sol", effort: "medium", modelID: "gpt-6.2-sol"))
        let rFail = await AISetup.connect(codexChoice, into: { cfg }, directory: tmp.url) { throw AIError.failed(.codex, "fail") }
        guard case .failure = rFail else { return XCTFail() }
        XCTAssertTrue(JumperConfig.load(from: tmp.url).aiCardDismissed)

        // Successful switch to another provider: resets to false.
        let r2 = await AISetup.connect(codexChoice, into: { cfg }, directory: tmp.url) {}
        cfg = try r2.get()
        XCTAssertFalse(cfg.aiCardDismissed)
        XCTAssertFalse(JumperConfig.load(from: tmp.url).aiCardDismissed)

        // Dismiss again on codex, then switch back to claude: resets to false.
        cfg.aiCardDismissed = true
        cfg.save(to: tmp.url)
        let r3 = await AISetup.connect(sameProvider, into: { cfg }, directory: tmp.url) {}
        cfg = try r3.get()
        XCTAssertFalse(cfg.aiCardDismissed)
        XCTAssertFalse(JumperConfig.load(from: tmp.url).aiCardDismissed)
    }

    func testConfigChangesDuringCheckArePreserved() async throws {
        let tmp = TempDir()
        var current = JumperConfig()
        current.aiProvider = .claude
        current.aiCardDismissed = false
        current.autoRunAfterMake = true
        current.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        current.save(to: tmp.url)

        let choice = AISetup.Choice(provider: .claude, settings: ProviderSettings(family: "sonnet", effort: "high", modelID: "sonnet"))
        let result = await AISetup.connect(choice, into: { current }, directory: tmp.url) {
            // While the check is in flight, the user dismisses the card and changes another setting.
            current.aiCardDismissed = true
            current.autoRunAfterMake = false
            current.save(to: tmp.url)
        }
        let saved = try result.get()
        XCTAssertTrue(saved.aiCardDismissed)
        XCTAssertFalse(saved.autoRunAfterMake)
        XCTAssertEqual(saved.settings(for: .claude).effort, "high")

        let reloaded = JumperConfig.load(from: tmp.url)
        XCTAssertTrue(reloaded.aiCardDismissed)
        XCTAssertFalse(reloaded.autoRunAfterMake)
        XCTAssertEqual(reloaded.settings(for: .claude).effort, "high")
    }

    func testPythonGate() {
        XCTAssertFalse(AISetup.pythonGateOpen(checkedPath: nil, currentPath: "/usr/bin/python3"))
        XCTAssertFalse(AISetup.pythonGateOpen(checkedPath: "", currentPath: ""))
        XCTAssertTrue(AISetup.pythonGateOpen(checkedPath: "/opt/py/bin/python3", currentPath: " /opt/py/bin/python3 "))
        XCTAssertFalse(AISetup.pythonGateOpen(checkedPath: "/opt/py/bin/python3", currentPath: "/opt/py/bin/python3.12"))
    }
}

final class PythonProbeTests: XCTestCase {
    func testVerify() async throws {
        let tmp = TempDir()
        let good = tmp.write("good", "#!/bin/bash\necho 'Python 3.12.4'\n", executable: true).path
        let py2 = tmp.write("py2", "#!/bin/bash\necho 'Python 2.7.18' >&2\n", executable: true).path
        let silent = tmp.write("silent", "#!/bin/bash\nexit 0\n", executable: true).path
        let plain = tmp.write("plain", "not executable").path

        let r1 = await PythonProbe.verify(good)
        XCTAssertEqual(try r1.get(), "3.12.4")
        if case .failure(.noVersion) = await PythonProbe.verify(py2) {} else { XCTFail() }
        if case .failure(.noVersion) = await PythonProbe.verify(silent) {} else { XCTFail() }
        if case .failure(.notExecutable) = await PythonProbe.verify(plain) {} else { XCTFail() }
        if case .failure(.notFound) = await PythonProbe.verify(tmp.url.appendingPathComponent("nope").path) {} else { XCTFail() }
        if case .failure(.notFound) = await PythonProbe.verify(tmp.url.path) {} else { XCTFail() }
    }

    func testSystemStubIsNotRunWithoutTools() async {
        let r = await PythonProbe.verify("/usr/bin/python3", toolsInstalled: { false })
        XCTAssertEqual(r, .failure(.needsCommandLineTools))
        XCTAssertNil(PythonProbe.autodetect(path: "/usr/bin", toolsInstalled: { false }))
    }

    func testAutodetectTakesTheFirstOnPath() {
        let tmp = TempDir()
        tmp.write("a/python3", "#!/bin/bash\n", executable: true)
        tmp.write("b/python3", "#!/bin/bash\n", executable: true)
        let path = tmp.url.appendingPathComponent("missing").path + ":" + tmp.url.appendingPathComponent("a").path
            + ":" + tmp.url.appendingPathComponent("b").path
        XCTAssertEqual(PythonProbe.autodetect(path: path, toolsInstalled: { true }), tmp.url.appendingPathComponent("a/python3").path)
    }

    func testParseVersion() {
        XCTAssertEqual(PythonProbe.parseVersion("Python 3.9.6"), "3.9.6")
        XCTAssertEqual(PythonProbe.parseVersion("warning\nPython 3.13.0rc1"), "3.13.0rc1")
        XCTAssertNil(PythonProbe.parseVersion("Python 2.7"))
        XCTAssertNil(PythonProbe.parseVersion("xcode-select: note: no developer tools"))
    }
}

final class ConfigMigrationTests: XCTestCase {
    func testOldClaudeSettingsBecomeTheClaudeProvider() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"hotkey":"⌘ Space","claudeModel":"opus","claudeEffort":"high","claudePath":"/opt/bin/claude","pythonPath":"/opt/bin/python3","autoRunAfterMake":false}"#)
        let c = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(c.aiProvider, .claude)
        XCTAssertEqual(c.settings(for: .claude), ProviderSettings(path: "/opt/bin/claude", family: "opus", effort: "high", modelID: "opus"))
        XCTAssertEqual(c.hotkey, "⌘ Space")
        XCTAssertFalse(c.autoRunAfterMake)
        XCTAssertEqual(c.pythonPath, "/opt/bin/python3")
        // Saved in the new shape, and read back the same.
        c.save(to: tmp.url)
        let text = try! String(contentsOf: tmp.url.appendingPathComponent("config.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("claudeModel"))
        XCTAssertEqual(JumperConfig.load(from: tmp.url), c)
    }

    func testNewConfigHasNoProvider() {
        let tmp = TempDir()
        XCTAssertNil(JumperConfig.load(from: tmp.url).aiProvider)
        tmp.write("config.json", #"{"hotkey":"⌘ Space"}"#)
        XCTAssertNil(JumperConfig.load(from: tmp.url).aiProvider)
        XCTAssertTrue(JumperConfig.load(from: tmp.url).showMenuBarIcon)
    }

    func testChosenProviderIsNotOverriddenByLegacyKeys() {
        let tmp = TempDir()
        tmp.write("config.json", #"{"aiProvider":"gemini","claudeModel":"opus"}"#)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).aiProvider, .gemini)
    }

    func testMenuBarSettingRoundTrips() {
        let tmp = TempDir()
        var c = JumperConfig()
        c.showMenuBarIcon = false
        c.save(to: tmp.url)
        XCTAssertFalse(JumperConfig.load(from: tmp.url).showMenuBarIcon)
    }

    func testAICardDismissedRoundTripsAndHandlesBrokenValue() {
        let tmp = TempDir()
        var c = JumperConfig()
        XCTAssertFalse(c.aiCardDismissed)
        c.aiCardDismissed = true
        c.save(to: tmp.url)
        XCTAssertTrue(JumperConfig.load(from: tmp.url).aiCardDismissed)
        XCTAssertTrue(JumperConfig.isFullyReadable(try! Data(contentsOf: tmp.url.appendingPathComponent("config.json"))))

        let broken = #"{"aiCardDismissed":"yes","hotkey":"⌥ Space"}"#
        tmp.write("config.json", broken)
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(broken.utf8)))
        let loaded = JumperConfig.load(from: tmp.url)
        XCTAssertFalse(loaded.aiCardDismissed)
        XCTAssertEqual(loaded.hotkey, "⌥ Space")
    }
}
