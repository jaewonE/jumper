import Foundation

/// The command line AI tools `make` can use. One is chosen at a time.
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case claude
    case codex
    case gemini

    var id: String { rawValue }

    /// What the UI calls it.
    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "ChatGPT"
        case .gemini: return "Gemini"
        }
    }

    /// The program that is run.
    var executableName: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex"
        case .gemini: return "agy"
        }
    }

    /// The product the program belongs to, for install hints.
    var toolName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex CLI"
        case .gemini: return "Antigravity CLI"
        }
    }

    var defaultFamily: String {
        switch self {
        case .claude: return "sonnet"
        case .codex, .gemini: return ""
        }
    }

    /// The command that logs in, for the error message.
    var loginCommand: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex login"
        case .gemini: return "agy login"
        }
    }

    /// Brand colour (`#RRGGBB`) for the suggestion card and generated action.
    var brandColor: String {
        switch self {
        case .claude: return "#D97757"
        case .codex: return "#10A37F"
        case .gemini: return "#4285F4"
        }
    }

    /// Darker button fill (`#RRGGBB`) that keeps >= 4.5:1 contrast with white text.
    var brandButtonColor: String {
        switch self {
        case .claude: return "#B4532F"
        case .codex: return "#0B7A5E"
        case .gemini: return "#2F6BD8"
        }
    }

    /// Where the executable is: the path given in Settings, or the first
    /// one on the augmented PATH.
    func locate(customPath: String) -> String? {
        let trimmed = customPath.trimmingCharacters(in: .whitespaces)
        return ExecutableSearch.find(trimmed.isEmpty ? executableName : trimmed)
    }
}

/// Why a call to a provider did not produce an answer. Each case gets its
/// own message, and the ones a setting can fix offer "Open AI Settings".
enum AIError: Error, Equatable {
    case notConfigured
    case executableNotFound(AIProvider)
    case notLoggedIn(AIProvider, String)
    case usageLimit(AIProvider, String)
    case modelUnavailable(AIProvider, String)
    case timedOut(AIProvider, Int)
    case cancelled
    case invalidResponse(AIProvider, String)
    case syntax(String)
    case failed(AIProvider, String)

    var message: String {
        switch self {
        case .notConfigured:
            return L("No AI provider is set up yet. Choose one in Settings → AI.")
        case .executableNotFound(let p):
            return L("%@ (%@) was not found. Install it, or set its path in Settings → AI.", p.toolName, p.executableName)
        case .notLoggedIn(let p, _):
            return L("%@ is not logged in. Run `%@` in Terminal and log in, then try again.", p.toolName, p.loginCommand)
        case .usageLimit(let p, let detail):
            return L("%@ usage limit reached. Try again later.", p.displayName) + Self.firstLine(detail)
        case .modelUnavailable(let p, let detail):
            return L("The chosen %@ model cannot be used. Pick another one in Settings → AI.", p.displayName) + Self.firstLine(detail)
        case .timedOut(let p, let seconds):
            return L("%@ did not answer within %d seconds.", p.displayName, seconds)
        case .cancelled:
            return L("Cancelled.")
        case .invalidResponse(let p, let detail):
            return L("%@'s answer could not be read.", p.displayName) + "\n" + detail
        case .syntax(let detail):
            return L("The generated script has a syntax error.") + "\n" + detail
        case .failed(let p, let detail):
            return L("%@ failed.", p.toolName) + "\n" + detail
        }
    }

    /// Whether Settings → AI can do something about it.
    var suggestsSettings: Bool {
        switch self {
        case .notConfigured, .executableNotFound, .notLoggedIn, .usageLimit, .modelUnavailable, .timedOut:
            return true
        case .cancelled, .invalidResponse, .syntax, .failed:
            return false
        }
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n").first ?? ""
        return line.isEmpty ? "" : "\n" + String(line.prefix(300))
    }

    /// Sorts a provider's error text into login, limit and model problems.
    /// nil when it is none of them.
    static func classify(_ text: String, provider: AIProvider, httpStatus: Int? = nil) -> AIError? {
        let t = text.lowercased()
        let login = ["not logged in", "/login", "please log in", "please login", "log in again", "login required",
                     "not signed in", "sign in to", "invalid api key", "oauth token", "authentication_error",
                     "authentication failed", "unauthorized", "token has expired", "refresh token", "credentials"]
        if httpStatus == 401 || login.contains(where: t.contains) {
            return .notLoggedIn(provider, text)
        }
        let limit = ["usage limit", "hit your limit", "limit reached", "rate_limit", "rate limit", "quota",
                     "resource_exhausted", "too many requests", "exceeded your"]
        if httpStatus == 429 || limit.contains(where: t.contains) {
            return .usageLimit(provider, text)
        }
        let model = ["model is not supported", "is not supported when using", "not recognized as a known model",
                     "model_not_found", "unknown model", "invalid model", "issue with the selected model",
                     "model does not exist", "does not have access to model", "no such model"]
        if httpStatus == 404 && t.contains("model") || model.contains(where: t.contains) {
            return .modelUnavailable(provider, text)
        }
        return nil
    }
}
