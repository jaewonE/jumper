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
    /// nil (missing) or true means enabled; false hides an action or pauses a routine's schedule.
    var enabled: Bool?
    /// Routine schedule; nil means no schedule ("주기 없음").
    var schedule: RoutineSchedule?
    /// Other names it is found by. They share one namespace with every name; nil when there are none.
    var aliases: [String]?

    static let defaultTimeout = 30
    static let defaultRoutineTimeout = 60

    /// The keys this version knows. Others in a file are kept on save.
    static let knownKeys: Set<String> = [
        "schema", "name", "description", "icon", "color", "input", "runner", "entry", "timeout", "origin", "prompt", "enabled", "schedule", "aliases",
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
        schedule = (try? c.decodeIfPresent(RoutineSchedule.self, forKey: .schedule)) ?? nil
        aliases = (try? c.decodeIfPresent([String].self, forKey: .aliases)) ?? nil
    }

    /// The aliases in `text`, separated by commas.
    static func aliases(from text: String) -> [String] {
        text.split(whereSeparator: { ",，".contains($0) }).map(String.init)
    }

    /// Trims the name and aliases and drops aliases that are empty, repeated or the name itself.
    mutating func tidyNames() {
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen: Set<String> = [name.lowercased()]
        let tidy = (aliases ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        aliases = tidy.isEmpty ? nil : tidy
    }

    /// Updates `schedule` and `enabled` together for a routine:
    /// - Clearing the schedule pauses automatic runs.
    /// - Picking a schedule on an unscheduled routine enables scheduling.
    /// - Changing an existing schedule preserves the current enabled/paused state.
    mutating func applySchedule(_ newSchedule: RoutineSchedule?) {
        let hadSchedule = schedule != nil
        schedule = newSchedule
        if newSchedule == nil {
            enabled = false
        } else if !hadSchedule {
            enabled = nil
        }
    }

    /// Why `data` is not a usable manifest, in words for Settings.
    static func problem(decoding data: Data, fileName: String = "action.json") -> String? {
        do {
            _ = try JSONDecoder().decode(ActionManifest.self, from: data)
            return nil
        } catch DecodingError.keyNotFound(let key, _) {
            return L("“%@” is missing.", key.stringValue)
        } catch DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx) {
            return L("“%@” has the wrong type.", ctx.codingPath.first?.stringValue ?? "?")
        } catch DecodingError.dataCorrupted(let ctx) {
            if let key = ctx.codingPath.first?.stringValue { return L("“%@” has an unknown value.", key) }
            return fileName == "routine.json"
                ? L("routine.json is not valid JSON.")
                : L("action.json is not valid JSON.")
        } catch {
            return error.localizedDescription
        }
    }
}

/// An action or routine folder that is not shown, and why.
struct ActionProblem: Equatable {
    let kind: Action.Kind
    let folder: URL
    let reason: String

    init(kind: Action.Kind = .action, folder: URL, reason: String) {
        self.kind = kind
        self.folder = folder
        self.reason = reason
    }
}

/// A registered action, routine, or the built-in `make`.
struct Action: Equatable, Hashable {
    enum Kind: String, Codable, Equatable, Hashable {
        case action
        case routine
    }

    static let makeName = "make"

    /// Folder name under `actions/`, `routine/<folder>` for routines, or `make` for the built-in.
    let id: String
    var kind: Kind = .action
    var manifest: ActionManifest
    /// The action or routine folder; nil for `make`.
    let directory: URL?

    var name: String { manifest.name }
    var aliases: [String] { manifest.aliases ?? [] }
    /// Every name it can be found by.
    var searchNames: [String] { [name] + aliases }
    var isMake: Bool { kind == .action && directory == nil && id == Action.makeName }
    var isRoutine: Bool { kind == .routine }
    var isEnabled: Bool { manifest.enabled != false }
    var isScheduled: Bool { isRoutine && isEnabled && manifest.schedule != nil }

    static func routineID(folder: String) -> String { "routine/" + folder }

    static let make = Action(
        id: makeName,
        kind: .action,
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

    var timeout: TimeInterval {
        let fallback = kind == .routine ? ActionManifest.defaultRoutineTimeout : ActionManifest.defaultTimeout
        return TimeInterval(manifest.timeout ?? fallback)
    }

    static func == (a: Action, b: Action) -> Bool { a.id == b.id && a.kind == b.kind && a.manifest == b.manifest }
    func hash(into h: inout Hasher) {
        h.combine(id)
        h.combine(kind)
    }
}

/// Action folders under `<config>/actions` and routine folders under `<config>/routines`.
final class ActionStore {
    enum StoreError: LocalizedError {
        case invalidName
        case nameTaken(String)
        case reserved

        var errorDescription: String? {
            switch self {
            case .invalidName: return L("The name is empty.")
            case .nameTaken(let n): return L("The name “%@” is already in use.", n)
            case .reserved: return L("“make” is built in and cannot be changed.")
            }
        }
    }

    /// Result of resolving a unique name for a new action or routine.
    struct ResolvedName: Equatable {
        let name: String
        /// Original requested name when a routine collided with an existing action.
        let actionConflictOriginal: String?

        var collidedWithAction: Bool { actionConflictOriginal != nil }

        var conflictWarning: String? {
            guard let original = actionConflictOriginal else { return nil }
            return L("“%@” is already in use, so it was created as “%@”.", original, name)
        }
    }

    private struct ManifestStamp: Equatable {
        let inode: UInt64
        let size: Int64
        let mtimeSec: Int
        let mtimeNsec: Int

        init?(path: String) {
            var st = stat()
            guard stat(path, &st) == 0 else { return nil }
            inode = st.st_ino
            size = st.st_size
            mtimeSec = st.st_mtimespec.tv_sec
            mtimeNsec = st.st_mtimespec.tv_nsec
        }
    }

    private struct CachedManifest {
        let stamp: ManifestStamp
        let manifest: ActionManifest
    }

    let directory: URL
    let routinesDirectory: URL
    /// Guards the lists and the folders: `make` in the launcher and in
    /// Settings can write at the same time, off the main thread.
    private let lock = NSRecursiveLock()
    private var _actions: [Action] = []
    private var _routines: [Action] = []
    private var _problems: [ActionProblem] = []
    private var manifestCache: [String: CachedManifest] = [:]

    var actions: [Action] { lock.lock(); defer { lock.unlock() }; return _actions }
    var routines: [Action] { lock.lock(); defer { lock.unlock() }; return _routines }
    /// Folders that could not be loaded or were hidden, for Settings.
    var problems: [ActionProblem] { lock.lock(); defer { lock.unlock() }; return _problems }

    func problems(for kind: Action.Kind) -> [ActionProblem] {
        lock.lock(); defer { lock.unlock() }
        return _problems.filter { $0.kind == kind }
    }

    init(configDirectory: URL = Paths.configDirectory) {
        directory = configDirectory.appendingPathComponent("actions", isDirectory: true)
        routinesDirectory = configDirectory.appendingPathComponent("routines", isDirectory: true)
        reload()
    }

    /// `make` first, then enabled registered actions, then all routines.
    var launcherActions: [Action] {
        lock.lock(); defer { lock.unlock() }
        return [Action.make] + _actions.filter(\.isEnabled) + _routines
    }

    /// The action Tab pins on the first screen: the chosen one while it is
    /// there and enabled, otherwise `make`.
    func defaultAction(id: String?) -> Action {
        actions.first { $0.id == id && $0.isEnabled } ?? Action.make
    }

    func directory(for kind: Action.Kind) -> URL {
        kind == .routine ? routinesDirectory : directory
    }

    private func manifestFileName(for kind: Action.Kind) -> String {
        kind == .routine ? "routine.json" : "action.json"
    }

    @discardableResult
    func reload() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let oldActions = _actions
        let oldRoutines = _routines
        let oldProblems = _problems

        var loadedActions: [Action] = []
        var loadedRoutines: [Action] = []
        var problems: [ActionProblem] = []
        var seen: [String: (kind: Action.Kind, folder: String)] = [:]
        var liveCacheKeys: Set<String> = []

        // Load actions first so an action always wins over a routine on disk collision.
        loadDirectory(directory, kind: .action, seen: &seen, loaded: &loadedActions, problems: &problems, liveCacheKeys: &liveCacheKeys)
        loadDirectory(routinesDirectory, kind: .routine, seen: &seen, loaded: &loadedRoutines, problems: &problems, liveCacheKeys: &liveCacheKeys)

        // Every name is known by now, so a name always wins over an alias.
        claimAliases(&loadedActions, seen: &seen, problems: &problems)
        claimAliases(&loadedRoutines, seen: &seen, problems: &problems)

        manifestCache = manifestCache.filter { liveCacheKeys.contains($0.key) }

        _actions = loadedActions.sorted { a, b in
            if a.isEnabled != b.isEnabled { return a.isEnabled }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        _routines = loadedRoutines.sorted { a, b in
            if a.isEnabled != b.isEnabled { return a.isEnabled }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        _problems = problems
        return _actions != oldActions || _routines != oldRoutines || _problems != oldProblems
    }

    private func loadDirectory(
        _ baseDir: URL,
        kind: Action.Kind,
        seen: inout [String: (kind: Action.Kind, folder: String)],
        loaded: inout [Action],
        problems: inout [ActionProblem],
        liveCacheKeys: inout Set<String>
    ) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(
            at: baseDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return }

        let fileName = manifestFileName(for: kind)
        let missingMessage = kind == .routine
            ? L("routine.json is missing or cannot be read.")
            : L("action.json is missing or cannot be read.")

        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let file = folder.appendingPathComponent(fileName)
            let path = file.path
            let manifest: ActionManifest
            if let stamp = ManifestStamp(path: path),
               let cached = manifestCache[path],
               cached.stamp == stamp {
                liveCacheKeys.insert(path)
                manifest = cached.manifest
            } else {
                guard let data = try? Data(contentsOf: file) else {
                    problems.append(ActionProblem(kind: kind, folder: folder, reason: missingMessage))
                    continue
                }
                guard let decoded = try? JSONDecoder().decode(ActionManifest.self, from: data) else {
                    problems.append(ActionProblem(
                        kind: kind, folder: folder,
                        reason: ActionManifest.problem(decoding: data, fileName: fileName) ?? "?"
                    ))
                    continue
                }
                if let stamp = ManifestStamp(path: path) {
                    manifestCache[path] = CachedManifest(stamp: stamp, manifest: decoded)
                    liveCacheKeys.insert(path)
                }
                manifest = decoded
            }
            let name = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            if name.isEmpty {
                problems.append(ActionProblem(kind: kind, folder: folder, reason: L("The name is empty.")))
            } else if key == Action.makeName {
                problems.append(ActionProblem(kind: kind, folder: folder, reason: L("“make” is built in and cannot be changed.")))
            } else if let owner = seen[key] {
                let reason = owner.kind != kind
                    ? L("Hidden: action “%@” already uses the name “%@”.", owner.folder, name)
                    : L("Hidden: folder “%@” already uses the name “%@”.", owner.folder, name)
                problems.append(ActionProblem(kind: kind, folder: folder, reason: reason))
            } else {
                seen[key] = (kind, folder.lastPathComponent)
                let id = kind == .routine ? Action.routineID(folder: folder.lastPathComponent) : folder.lastPathComponent
                loaded.append(Action(id: id, kind: kind, manifest: manifest, directory: folder))
            }
        }
    }

    /// Leaves out aliases already in use, which only happens when files are edited by hand.
    private func claimAliases(
        _ items: inout [Action],
        seen: inout [String: (kind: Action.Kind, folder: String)],
        problems: inout [ActionProblem]
    ) {
        for i in items.indices where items[i].manifest.aliases != nil {
            items[i].manifest.tidyNames()
            let kind = items[i].kind
            guard let folder = items[i].directory else { continue }
            let free = items[i].aliases.filter { alias in
                let key = alias.lowercased()
                guard key != Action.makeName, seen[key] == nil else {
                    problems.append(ActionProblem(kind: kind, folder: folder, reason: L("Alias “%@” is ignored: it is already in use.", alias)))
                    return false
                }
                seen[key] = (kind, folder.lastPathComponent)
                return true
            }
            items[i].manifest.aliases = free.isEmpty ? nil : free
        }
    }

    func action(named name: String) -> Action? {
        lock.lock(); defer { lock.unlock() }
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { return Action.make }
        return _actions.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? _routines.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func routine(id: String) -> Action? {
        lock.lock(); defer { lock.unlock() }
        return _routines.first { $0.id == id }
    }

    func item(id: String) -> Action? {
        lock.lock(); defer { lock.unlock() }
        if id == Action.makeName { return Action.make }
        return _actions.first { $0.id == id } ?? _routines.first { $0.id == id }
    }

    /// Whether another item uses `name`, as its name or an alias.
    func isNameTaken(_ name: String, except id: String? = nil) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { return true }
        return (_actions + _routines).contains { $0.id != id && Self.answers($0, to: name) }
    }

    private func isNameTakenByAction(_ name: String) -> Bool {
        if name.caseInsensitiveCompare(Action.makeName) == .orderedSame { return true }
        return _actions.contains { Self.answers($0, to: name) }
    }

    private static func answers(_ action: Action, to name: String) -> Bool {
        action.searchNames.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// `manifest` with its names tidied, or an error when one cannot be used.
    private func checkedNames(_ manifest: ActionManifest, except id: String? = nil) throws -> ActionManifest {
        var m = manifest
        m.tidyNames()
        guard !m.name.isEmpty else { throw StoreError.invalidName }
        if m.name.caseInsensitiveCompare(Action.makeName) == .orderedSame { throw StoreError.reserved }
        for name in [m.name] + (m.aliases ?? []) where isNameTaken(name, except: id) {
            throw StoreError.nameTaken(name)
        }
        return m
    }

    /// Resolves a free name for `kind`, applying the name-collision rules:
    /// - Routine vs existing action: `<name>-routine`, then `<name>-routine-2`, … (reported via `actionConflictOriginal`).
    /// - Routine vs routine, or action vs anything: `<name>-2`, `<name>-3`, ….
    /// Keeps within `maxLength` by shortening the base.
    func resolveUniqueName(_ name: String, kind: Action.Kind, maxLength: Int = 24) -> ResolvedName {
        lock.lock(); defer { lock.unlock() }
        if !isNameTaken(name) {
            return ResolvedName(name: name, actionConflictOriginal: nil)
        }
        if kind == .routine && isNameTakenByAction(name) {
            let firstSuffix = "-routine"
            let firstBase = String(name.prefix(max(1, maxLength - firstSuffix.count)))
            let firstCandidate = firstBase + firstSuffix
            if !isNameTaken(firstCandidate) {
                return ResolvedName(name: firstCandidate, actionConflictOriginal: name)
            }
            var n = 2
            while true {
                let suffix = "-routine-\(n)"
                let base = String(name.prefix(max(1, maxLength - suffix.count)))
                let candidate = base + suffix
                if !isNameTaken(candidate) {
                    return ResolvedName(name: candidate, actionConflictOriginal: name)
                }
                n += 1
            }
        }
        var n = 2
        while true {
            let suffix = "-\(n)"
            let base = String(name.prefix(max(1, maxLength - suffix.count)))
            let candidate = base + suffix
            if !isNameTaken(candidate) {
                return ResolvedName(name: candidate, actionConflictOriginal: nil)
            }
            n += 1
        }
    }

    /// `name`, or `name-2`, `name-3`, … if it is taken. Keeps within
    /// `maxLength` by shortening the base.
    func uniqueName(_ name: String, maxLength: Int = 24) -> String {
        resolveUniqueName(name, kind: .action, maxLength: maxLength).name
    }

    /// Writes a new action or routine. With `script`, the entry file is created inside
    /// the folder; without, `manifest.entry` must point at an existing file.
    @discardableResult
    func add(_ manifest: ActionManifest, kind: Action.Kind = .action, script: String? = nil) throws -> Action {
        lock.lock(); defer { lock.unlock() }
        let manifest = try checkedNames(manifest)
        let name = manifest.name

        let fm = FileManager.default
        let baseDir = directory(for: kind)
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let folder = uniqueFolder(for: name, in: baseDir, fallback: kind == .routine ? "routine" : "action")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let script {
            let file = folder.appendingPathComponent(manifest.entry)
            try script.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        try write(manifest, kind: kind, to: folder)
        reload()
        let id = kind == .routine ? Action.routineID(folder: folder.lastPathComponent) : folder.lastPathComponent
        let pool = kind == .routine ? _routines : _actions
        return pool.first { $0.id == id } ?? Action(id: id, kind: kind, manifest: manifest, directory: folder)
    }

    /// Adds under the first free name, picked and written in one step so two
    /// `make`s finishing together both succeed.
    @discardableResult
    func addUnique(_ manifest: ActionManifest, kind: Action.Kind = .action, script: String? = nil, maxLength: Int = 24) throws -> Action {
        try addUniqueWithResolution(manifest, kind: kind, script: script, maxLength: maxLength).action
    }

    /// Adds under the first free name and returns how the name was resolved
    /// (including whether a routine collided with an action).
    @discardableResult
    func addUniqueWithResolution(
        _ manifest: ActionManifest,
        kind: Action.Kind,
        script: String? = nil,
        maxLength: Int = 24
    ) throws -> (action: Action, resolvedName: ResolvedName) {
        lock.lock(); defer { lock.unlock() }
        reload()
        var m = manifest
        let trimmed = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = resolveUniqueName(trimmed, kind: kind, maxLength: maxLength)
        m.name = resolved.name
        let added = try add(m, kind: kind, script: script)
        return (added, resolved)
    }

    func update(_ action: Action, with manifest: ActionManifest) throws {
        lock.lock(); defer { lock.unlock() }
        guard let folder = action.directory else { throw StoreError.reserved }
        try write(try checkedNames(manifest, except: action.id), kind: action.kind, to: folder)
        reload()
    }

    /// Atomically replaces the script of an existing action or routine in its
    /// folder, keeping name, icon, colour, schedule, input, prompt and id.
    /// Either both script and manifest are updated, or neither changes.
    /// Removes the old script file inside the folder when the language changes.
    @discardableResult
    func replaceScript(
        of action: Action,
        runner: ActionManifest.Runner,
        entry: String,
        script: String
    ) throws -> Action {
        lock.lock(); defer { lock.unlock() }
        guard let folder = action.directory else { throw StoreError.reserved }
        let fm = FileManager.default
        let oldEntry = action.manifest.entry
        let newFile = folder.appendingPathComponent(entry)
        let backupData: Data? = (oldEntry == entry) ? (try? Data(contentsOf: newFile)) : nil
        let backupPerms = (oldEntry == entry)
            ? ((try? fm.attributesOfItem(atPath: newFile.path)[.posixPermissions]) as? NSNumber)
            : nil

        try Data(script.utf8).write(to: newFile, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: newFile.path)

        var manifest = action.manifest
        manifest.runner = runner
        manifest.entry = entry
        do {
            try write(manifest, kind: action.kind, to: folder)
        } catch {
            // Roll back script write so script and manifest never diverge.
            if oldEntry == entry, let backupData {
                try? backupData.write(to: newFile, options: .atomic)
                if let backupPerms {
                    try? fm.setAttributes([.posixPermissions: backupPerms], ofItemAtPath: newFile.path)
                }
            } else if oldEntry != entry {
                try? fm.removeItem(at: newFile)
            }
            throw error
        }

        if oldEntry != entry, !oldEntry.hasPrefix("/"), !oldEntry.hasPrefix("~") {
            let oldFile = folder.appendingPathComponent(oldEntry)
            if oldFile.standardizedFileURL.deletingLastPathComponent() == folder.standardizedFileURL {
                try? fm.removeItem(at: oldFile)
            }
        }
        reload()
        return item(id: action.id) ?? Action(id: action.id, kind: action.kind, manifest: manifest, directory: folder)
    }

    func delete(_ action: Action) throws {
        lock.lock(); defer { lock.unlock() }
        guard let folder = action.directory else { throw StoreError.reserved }
        try FileManager.default.removeItem(at: folder)
        reload()
    }

    /// Writes `manifest`, keeping any keys of the existing file that this
    /// version does not know.
    private func write(_ manifest: ActionManifest, kind: Action.Kind, to folder: URL) throws {
        let file = folder.appendingPathComponent(manifestFileName(for: kind))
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

    private func uniqueFolder(for name: String, in baseDir: URL, fallback: String) -> URL {
        var slug = name.lowercased().map { c -> Character in
            c.isLetter || c.isNumber || c == "-" || c == "_" ? c : "-"
        }.reduce(into: "") { $0.append($1) }
        if slug.isEmpty { slug = fallback }
        var candidate = baseDir.appendingPathComponent(slug, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = baseDir.appendingPathComponent("\(slug)-\(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }
}
