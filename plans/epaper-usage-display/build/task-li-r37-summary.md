---
schema: gc.build.implementation-summary.v1
title: "li-r37: Onboarding, pairing, uninstall"
workflow:
  id: li-xtrh
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-r37
step_bead: li-5ecd
worktree: /Users/dan/limits/worktrees/li-r37
base_revision: fc25544
implementation_commit: 1e71e5eecc5f5ede754971017287a9f1adead7c8
created_at: "2026-12-10T19:18:21Z"
trace:
  upstream:
    - path: beads/li-r37
      hash: "bead:li-r37"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:fc25544"
    - path: helper/Sources/LimitsApp/AppEnvironment.swift
      hash: "sha256:47705a90703e5acec176c78b2a538ce526a017c7fac182dc06b1d8a4dde00211"
    - path: helper/Sources/LimitsApp/AppModel.swift
      hash: "sha256:501e593f03beb95f45459aa0e82ba4f8e188e83ee73cae9841c7d02c291c587d"
    - path: helper/Sources/LimitsApp/Bluetooth.swift
      hash: "sha256:b95afcde8ddee14b34b2057b145249689bf795bfbbb14f0d815eacea61c5665e"
    - path: helper/Sources/LimitsApp/LimitsMenuBarApp.swift
      hash: "sha256:454cf86032bb79775c60074c74c2090a1b603185c26b60fd8157f0bed0865cde"
    - path: helper/Sources/LimitsApp/OnboardingModel.swift
      hash: "sha256:bd8ffac6c7ff64df8bc38ec0438bb6568eada4795724cbe17d3d57ca114e641a"
    - path: helper/Sources/LimitsApp/OnboardingView.swift
      hash: "sha256:0c77c3b970be3729e9399957e8a60d377e266f9b1fbe1a152b4953e41083f33d"
    - path: helper/Sources/LimitsApp/OnboardingWindow.swift
      hash: "sha256:ad923eff401db13ece758aa6de13e979f4845dcc2dd65dc8445a564134e55531"
    - path: helper/Sources/LimitsApp/PushController.swift
      hash: "sha256:5d1b49e192d34f1c08515404da152fa388dfac9e3c0c76d778e143a161cb0fef"
    - path: helper/Sources/LimitsApp/SettingsView.swift
      hash: "sha256:84cf1ccf844abf545bdf2ca08272e441ad254c0c2e1940f953b87924680286e2"
    - path: helper/Sources/LimitsApp/UninstallFlow.swift
      hash: "sha256:d15ed700fe1c8bddff76853079eee858b433873988ce80d21964a26d1445b561"
    - path: helper/Sources/LimitsCore/Push/PushCoordinator.swift
      hash: "sha256:3dbb4111cb3dca0b197d6de45383468d55978fd6b344eec4547d007457296156"
    - path: helper/Sources/LimitsCore/Setup/LimitsUninstaller.swift
      hash: "sha256:361d7745d4fc2035de9b3c79610780d970f37654846ddca613f9394573378c3e"
    - path: helper/Sources/LimitsCore/Setup/PairedDevice+Config.swift
      hash: "sha256:4c297cddb280b126498ac563a44732379271c85787b3a0928449e87369b1bd0f"
    - path: helper/Sources/LimitsCore/Setup/ProviderDetection.swift
      hash: "sha256:552acbbd0b448944f18dec6deaa2912b95d62a37bad1333ed05ed2f37455f7ba"
    - path: helper/Sources/LimitsCore/Store/AtomicFile.swift
      hash: "sha256:015c78e668ae7cb39f144553faf8a120c12126d537f722b37c9444ae981074d7"
    - path: helper/Sources/LimitsCore/Store/Settings.swift
      hash: "sha256:8b36fc202dc984eb6bdd43cc08091806843aa1addffb6da7b923bfcd07e84bc9"
    - path: helper/Tests/LimitsCoreTests/SetupTests.swift
      hash: "sha256:6850802e136846303d3e12957bdb9156efdfe29e9f8331ed5d024b59e88d4e7c"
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
    - id: AC-003
      status: deferred
      rationale: "Needs an OpenDisplay on the bench (label needs-hardware). No display was in range of the build Mac; pairing and the first push are unit-covered through the coordinator and uploader paths only."
---

# li-r37: Onboarding, pairing, uninstall

## Summary

Limits now has a first-run onboarding window, Bluetooth pairing with a first push, and "Uninstall Limits…". Together with the earlier app work, a user can set Limits up without a terminal.

- **Onboarding** (`OnboardingModel`, `OnboardingView`, `OnboardingWindowController`) has five steps: providers, Claude status line, Bluetooth, pair a display, done. It opens on launch while `settings.json` has no `onboardingCompleted: true`. Finishing it or closing the window sets that flag. The menu's "Set Up Limits…" (or "Pair a Display…" once paired) reopens it, and so does the new Display section in Settings.
- **Pairing** (`AppModel.pair`) reads the display's config and pushes the current dashboard, drawn at the display's logical size, in one `ODUploader.send`. Only after that push succeeds does it save the `PairedDevice` with a `CachedDisplayConfig` (size, rotation, raw bytes, read time). It then hands the frame to the push coordinator, which records it without sending it again.
- **Real uploads**: `PushController` gets its uploader from `BluetoothHub`, the app's single lazily created `ODBLECentral` with a shared `ODConfigCache`. At launch the cache is seeded from the config cached in `settings.json`.
- **Uninstall** (`UninstallFlow` plus `LimitsUninstaller` in LimitsCore) asks for confirmation, stops collection, restores the status line, unregisters the login item, deletes Application Support and Logs, moves Limits.app to the Trash, reports what it did, and quits.

## Intended Behavior

| Area | Behavior |
| --- | --- |
| Providers step | Claude Code counts as present when `~/.claude` exists or a `claude` executable is on PATH or in `~/.claude/local`, `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`. For Codex, Limits first locates `codex`; when it is missing, nothing is spawned. Otherwise one `account/rateLimits/read` call runs: success means signed in, `rpc_error` or `no_windows` means not signed in, and anything else means "found, check failed". A Check Again button repeats the check. |
| Status line step | Explains the change: only `statusLine` is edited, the user's own line is saved and keeps showing through the tee, and uninstall restores it. `ClaudeSettingsInstaller.install()` runs only from the "Install Status Line" button. "Not Now" changes nothing. Invalid JSON, a concurrent edit, or a missing `limits-statusline` helper each show a plain sentence. The helper is looked for in `Limits.app/Contents/Helpers/`, else beside the running binary (for `swift run`). |
| Bluetooth step | No `CBCentralManager` exists until the user presses "Allow Bluetooth", so the system prompt comes after the explanation. A launch with no paired display never touches Bluetooth. Limits waits up to 60 s for power-on. Denied or restricted shows "Open System Settings" (`x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth`) and Check Again. Off or unsupported shows the `ODBLEError` sentence and Try Again. The step can be skipped. |
| Pairing step | Scans in 3-second rounds while the step is visible. Each row shows the device's name and signal (dBm and strong, good, weak or very weak), its battery, a "claimed: cannot pair" note, and "paired" when it applies. Pair stops scanning and runs the first push. On failure the row shows a sentence (claimed or encrypted devices get their own) and scanning resumes. No Wi-Fi, network or credential fields exist anywhere. |
| After pairing | The coordinator's `adoptPush` records the hash and "Updated" time and marks the first collection as done, so the next collection does not push the same frame again. A later change waits out the 5-minute minimum as usual. Re-pairing clears any security-refusal block. Settings › Display shows the device and its size and rotation, with Forget. |
| Menu push line | "<name>: last push 10:41 AM", with the uploader's plain-language error appended after a failure. |
| Uninstall | A confirmation lists what will happen. Then: collection, the watcher, the timer and push stop, and no settings are written after this. The login item is unregistered only if it is registered. Then the status line is handled: restored, removed, left alone (when someone else changed it), or failed. If it failed, Application Support is kept, because it holds the saved original, and the reason is shown. Logs are deleted. The bundle goes to the Trash only when running from a `.app`. A summary alert follows, then the app quits. |
| QA overrides | `LIMITS_SUPPORT_DIR` (existing) also redirects the logs that uninstall deletes. The new `LIMITS_HOME_DIR` replaces the home folder that holds `.claude/settings.json`, for onboarding, the menu's installed check, and uninstall. |

## Changed Files

- `helper/Sources/LimitsApp/OnboardingModel.swift` (new): the steps, provider detection, consent-gated install, Bluetooth permission, scan loop, and pairing.
- `helper/Sources/LimitsApp/OnboardingView.swift` (new): the SwiftUI steps and the device list.
- `helper/Sources/LimitsApp/OnboardingWindow.swift` (new): the `NSWindow` host, so the app delegate can open it at launch.
- `helper/Sources/LimitsApp/Bluetooth.swift` (new): `BluetoothHub` (a lazy central, the config cache, uploaders, the System Settings link).
- `helper/Sources/LimitsApp/AppEnvironment.swift` (new): `LIMITS_HOME_DIR`, the `limits-statusline` lookup, and the app bundle URL.
- `helper/Sources/LimitsApp/UninstallFlow.swift` (new): "Uninstall Limits…".
- `helper/Sources/LimitsApp/AppModel.swift`: the Bluetooth uploader factory, `needsOnboarding`, `completeOnboarding`, `pair`, `forgetDisplay`, `statusLineChanged`, `displayState`, `prepareForUninstall`, and the home override.
- `helper/Sources/LimitsApp/PushController.swift`: `adoptFirstPush`, and a clearer status line.
- `helper/Sources/LimitsApp/LimitsMenuBarApp.swift`: opens onboarding on first run; adds "Set Up Limits…" (or "Pair a Display…") and "Uninstall Limits…".
- `helper/Sources/LimitsApp/SettingsView.swift`: the Display section.
- `helper/Sources/LimitsCore/Setup/ProviderDetection.swift` (new): `CodexSetupState`, `ClaudeCodeDetector`.
- `helper/Sources/LimitsCore/Setup/LimitsUninstaller.swift` (new): restores the status line, then deletes the folders.
- `helper/Sources/LimitsCore/Setup/PairedDevice+Config.swift` (new): `CachedDisplayConfig(ODConfig, readAt:)`, `parsedConfig`.
- `helper/Sources/LimitsCore/Push/PushCoordinator.swift`: `adoptPush(_:at:)`.
- `helper/Sources/LimitsCore/Store/Settings.swift`: `onboardingCompleted`, which defaults to false when the key is missing, so no schema bump is needed.
- `helper/Sources/LimitsCore/Store/AtomicFile.swift`: `LimitsDirectory.logs`.
- `helper/Tests/LimitsCoreTests/SetupTests.swift` (new): 10 tests in 3 suites.

## Coverage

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
| AC-003 | deferred |

- **REQ-001:** detects Codex (found, signed in) and Claude Code (present). `CodexSetupState.classify`, `ClaudeCodeDetector`, and the providers step.
- **REQ-002:** explains the status-line change and installs it only with consent, through `ClaudeSettingsInstaller`. The status line step.
- **REQ-003:** asks for Bluetooth permission, with a System Settings link when denied. The Bluetooth step and `BluetoothHub.privacySettingsURL`.
- **REQ-004:** scans and lists nearby OpenDisplays with name and signal strength. The pairing step.
- **REQ-005:** pairs, caches the config, and does the first push. `AppModel.pair`, `CachedDisplayConfig(ODConfig, readAt:)`, and `PushCoordinator.adoptPush`.
- **REQ-006:** "Uninstall Limits…" restores the status line, unregisters the login item, deletes Application Support and Logs, and moves the app to the Trash. `UninstallFlow` and `LimitsUninstaller`.
- **REQ-007:** pairing never asks for Wi-Fi details. The flow is Bluetooth only and has no network fields.
- **AC-001:** onboarding completes without a terminal. It opens at launch and every step has a button path to Done.
- **AC-002:** the status line is installed only after explicit consent, and uninstall restores the original. Install runs only from the button. Unit tests show the original coming back byte for byte, and the support folder kept when the restore fails.
- **AC-003:** pairing and a first push on a real display. Deferred: no OpenDisplay was in range, and the item is labelled needs-hardware.

## Verification

First verification command (from the worktree, `helper/`): `swift test --filter Setup`. **Pass**: 10 tests in 3 suites. They cover Codex state mapping; Claude Code detection by `~/.claude`, PATH and fallback paths; the uninstaller restoring the original byte for byte, removing an added line, leaving someone else's line alone, keeping the support folder when `settings.json` is invalid, and doing nothing when nothing is installed; the `onboardingCompleted` default, missing key and round trip; the cached config round-tripping through `settings.json` and parsing back to the same `ODConfig`; and an adopted push not being re-sent after the next collection while a real change still goes out after 5 minutes.

Launch smoke test: `.build/debug/LimitsApp` ran with `LIMITS_SUPPORT_DIR` and `LIMITS_HOME_DIR` pointed at scratch folders, and the scratch `.claude/settings.json` held a custom `statusLine`. The app ran for 8 s with no crash or log output and wrote `settings.json` with `onboardingCompleted: false`, so onboarding is pending. The scratch Claude settings were unchanged, because nothing installs without consent. The window itself was not inspected: an accessibility query hung and was stopped.

Final proof command: `cd helper && swift build && swift test`. **Build passes** with no warnings. **Tests: 225 of 226 pass.** The one failure is `CollectorTests` "providers run concurrently, and one still running is not called again" (`CollectorTests.swift:170`, `overlap.outcomes["claude"] == .collected`). It is **pre-existing**: it fails the same way on the base commit `fc25544`, checked from a clean `git archive` export. This change touches neither the Collector nor its tests.

## Remaining Risks

- **Not run against a display.** The connect, config read, first push and refresh are unverified on hardware (AC-003). Manual check: run Limits.app (or `swift run LimitsApp`), go through onboarding, pair the CrowPanel, and confirm that the image appears and Settings › Display shows the right size and rotation.
- **The onboarding UI was not seen.** The window's layout and step flow were built and launched but not visually checked. A human pass should click through every step, including Bluetooth denied (revoke it in System Settings) and Uninstall from a built Limits.app.
- **Bluetooth permission under `swift run`** is attributed to the terminal, not to Limits. A real check of the prompt needs the bundled app from `build-app.sh` (li-app-build-script), which also supplies `NSBluetoothAlwaysUsageDescription` and `Contents/Helpers/limits-statusline`. Without that helper, the status line step reports it missing instead of installing.
- **Absent display is slow to fail.** As li-f97 noted, each of the uploader's three connection attempts may scan for up to 15 s, so pairing a display that has gone away fails after about 50 s, with the spinner showing. Background pushes are unaffected beyond their own delay.
- **Closing onboarding counts as finished.** This avoids nagging on every launch; "Set Up Limits…" in the menu reopens it. A reviewer may prefer to show it again until a provider is set up.
- **Pre-existing failing Collector test** (above) should get its own bead. It looks like the fast provider's one-entry script running out on the second call during the overlap.
