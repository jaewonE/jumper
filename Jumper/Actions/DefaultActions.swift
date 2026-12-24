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
    #!/bin/bash
    # Opens YouTube, or its search results for the text passed in.
    # The text is percent-encoded byte by byte, so spaces, Hangul, "&" and
    # quotes all reach the address as they were typed.
    if [ -z "${1:-}" ]; then
        exec open "https://www.youtube.com/"
    fi
    encoded=$(printf %s "$1" | xxd -p | tr -d '\\n' | sed 's/../%&/g')
    exec open "https://www.youtube.com/results?search_query=$encoded"

    """

    static var youtube: Definition {
        Definition(
            id: "youtube",
            manifest: ActionManifest(
                name: "youtube",
                description: L("Open YouTube, or search it"),
                icon: "play.rectangle",
                color: "#FF0000",
                input: .optional,
                runner: .bash,
                entry: "main.sh",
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
