---
schema: gc.build.implementation-summary.v1
title: "li-v28: Developer CLI: collect and render"
workflow:
  id: li-0qge
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-v28
step_bead: li-a7q3
worktree: /Users/dan/limits/worktrees/li-v28
base_revision: 3ae423e0f7d4bfa77f0ebad81ce5df6ca30c8a46
implementation_commit: 2dcb3796fc1702be25dd6a8875c80fdf6d58d5c1
created_at: "2026-12-10T17:58:00Z"
trace:
  upstream:
    - path: beads/li-v28
      hash: "bead:li-v28"
      ids: [REQ-001, REQ-002, REQ-003, AC-001, AC-002]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:3ae423e0f7d4bfa77f0ebad81ce5df6ca30c8a46"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:3ae423e0f7d4bfa77f0ebad81ce5df6ca30c8a46"
    - path: helper/Sources/limits-cli/main.swift
      hash: "sha256:2f71fcf2d9f46148548d23a3100ff60331b97669b7c50430c4a0990238a5149d"
    - path: helper/Sources/limits-cli/Arguments.swift
      hash: "sha256:2c6c5198075c71eb2a6d803087b96ddb6fb97250433de23c18990315be62ca8d"
    - path: helper/Sources/limits-cli/CollectCommand.swift
      hash: "sha256:fa65800d950204006ac119aebfccf07215e1f3fc50dc18c47ad7e32faa924596"
    - path: helper/Sources/limits-cli/RenderCommand.swift
      hash: "sha256:90491b22f8023cd678f12000ca12d51dc2a65a3fb95be8a4c7be0f91fc41b70b"
    - path: helper/Sources/limits-cli/Settings+CLI.swift
      hash: "sha256:39621a26f6525614c6195ce77d5dd800d20d0a04292f594274e762f7198aeb19"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
---

# li-v28: Developer CLI: collect and render

## Summary

`limits-cli` now has `collect --once` and `render`, built only from existing LimitsCore APIs: the providers, `SnapshotStore`, `SettingsStore`, `DashboardRenderer` and `ProviderSummary`. No LimitsCore code changed. The devices and push commands are left to app-ble-transport, and `--help` says they are not implemented yet.

Implementation commit `2dcb379` is in worktree `/Users/dan/limits/worktrees/li-v28`, on top of `3ae423e`.

## Intended Behavior

- **REQ-001, `collect --once [--codex PATH]`:**
  - Loads `settings.json` (it never writes it). A missing file gives the defaults: Claude, then Codex.
  - Runs each enabled provider in display order. `claude` reads the status-line cache with `ClaudeStatusLineProvider`. `codex` runs `CodexAppServerProvider`, and `--codex PATH` overrides the executable lookup.
  - Merges each result into `snapshots.json`. A success goes through `recordSuccess`, with `fetchedAt` set to the cache's `capturedAt`, or to now when that is missing. A failure goes through `recordFailure`, which keeps the last windows and stores the error code (`no_statusline_yet`, `rpc_error`, `codex_not_found` and so on).
  - Prints one `ProviderSummary` line per provider, followed by `[ok]`, `[error <code> (<detail>)]`, or `[skipped: no collector for this provider]` for unknown IDs.
  - Running `collect` without `--once` is a usage error, because continuous collection is the app's job.
  - Exit codes: 0 when the pass completes, even if a provider failed (the error shows in the output); 1 when a store cannot be read or written; 64 for a usage error.
- **REQ-002, `render --out FILE.png [--size WxH] [--rotation N]`:**
  - Builds a `DisplayState` from the enabled providers and their stored snapshots, with `now` set to the current time.
  - `--size` is the panel's native size. The default is the paired display's cached config, else 400×300.
  - `--rotation` takes degrees (0, 90, 180, 270) or quarter turns (0–3). The default is the paired display's rotation, else 0.
  - The dashboard is drawn at `PanelRotation.logicalSize`, so the PNG is transposed for 90 and 270. The packed MONO frame (`frame(rotation:)`, native order, `ceil(W/8)·H` bytes) goes to `FILE.bin` next to the PNG; a name without `.png` gets `.bin` appended.
  - Prints both paths, the sizes and the content hash.
- **REQ-003, shared options:** every file comes from `LIMITS_SUPPORT_DIR` when it is set, else from `~/Library/Application Support/Limits/`, the same rule as `ClaudeStatusLineFiles.standard()`. Unknown options, malformed `--size` values (sides must be 1–4096) and bad rotations are usage errors, so a typo is never silently ignored.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| AC-001 | covered |
| AC-002 | covered |

## Changed Files

- `helper/Sources/limits-cli/main.swift`: rewritten. Usage text, command dispatch, and the mapping from errors to exit codes.
- `helper/Sources/limits-cli/Arguments.swift`: new. A strict `--name value` / `--name=value` option parser.
- `helper/Sources/limits-cli/CollectCommand.swift`: new. `collect --once`.
- `helper/Sources/limits-cli/RenderCommand.swift`: new. `render`, with size and rotation parsing and the `.bin` path.
- `helper/Sources/limits-cli/Settings+CLI.swift`: new. Read-only settings loading and the provider display names (Claude, Codex).

## Verification

- First verification command: `cd helper && swift build`: `Build complete!`, with no warnings in limits-cli (PASS).
- Closed-loop runs in a scratch `LIMITS_SUPPORT_DIR`:
  - With no status-line cache: Claude prints `Claude N/A  [error no_statusline_yet]`, and snapshots.json records the error.
  - AC-001: with a sample `claude-statusline.json` (five_hour at 35% used, seven_day at 62% used, with `capturedAt`) and `--codex helper/Fixtures/fake-codex/codex`, the run printed `Claude  5h 65% 2h  7d 38% 3d11h  [ok]` and `Codex  7d ~24% —  [ok]`. The fixture's reset time has passed, hence `—`.
  - With `FAKE_CODEX_MODE=rpc_error`, Codex printed `[error rpc_error (failed to fetch rate limits)]` and kept its last windows.
  - `snapshots.json` has mode 0600, and `acct-FAKE-SECRET` does not appear in it (0 matches).
- AC-002:
  - `swift run limits-cli render --out .build/limits-test.png --size 400x300` wrote a 400×300 grayscale PNG and a 15000-byte `.bin` (= 50 × 300).
  - `--rotation 90` gave a 300×400 PNG and a 15000-byte frame.
  - `--size 800x480 --rotation 3` gave a 480×800 PNG and a 48000-byte frame (= 100 × 480).
  - I checked the 400×300 PNG by eye: the header, the Claude 65%/38% bars with reset times, and Codex with its plan and an expired `—` row.
- Usage errors (no `--out`, `collect` without `--once`, `--rotation 45`, `--size 4x`, unknown command) each print a message and the usage text and exit 64.
- Full suite: `cd helper && swift test`: `✔ Test run with 131 tests in 30 suites passed`.
- Final proof command: `cd helper && swift run limits-cli render --out .build/limits-test.png --size 400x300` wrote the PNG and a 15000-byte frame, exit 0 (PASS).

## Remaining Risks

- **No automated CLI tests:** limits-cli is an executable target, so the verification above was run by hand rather than in `swift test`. Moving the command logic into a testable target, or adding a shell test, would let CI cover it.
- **Real codex lookup:** without `--codex`, the provider searches `PATH` and then the app-bundle and Homebrew fallbacks. One QA run with `PATH=/usr/bin:/bin` still found the real `codex` through a fallback path and read real rate limits, without spending quota. Use `--codex` with the fake for hermetic runs.
- **`fetchedAt` fallback:** a status-line cache without `capturedAt` is stored with `fetchedAt` set to now, which can make old data look fresh. The tee always writes `capturedAt`, so this only affects hand-written caches.
- **Exit status on provider errors:** `collect --once` returns 0 even when a provider fails. Scripts that need to detect failure must parse the `[error …]` marker. A reviewer may prefer a nonzero exit.
- **Provider names:** "Claude" and "Codex" are hard-coded in the CLI because LimitsCore has no shared display-name table. The menu-bar app will need the same mapping and could move it into LimitsCore.
