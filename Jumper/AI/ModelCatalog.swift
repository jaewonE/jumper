import Foundation

/// A model line shown without its version ("Sol", "Sonnet"), resolved to
/// the newest model ID of that line when it is used.
struct ModelFamily: Equatable, Identifiable {
    /// Lowercase, as it appears in model IDs: `sol`, `neon`, `sonnet`.
    let key: String
    let title: String
    /// Reasoning levels this family accepts, lowest first.
    let efforts: [String]
    /// The ID to call for each effort. Gemini spells the effort into the
    /// ID; the others have one ID for every effort.
    let ids: [String: String]
    /// The version the IDs belong to, for display in logs and tests.
    let version: ModelVersion

    var id: String { key }

    func modelID(effort: String) -> String? {
        ids[effort] ?? ids[""]
    }

    /// `medium` when offered, else the middle of the list.
    var defaultEffort: String {
        if efforts.contains("medium") { return "medium" }
        return efforts.isEmpty ? "" : efforts[efforts.count / 2]
    }
}

/// A dotted version compared number by number: 6.10 is newer than 6.9.
/// A name without a version sorts below every versioned one.
struct ModelVersion: Comparable, CustomStringConvertible {
    let parts: [Int]

    init(_ text: String?) {
        parts = (text ?? "").split(separator: ".").compactMap { Int($0) }
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (a: ModelVersion, b: ModelVersion) -> Bool {
        if a.parts.isEmpty != b.parts.isEmpty { return a.parts.isEmpty }
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0
            let y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    static func == (a: ModelVersion, b: ModelVersion) -> Bool { !(a < b) && !(b < a) }
}

/// Reading each provider's model list, and picking the newest ID of a family.
enum ModelCatalog {
    /// Effort names in the order they are shown. Unknown names follow.
    static let effortOrder = ["none", "minimal", "low", "medium", "high", "xhigh", "max"]

    static func sortEfforts(_ efforts: some Sequence<String>) -> [String] {
        let unique = Array(Set(efforts))
        return unique.sorted { a, b in
            let i = effortOrder.firstIndex(of: a) ?? Int.max
            let j = effortOrder.firstIndex(of: b) ?? Int.max
            return i != j ? i < j : a < b
        }
    }

    // MARK: - Claude

    /// Claude Code takes these aliases and maps each to its newest model,
    /// so no list is read.
    static let claudeFamilies: [ModelFamily] = ["fable", "opus", "sonnet", "haiku"].map { key in
        ModelFamily(key: key, title: key.capitalized,
                    efforts: ["low", "medium", "high", "xhigh", "max"],
                    ids: ["": key], version: ModelVersion(nil))
    }

    /// The family an older `claudeModel` setting meant: an alias as it is,
    /// a full ID (`claude-opus-5-6`) by the family inside it.
    static func claudeFamily(fromLegacyModel model: String) -> String {
        let m = model.lowercased().trimmingCharacters(in: .whitespaces)
        for f in claudeFamilies where m == f.key || m.contains(f.key) { return f.key }
        return "sonnet"
    }

    // MARK: - ChatGPT (codex)

    /// `codex debug models` prints `{"models": [...]}`. Listed models named
    /// `gpt-<version>-<family>` count; for each family the newest version
    /// wins, with the reasoning levels it supports.
    static func parseCodex(_ data: Data) throws -> [ModelFamily] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else {
            throw ListError.unreadable(String(decoding: data.prefix(200), as: UTF8.self))
        }
        var order: [String] = []
        var best: [String: (ModelVersion, String, [String])] = [:]
        for m in models {
            guard (m["visibility"] as? String) == "list",
                  let slug = m["slug"] as? String,
                  let (version, family) = splitCodexSlug(slug) else { continue }
            let levels = (m["supported_reasoning_levels"] as? [[String: Any]] ?? [])
                .compactMap { $0["effort"] as? String }
            if best[family] == nil { order.append(family) }
            if let current = best[family], current.0 >= version { continue }
            best[family] = (version, slug, levels)
        }
        return order.compactMap { family in
            guard let (version, slug, levels) = best[family] else { return nil }
            let efforts = levels.isEmpty ? ["medium"] : levels
            return ModelFamily(key: family, title: family.capitalized, efforts: efforts,
                               ids: ["": slug], version: version)
        }
    }

    /// `gpt-6.2-sol` → (6.2, sol). Names of another shape are not families.
    static func splitCodexSlug(_ slug: String) -> (ModelVersion, String)? {
        let parts = slug.lowercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "gpt", isVersion(parts[1]), isWord(parts[2]) else { return nil }
        return (ModelVersion(parts[1]), parts[2])
    }

    // MARK: - Gemini (agy)

    /// `agy models` prints `<id>\t<name>` lines. IDs are
    /// `gemini-[<version>-]<family>[-<effort>]`; Orchestrator, Claude and
    /// other entries are left out.
    static func parseGemini(_ text: String) -> [ModelFamily] {
        var order: [String] = []
        // family → effort → (version, id)
        var table: [String: [String: (ModelVersion, String)]] = [:]
        for line in text.components(separatedBy: .newlines) {
            guard let id = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).first.map(String.init),
                  let (version, family, effort) = splitGeminiID(id) else { continue }
            if table[family] == nil { order.append(family); table[family] = [:] }
            if let current = table[family]?[effort], current.0 >= version { continue }
            table[family]?[effort] = (version, id)
        }
        return order.compactMap { family in
            guard let byEffort = table[family], !byEffort.isEmpty else { return nil }
            let newest = byEffort.values.map(\.0).max() ?? ModelVersion(nil)
            var ids: [String: String] = [:]
            for (effort, entry) in byEffort { ids[effort] = entry.1 }
            let efforts = sortEfforts(byEffort.keys.filter { !$0.isEmpty })
            return ModelFamily(key: family, title: family.capitalized,
                               efforts: efforts,
                               ids: ids, version: newest)
        }
    }

    static let geminiEfforts: Set<String> = ["low", "medium", "high", "xhigh", "max", "minimal", "none"]

    /// `gemini-4-neon-high` → (4, neon, high); `gemini-helium-low` →
    /// (none, helium, low). An ID without an effort gets "".
    static func splitGeminiID(_ id: String) -> (ModelVersion, String, String)? {
        var parts = id.lowercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, parts.removeFirst() == "gemini" else { return nil }
        var version: String?
        if let first = parts.first, isVersion(first) { version = first; parts.removeFirst() }
        var effort = ""
        if parts.count == 2, geminiEfforts.contains(parts[1]) { effort = parts.removeLast() }
        // One word must be left: `gemini-pro-orchestrator` has two.
        guard parts.count == 1, isWord(parts[0]), !geminiEfforts.contains(parts[0]),
              parts[0] != "orchestrator" else { return nil }
        return (ModelVersion(version), parts[0], effort)
    }

    private static func isVersion(_ s: String) -> Bool {
        !s.isEmpty && s.first!.isNumber && s.allSatisfy { $0.isNumber || $0 == "." }
    }

    private static func isWord(_ s: String) -> Bool {
        !s.isEmpty && s.first!.isLetter && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    // MARK: - Reading the lists

    enum ListError: Error, Equatable {
        case unreadable(String)
        case failed(String)

        var message: String {
            switch self {
            case .unreadable(let d): return L("The model list could not be read.") + (d.isEmpty ? "" : "\n" + d)
            case .failed(let d): return L("The model list could not be read.") + (d.isEmpty ? "" : "\n" + d)
            }
        }
    }

    /// Runs the provider's list command. Only called when the user is
    /// choosing in Settings → AI, or by `make` to find the newest ID.
    static func load(_ provider: AIProvider, executable: String, timeout: TimeInterval = 20) async throws -> [ModelFamily] {
        switch provider {
        case .claude:
            return claudeFamilies
        case .codex, .gemini:
            let args = provider == .codex ? ["debug", "models"] : ["models"]
            let scratch = try ScratchFolder()
            defer { scratch.remove() }
            let result = await ProcessRunner().run(ProcessRunner.Request(
                executable: executable, arguments: args,
                workingDirectory: scratch.url.path, timeout: timeout, outputLimit: 8 << 20))
            guard result.succeeded else {
                let text = (result.stderr + "\n" + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
                throw ListError.failed(String(text.prefix(300)))
            }
            let families = provider == .codex
                ? try parseCodex(Data(result.stdout.utf8))
                : parseGemini(result.stdout)
            if families.isEmpty { throw ListError.unreadable(String(result.stdout.prefix(200))) }
            return families
        }
    }

    /// The ID to call for `family` at `effort`. With a list, the newest ID
    /// in it; without one (it could not be read), the last ID that worked.
    /// A family missing from a list that was read is an error: another
    /// model is never put in its place.
    static func resolve(provider: AIProvider, settings: ProviderSettings,
                        families: [ModelFamily]?) -> Result<String, AIError> {
        guard let families else {
            if settings.modelID.isEmpty {
                return .failure(.modelUnavailable(provider, L("The model list could not be read.")))
            }
            return .success(settings.modelID)
        }
        guard let family = families.first(where: { $0.key == settings.family }) else {
            return .failure(.modelUnavailable(provider, L("“%@” is no longer in the model list.", settings.family)))
        }
        guard let id = family.modelID(effort: settings.effort) else {
            return .failure(.modelUnavailable(provider, L("“%@” does not offer the reasoning level “%@”.", family.title, settings.effort)))
        }
        return .success(id)
    }
}

/// An empty folder in the temporary directory that a CLI runs in, removed
/// afterwards.
struct ScratchFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jumper-ai-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
