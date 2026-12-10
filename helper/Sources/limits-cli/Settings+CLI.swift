import Foundation
import LimitsCore

extension LimitsSettings {
    /// The settings as the app would use them. A missing or unusable file
    /// gives the defaults; the CLI never writes settings.json.
    static func loadForCLI(files: ClaudeStatusLineFiles) throws -> LimitsSettings {
        do {
            return try SettingsStore(root: files.directory).load().settings
        } catch {
            throw CommandError("cannot read \(SettingsStore(root: files.directory).fileURL.path): \(error)")
        }
    }
}

/// The heading a provider gets on the dashboard and in summaries.
func providerName(_ id: String) -> String {
    switch id {
    case "claude": return "Claude"
    case "codex": return "Codex"
    default: return id.prefix(1).uppercased() + id.dropFirst()
    }
}
