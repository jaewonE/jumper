import Foundation

/// Where Jumper keeps its files. `JUMPER_CONFIG_DIR` points it at another
/// folder, which tests and development use to leave `~/.config/jumper` alone.
enum Paths {
    static var configDirectory: URL {
        if let custom = ProcessInfo.processInfo.environment["JUMPER_CONFIG_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/jumper", isDirectory: true)
    }
}

/// One AI provider's choices. Written only after a connection check passed
/// (Settings → AI), so `modelID` is the last ID known to work.
struct ProviderSettings: Codable, Equatable {
    /// Empty means "find it on PATH".
    var path: String = ""
    /// A family name without a version: `sonnet`, `sol`, `neon`.
    var family: String = ""
    var effort: String = "medium"
    var modelID: String = ""

    init(path: String = "", family: String = "", effort: String = "medium", modelID: String = "") {
        self.path = path
        self.family = family
        self.effort = effort
        self.modelID = modelID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = (try? c.decodeIfPresent(String.self, forKey: .path)) ?? ""
        family = (try? c.decodeIfPresent(String.self, forKey: .family)) ?? ""
        effort = (try? c.decodeIfPresent(String.self, forKey: .effort)) ?? "medium"
        modelID = (try? c.decodeIfPresent(String.self, forKey: .modelID)) ?? ""
    }
}

/// `config.json`. Missing keys fall back to their defaults, so an older or
/// hand-edited file still loads.
struct JumperConfig: Codable, Equatable {
    static let defaultSearchURL = "https://www.google.com/search?q={query}"

    var hotkey: String = "⌘ ⇧ Space"
    var searchURL: String = JumperConfig.defaultSearchURL
    var autoRunAfterMake: Bool = true
    var showMenuBarIcon: Bool = true
    /// The Python that Settings → AI ran and saw a version from. Empty
    /// until then; actions fall back to `python3` on PATH.
    var pythonPath: String = ""
    /// nil until a provider passed its connection check.
    var aiProvider: AIProvider?
    /// Keyed by `AIProvider.rawValue`.
    var providers: [String: ProviderSettings] = [:]
    /// Built-in actions already put in `actions/` once. One the user
    /// deleted is not put back.
    var installedDefaults: [String] = []
    /// Whether the provider action suggestion card in Settings → AI was dismissed.
    var aiCardDismissed: Bool = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case hotkey, searchURL, autoRunAfterMake, showMenuBarIcon, pythonPath
        case aiProvider, providers, installedDefaults, aiCardDismissed
    }

    /// Keys of the versions before Settings → AI, read once to carry the
    /// Claude choices over.
    private enum LegacyKeys: String, CodingKey {
        case claudeModel, claudeEffort, claudePath
    }

    /// Each key is read on its own: one wrong value (say `"hotkey": 5`)
    /// falls back to its default and the other keys keep their values.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = JumperConfig()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        hotkey = value(.hotkey, d.hotkey)
        searchURL = value(.searchURL, d.searchURL)
        autoRunAfterMake = value(.autoRunAfterMake, d.autoRunAfterMake)
        showMenuBarIcon = value(.showMenuBarIcon, d.showMenuBarIcon)
        pythonPath = value(.pythonPath, d.pythonPath)
        aiProvider = (try? c.decodeIfPresent(AIProvider.self, forKey: .aiProvider)) ?? nil
        providers = value(.providers, d.providers)
        installedDefaults = value(.installedDefaults, d.installedDefaults)
        aiCardDismissed = value(.aiCardDismissed, d.aiCardDismissed)

        if !c.contains(.aiProvider), let legacy = try? decoder.container(keyedBy: LegacyKeys.self) {
            let model = (try? legacy.decodeIfPresent(String.self, forKey: .claudeModel)) ?? nil
            let effort = (try? legacy.decodeIfPresent(String.self, forKey: .claudeEffort)) ?? nil
            let path = (try? legacy.decodeIfPresent(String.self, forKey: .claudePath)) ?? nil
            if model != nil || effort != nil || path != nil {
                let family = ModelCatalog.claudeFamily(fromLegacyModel: model ?? "")
                aiProvider = .claude
                providers[AIProvider.claude.rawValue] = ProviderSettings(
                    path: path ?? "", family: family,
                    effort: (effort?.isEmpty ?? true) ? "medium" : effort!,
                    modelID: family
                )
            }
        }
    }

    func settings(for provider: AIProvider) -> ProviderSettings {
        providers[provider.rawValue] ?? ProviderSettings(family: provider.defaultFamily)
    }

    mutating func setSettings(_ s: ProviderSettings, for provider: AIProvider) {
        providers[provider.rawValue] = s
    }

    static func load(from directory: URL = Paths.configDirectory) -> JumperConfig {
        let url = directory.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(JumperConfig.self, from: data)
        else { return JumperConfig() }
        return config
    }

    /// Whether every key in `data` was read as it is. A file that fails
    /// this is kept aside before Jumper writes its own.
    static func isFullyReadable(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        func isBool(_ v: Any) -> Bool {
            guard let n = v as? NSNumber else { return false }
            return CFGetTypeID(n) == CFBooleanGetTypeID()
        }
        for key in ["hotkey", "searchURL", "pythonPath", "claudeModel", "claudeEffort", "claudePath"] {
            if let v = object[key], !(v is String) { return false }
        }
        for key in ["autoRunAfterMake", "showMenuBarIcon", "aiCardDismissed"] {
            if let v = object[key], !isBool(v) { return false }
        }
        if let v = object["aiProvider"] {
            guard let s = v as? String, AIProvider(rawValue: s) != nil else { return false }
        }
        if let v = object["installedDefaults"], !(v is [String]) { return false }
        if let v = object["providers"] {
            guard let dict = v as? [String: Any] else { return false }
            for case let entry in dict.values {
                guard let fields = entry as? [String: Any] else { return false }
                if fields.values.contains(where: { !($0 is String) }) { return false }
            }
        }
        return true
    }

    func save(to directory: URL = Paths.configDirectory) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("config.json")
        BrokenFile.preserveIfUnreadable(url) { JumperConfig.isFullyReadable($0) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// The search address for `query`, with the query percent-encoded.
    func webSearchURL(for query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        let template = searchURL.contains("{query}") ? searchURL : JumperConfig.defaultSearchURL
        return URL(string: template.replacingOccurrences(of: "{query}", with: encoded))
    }
}

/// Keeps a file Jumper could not read before writing over it.
enum BrokenFile {
    /// If `url` exists and `isReadable` rejects it, renames it to
    /// `<name>.broken-<yyyyMMdd-HHmmss>` and returns the new location.
    @discardableResult
    static func preserveIfUnreadable(_ url: URL, now: Date = Date(), isReadable: (Data) -> Bool) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        if let data = try? Data(contentsOf: url), isReadable(data) { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let base = url.lastPathComponent + ".broken-" + f.string(from: now)
        var target = url.deletingLastPathComponent().appendingPathComponent(base)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = url.deletingLastPathComponent().appendingPathComponent("\(base)-\(n)")
            n += 1
        }
        do {
            try fm.moveItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }
}

/// Finding executables. GUI apps do not inherit the terminal's PATH, so the
/// usual user install folders are added in front of the system ones.
enum ExecutableSearch {
    static var extraDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    }

    static func augmentedPATH(_ base: String? = ProcessInfo.processInfo.environment["PATH"]) -> String {
        var parts = extraDirectories
        for p in (base ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        where !parts.contains(p) {
            parts.append(p)
        }
        for p in ["/usr/bin", "/bin", "/usr/sbin", "/sbin"] where !parts.contains(p) {
            parts.append(p)
        }
        return parts.joined(separator: ":")
    }

    /// `name` if it is a path, otherwise the first executable of that name on
    /// the augmented PATH.
    static func find(_ name: String, path: String = augmentedPATH()) -> String? {
        let fm = FileManager.default
        if name.contains("/") {
            let expanded = (name as NSString).expandingTildeInPath
            return fm.isExecutableFile(atPath: expanded) ? expanded : nil
        }
        for dir in path.split(separator: ":") {
            let candidate = String(dir) + "/" + name
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue,
               fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
