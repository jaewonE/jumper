import Foundation

/// Actions Jumper puts in `actions/` the first time it runs. Each goes in
/// once: after that it is an ordinary action, and one that was deleted is
/// not put back. An action or folder of the same name is left alone.
enum DefaultActions {
    struct Definition {
        let id: String
        let manifest: ActionManifest
        let script: String
    }

    static let youtubeScript = """
    #!/usr/bin/env python3
    import subprocess
    import sys
    from urllib.parse import quote_plus

    query = sys.argv[1].strip() if len(sys.argv) > 1 else ""

    if query:
        url = "https://www.youtube.com/results?search_query=" + quote_plus(query)
    else:
        url = "https://www.youtube.com/"

    subprocess.run(["open", url], check=True)

    """

    static var youtube: Definition {
        Definition(
            id: "youtube",
            manifest: ActionManifest(
                name: "youtube",
                description: L("Open YouTube, or search it"),
                icon: "play.rectangle.fill",
                color: "#FF0000",
                input: .optional,
                runner: .python,
                entry: "main.py",
                timeout: ActionManifest.defaultTimeout,
                origin: "jumper"
            ),
            script: youtubeScript
        )
    }

    static var all: [Definition] { [youtube] }

    /// Installs what has not been installed before. Returns the updated
    /// list of installed IDs for `config.installedDefaults`; the caller
    /// saves it.
    static func installMissing(into store: ActionStore, installed: [String]) -> [String] {
        var done = installed
        for d in all where !done.contains(d.id) {
            let folder = store.directory.appendingPathComponent(d.id, isDirectory: true)
            let taken = store.isNameTaken(d.manifest.name) || FileManager.default.fileExists(atPath: folder.path)
            if !taken {
                do { try store.add(d.manifest, script: d.script) } catch { continue }
            }
            done.append(d.id)
        }
        return done
    }
}
