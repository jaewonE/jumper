import Foundation

/// `action.json` (DESIGN 6.1).
struct ActionManifest: Codable, Equatable {
    enum Input: String, Codable, CaseIterable { case none, optional, required }
    enum Runner: String, Codable, CaseIterable { case bash, python, executable }

    var schema: Int = 1
    var name: String
    var description: String?
    var icon: String?
    /// `#RRGGBB` for the icon. Missing or malformed means the default.
    var color: String?
    var input: Input = .optional
    var runner: Runner
    /// A file inside the action folder, or an absolute path.
    var entry: String
    var timeout: Int?
    /// `claude`, `codex`, `gemini`, `file`, `jumper` (a default action).
    var origin: String?
    var prompt: String?
    /// nil (missing) or true means enabled; false hides it from the launcher.
    var enabled: Bool?

    static let defaultTimeout = 30

    /// The keys this version knows. Others in a file are kept on save.
    static let knownKeys: Set<String> = [
        "schema", "name", "description", "icon", "color", "input", "runner", "entry", "timeout", "origin", "prompt", "enabled",
    ]
}

extension ActionManifest {
    /// Only `name`, `runner` and `entry` are required. Missing or malformed
    /// optional fields take their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        runner = try c.decode(Runner.self, forKey: .runner)
        entry = try c.decode(String.self, forKey: .entry)
        schema = (try? c.decodeIfPresent(Int.self, forKey: .schema)) ?? 1
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil
        icon = (try? c.decodeIfPresent(String.self, forKey: .icon)) ?? nil
        // Kept as written; ActionColor decides whether it is usable.
        color = (try? c.decodeIfPresent(String.self, forKey: .color)) ?? nil
        input = (try? c.decodeIfPresent(Input.self, forKey: .input)) ?? .optional
        timeout = (try? c.decodeIfPresent(Int.self, forKey: .timeout)) ?? nil
        origin = (try? c.decodeIfPresent(String.self, forKey: .origin)) ?? nil
        prompt = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? nil
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil
    }

    /// Why `data` is not a usable manifest, in words for Settings.
    static func problem(decoding data: Data) -> String? {
        do {
            _ = try JSONDecoder().decode(ActionManifest.self, from: data)
            return nil
        } catch DecodingError.keyNotFound(let key, _) {
            return L("“%@” is missing.", key.stringValue)
        } catch DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx) {
            return L("“%@” has the wrong type.", ctx.codingPath.first?.stringValue ?? "?")
        } catch DecodingError.dataCorrupted(let ctx) {
            if let key = ctx.codingPath.first?.stringValue { return L("“%@” has an unknown value.", key) }
            return L("action.json is not valid JSON.")
        } catch {
            return error.localizedDescription
        }
    }
}

/// An action folder that is not shown, and why.
struct ActionProblem: Equatable {
    let folder: URL
    let reason: String
}

/// A registered action, or the built-in `make`.
struct Action: Equatable, Hashable {
    static let makeName = "make"

    /// Folder name under `actions/`; `make` for the built-in.
    let id: String
    var manifest: ActionManifest
    /// The action folder; nil for `make`.
    let directory: URL?

    var name: String { manifest.name }
    var isMake: Bool { directory == nil && id == Action.makeName }
    var isEnabled: Bool { manifest.enabled != false }

    static let make = Action(
        id: makeName,
        manifest: ActionManifest(
            name: makeName,
            description: nil,
            icon: "wand.and.stars",
            input: .required,
            runner: .executable,
            entry: "",
            origin: "builtin"
        ),
        directory: nil
    )

    var entryURL: URL? {
        guard let directory else { return nil }
        let entry = (manifest.entry as NSString).expandingTildeInPath
        if entry.hasPrefix("/") { return URL(fileURLWithPath: entry) }
        return directory.appendingPathComponent(entry)
    }

    var entryExists: Bool {
        guard let url = entryURL else { return isMake }
        return FileManager.default.fileExists(atPath: url.path)
    }

    var timeout: TimeInterval { TimeInterval(manifest.timeout ?? ActionManifest.defaultTimeout) }

    static func == (a: Action, b: Action) -> Bool { a.id == b.id && a.manifest == b.manifest }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Action folders under `<config>/actions`.
final class ActionStore {
    enum StoreError: LocalizedError {
        case invalidName
        case nameTaken(String)
        case reserved

        var errorDescription: String? {
            switch self {
            case .invalidName: return L("The name is empty.")
            case .nameTaken(let n): return L("An action named “%@” already exists.", n)
            case .reserved: return L("“make” is built in and cannot be changed.")
            }
        }
    }

    let directory: URL
    /// Guards the lists and the folder: `make` in the launcher and in
    /// Settings can write at the same time, off the main thread.
    private let lock = NSRecursiveLock()
    private var _actions: [Action] = []
    private var _problems: [ActionProblem] = []

    var actions: [Action] { lock.lock(); defer { lock.unlock() }; return _actions }
    /// Folders that could not be loaded or were hidden, for Settings.
    var problems: [ActionProblem] { lock.lock(); defer { lock.unlock() }; return _problems }

    init(configDirectory: URL = Paths.configDirectory) {
        directory = configDirectory.appendingPathComponent("actions", isDirectory: true)
        reload()
    }

    /// `make` first, then the enabled registered actions by name.
    var launcherActions: [Action] { [Action.make] + actions.filter(\.isEnabled) }

    func reload() {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { _actions = []; _problems = []; return }
        var loaded: [Action] = []
        var problems: [ActionProblem] = []
        var seen: [String: String] = [:]
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let file = folder.appendingPathComponent("action.json")
            guard let data = try? Data(contentsOf: file) else {
                problems.append(ActionProblem(folder: folder, reason: L("action.json is missing or cannot be read.")))
                continue
            }
            guard let manifest = try? JSONDecoder().decode(ActionManifest.self, from: data) else {
                problems.append(ActionProblem(folder: folder, reason: ActionManifest.problem(decoding: data) ?? "?"))
                continue
            }
            let name = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            if name.isEmpty {
                problems.append(ActionProblem(folder: folder, reason: L("The name is empty.")))
            } else if key == Action.makeName {
                problems.append(ActionProblem(folder: folder, reason: L("“make” is built in and cannot be changed.")))
            } else if let owner = seen[key] {
                // Names are unique ignoring case: the first folder wins.
                problems.append(ActionProblem(folder: folder, reason: L("Hidden: folder “%@” already uses the name “%@”.", owner, name)))
            } else {
                seen[key] = folder.lastPathComponent
                loaded.append(Action(id: folder.lastPathComponent, manifest: manifest, directory: folder))
            }
        }
        _actions = loaded.sorted { a, b in
            if a.isEnabled != b.isEnabled { return a.isEnabled }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        _problems = problems
    }

    func action(named name: String) -> Action? {
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { return Action.make }
        return actions.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func isNameTaken(_ name: String, except id: String? = nil) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { return true }
        return actions.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// `name`, or `name-2`, `name-3`, … if it is taken. Keeps within
    /// `maxLength` by shortening the base.
    func uniqueName(_ name: String, maxLength: Int = 24) -> String {
        lock.lock(); defer { lock.unlock() }
        if !isNameTaken(name) { return name }
        var n = 2
        while true {
            let suffix = "-\(n)"
            let base = String(name.prefix(max(1, maxLength - suffix.count)))
            let candidate = base + suffix
            if !isNameTaken(candidate) { return candidate }
            n += 1
        }
    }

    /// Writes a new action. With `script`, the entry file is created inside
    /// the folder; without, `manifest.entry` must point at an existing file.
    @discardableResult
    func add(_ manifest: ActionManifest, script: String? = nil) throws -> Action {
        lock.lock(); defer { lock.unlock() }
        let name = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.invalidName }
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { throw StoreError.reserved }
        if isNameTaken(name) { throw StoreError.nameTaken(name) }
        var manifest = manifest
        manifest.name = name

        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = uniqueFolder(for: name)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let script {
            let file = folder.appendingPathComponent(manifest.entry)
            try script.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        try write(manifest, to: folder)
        reload()
        return actions.first { $0.id == folder.lastPathComponent }
            ?? Action(id: folder.lastPathComponent, manifest: manifest, directory: folder)
    }

    /// Adds under the first free name (`name`, `name-2`, …), picked and
    /// written in one step so two `make`s finishing together both succeed.
    @discardableResult
    func addUnique(_ manifest: ActionManifest, script: String? = nil, maxLength: Int = 24) throws -> Action {
        lock.lock(); defer { lock.unlock() }
        reload()
        var m = manifest
        m.name = uniqueName(manifest.name.trimmingCharacters(in: .whitespacesAndNewlines), maxLength: maxLength)
        return try add(m, script: script)
    }

    func update(_ action: Action, with manifest: ActionManifest) throws {
        lock.lock(); defer { lock.unlock() }
        guard let folder = action.directory else { throw StoreError.reserved }
        let name = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.invalidName }
        if isNameTaken(name, except: action.id) { throw StoreError.nameTaken(name) }
        var manifest = manifest
        manifest.name = name
        try write(manifest, to: folder)
        reload()
    }

    func delete(_ action: Action) throws {
        lock.lock(); defer { lock.unlock() }
        guard let folder = action.directory else { throw StoreError.reserved }
        try FileManager.default.removeItem(at: folder)
        reload()
    }

    /// Writes `manifest`, keeping any keys of the existing file that this
    /// version does not know.
    private func write(_ manifest: ActionManifest, to folder: URL) throws {
        let file = folder.appendingPathComponent("action.json")
        let encoded = try JSONEncoder().encode(manifest)
        var object = (try JSONSerialization.jsonObject(with: encoded) as? [String: Any]) ?? [:]
        if let old = try? Data(contentsOf: file),
           let existing = (try? JSONSerialization.jsonObject(with: old)) as? [String: Any] {
            for (key, value) in existing where !ActionManifest.knownKeys.contains(key) {
                object[key] = value
            }
        }
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: file, options: .atomic)
    }

    private func uniqueFolder(for name: String) -> URL {
        var slug = name.lowercased().map { c -> Character in
            c.isLetter || c.isNumber || c == "-" || c == "_" ? c : "-"
        }.reduce(into: "") { $0.append($1) }
        if slug.isEmpty { slug = "action" }
        var candidate = directory.appendingPathComponent(slug, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(slug)-\(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }
}
