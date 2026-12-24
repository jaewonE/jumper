import Foundation

/// Finding and checking the Python that `make` and Python actions use. A
/// path counts as checked only after it ran and printed a Python 3 version.
enum PythonProbe {
    enum Problem: Error, Equatable {
        case notFound(String)
        case notExecutable(String)
        /// `/usr/bin/python3` without the command line tools: running it
        /// would open the macOS install dialog, so it is not run.
        case needsCommandLineTools
        case noVersion(String)

        var message: String {
            switch self {
            case .notFound(let p): return L("No file at %@.", p)
            case .notExecutable(let p): return L("%@ cannot be run.", p)
            case .needsCommandLineTools:
                return L("/usr/bin/python3 needs the Xcode command line tools. Install them with `xcode-select --install`, or choose another Python.")
            case .noVersion(let detail):
                return L("It ran but did not report a Python 3 version.") + (detail.isEmpty ? "" : "\n" + detail)
            }
        }
    }

    static let systemStub = "/usr/bin/python3"

    /// The first `python3` on the augmented PATH that is worth trying.
    /// The system stub is skipped while the command line tools are missing.
    static func autodetect(path: String = ExecutableSearch.augmentedPATH(),
                           toolsInstalled: () -> Bool = commandLineToolsInstalled) -> String? {
        for dir in path.split(separator: ":") {
            let candidate = String(dir) + "/python3"
            guard FileManager.default.isExecutableFile(atPath: candidate) else { continue }
            if resolves(candidate, to: systemStub) && !toolsInstalled() { continue }
            return candidate
        }
        return nil
    }

    /// Runs `path --version`. Returns the version ("3.12.4").
    static func verify(_ rawPath: String, toolsInstalled: () -> Bool = commandLineToolsInstalled) async -> Result<String, Problem> {
        let path = (rawPath.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard !path.isEmpty, fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.notFound(path))
        }
        guard fm.isExecutableFile(atPath: path) else { return .failure(.notExecutable(path)) }
        if resolves(path, to: systemStub) && !toolsInstalled() { return .failure(.needsCommandLineTools) }
        let r = await ProcessRunner().run(ProcessRunner.Request(executable: path, arguments: ["--version"], timeout: 8))
        if case .launchFailed = r.ending { return .failure(.notExecutable(path)) }
        let text = (r.stdout + "\n" + r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        if let version = parseVersion(text) { return .success(version) }
        return .failure(.noVersion(String(text.prefix(200))))
    }

    /// "Python 3.12.4" → "3.12.4". Python 2 and anything else → nil.
    static func parseVersion(_ text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("Python 3") else { continue }
            let version = t.dropFirst("Python ".count).split(separator: " ").first.map(String.init) ?? ""
            if version.split(separator: ".").first == "3" { return version }
        }
        return nil
    }

    static func resolves(_ path: String, to target: String) -> Bool {
        let a = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let b = URL(fileURLWithPath: target).resolvingSymlinksInPath().path
        return a == b
    }

    /// `xcode-select -p` succeeds once the tools (or Xcode) are installed.
    static func commandLineToolsInstalled() -> Bool {
        let r = ProcessRunner().runSync(ProcessRunner.Request(executable: "/usr/bin/xcode-select", arguments: ["-p"], timeout: 5))
        return r.succeeded && !r.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
