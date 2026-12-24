import Foundation

/// One structured request: rules, the user's text and the JSON schema the
/// answer must follow. Every provider gets the same three.
struct AIRequest {
    var rules: String
    var prompt: String
    var schema: String

    /// For CLIs without a system prompt flag, the rules go in front.
    var combinedPrompt: String {
        rules + "\n\n---\nRequest:\n" + prompt
    }
}

/// Calls one provider's CLI, isolated as far as it allows: stdin closed,
/// an empty scratch folder as the working directory (removed afterwards),
/// no tools for Claude, a read-only sandbox for codex and agy, no user
/// configuration or rules for codex. Nothing auto-approves permissions.
final class AIClient: @unchecked Sendable {
    let provider: AIProvider
    let executable: String
    let modelID: String
    let effort: String
    var timeout: TimeInterval

    private let runner = ProcessRunner()

    init(provider: AIProvider, executable: String, modelID: String, effort: String, timeout: TimeInterval = 120) {
        self.provider = provider
        self.executable = executable
        self.modelID = modelID
        self.effort = effort
        self.timeout = timeout
    }

    func cancel() { runner.cancel() }

    /// Files a call writes beside it in the scratch folder.
    struct Files {
        let folder: URL
        var schema: URL { folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + "-schema.json") }
        var answer: URL { folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + "-answer.txt") }
    }

    /// The arguments for `request`. `files` is where codex reads its schema
    /// and writes its answer.
    func arguments(for request: AIRequest, files: Files) -> [String] {
        switch provider {
        case .claude:
            return [
                "-p", request.prompt,
                "--model", modelID,
                "--effort", effort,
                "--safe-mode",
                "--tools", "",
                "--no-session-persistence",
                "--output-format", "json",
                "--json-schema", request.schema,
                "--system-prompt", request.rules,
            ]
        case .codex:
            return [
                "exec",
                "--skip-git-repo-check",
                "--ephemeral",
                "--ignore-user-config",
                "--ignore-rules",
                "--no-subagents",
                "-s", "read-only",
                "-m", modelID,
                "-c", "model_reasoning_effort=\(effort)",
                "--output-schema", files.schema.path,
                "-o", files.answer.path,
                request.combinedPrompt,
            ]
        case .gemini:
            return [
                "-p", request.combinedPrompt,
                "--model", modelID,
                "--output-format", "json",
                "--json-schema", request.schema,
                "--sandbox",
                "--disable-slash-commands",
            ]
        }
    }

    /// Sends `request` and returns the structured answer.
    func send(_ request: AIRequest) async throws -> [String: Any] {
        let scratch = try ScratchFolder()
        let files = Files(folder: scratch.url)
        defer {
            scratch.remove()
            try? FileManager.default.removeItem(at: files.schema)
            try? FileManager.default.removeItem(at: files.answer)
        }
        if provider == .codex {
            try request.schema.write(to: files.schema, atomically: true, encoding: .utf8)
        }
        var env = ProcessRunner.defaultEnvironment()
        // Running inside Claude Code (as in development) must not leak in.
        env["CLAUDECODE"] = nil
        env["CLAUDE_CODE_ENTRYPOINT"] = nil
        let result = await runner.run(ProcessRunner.Request(
            executable: executable,
            arguments: arguments(for: request, files: files),
            workingDirectory: scratch.url.path,
            environment: env,
            timeout: timeout,
            outputLimit: 4 << 20
        ))
        switch result.ending {
        case .timedOut: throw AIError.timedOut(provider, Int(timeout))
        case .cancelled: throw AIError.cancelled
        case .launchFailed: throw AIError.executableNotFound(provider)
        default: break
        }
        let answer = provider == .codex ? (try? String(contentsOf: files.answer, encoding: .utf8)) : nil
        return try Self.parse(provider: provider, stdout: result.stdout, stderr: result.stderr,
                              ending: result.ending, answerFile: answer)
    }

    // MARK: - Reading answers

    static func parse(provider: AIProvider, stdout: String, stderr: String,
                      ending: ProcessResult.Ending, answerFile: String? = nil) throws -> [String: Any] {
        switch provider {
        case .claude: return try parseClaude(stdout: stdout, stderr: stderr, ending: ending)
        case .codex: return try parseCodex(stdout: stdout, stderr: stderr, ending: ending, answer: answerFile)
        case .gemini: return try parseGemini(stdout: stdout, stderr: stderr, ending: ending)
        }
    }

    /// `claude -p --output-format json`: one envelope with `is_error`,
    /// `result` and `structured_output`.
    static func parseClaude(stdout: String, stderr: String, ending: ProcessResult.Ending) throws -> [String: Any] {
        guard let envelope = jsonObject(stdout) else {
            throw failure(.claude, text: stderr + "\n" + stdout, ending: ending, unreadable: stdout)
        }
        let resultText = envelope["result"] as? String ?? ""
        let failed = (envelope["is_error"] as? Bool) == true
            || (envelope["subtype"] as? String).map { $0 != "success" } == true
        if failed {
            let text = [resultText, stderr].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            throw AIError.classify(text, provider: .claude, httpStatus: envelope["api_error_status"] as? Int)
                ?? AIError.failed(.claude, String(text.prefix(500)))
        }
        if let structured = envelope["structured_output"] as? [String: Any] { return structured }
        if let fromText = jsonObject(resultText) { return fromText }
        throw AIError.invalidResponse(.claude, String(resultText.prefix(300)))
    }

    /// `codex exec -o <file>`: the last message, JSON by the schema, lands
    /// in the file. Errors are `ERROR: …` lines on stderr with exit 1.
    static func parseCodex(stdout: String, stderr: String, ending: ProcessResult.Ending, answer: String?) throws -> [String: Any] {
        if ending != .exited(0) {
            let errors = (stderr + "\n" + stdout).components(separatedBy: "\n")
                .filter { $0.hasPrefix("ERROR:") || $0.lowercased().contains("error") }
            let text = errors.isEmpty ? stderr + "\n" + stdout : errors.joined(separator: "\n")
            throw failure(.codex, text: text, ending: ending, unreadable: "")
        }
        let message = (answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let object = jsonObject(message) { return object }
        if message.isEmpty, let e = AIError.classify(stderr, provider: .codex) { throw e }
        throw AIError.invalidResponse(.codex, String((message.isEmpty ? stderr : message).prefix(300)))
    }

    /// `agy -p --output-format json`: `status`, `error`, and the answer in
    /// `structured_output` (or as JSON text in `response`).
    static func parseGemini(stdout: String, stderr: String, ending: ProcessResult.Ending) throws -> [String: Any] {
        guard let envelope = jsonObject(stdout) else {
            throw failure(.gemini, text: stderr + "\n" + stdout, ending: ending, unreadable: stdout)
        }
        if (envelope["status"] as? String)?.uppercased() == "ERROR" || ending != .exited(0) {
            let text = (envelope["error"] as? String ?? stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            throw AIError.classify(text, provider: .gemini) ?? AIError.failed(.gemini, String(text.prefix(500)))
        }
        if let structured = envelope["structured_output"] as? [String: Any] { return structured }
        let response = envelope["response"] as? String ?? ""
        // The response can hold several attempts, one per line; the last counts.
        for line in response.components(separatedBy: "\n").reversed() {
            if let object = jsonObject(line) { return object }
        }
        throw AIError.invalidResponse(.gemini, String(response.prefix(300)))
    }

    private static func failure(_ p: AIProvider, text: String, ending: ProcessResult.Ending, unreadable: String) -> AIError {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = AIError.classify(trimmed, provider: p) { return e }
        if ending != .exited(0) {
            return .failed(p, String(trimmed.suffix(500)).isEmpty ? L("Exited with an error.") : String(trimmed.suffix(500)))
        }
        return .invalidResponse(p, String(unreadable.prefix(300)))
    }

    /// A JSON object from `text`, allowing a ```json fence around it.
    static func jsonObject(_ text: String) -> [String: Any]? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = t.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
            if t.hasSuffix("```") { t = String(t.dropLast(3)) }
        }
        guard let data = t.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// The connection check of Settings → AI: a real, short request whose
/// answer must come back in the expected shape.
enum ConnectionCheck {
    static let request = AIRequest(
        rules: "You are checking a connection. Answer only with the structured output.",
        prompt: "Put the word PONG in the reply field.",
        schema: #"{"type":"object","additionalProperties":false,"required":["reply"],"properties":{"reply":{"type":"string"}}}"#
    )

    static func run(_ client: AIClient) async throws {
        let answer = try await client.send(request)
        guard answer["reply"] is String else {
            throw AIError.invalidResponse(client.provider, L("The answer did not have the expected shape."))
        }
    }
}
