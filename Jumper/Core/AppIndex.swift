import CoreServices
import Foundation

/// An installed app as the search sees it.
struct AppEntry: Equatable, Hashable {
    let path: String
    let bundleID: String?
    /// The English name (or the only name the app has).
    let englishName: String
    /// The Korean name, when the app has one.
    let koreanName: String?
    /// The bundle's file name without `.app`, kept when it says something
    /// the names do not ("Visual Studio Code" for an app named "Code").
    var fileName: String? = nil

    /// The name in Jumper's language (Settings → General).
    var displayName: String {
        AppLanguage.current == .korean ? (koreanName ?? englishName) : englishName
    }

    /// Every name the app can be found by, without repeats.
    var searchNames: [String] {
        var names: [String] = []
        for candidate in [englishName, koreanName, fileName].compactMap({ $0 })
        where !names.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
            names.append(candidate)
        }
        return names
    }

    var usageKey: String { UsageStore.appKey(bundleID: bundleID, path: path) }

    /// Apps sorted by their display name in the current language.
    static func sortedForGrid(_ apps: [AppEntry]) -> [AppEntry] {
        apps.sorted { a, b in
            let order = a.displayName.localizedStandardCompare(b.displayName)
            return order != .orderedSame ? order == .orderedAscending : a.path < b.path
        }
    }
}

/// Finding apps and reading their names (DESIGN 5.4).
enum AppDiscovery {
    /// Where apps are looked for. Subfolders are searched too (Utilities,
    /// vendor folders), but never the inside of a bundle.
    static var searchRoots: [String] {
        ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
         NSHomeDirectory() + "/Applications"]
    }

    /// Finder sits apart from the other apps.
    static let extraApps = ["/System/Library/CoreServices/Finder.app"]

    static let folderDepth = 3

    /// Every `.app` under the roots.
    static func bundlePaths(roots: [String] = searchRoots) -> [String] {
        var found = extraApps.filter { FileManager.default.fileExists(atPath: $0) }
        func walk(_ dir: String, depth: Int) {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
            for name in names where !name.hasPrefix(".") {
                let path = dir + "/" + name
                if name.hasSuffix(".app") {
                    found.append(path)
                } else if depth > 0, !isPackage(name), isDirectory(path) {
                    walk(path, depth: depth - 1)
                }
            }
        }
        for root in roots { walk(root, depth: folderDepth) }
        return found
    }

    private static func isPackage(_ name: String) -> Bool {
        [".bundle", ".framework", ".plugin", ".appex", ".xpc", ".kext"].contains { name.hasSuffix($0) }
    }

    private static func isDirectory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    // MARK: Names

    /// A name worth showing, or nil. Some bundles put a path in their name
    /// ("wdc/tools/Uninstall WD Discovery.app"); those fall back to the
    /// file name.
    static func plausibleName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikePath = name.contains("/") || name.lowercased().hasSuffix(".app")
        return name.isEmpty || looksLikePath ? nil : name
    }

    /// The localized Info.plist strings for the first language found:
    /// from `InfoPlist.loctable`, which newer apps ship, or from
    /// `<language>.lproj/InfoPlist.strings`.
    static func localizedStrings(in bundle: String, languages: [String]) -> [String: String]? {
        let resources = URL(fileURLWithPath: bundle).appendingPathComponent("Contents/Resources")
        if let table = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")) as? [String: Any],
           let hit = languages.lazy.compactMap({ table[$0] as? [String: String] }).first {
            return hit
        }
        for language in languages {
            let file = resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")
            if let strings = NSDictionary(contentsOf: file) as? [String: String] { return strings }
        }
        return nil
    }

    private static func bundleName(_ values: [String: Any]?) -> String? {
        guard let values else { return nil }
        return ["CFBundleDisplayName", "CFBundleName"].lazy
            .compactMap { values[$0] as? String }
            .compactMap(plausibleName)
            .first
    }

    /// What Spotlight calls the app, in the system language.
    static func spotlightName(_ path: String) -> String? {
        guard let item = MDItemCreate(nil, path as CFString),
              var name = MDItemCopyAttribute(item, kMDItemDisplayName) as? String else { return nil }
        if name.hasSuffix(".app") { name.removeLast(4) }
        return name
    }

    // MARK: Reading one app

    /// The entry for the bundle at `path`, or nil for background-only and
    /// unreadable bundles.
    static func query(_ path: String, useSpotlight: Bool = true) -> AppEntry? {
        guard let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any] else { return nil }
        if let background = info["LSBackgroundOnly"], isTrue(background) { return nil }

        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping
        // The English strings first: some apps ship a lowercase bundle
        // name and the proper one only there ("Logi Options+").
        let english = bundleName(localizedStrings(in: path, languages: ["en", "Base", "English"]))
            ?? bundleName(info)
            ?? file
        let korean = koreanName(path: path, fileName: file, useSpotlight: useSpotlight)
        return AppEntry(
            path: path,
            bundleID: info["CFBundleIdentifier"] as? String,
            englishName: english.precomposedStringWithCanonicalMapping,
            koreanName: korean,
            fileName: file
        )
    }

    /// The app's own Korean strings, else Spotlight's name, else a Korean
    /// file name. Only names that contain Hangul count.
    private static func koreanName(path: String, fileName: String, useSpotlight: Bool) -> String? {
        var candidates: [String?] = [bundleName(localizedStrings(in: path, languages: ["ko", "ko-KR", "Korean"]))]
        if useSpotlight { candidates.append(spotlightName(path).flatMap(plausibleName)) }
        candidates.append(fileName)
        return candidates.lazy.compactMap { $0 }
            .first(where: Hangul.containsHangul)?
            .precomposedStringWithCanonicalMapping
    }

    private static func isTrue(_ value: Any) -> Bool {
        switch value {
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["1", "yes", "true"].contains(s.lowercased())
        default: return false
        }
    }

    // MARK: All apps

    /// One entry per bundle ID; a copy in /Applications wins over others
    /// (old versions, build folders).
    static func installedApps() -> [AppEntry] {
        let ranked = Set(bundlePaths()).sorted { a, b in
            let (x, y) = (a.hasPrefix("/Applications/"), b.hasPrefix("/Applications/"))
            return x != y ? x : a < b
        }
        var ids = Set<String>()
        var apps: [AppEntry] = []
        for path in ranked {
            guard let app = query(path) else { continue }
            if let id = app.bundleID, !ids.insert(id).inserted { continue }
            apps.append(app)
        }
        return apps
    }

    // MARK: Usage

    /// The days macOS recorded the app being opened (`kMDItemUsedDates`),
    /// which counts launches from the Dock and Finder too.
    static func systemUsage(of path: String) -> UsageStats {
        guard let item = MDItemCreate(nil, path as CFString) else { return UsageStats() }
        let dates = MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date] ?? []
        var stats = UsageStats.from(dates: dates)
        if let lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date {
            stats.last = [stats.last, lastUsed].compactMap { $0 }.max()
        }
        return stats
    }
}

/// The app list and its usage, rebuilt in the background. Searches keep
/// using the previous list until the new one is ready.
final class AppIndex {
    struct Snapshot {
        var apps: [AppEntry] = []
        var systemUsage: [String: UsageStats] = [:]
    }

    private let guardLock = NSLock()
    private var latest = Snapshot()
    private var busy = false
    private let worker = DispatchQueue(label: "jumper.apps", qos: .utility)

    var current: Snapshot {
        guardLock.withLock { latest }
    }

    /// Rebuilds the list unless a rebuild is already running. `completion`
    /// runs on the main queue.
    func refresh(completion: (() -> Void)? = nil) {
        let start = guardLock.withLock { () -> Bool in
            if busy { return false }
            busy = true
            return true
        }
        guard start else { return }
        worker.async { [weak self] in
            let apps = AppDiscovery.installedApps()
            let usage = Dictionary(uniqueKeysWithValues: apps.map { ($0.path, AppDiscovery.systemUsage(of: $0.path)) })
            self?.guardLock.withLock {
                self?.latest = Snapshot(apps: apps, systemUsage: usage)
                self?.busy = false
            }
            if let completion { DispatchQueue.main.async(execute: completion) }
        }
    }
}
