---
schema: gc.build.implementation-summary.v1
title: "li-zuc: Claude status-line tee and provider"
workflow:
  id: li-8jcy
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-zuc
step_bead: li-png1
worktree: /Users/dan/limits/worktrees/li-zuc
base_revision: 722e7be
implementation_commit: 47258e280f0418fc6b13db6e90222bf8025ca131
created_at: "2026-12-10T17:40:00Z"
trace:
  upstream:
    - path: beads/li-zuc
      hash: "bead:li-zuc"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, AC-001, AC-002, AC-003, AC-004]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:722e7be"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:722e7be"
    - path: helper/Sources/LimitsCore/Providers/ClaudeStatusLineProvider.swift
      hash: "sha256:734ae19b55112f296fb8c366ba7281683487baa02017d8f3dd42f7a3acd2c6c6"
    - path: helper/Sources/LimitsCore/StatusLine/ShellCommand.swift
      hash: "sha256:0059222d9148be5aba0217f3c8adef55e6706755bfaaf173e1bc41531c905296"
    - path: helper/Sources/LimitsCore/StatusLine/StatusLineTee.swift
      hash: "sha256:df750c535edaf25b53e2db3e7785aed3956ca2c3d0af622144f45e4b28fed082"
    - path: helper/Sources/limits-statusline/main.swift
      hash: "sha256:e52ff6deec9774de5648d6be5ac402e3fc0a6b22e05212d2940c9a3f08a2f420"
    - path: helper/Tests/LimitsCoreTests/StatusLineTests.swift
      hash: "sha256:b7fe769f20764fe18e7a37413236fb27e1c1f433df04eccaaa581cd214c65dae"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
    - {id: AC-004, status: covered}
---

# li-zuc: Claude status-line tee and provider

## Summary

Implemented the `limits-statusline` executable and `ClaudeStatusLineProvider`, following the plan's section "Claude Code status line". The logic lives in LimitsCore (`StatusLineTee`, `ShellCommand`, `ClaudeStatusLineFiles`, `ClaudeStatusLineProvider`), so `swift test` covers it. The executable's `main.swift` only reads stdin, calls `StatusLineTee.run`, writes stdout and exits with the returned code. Implementation commit: `47258e2` in `/Users/dan/limits/worktrees/li-zuc`.

## Intended Behavior

Requirements are taken from the source anchor's description (REQ) and acceptance criteria (AC):

- **REQ-001** `limits-statusline` reads Claude Code's statusLine JSON from stdin.
- **REQ-002** It writes only `rate_limits` (`five_hour` and `seven_day`, each with only `used_percentage` and `resets_at`) plus `capturedAt` to `~/Library/Application Support/Limits/claude-statusline.json`. The file has mode 0600 and is written atomically: a temporary file is created 0600 with `O_EXCL`, fsynced, then renamed. The folder is created 0700. An input with no numeric window leaves the last cache alone, and a failed cache write never breaks the status line.
- **REQ-003** If `claude-statusline-original.json` holds a saved statusLine value with a `command` (and `type` of `command` or no type), the tee runs it with `/bin/sh -c`, passes the same stdin bytes, and forwards its stdout bytes and exit code unchanged. A signal exit becomes 128 plus the signal. The 2 s timeout kills the child's whole process group (the child is spawned with `POSIX_SPAWN_SETPGROUP`).
- **REQ-004** Otherwise, or when the original command times out or cannot start, the tee prints `Claude · 5h NN% · 7d NN%` (percent left, rounded, for the windows present). With no rate limits it prints the model's `display_name`, and with neither it prints `Claude`. It exits 0.
- **REQ-005** `ClaudeStatusLineProvider.fetch()` reads the cache, normalizes it with `ClaudeNormalizer.normalize(statusLineRateLimits:)`, and returns a `ProviderSnapshot` with `fetchedAt` = `capturedAt` and `source` = `claude-statusline`. Errors are `no_statusline_yet` (no cache), `invalid_cache` (unreadable, or not a JSON object) and `no_windows`.
- **REQ-006** The tee never reads or stores any other input field. The only other field it reads is `model.display_name`, and only to print the fallback line, as the bead allows. It never writes that field.
- **AC-001** Only `rate_limits` and `capturedAt` are written to the cache.
- **AC-002** With an original command configured, its output and exit code pass through unchanged, using the same stdin.
- **AC-003** A slow original command is cut off at 2 s, and the fallback line is printed.
- **AC-004** The provider reports `no_statusline_yet` when the cache is missing.

Additional decisions, recorded here because the run is headless:

- The original file is expected to hold the `statusLine` value verbatim, as the installer (li-qx6) will save it. A bare string, a non-`command` type, a blank command, or a command whose first word is a `limits-statusline` executable is ignored. The last case prevents the tee from running itself recursively.
- `LIMITS_SUPPORT_DIR` overrides the Application Support folder, for QA runs and the developer CLI. The real path is used when it is unset.
- No shared `Provider` protocol was added, so this item does not collide with the Codex provider item. `ClaudeStatusLineProvider.fetch()` is synchronous and returns `Result<ProviderSnapshot, ClaudeStatusLineError>`. The collector item can adapt it to a common protocol.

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
| AC-004 | covered |

Test evidence per ID (all in `helper/Tests/LimitsCoreTests/StatusLineTests.swift`):

- REQ-001, REQ-002, REQ-006, AC-001: `StatusLineCacheTests` (exact cache document, no leaked fields, 0600/0700 modes, no temp files left, last cache kept, unwritable folder).
- REQ-003, AC-002: `passThrough`, `outputUnchanged`, `largeInput`, `signalExitCode`.
- AC-003: `slowCommandTimesOut` (real 2 s default), `timeoutKillsChildren`.
- REQ-004: `StatusLineFallbackTests`, `fallbackWithoutUsableOriginal`.
- REQ-005, AC-004: `ClaudeStatusLineProviderTests`.

## Changed Files

- `helper/Sources/LimitsCore/Providers/ClaudeStatusLineProvider.swift`: new. `ClaudeStatusLineFiles` (paths), `ClaudeStatusLineError`, `ClaudeStatusLineProvider`.
- `helper/Sources/LimitsCore/StatusLine/StatusLineTee.swift`: new. Cache document, atomic 0600 write, original-command loading, fallback line, `run`.
- `helper/Sources/LimitsCore/StatusLine/ShellCommand.swift`: new. A `posix_spawn` and `poll` runner with stdin feed, stdout capture, a timeout, and a process-group kill.
- `helper/Sources/limits-statusline/main.swift`: replaced the placeholder with the tee entry point. SIGPIPE is ignored.
- `helper/Tests/LimitsCoreTests/StatusLineTests.swift`: new. 19 tests in 4 suites.

## Verification

- First verification command: `cd helper && swift test --filter StatusLine`. Result: **pass**, 19 tests in 4 suites, about 2.0 s.
- End-to-end run of the built binary with `LIMITS_SUPPORT_DIR` set to a scratch folder:
  - With no original, it printed `Claude · 5h 83% · 7d 80%` and exited 0. The cache was `-rw-------` and held only `capturedAt` and `rate_limits`; `session_id`, `cwd` and `model` were not in it.
  - With the original `head -c 20; echo; exit 3`, it forwarded the first 20 bytes of the same stdin and exited 3.
  - With the original `sleep 10`, it printed the fallback line in 2.03 s and exited 0.
- Final proof command: `cd helper && swift build && swift test`. Result: **pass**, 63 tests in 17 suites.

## Remaining Risks

- The 2 s timeout applies to the original command only. Reading stdin waits for Claude Code to close it, as any status line command does.
- If the original command exits but leaves a background child holding stdout, the tee waits until the 2 s deadline, then kills the group and prints the fallback line. Any output the command produced in that case is dropped.
- A grandchild that calls `setsid` escapes the process-group kill. It is orphaned but cannot block the tee.
- The recursion guard only matches a first word named `limits-statusline`. A wrapper script that calls the tee indirectly would still recurse, bounded by the 2 s timeout at each level.
- The installer (li-qx6) must save the original `statusLine` value in the shape `originalCommand(at:)` reads: the verbatim object with `type` and `command`.
- The real Claude Code `rate_limits` shape was taken from the plan and touchbar-layers, not captured live in this run.
