import Foundation

/// The outcome of running an action, as the output area shows it.
struct ActionOutcome: Equatable {
    enum Kind: Equatable {
        /// Exit 0. Empty output closes the window.
        case success
        /// Non-zero exit, timeout, limit, launch failure.
        case failure(String)
        case cancelled
    }

    var kind: Kind
    var output: String
    var errorOutput: String
    /// Underlying process ending when the script actually launched; nil for setup errors.
    var ending: ProcessResult.Ending? = nil

    var lines: [String] { ActionOutcome.lines(of: output) }

    static func lines(of text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }
}

/// Runs an action's script (DESIGN 6.2).
final class ActionRunner {
    enum SetupError: Error, Equatable {
        case missingEntry(String)
        case notExecutable(String)
        case pythonNotFound
    }

    let pythonPath: String

    init(pythonPath: String = "") {
        self.pythonPath = pythonPath
    }

    /// The program and arguments for `action` with `input`. The input is
    /// one argument, whatever it contains; empty input means no argument.
    func request(for action: Action, input: String?, background: Bool = false) throws -> ProcessRunner.Request {
        guard let entry = action.entryURL else { throw SetupError.missingEntry(action.name) }
        let fm = FileManager.default
        guard fm.fileExists(atPath: entry.path) else { throw SetupError.missingEntry(entry.path) }
        var args: [String] = []
        let executable: String
        switch action.manifest.runner {
        case .bash:
            executable = "/bin/bash"
            args = [entry.path]
        case .python:
            let python = pythonPath.isEmpty ? PythonProbe.autodetect() : ExecutableSearch.find(pythonPath)
            guard let python else { throw SetupError.pythonNotFound }
            executable = python
            args = [entry.path]
        case .executable:
            guard fm.isExecutableFile(atPath: entry.path) else { throw SetupError.notExecutable(entry.path) }
            executable = entry.path
        }
        if let input, !input.isEmpty, action.manifest.input != .none { args.append(input) }
        return ProcessRunner.Request(
            executable: executable,
            arguments: args,
            workingDirectory: entry.deletingLastPathComponent().path,
            timeout: action.timeout,
            background: background
        )
    }

    func run(_ action: Action, input: String?, background: Bool = false, runner: ProcessRunner = ProcessRunner()) async -> ActionOutcome {
        let req: ProcessRunner.Request
        do {
            req = try request(for: action, input: input, background: background)
        } catch let e as SetupError {
            return ActionOutcome(kind: .failure(Self.describe(e)), output: "", errorOutput: "")
        } catch {
            return ActionOutcome(kind: .failure(error.localizedDescription), output: "", errorOutput: "")
        }
        let result = await runner.run(req)
        return Self.outcome(from: result, timeout: req.timeout)
    }

    static func outcome(from result: ProcessResult, timeout: TimeInterval) -> ActionOutcome {
        let kind: ActionOutcome.Kind
        switch result.ending {
        case .exited(0): kind = .success
        case .exited(let code): kind = .failure(L("Exited with code %d.", Int(code)))
        case .signaled(let s): kind = .failure(L("Stopped by signal %d.", Int(s)))
        case .timedOut: kind = .failure(L("Timed out after %d seconds.", Int(timeout)))
        case .outputLimit: kind = .failure(L("Stopped: output passed 1 MB."))
        case .cancelled: kind = .cancelled
        case .launchFailed(let why): kind = .failure(L("Could not start: %@", why))
        }
        return ActionOutcome(kind: kind, output: result.stdout, errorOutput: result.stderr, ending: result.ending)
    }

    static func describe(_ e: SetupError) -> String {
        switch e {
        case .missingEntry(let p): return L("The script is missing: %@", p)
        case .notExecutable(let p): return L("The file is not executable: %@ (chmod +x)", p)
        case .pythonNotFound: return L("python3 was not found. Set its path in Settings → AI.")
        }
    }
}
