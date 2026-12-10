---
schema: gc.build.implementation-summary.v1
title: "li-qx6: Install and uninstall the Claude statusLine"
workflow:
  id: li-ia3f
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-qx6
step_bead: li-imxy
worktree: /Users/dan/limits/worktrees/li-qx6
base_revision: 3ae423e
implementation_commit: 17a90a5e2569ea5fc4d562e159b57c2c62723e9b
created_at: "2026-12-10T18:05:00Z"
trace:
  upstream:
    - path: beads/li-qx6
      hash: "bead:li-qx6"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:3ae423e"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:3ae423e"
    - path: helper/Sources/LimitsCore/Providers/ClaudeSettingsInstaller.swift
      hash: "sha256:9bafc6e776f641ac14c81b95d4cae9588fe6f5c4126a5191097bb425114f4b40"
    - path: helper/Sources/LimitsCore/Store/AtomicFile.swift
      hash: "sha256:28b09d6d222b82139720f285a83ee6062f5c52f92ff137056461a30401230c94"
    - path: helper/Tests/LimitsCoreTests/ClaudeSettingsInstallerTests.swift
      hash: "sha256:212eaffc530d353b58233992a9f4f7fc0508203eb6b6a6077fb59a73f9836f86"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-qx6: Install and uninstall the Claude statusLine

## Summary

Added `ClaudeSettingsInstaller` in LimitsCore. It installs the `limits-statusline` tee as Claude Code's user-scope `statusLine` in `~/.claude/settings.json` and uninstalls it, following the plan's section "Claude Code status line". The file is edited as text: a small scanner finds the byte ranges of the top-level members, and only the `statusLine` member's bytes are replaced, inserted or removed. Install and uninstall are exact inverses, so with no edits in between the file comes back byte for byte. `AtomicFile.write` gained an optional `mode` parameter (default 0600, unchanged for existing callers) so settings.json keeps its own mode. Implementation commit: `17a90a5` in `/Users/dan/limits/worktrees/li-qx6`.

## Intended Behavior

- **REQ-001 Install.** Read `~/.claude/settings.json`, or treat a missing or blank file as `{\n}\n`. Save any existing `statusLine` value, exactly as its bytes appear in the file, to `claude-statusline-original.json` (`ClaudeStatusLineFiles.original`, mode 0600, atomic). Then set `statusLine` to `{"type": "command", "command": "<path to limits-statusline>"}` and write the file back atomically, keeping every other key and all other bytes. The path is shell-quoted only when it has characters outside a safe set, because Claude Code runs it with `/bin/sh -c`. If there was no `statusLine`, a leftover saved copy is deleted so the tee never runs a stale command. If writing settings fails after saving the copy, the copy is removed.
- **REQ-002 Reinstall.** When `statusLine` already runs a `limits-statusline` executable, the saved original is kept (it is never overwritten with Limits' own value). The same command returns `.alreadyInstalled` and changes nothing; a different path returns `.updated` and changes only the value.
- **REQ-003 Uninstall.** Only while `statusLine` still runs `limits-statusline` (`type` absent or `command`, and the first word of `command` is a `limits-statusline` executable, using the tee's own `refersToSelf`): splice the saved bytes back in (`.restored`) or remove the member and the separator install added (`.removed`), then delete the saved copy. Otherwise return `.modifiedBySomeoneElse` and change neither file. With no settings file, or no `statusLine` and no saved copy, return `.notInstalled`.
- **REQ-004 Injection and scope.** The home folder, the support folder (`ClaudeStatusLineFiles`) and the executable path are injected, so tests use temporary folders. Only user-scope settings are touched.
- **REQ-005 Safety.** Settings that are not a JSON object, or a saved copy that is not JSON, are refused with `Failure.invalidSettings` / `Failure.invalidSavedOriginal` and nothing is written. Every result is re-parsed before it is written. The file is re-read just before the rename, and `Failure.settingsChangedDuringUpdate` is thrown if Claude Code or another tool changed it meanwhile. A symlinked settings.json is written through to its target, so the link survives, and the file's existing mode is kept (0600 for a new file).
- **AC-001.** Installing then uninstalling restores settings.json byte for byte when nothing else changed: tested on pretty and minified files, files with and without `statusLine`, `{}`, `{\n}\n`, tabs, a BOM, CRLF, escaped strings, non-ASCII text and numbers spelled `30.0` and `1e3`.
- **AC-002.** An existing custom `statusLine` is saved verbatim, and `StatusLineTee.run` with the same files runs it and passes its output through.
- **AC-003.** Uninstall leaves settings.json and the saved copy untouched when `statusLine` points somewhere else or was removed.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

## Changed Files

- `helper/Sources/LimitsCore/Providers/ClaudeSettingsInstaller.swift` (new): `ClaudeSettingsInstaller` with `install()`, `uninstall()`, `pointsAtLimits(_:)` and the result and failure enums, plus the internal `SettingsDocument` text splicer and its scanner.
- `helper/Sources/LimitsCore/Store/AtomicFile.swift`: `write(_:to:mode:)` takes an optional mode, defaulting to 0600.
- `helper/Tests/LimitsCoreTests/ClaudeSettingsInstallerTests.swift` (new): suite `ClaudeSettingsInstaller`, 12 tests (8 round-trip cases and 4 invalid-settings cases among them).

## Verification

- First verification command: `cd helper && swift test --filter SettingsInstaller` — pass: "Test run with 12 tests in 1 suite passed".
- Final proof command: `cd helper && swift build && swift test` — pass: "Build complete!" and "Test run with 143 tests in 31 suites passed".

## Remaining Risks

- Uninstall of a `{}` file whose install produced `{\n  "statusLine": …}` gives back `{}` exactly, but the installed form is a little untidy. A missing settings file is created as `{\n}\n` plus the member, and uninstall leaves `{\n}\n` rather than deleting the file.
- "Points at Limits" means the command's first word ends in `limits-statusline`. A user wrapper that calls the tee as its first word would count as Limits.
- The scanner relies on the file first passing `JSONValue` parsing, so it only checks structure as far as it needs. Duplicate `statusLine` keys are handled by editing the last one, which is the one JSON readers use.
- Project-level `statusLine` overrides are not handled; that is the documented v1 limitation. Wiring the installer into onboarding and the uninstall flow belongs to li-r37.
