import Foundation

/// The rules of Settings → AI, apart from its view.
enum AISetup {
    /// A provider with its family, effort and path, as picked on screen.
    struct Choice: Equatable {
        var provider: AIProvider
        var settings: ProviderSettings
    }

    /// Runs the connection check for `choice` and, only if it passes,
    /// reads the latest config and saves the choice on top of it. On
    /// failure `config.json` is left as it was.
    static func connect(_ choice: Choice, into latest: () async -> JumperConfig,
                        directory: URL = Paths.configDirectory,
                        check: () async throws -> Void) async -> Result<JumperConfig, AIError> {
        do {
            try await check()
        } catch let e as AIError {
            return .failure(e)
        } catch {
            return .failure(.failed(choice.provider, error.localizedDescription))
        }
        var updated = await latest()
        if updated.aiProvider != choice.provider {
            updated.aiCardDismissed = false
        }
        updated.aiProvider = choice.provider
        updated.setSettings(choice.settings, for: choice.provider)
        updated.save(to: directory)
        return .success(updated)
    }

    /// Whether the provider step is open: a Python path ran and reported
    /// its version, and it is still the path in the field.
    static func pythonGateOpen(checkedPath: String?, currentPath: String) -> Bool {
        guard let checkedPath, !checkedPath.isEmpty else { return false }
        return normalize(checkedPath) == normalize(currentPath)
    }

    private static func normalize(_ p: String) -> String {
        (p.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
    }
}
