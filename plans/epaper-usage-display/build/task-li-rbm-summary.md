---
schema: gc.build.implementation-summary.v1
title: "li-rbm: Codex app-server provider"
workflow:
  id: li-rw7s
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-rbm
step_bead: li-z2r1
worktree: /Users/dan/limits/worktrees/li-rbm
base_revision: 722e7bef951f311ccec71b539460a10bc7778f65
implementation_commit: e7a6deb57f10e401cf48aadb180a1c037fc8934c
created_at: "2026-12-10T17:45:00Z"
trace:
  upstream:
    - path: beads/li-rbm
      hash: "bead:li-rbm"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: helper/Fixtures/codex-app-server.sanitized.json
      hash: "sha256:0d213d0e108e913587176b5769c1ef3de6a4b2d8b248c08dfd9d3d59e278bbd6"
    - path: helper/Sources/LimitsCore/Normalize/CodexNormalizer.swift
      hash: "sha256:713ff28a4672c1bcb12304f4f3ee6c63fa73289ac1466516f21b91b6f4b7647f"
    - path: helper/Sources/LimitsCore/Providers/CodexAppServerProvider.swift
      hash: "sha256:fe29ba4a5cdaba486c95ecb22fc9772cf04f46ff2a29a3d430e1b6977a7d29cd"
    - path: helper/Fixtures/fake-codex/codex
      hash: "sha256:81a8988e024e0851e9036bb604d538326859fec73914a116d8b911e79fd305c8"
    - path: helper/Tests/LimitsCoreTests/CodexAppServerProviderTests.swift
      hash: "sha256:7da367d0d49b2cedf48490dbbbfa193bac17de28e7d0785eff5906a191f35367"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: REQ-008, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-rbm: Codex app-server provider

## Summary

Added `CodexAppServerProvider` to `LimitsCore`. It locates `codex`, spawns
`codex app-server` with stdio pipes, runs the JSON-RPC exchange that
touchbar-layers' `ai-quota.mjs` uses, normalizes the read result with the
existing `CodexNormalizer`, and maps every failure to one of the seven
documented error codes. A shell-script fake `codex` under `helper/Fixtures`
answers from the sanitized fixture so the provider is tested end to end
without the real CLI. Implementation commit: `e7a6deb` on base `722e7be`.

## Intended Behavior

- **Locating codex** (`CodexExecutableLocator`): a non-blank settings override
  (`~` expanded) is the only place looked at; if it is not an executable file
  the result is `codex_not_found` rather than silently running another codex.
  Without an override: each `PATH` entry, then
  `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`,
  `/Applications/Codex.app/Contents/Resources/codex`, `/opt/homebrew/bin/codex`,
  `/usr/local/bin/codex`. Directories and non-executable files are skipped.
- **Exchange**: send `{"id":1,"method":"initialize","params":{"clientInfo":{"name":"limits",...}}}`,
  wait for the reply to id 1, then send the `initialized` notification and
  `{"id":2,"method":"account/rateLimits/read"}`, and wait for the reply to id 2.
  Stdout is split on newlines; non-JSON lines, notifications, server-to-client
  requests (messages with a `method`, even if they reuse id 2) and replies to
  other ids are skipped. Messages omit a `jsonrpc` field, as the Codex
  app-server protocol does.
- **Time limit**: the whole collection, from spawn to the read's reply, is
  bounded by `timeout` (default 20 s). A timer task races the conversation; the
  loser is cancelled and the process is sent SIGTERM, then SIGKILL after 1 s.
- **Error codes** (`CodexAppServerErrorCode`): `codex_not_found` (nothing
  found), `spawn_failed` (`Process.run` threw), `exited` (stdout EOF or stdin
  write failure before the needed reply), `timeout`, `init_failed` (error reply
  to `initialize`), `rpc_error` (error reply or no object result for the read),
  `no_windows` (normalizer found no windows). `CodexAppServerError.detail`
  carries the server's error message or exit status for logs.
- **Privacy**: only `NormalizedUsage` (windows and plan) leaves the provider;
  `snapshot(fetchedAt:)` wraps it as a `ProviderSnapshot` with source
  `codex-app-server`. `accountId` and the rest of the response are dropped.
- **Robustness**: SIGPIPE is disabled on the stdin pipe (`F_SETNOSIGPIPE`), so
  a server that dies cannot kill the host process; stderr goes to
  `/dev/null`; a line over 8 MiB without a newline ends the session.

## Changed Files

- `helper/Sources/LimitsCore/Providers/CodexAppServerProvider.swift` (new):
  error code enum and error type, `CodexExecutableLocator`,
  `CodexAppServerProvider` (`locateExecutable`, `fetch`, `snapshot`), and the
  internal `CodexAppServerSession` that owns the process and pipes.
- `helper/Fixtures/fake-codex/codex` (new, mode 755): POSIX `sh` fake with
  modes `ok`, `noise`, `init_error`, `rpc_error`, `empty`, `exit`, `hang`,
  `stall_read`; logs request lines to `FAKE_CODEX_LOG`; substitutes a
  recognisable `accountId` (`acct-FAKE-SECRET-0001`) into the fixture.
- `helper/Tests/LimitsCoreTests/CodexAppServerProviderTests.swift` (new): 23
  tests in four suites whose names contain "Codex".

`Package.swift` is unchanged: the fake lives under `helper/Fixtures` and is
found with `#filePath`, like the existing fixtures.

## Verification

All commands run from inside `/Users/dan/limits/worktrees/li-rbm` (`pwd -P`
checked).

- First verification command: `cd helper && swift build` — **pass**, no
  warnings.
- `cd helper && swift test --filter Codex` — **pass**: 27 tests in 6 suites
  (23 new plus the 4 existing Codex normalizer tests), 1.5 s. The two timeout
  cases (`hang`, `stall_read`) finish in about 1.5 s with a 1.5 s limit,
  asserting under 5 s. No stray `sleep` or fake processes remained afterwards
  (`pgrep` empty).
- Live check against the real CLI (not committed): a throwaway test running
  `CodexAppServerProvider()` with the default locator returned plan `promax`
  and one `7d` window, in 0.76 s; the temporary test file was deleted before
  commit. A Python probe with the same byte-for-byte messages confirmed the
  real `codex app-server` accepts `initialize` without a `jsonrpc` field and
  `account/rateLimits/read` without `params`.
- Final proof command: `cd helper && swift test` — **pass**: 66 tests in 17
  suites.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| REQ-008 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

Requirement key (from the li-rbm description):

- REQ-001: locate codex on PATH, then the app-bundle and Homebrew paths, in order (`CodexExecutableLocatorTests`).
- REQ-002: settings override (`override`, `badOverride`).
- REQ-003: spawn `codex app-server` with Process and stdio pipes (all fake-driven tests).
- REQ-004: initialize with clientInfo name "limits", then initialized, then read with id 2 (`requestSequence`).
- REQ-005: newline-delimited JSON parsing, skipping noise (`skipsNoise`).
- REQ-006: give up after 20 s (`defaultTimeout`, `timeout`).
- REQ-007: the seven error codes (`CodexAppServerErrorTests`).
- REQ-008: fake codex executable answering from the fixture (`helper/Fixtures/fake-codex/codex`).
- AC-001: fixture response produces normalized windows (`fixtureWindows`, `matchesNormalizer`).
- AC-002: each error path maps to its code with no hang beyond the timeout.
- AC-003: no account identifiers stored (`CodexAppServerPrivacyTests`).

## Remaining Risks

- **Fake location**: the task says "a script in the test bundle". It lives in
  `helper/Fixtures/fake-codex/` and is found via `#filePath`, like the other
  fixtures, to avoid adding test resources to `Package.swift` (which sibling
  items also edit). If the test bundle is ever run away from the source tree,
  these tests would need a resource copy instead.
- **No shared `Provider` protocol yet**: the plan lists `Providers/Provider`
  and `ProviderRegistry`, but no item owns them and the Claude status-line
  provider is being built in parallel. To avoid a merge collision this item
  exposes `fetch()`/`snapshot(fetchedAt:)` and Codex-prefixed types only; the
  collector item (`app-menubar`) or `core-cli` should add the protocol and
  conform this type to it.
- **Override semantics**: an invalid override reports `codex_not_found`
  instead of falling back to PATH. This is a choice, made so a wrong setting is
  visible; the settings UI should say "Codex CLI not found at <path>".
- **Server-side login state**: a signed-out Codex is expected to surface as
  `rpc_error` or `init_failed`; the exact reply was not reproduced live because
  the machine is signed in. The menu's "Codex not signed in" wording will need
  the server's error text if it is to be told apart from other RPC errors.
- **Process cleanup** relies on SIGTERM then SIGKILL of the direct child; if a
  future codex forks helpers that keep stdout open, EOF detection could be
  delayed, though the timeout still bounds `fetch()`.
