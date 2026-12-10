---
schema: gc.build.implementation-summary.v1
title: "li-oo2: Opt-in Claude probe"
workflow:
  id: li-x4tfl
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-oo2
step_bead: li-622qd
worktree: /Users/dan/limits/worktrees/li-oo2
base_revision: fc25544
implementation_commit: c235a97
created_at: "2026-12-10T19:30:00Z"
trace:
  upstream:
    - path: beads/li-oo2
      hash: "bead:li-oo2"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:fc25544"
    - path: helper/Sources/LimitsCore/Providers/ClaudeProbeProvider.swift
      hash: "sha256:b44df6762fe8db83f40c0036019bd8848cf7dbb2ff3f797a1a02d918c5d90a78"
    - path: helper/Tests/LimitsCoreTests/ClaudeProbeTests.swift
      hash: "sha256:86aca49cb785be6b689d5faab0a43a493313459f9ae8dcfbb7c77ee601ca73f1"
    - path: helper/Sources/LimitsCore/Store/Settings.swift
      hash: "sha256:a5b9eb7bcc15706c8fdbb5cd6b39233c30f965f10475a673e5db35f29f719846"
    - path: helper/Sources/LimitsApp/AppModel.swift
      hash: "sha256:b511f06540fbd8eae5a6927d27311901abc6120ad77ce7cc1ff5487419ce49e6"
    - path: helper/Sources/LimitsApp/SettingsView.swift
      hash: "sha256:e159f2ee3c59a179587a1fb11dbe8d69890f8e232fa0bdaa9147764c5417842d"
  coverage:
    - id: REQ-001
      status: covered
    - id: REQ-002
      status: covered
    - id: REQ-003
      status: covered
    - id: REQ-004
      status: covered
    - id: REQ-005
      status: covered
    - id: REQ-006
      status: covered
    - id: AC-001
      status: covered
    - id: AC-002
      status: covered
    - id: AC-003
      status: covered
---

# li-oo2: Opt-in Claude probe

## Summary

`ClaudeProbeProvider` (`helper/Sources/LimitsCore/Providers/ClaudeProbeProvider.swift`) is the Swift port of touchbar-layers' `scripts/claude-probe.py`. The reference script was not available to this worker: it is not on this machine, and `dcgrigsby/touchbar-layers` returned 404 on GitHub. The port therefore follows the bead description and the plan's data-flow section. It contains:

- **`ClaudeProbeOutcome`**: `updated`, `not_logged_in`, `folder_not_trusted`, `probe_timeout`, `claude_exited`, `claude_not_found`, `statusline_not_installed` and `spawn_failed`. Each has a stable code and a plain-language message.
- **`ClaudeProbeScreen`**: classifies terminal output into login, folder trust, theme picker, other offer, or nothing. It strips CSI and OSC escapes, lowercases the text and removes all whitespace, because the TUI may draw a space as a cursor move. Login and trust always take priority.
- **`ClaudeProbeSession`**: a pure state machine. It presses Return on the theme picker and Escape on an offer, at most once per screen and at most 8 keys in a run. It finishes on login or trust without sending a key.
- **`ClaudeExecutableLocator`**: searches `PATH`, then `~/.local/bin`, `~/.claude/local`, and the Homebrew bin folders.
- **`ClaudeProbeEnvironment`**: builds a clean environment from an allowlist (HOME, USER, LOGNAME, TMPDIR, LANG/LC_*), plus `TERM=xterm-256color` and a fixed `PATH` that starts with claude's own folder.
- **`ClaudeProbeSchedule`**: the cadence (default 10 min, at least 5 min), whether a run is due, requests per day, and the cost text shown in Settings.
- **`PseudoTerminalProcess`**: wraps `forkpty`. Before the fork it allocates everything the child needs. The child resets its signal mask and dispositions, then runs `chdir` and `execve`. To stop the child, the parent hangs up and sends SIGTERM to its process group, then SIGKILL after 3 s.

Integration:
- `OptIns.claudeProbeInterval` is a new setting. A missing key decodes as the default, so the schema version is unchanged.
- `AppModel` runs a probe loop only while the opt-in is on. Each run also requires that Claude is enabled, the Mac is awake and no other probe is running. When a run reports `updated`, the app re-collects Claude.
- `SettingsView` adds a cadence picker (10, 15, 30 or 60 minutes), the cost text ("about 144 small requests a day" at 10 minutes), a note that the probe never signs in or trusts the folder, and the last result.

## Intended Behavior

- **Off by default:** `OptIns.claudeProbe` defaults to `false`, and the loop does not start until the user turns it on in Settings.
- **Each run:**
  - If `~/.claude/settings.json` does not run `limits-statusline`, the run reports `statusline_not_installed` and spends no request.
  - Otherwise it runs `claude --model haiku x` on a pty (120×40) in `~/Library/Application Support/Limits/probe`. The folder is created with mode 0700, and the clean environment carries no `ANTHROPIC_API_KEY` and no `CLAUDECODE`.
- **Screens:**
  - The theme picker gets Return. Any other offer ("Esc to skip/cancel", "(y/n)", "Would you like to") gets Escape.
  - A running request ("esc to interrupt") is left alone.
  - A login or folder-trust screen is never answered: the run stops with `not_logged_in` or `folder_not_trusted`, and Settings tells the user what to do.
- **Stop:** the run ends as soon as the status-line cache's inode or nanosecond mtime changes, or after 120 s (`probe_timeout`), or when claude exits (`claude_exited`). In every case the claude process group is terminated.
- **Cadence:** configurable through 10, 15, 30 or 60 minutes in Settings. A stored value is clamped to at least 5 minutes. Toggling the probe off and on does not start an extra run before the interval has passed.

## Changed Files

- `helper/Sources/LimitsCore/Providers/ClaudeProbeProvider.swift`: new. Outcome, screen classifier, session, locator, environment, schedule, provider and pty process.
- `helper/Tests/LimitsCoreTests/ClaudeProbeTests.swift`: new. 22 tests in 5 suites, all named "Probe…". The process tests run a fake `claude` shell script on a real pty.
- `helper/Sources/LimitsCore/Store/Settings.swift`: adds `OptIns.claudeProbeInterval` (decodeIfPresent, clamped).
- `helper/Sources/LimitsApp/AppModel.swift`: adds the probe loop, `probeStatus`, `isProbing` and `setClaudeProbeInterval`.
- `helper/Sources/LimitsApp/SettingsView.swift`: adds the cadence picker, the cost and safety text, and the last result. The placeholder text now says only that the OAuth collector is still pending.

## Verification

First verification command: `cd helper && swift test --filter Probe`. On its first run, 20 of 22 tests passed and 2 expectations failed in the fake-claude happy path:
- The fake script read `0a` instead of `0d`, because it switched to raw mode only after printing the screen.
- The cwd comparison failed on `/var` versus `/private/var`.

The same run showed that stopping the child took 3 s. The cause was the child inheriting a blocked signal mask. The provider now resets the mask and signal dispositions in the child. The fake script enters raw mode first, as Claude Code does, and the cwd check now uses a path suffix.

Final proof command, run from inside the worktree: `cd helper && swift build && swift test --filter Probe && swift test`.
- `swift build`: Build complete.
- `swift test --filter Probe`: **pass**, 22 tests in 5 suites.
- Full `swift test`: **238 tests in 43 suites passed** on one of the final runs. On other runs, the pre-existing test `Collector` "providers run concurrently, and one still running is not called again" (`CollectorTests.swift:170`) failed intermittently. It also fails in about 1 of 3 runs of `swift test --filter Collector` alone, with no probe code involved. The test waits only for `fast.callCount > 0`, not for the result to be recorded. This item does not touch that code.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

- REQ-001: a Swift `ClaudeProbeProvider`, off by default (`ProbeScheduleTests.settings`).
- REQ-002: runs every 10 minutes by default via forkpty, `claude --model haiku` with a one-letter prompt in `…/Limits/probe` (`ProbeProcessTests.updates` checks the args, the cwd and the 0700 mode).
- REQ-003: clean environment (`ProbeEnvironmentTests.clean`, plus the env check in `ProbeProcessTests.updates`).
- REQ-004: Return on the theme picker and Escape on other offers (`ProbeProcessTests.updates` records `0d1b`; `ProbeSessionTests.keys`).
- REQ-005: login and trust prompts are never answered (`ProbeProcessTests.login` and `.trust` record nothing typed; `ProbeScreenTests.priority`).
- REQ-006: stops at 120 s or when the cache updates (`ProbeProcessTests.updates`, and `.timeout` checks that the child is killed).
- AC-001: off by default, and Settings explains the quota cost (`ClaudeProbeSchedule.costDescription`, "about 144 small requests a day").
- AC-002: login and trust prompts are reported, never answered (see REQ-005).
- AC-003: the cadence is configurable (`OptIns.claudeProbeInterval`, the Settings picker, `ProbeScheduleTests.clamp` and `.settings`).

## Remaining Risks

- **Screen text is inferred.** The reference `claude-probe.py` could not be read, so the screen needles come from known Claude Code wording, not from the script. A Claude Code release that rewords its login, trust or theme screens could let a probe time out instead of reporting precisely. It still never answers a login or trust prompt: only theme and offer needles lead to a key. Check this against a real `claude` during the hardware or end-to-end QA.
- **No live run.** Nothing was tested against the real `claude`, because that spends quota and needs a trusted probe folder. A user who enables the probe must trust `~/Library/Application Support/Limits/probe` once by running `claude` there; until then each run reports `folder_not_trusted`.
- **Results show only in Settings.** Probe failures are not written to `snapshots.json` or the menu's provider line, so the status line's own state stays authoritative there.
- **The fixed probe PATH** covers npm installs (node next to claude), `~/.local/bin` and Homebrew. A `#!/usr/bin/env node` install whose node lives elsewhere would exit early (`claude_exited`).
- **`CollectorTests.swift:170` is a flaky pre-existing test**, outside this item's boundary; it should get its own fix.
