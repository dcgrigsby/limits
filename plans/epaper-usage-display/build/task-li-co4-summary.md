---
schema: gc.build.implementation-summary.v1
title: "li-co4: Opt-in Claude OAuth usage provider"
workflow:
  id: li-rtec
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-co4
step_bead: li-rg3d
worktree: /Users/dan/limits/worktrees/li-co4
base_revision: fc25544
implementation_commit: 748c7dd03e955cf5ddf9a1b4f84a685840286c6b
created_at: "2026-12-10T19:30:00Z"
trace:
  upstream:
    - path: beads/li-co4
      hash: "bead:li-co4"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:fc25544"
    - path: helper/Sources/LimitsCore/Providers/ClaudeOAuthUsageProvider.swift
      hash: "sha256:e4c736c94c78c49ab5ff00878d01b1e95c03ab2cba5ff2395712c8aed4a8fb28"
    - path: helper/Tests/LimitsCoreTests/ClaudeOAuthUsageProviderTests.swift
      hash: "sha256:5984c36b9410a16fc403c4b1e00717fd18fcc64f47734d6b2978859741dab4c7"
    - path: helper/Sources/LimitsCore/Collect/UsageProvider.swift
      hash: "sha256:c557ba791a9137af6e3035b640052ad549688e6a9ba731d61ee558b4c089e6b0"
    - path: helper/Sources/LimitsCore/Collect/ProviderStatus.swift
      hash: "sha256:15e46eef15d208b76d4a5bb8c2d2ea5bedc6ae053771626c14eea8b263c7d05f"
    - path: helper/Sources/LimitsApp/SettingsView.swift
      hash: "sha256:76d62cc6cd0116fb171bacf204dad19b8de4f1fae74e4df3531fce6dd54763a0"
    - path: helper/Sources/LimitsApp/AppModel.swift
      hash: "sha256:be5c66cad2208c08f3617ab749033fb4f2d6bb545635fc22986ea0417713a5a5"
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
    - id: AC-001
      status: covered
    - id: AC-002
      status: covered
    - id: AC-003
      status: covered
---

# li-co4: Opt-in Claude OAuth usage provider

## Summary

Added `ClaudeOAuthUsageProvider` in `LimitsCore`. Each time it is called, it reads Claude Code's OAuth access token from the Keychain (generic password `Claude Code-credentials`, JSON `claudeAiOauth.accessToken`), sends one `GET https://api.anthropic.com/api/oauth/usage` (with `Authorization: Bearer …` and `anthropic-beta: oauth-2025-04-20`), and normalizes the body with `ClaudeNormalizer`. It is off by default. `UsageProviders.enabled` picks it for `claude` only when `optIns.claudeOAuth` is on; otherwise Claude still comes from the status-line cache. In Settings, switching the opt-in on opens a consent alert (`consentTitle` and `consentText`) before anything touches the Keychain. The token is never stored, logged or refreshed. A 429 returns `.rateLimited(retryAfter:)` so the Collector's `Backoff` applies. The menu has plain-language text for every new error code.

Implementation commit: `748c7dd` in `/Users/dan/limits/worktrees/li-co4` (base `fc25544`).

## Intended Behavior

- **REQ-001, off by default:** `OptIns.claudeOAuth` defaults to `false`. With it off, `UsageProviders.enabled` returns the status-line provider for `claude`, and the OAuth provider is not even built, because it is passed as an `@autoclosure`. The Keychain is never read.
- **REQ-002, consent first:** In `SettingsView`, switching "Claude usage endpoint" on shows an alert with `ClaudeOAuthUsageProvider.consentText`, which covers the Keychain read, the macOS prompt, that the token goes only to api.anthropic.com and is never saved, that the endpoint is undocumented and may change, and how to turn it off. Only "Allow Keychain Access" calls `AppModel.setClaudeOAuth(true)`. Switching it off needs no confirmation. Either change collects Claude again from the newly chosen source.
- **REQ-003, token at call time only:** The token lives in a local `ClaudeOAuthToken` value whose `description` and `debugDescription` are `<redacted>`. The HTTP client is an ephemeral `URLSession` with no URL cache, cookie storage or credential storage. Failure details hold only fixed text, HTTP status numbers or `URLError` codes, never the token or the response body. An expired token (per `expiresAt`) fails with `oauth_token_expired` before any request; Limits never refreshes it.
- **REQ-004, normalization:** A 2xx body goes through `ClaudeNormalizer.normalize(data:)` with snapshot source `claude-oauth`. Other outcomes map to documented error codes: `oauth_no_token`, `oauth_keychain_denied`, `oauth_keychain_error`, `oauth_token_expired`, `oauth_unauthorized` (401/403), `http_error`, `network_error`, `invalid_response` and `no_windows`. Old OAuth data reads "Data from …", not "Last Claude Code reply at …".
- **REQ-005, undocumented endpoint:** The type's doc comment and the consent text both say that the endpoint is undocumented and may change.
- **AC-003, 429 backoff:** `obeysBackoff` is `true`. A 429 returns `Retry-After` (seconds or an HTTP date) to the Collector, which waits 5 minutes, then doubles the wait up to 60 minutes, never waits less than `Retry-After`, sends nothing while waiting, and saves the timing in `snapshots.json`.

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

AC-001 is "Off by default, with consent text shown before the first Keychain access". AC-002 is "Token never written to disk or logs (fake-Keychain test)". AC-003 is "429 responses back off correctly".

## Changed Files

- `helper/Sources/LimitsCore/Providers/ClaudeOAuthUsageProvider.swift` (new): the provider, the `KeychainReading` protocol with `SystemKeychain` (`SecItemCopyMatching`), the `ClaudeOAuthHTTPClient` protocol with `EphemeralHTTPClient`, the redacted `ClaudeOAuthToken`, the `ClaudeOAuthErrorCode` codes, and the consent text.
- `helper/Sources/LimitsCore/Collect/UsageProvider.swift`: `enabled(in:files:codex:claudeOAuth:)` picks the OAuth provider for `claude` when the opt-in is on.
- `helper/Sources/LimitsCore/Collect/ProviderStatus.swift`: menu text for the OAuth error codes; old OAuth data says "Data from".
- `helper/Sources/LimitsApp/SettingsView.swift`: the consent alert before the opt-in turns on; updated captions.
- `helper/Sources/LimitsApp/AppModel.swift`: `setClaudeOAuth` collects Claude again after the change.
- `helper/Tests/LimitsCoreTests/ClaudeOAuthUsageProviderTests.swift` (new): 12 tests (22 cases) using a fake Keychain and a fake server.

## Verification

First verification command, from `/Users/dan/limits/worktrees/li-co4/helper`:

```
swift test --filter OAuth
```

Observed on the first run: **fail**, 3 issues, all in the test fixtures. One HTTP-date epoch constant was wrong, and the "never stored" test used a token that expired after its first clock advance. After fixing both fixtures, it **passed**: 12 tests in 1 suite.

Final proof commands, from the same directory at commit `748c7dd`:

```
swift build && swift test --filter OAuth
```

Observed: build complete, and **pass**: "Test run with 12 tests in 1 suite passed".

```
swift test
```

Observed: 227 of 228 Swift Testing tests pass, and 26 of 26 in the BLE run pass. The one failure is `CollectorTests` "providers run concurrently, and one still running is not called again" (`CollectorTests.swift:170`). It is **pre-existing and unrelated**: it failed 3 out of 3 runs of the full suite on unchanged `fc25544`, in a scratch worktree, and about 1 in 5 runs of `--filter Collector` here. The test reads the fast provider's outcome as soon as its call count rises, before the Collector has recorded its result, so it races.

The tests cover:

- off by default, with no Keychain read or request;
- the opt-in selects the OAuth provider;
- the consent text's content;
- a 200: windows, headers, and the token sent only in `Authorization`;
- the Keychain and token failure codes, with no request sent;
- the HTTP and body failure codes, and the network error;
- the token never in `snapshots.json` or failure details, even when the server echoes it, and never in the token's descriptions;
- `Retry-After` as seconds, as an HTTP date, and absent;
- Collector backoff through repeated 429s, then recovery;
- the menu text.

## Remaining Risks

- **Pre-existing flaky test:** `CollectorTests.concurrentAndInFlight` fails often in the full suite on `master` too. Step 3 of the mayor's integration (`swift test`) can fail for that reason alone. It needs its own fix: wait until the fast provider's result is recorded, not just until it is called.
- **Undocumented endpoint:** the endpoint, the `anthropic-beta` value, and Claude Code's Keychain item name and JSON shape are all undocumented and could change. Failures show up as error codes in the menu, but they are not checked against the live service. This step made no real network or Keychain call; the real `SystemKeychain` and `EphemeralHTTPClient` are untested.
- **Status line goes quiet while OAuth is on:** with the opt-in on, Claude comes only from OAuth, and status-line cache changes trigger a collection that `Backoff` usually defers. There is no fallback to the status line when OAuth fails, for example when the token is missing or expired; the last windows are kept and the error is shown.
- **CLI not wired:** `limits-cli collect --once` still reads only the status line. Wiring OAuth there would bypass the Collector's backoff, so it was left out.
- **Consent recorded only as the toggle:** consent is the `claudeOAuth` setting itself. If someone edits `settings.json` by hand to turn it on, the dialog is skipped.
- **Docs:** `docs/privacy.md` and `docs/data-sources.md` belong to the separate docs bead. The undocumented-endpoint note lives only in the code doc comment and the consent text.
