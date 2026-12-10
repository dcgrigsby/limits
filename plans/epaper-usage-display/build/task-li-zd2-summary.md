---
schema: gc.build.implementation-summary.v1
title: "li-zd2: Menu-bar app, collector, settings, login item"
workflow:
  id: li-vh2u
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-zd2
step_bead: li-82sc
worktree: /Users/dan/limits/worktrees/li-zd2
base_revision: bccf696
implementation_commit: 8757843adc008b9f523e830103b1e454f8fb5059
created_at: "2026-12-10T18:57:00Z"
trace:
  upstream:
    - path: beads/li-zd2
      hash: "bead:li-zd2"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:bccf696"
    - path: helper/Sources/LimitsCore/Collect/Collector.swift
      hash: "sha256:698702ad471019332e38e5b3d3b9c3d6c3be44787539e71b2afd4eb44dc0529c"
    - path: helper/Sources/LimitsCore/Collect/UsageProvider.swift
      hash: "sha256:547752ed35ca9b54ed94775b4c8eded7996fc9cc3531a5c3b49fd6ac6f988742"
    - path: helper/Sources/LimitsCore/Collect/ProviderStatus.swift
      hash: "sha256:81cd8f8d02e062f0c8693756afd3132536df5ac217fae96d07664e0b3ac648ee"
    - path: helper/Sources/LimitsCore/Collect/FileChangeWatcher.swift
      hash: "sha256:6232007cb6d2bd2f0c0f12ad83a6bb0059a6800f36bfe0d68e450b671959490b"
    - path: helper/Sources/LimitsCore/Model/ProviderSnapshot.swift
      hash: "sha256:4d415bfcbdb0f10edd930fe1c57543d0fdce4eb6fecc5294af7f91a02685174e"
    - path: helper/Sources/LimitsCore/Store/SnapshotStore.swift
      hash: "sha256:3fd4e7cfaf5e2e4dcd6e064e3a4a858761ed377a896204ca041374dd73f31325"
    - path: helper/Sources/LimitsApp/LimitsMenuBarApp.swift
      hash: "sha256:05a3d524fac43e5052c62a3d3f439f14293fd53f7c1d56554c9a3754ff8e698b"
    - path: helper/Sources/LimitsApp/AppModel.swift
      hash: "sha256:6c5c4957f8b4bc3e3f25e0334d3be00977c0f88f648b0c1163a4b8efadcbd281"
    - path: helper/Sources/LimitsApp/PushController.swift
      hash: "sha256:b5a4bf9d1a811319a1a843072b41283848fc00667a02687cbe4516ed64a7d8c3"
    - path: helper/Sources/LimitsApp/LoginItem.swift
      hash: "sha256:357f7854b259a6f4896162e76cfd498b6d83f21396a1448c7b7217121b56e28c"
    - path: helper/Sources/LimitsApp/SettingsView.swift
      hash: "sha256:2e1c007327e37826e5d0f1f7c6bd56ea1bd5840da66ba315a477fa2c4ba00692"
    - path: helper/Tests/LimitsCoreTests/CollectorTests.swift
      hash: "sha256:971f0fae8f531f383747753766200eb920e5d37bafe9c268c0ab67983fdda094"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-zd2: Menu-bar app, collector, settings, login item

## Summary

`LimitsApp` was a placeholder menu. It is now a menu-bar-only SwiftUI app (`MenuBarExtra` plus a `Settings` scene) that collects live usage, shows each provider's state, and wires the `PushCoordinator`. The logic that tests can reach lives in `LimitsCore/Collect/`; the UI and system integration live in `LimitsApp`.

- **`Collector`** (actor, `LimitsCore/Collect/Collector.swift`). It calls the enabled providers concurrently through a task group and stores each result as soon as it arrives. A success replaces the windows; a failure keeps them and records the error. It obeys `Backoff` for providers that reach a server, and keeps a provider whose call is still running from being called twice.
- **`UsageProvider`** adapters wrap the existing `ClaudeStatusLineProvider` and `CodexAppServerProvider`. `UsageProviders.enabled(in:files:)` returns the enabled providers in settings order and skips IDs that have no collector yet.
- **`ProviderStatus`** turns a snapshot plus the latest outcome into the menu's text, using the plain-language states from the plan's "Error handling" section.
- **`FileChangeWatcher`** is a `DispatchSource` watch on the Limits folder. It fires only when the status-line cache's inode, size or modification time changes, so it catches the tee's atomic rename.
- **`ProviderSnapshot.backoff`** (optional) and **`SnapshotStore.recordBackoff`** persist request timing, so the 5-minute spacing and a 429 wait both survive a restart, as `BackoffState`'s documentation intends.
- **App** (`LimitsApp/`):
  - `AppModel` (`@Observable`, main actor) runs the 5-minute loop, the `NSWorkspace` sleep and wake observers, and the cache watch, and owns the settings.
  - `StatusMenu` shows the provider lines, the display line, "Last checked", the next server check, any storage problem, "Refresh Now", "Settings…" and "Quit".
  - `SettingsView` enables, disables and reorders providers, sets the two opt-ins and toggles Open at Login.
  - `LoginItem` wraps `SMAppService.mainApp`.
  - `PushController` follows `settings.pairedDevice`, renders a `PushFrame` at the device's logical size after each collection, offers it, and calls `evaluate()` again at a skip's `retryAt`.

## Intended Behavior

- **Menu-bar only:**
  - The app uses the `.accessory` activation policy, so it has no Dock icon even under `swift run`. Limits.app's `LSUIElement` is left to `build-app.sh` (li-c9d).
  - Quitting is in the menu.
- **When collection runs:**
  - At launch and every 5 minutes.
  - On `NSWorkspace.didWakeNotification`, after `PushCoordinator.systemDidWake()`.
  - When `claude-statusline.json` changes. This re-reads Claude only.
  - On "Refresh Now".
  - When a provider is enabled. This collects just that provider.
- **Backoff:**
  - Codex obeys `Backoff`: at least 5 minutes minus 15 s between calls, and after a 429, 5 minutes doubling up to 60 minutes, never less than `Retry-After`.
  - "Refresh Now" respects the same limit. The menu then shows "Next server check at …".
  - The Claude status-line cache is a local file read that spends no quota, so it is read on every trigger.
- **Menu states:**
  - Codex: "Codex CLI not found", "Codex not signed in" (`rpc_error` or `no_windows`), "Codex did not answer in time" and "Codex could not start".
  - Claude: "Claude status line not installed" (when `~/.claude/settings.json` does not point at `limits-statusline`) and "No Claude data yet: use Claude Code once".
  - Any provider: "Rate-limited: retrying at 11:05" (also after a restart, from the stored backoff), "Not collected yet", "Last Claude Code reply at …" or "Data from …" when stale, and "Error: <code>" for anything else.
  - Fresh data reads as `Codex  5h 80% 2h  7d 15% 3d`.
- **Display line:**
  - "No display paired" until app-pairing-onboarding (li-r37) writes `pairedDevice`.
  - With a device but no uploader (no BLE transport in this build), "<name>: not reachable in this build".
  - Otherwise "Last push 10:41 AM" or "Not pushed yet", plus the last failure.
- **Settings:**
  - Changes are saved through `SettingsStore.update`.
  - A missing, migrated or reset file is saved at launch. A file from a newer build is not overwritten at launch.
  - The opt-ins default to off and only persist the choice. Their collectors are li-oo2 and li-co4.
- **Login item:**
  - The toggle reads `SMAppService.mainApp.status` every time Settings opens. The registration is kept by the system, so it persists across restarts.
  - `requiresApproval` and `notFound` show a note with a "Login Items…" button.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

| ID | Requirement (from li-zd2) | Where |
| --- | --- | --- |
| REQ-001 | SwiftUI `MenuBarExtra`, menu-bar only | `LimitsMenuBarApp.swift` |
| REQ-002 | Collector every 5 min, on wake, on cache change | `Collector.swift`, `AppModel.start()`, `FileChangeWatcher.swift` |
| REQ-003 | Enabled providers called concurrently, with backoff | `Collector.collect`, `CollectorTests` |
| REQ-004 | Plain-language state per provider, last push time, "Refresh now" | `ProviderStatus.swift`, `StatusMenu`, `PushController.statusText` |
| REQ-005 | Settings: enable, disable, reorder; opt-ins off by default | `SettingsView.swift`, `AppModel.setEnabled/move/setClaude*` |
| REQ-006 | Login item via `SMAppService` | `LoginItem.swift` |
| REQ-007 | `PushCoordinator` wired, no paired device yet | `PushController.swift` |
| AC-001 | Menu-bar-only app showing live provider states | smoke run: `ApplicationType=UIElement`, live Codex collection |
| AC-002 | Login item toggles and persists across restarts | `SMAppService` keeps the registration; not exercised from a bundle yet |
| AC-003 | Collector respects backoff, re-collects on wake | `CollectorTests` (interval, 429 doubling, restart); wake observer in `AppModel` |

## Changed Files

- `helper/Sources/LimitsCore/Collect/Collector.swift` (new): the `Collector` actor, `CollectionTrigger`, `ProviderCollectionOutcome` and `CollectionReport`.
- `helper/Sources/LimitsCore/Collect/UsageProvider.swift` (new): the `UsageProvider` protocol, the Claude and Codex adapters, and `UsageProviders`.
- `helper/Sources/LimitsCore/Collect/ProviderStatus.swift` (new): the menu text and `ClaudeStatusLineInstallation`.
- `helper/Sources/LimitsCore/Collect/FileChangeWatcher.swift` (new): the cache watch.
- `helper/Sources/LimitsCore/Model/ProviderSnapshot.swift`: an optional `backoff` field. Older `snapshots.json` files still decode.
- `helper/Sources/LimitsCore/Store/SnapshotStore.swift`: `recordBackoff(provider:_:)`.
- `helper/Sources/LimitsApp/LimitsMenuBarApp.swift`: the app, `AppDelegate` and `StatusMenu`, replacing the placeholder.
- `helper/Sources/LimitsApp/AppModel.swift` (new), `PushController.swift` (new), `LoginItem.swift` (new) and `SettingsView.swift` (new).
- `helper/Tests/LimitsCoreTests/CollectorTests.swift` (new): 12 tests in 3 suites.

## Verification

- **First verification command:** `cd helper && swift test --filter "Collector|ProviderStatus|FileChangeWatcher"`.
  - First run: **fail**, 1 issue. In the "providers run concurrently" test, Claude stayed in flight until the slow Codex call finished, so a status-line change during a 20 s Codex call would have been dropped.
  - The fix records each result as it arrives. The rerun **passed**: 12 tests in 3 suites.
- **Final proof command:** `cd helper && swift build && swift test`. **Pass**: the build completes with no warnings, and the test run passes with 216 tests in 38 suites.
- **Manual smoke run.** I ran `LIMITS_SUPPORT_DIR=<scratch> .build/debug/LimitsApp`, so nothing touched the real Application Support folder.
  - `settings.json` was written with the defaults, opt-ins false and mode 0600.
  - `snapshots.json` held a live Codex collection (plan `promax`, one window, `backoff.lastAttemptAt` set) and Claude `no_statusline_yet`.
  - Atomically replacing `claude-statusline.json` was followed within 2 s by a Claude window at 83% left (17% used).
  - `lsappinfo` reported `ApplicationType=UIElement`.
- **Not verified by hand:**
  - What the menu and Settings window look like when clicked. The worker is headless; a System Events probe hung on permissions.
  - The `SMAppService` toggle, which needs a bundled Limits.app (li-c9d) and otherwise reports `notFound`.

## Remaining Risks

- **"Codex not signed in" is inferred.** `CodexAppServerProvider` has no not-signed-in code, so `rpc_error` and `no_windows` map to "Codex not signed in". A different RPC failure gets the same text. A dedicated code from the provider would make this exact.
- **Backoff scope.** I decided that the local status-line read is exempt from `Backoff`, so the cache watch is useful. The plan says "every provider call obeys `Backoff`"; I read that as calls that reach a server. Review should confirm.
- **"Refresh Now" also respects the 5-minute minimum for Codex**, per the requirement that provider calls are at least 5 minutes apart. Users may expect an immediate fetch; the menu explains the wait instead.
- **Opt-in toggles persist but do nothing yet.** Settings says so. li-oo2 and li-co4 add the collectors, and they should add consent prompts.
- **Per-window hiding (`hiddenWindowIDs`) has no UI yet.** The requirement for showing and hiding windows is outside this bead's description.
- **Push is idle without a device.** `PushController` takes an uploader factory that returns `nil` until li-r37 and the BLE transport supply `ODUploader` over `ODBLETransport`. The render, offer and `retryAt` re-evaluation path has not run against a real coordinator in the app.
- **The menu bar icon does not reflect the worst colour state.** A later polish item could tint or vary it.
