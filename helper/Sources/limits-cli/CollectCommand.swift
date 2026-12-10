import Foundation
import LimitsCore

/// `collect --once`: one pass over the enabled providers, as the app's
/// collector does on each tick. A success replaces the provider's windows; a
/// failure keeps the last windows and records the error code.
struct CollectCommand {
    var codexOverride: String?

    init(arguments: [String]) throws {
        let options = try ParsedOptions(arguments, valued: ["--codex"], flags: ["--once"])
        guard options.flags.contains("--once") else {
            throw UsageError("collect needs --once (continuous collection is the app's job)")
        }
        codexOverride = options["--codex"]
    }

    func run(files: ClaudeStatusLineFiles) async throws {
        let settings = try LimitsSettings.loadForCLI(files: files)
        let store = SnapshotStore(root: files.directory)
        let enabled = settings.enabledProviderIDs
        if enabled.isEmpty {
            print("No providers are enabled in \(SettingsStore(root: files.directory).fileURL.path).")
            return
        }
        for id in enabled {
            let outcome = await collect(id, files: files)
            let now = Date()
            let snapshot: ProviderSnapshot?
            let status: String
            do {
                switch outcome {
                case .success(let fetched):
                    snapshot = try store.recordSuccess(
                        provider: id,
                        usage: NormalizedUsage(windows: fetched.windows, plan: fetched.plan),
                        fetchedAt: fetched.fetchedAt ?? now,
                        source: fetched.source
                    )
                    status = "ok"
                case .failure(let code, let detail):
                    snapshot = try store.recordFailure(provider: id, error: code, at: now)
                    status = "error \(code)" + (detail.map { " (\($0))" } ?? "")
                case .unsupported:
                    snapshot = try store.snapshot(for: id)
                    status = "skipped: no collector for this provider"
                }
            } catch {
                throw CommandError("cannot write \(store.fileURL.path): \(error)")
            }
            let summary = ProviderSummary(name: providerName(id), snapshot: snapshot, now: now)
            print("\(summary.text)  [\(status)]")
        }
    }

    private enum Outcome {
        case success(ProviderSnapshot)
        case failure(code: String, detail: String?)
        case unsupported
    }

    private func collect(_ id: String, files: ClaudeStatusLineFiles) async -> Outcome {
        switch id {
        case "claude":
            switch ClaudeStatusLineProvider(cacheURL: files.cache).fetch() {
            case .success(let snapshot): return .success(snapshot)
            case .failure(let error): return .failure(code: error.code, detail: nil)
            }
        case "codex":
            do {
                let provider = CodexAppServerProvider(executableOverride: codexOverride)
                return .success(try await provider.snapshot())
            } catch {
                return .failure(code: error.code.rawValue, detail: error.detail)
            }
        default:
            return .unsupported
        }
    }
}
