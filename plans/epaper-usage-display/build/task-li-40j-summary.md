---
schema: gc.build.implementation-summary.v1
title: "li-40j: Usage models and normalization (port quota-core)"
workflow:
  id: li-ho02
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-40j
step_bead: li-i4b7
worktree: /Users/dan/limits/worktrees/li-40j
base_revision: 6edd5a266d8d9396ea465b06fff7c2be97cb08f7
implementation_commit: aec2b7ab0f4e39d3be963aee779fb63a2f4db535
created_at: "2026-12-10T17:30:00Z"
trace:
  upstream:
    - path: beads/li-40j
      hash: "bead:li-40j"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, REQ-009, REQ-010, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:6edd5a266d8d9396ea465b06fff7c2be97cb08f7"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:6edd5a266d8d9396ea465b06fff7c2be97cb08f7"
    - path: helper/Fixtures/codex-app-server.sanitized.json
      hash: "sha256:0d213d0e108e913587176b5769c1ef3de6a4b2d8b248c08dfd9d3d59e278bbd6"
    - path: helper/Sources/LimitsCore/Model/JSONValue.swift
      hash: "sha256:285c7deb41252947301b89a594fff1c115cbe2e9afbf5afc28d7ee48feb6ed54"
    - path: helper/Sources/LimitsCore/Model/ProviderSnapshot.swift
      hash: "sha256:6dc750f59ea004d5a066354b6613b351d4d533059b3a949349648e49593f10b2"
    - path: helper/Sources/LimitsCore/Model/UsageWindow.swift
      hash: "sha256:acd752e414fc581157ef92edd9ba6488410261c9b02a31b066e165ff01995622"
    - path: helper/Sources/LimitsCore/Normalize/Backoff.swift
      hash: "sha256:3594f1c8febe8e6943e7de45a05c53a8b691a37d80c5b6b39de15bc9f98a2820"
    - path: helper/Sources/LimitsCore/Normalize/ClaudeNormalizer.swift
      hash: "sha256:d328fbd167ae45bdfd70757d9004fa7bfd4306d12f2ef827b7be65dd64c92c36"
    - path: helper/Sources/LimitsCore/Normalize/CodexBarNormalizer.swift
      hash: "sha256:82f51fdcb2032f5cd34546b03705c7ca3be3737c687269daf071e88287ccb14a"
    - path: helper/Sources/LimitsCore/Normalize/CodexNormalizer.swift
      hash: "sha256:713ff28a4672c1bcb12304f4f3ee6c63fa73289ac1466516f21b91b6f4b7647f"
    - path: helper/Sources/LimitsCore/Normalize/ColorState.swift
      hash: "sha256:ce73a4f802859bdb35f76b4fd78c1985aabf6ba5b7bcd20af18c8a24617f63b6"
    - path: helper/Sources/LimitsCore/Normalize/ProviderSummary.swift
      hash: "sha256:d1a707260dce91b7e15d11b21be9edfd4aede45b84ccc841db831ff7fb0ee137"
    - path: helper/Sources/LimitsCore/Normalize/Staleness.swift
      hash: "sha256:636d7181789f86d0314ec3ab91bf93facb49d3e5e5b5f75605b58803a9bdd6e6"
    - path: helper/Sources/LimitsCore/Normalize/Windows.swift
      hash: "sha256:6f0bfef6798b902dac30e626d8e94ed61a31be5512d24cba0d1a296fb2515eff"
    - path: helper/Tests/LimitsCoreTests/NormalizeBehaviourTests.swift
      hash: "sha256:cc9e118dfdab7ac97ad8c62c8666459eb9e75c97a8c22f38b184322b7ae05e2d"
    - path: helper/Tests/LimitsCoreTests/NormalizeQuotaCoreTests.swift
      hash: "sha256:e98ff6f873789f280e7eee1a9c23690317bceb2e92a62f297afe24df6547149d"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: REQ-008, status: covered}
    - {id: REQ-009, status: covered}
    - {id: REQ-010, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-40j: Usage models and normalization (port quota-core)

## Summary

Ported touchbar-layers `lib/quota-core.mjs` (commit 39b9b2f) to Swift in
`LimitsCore/Model` and `LimitsCore/Normalize`, ported all 19 test cases of
`test/quota-core.test.mjs` (tagged QC-01 to QC-19 in the test names), added
acceptance and edge-case tests, and copied `docs/samples/codex-app-server.sanitized.json`
to `helper/Fixtures/`. One commit in the item worktree: `aec2b7a`.

## Intended Behavior

- `UsageWindow` (id, label, minutes, scope, usedPercent, remainingPercent, resetsAt)
  and `ProviderSnapshot` (windows, plan, fetchedAt, error, errorAt, source) are
  `Codable`, `Sendable` value types; `NormalizedUsage` is what a normalizer returns.
- `JSONValue` carries raw provider JSON into the normalizers. A used percentage
  must be a JSON number or a numeric string; null, booleans and empty strings
  drop the window rather than showing 100% left.
- `Windows`: labels (300 is `5h`, 10080 is `7d`, else `Nd`, `Nh`, `Nm`, unknown `?`),
  clamping to 0-100, remaining rounded to 0.1 (halves up, as `Math.round`),
  dedupe by id (first wins), and a stable sort: unscoped first, then by length,
  unknown length last.
- `CodexNormalizer`: `rateLimitsByLimitId` when non-empty, else `rateLimits`;
  primary and secondary windows, `resetsAt` in Unix seconds; the `codex` bucket is
  unscoped, others are scoped by `limitName` or limit ID; plan from the first
  bucket that has one. The account ID is never read.
- `ClaudeNormalizer`: `statusLineToUsage` converts status-line `rate_limits`;
  `normalize` reads the keyed `/api/oauth/usage` shape (`five_hour_`/`seven_day_`
  prefixes give a scope, unknown keys with `utilization` are kept) and the
  `limits[]` array (kind, alternative field names, model scope).
- `ColorState`: above 60 green, 30-60 yellow, 10-30 orange, below 10 red,
  unknown or stale grey. `DurationFormat.compact` ports `formatDuration`.
- `Staleness`: stale with no windows (carrying the last error) or when older
  than 30 minutes or without a fetch time; an error alone keeps fresh data fresh.
  `isExpired` is true once `resetsAt` has passed.
- `Backoff`: at least 5 minutes between requests with 15 s of slack; after a
  429 the wait starts at 5 minutes and doubles up to 60, never below
  `Retry-After` (capped at 60). `BackoffState` records attempts and 429s;
  `retryAfterSeconds(header:)` reads delay-seconds or an HTTP date.
- `ProviderSummary` ports `renderTile` (text plus colour, `~` stale or expired,
  `—` expired, `N/A` without data) without the Touch Bar colours.
- `CodexBarNormalizer` ports `normalizeCodexBar` only so its reference test has
  a Swift equivalent; no provider uses it yet.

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
| REQ-009 | covered |
| REQ-010 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

Requirement IDs, from the li-40j description and acceptance criteria:

- REQ-001: UsageWindow and ProviderSnapshot models (`Model/UsageWindow.swift`, `Model/ProviderSnapshot.swift`).
- REQ-002: CodexNormalizer (QC-02 to QC-05, plus scope, no-length and fallback tests).
- REQ-003: ClaudeNormalizer for the status line and `/api/oauth/usage`, including `limits[]` (QC-06 to QC-08, QC-19, plus shape tests).
- REQ-004: window labels (QC-01, "labels for other lengths").
- REQ-005: clamping and rounding to 0.1 ("used percent is clamped ... rounded to 0.1").
- REQ-006: dedupe and sort ("deduplication keeps the first", "unscoped first ...").
- REQ-007: colour state (QC-10, QC-13, QC-16).
- REQ-008: Staleness and expiry (QC-12, QC-14, QC-16, boundary tests).
- REQ-009: Backoff and Retry-After (QC-17, QC-18, backoff state tests).
- REQ-010: every quota-core test case ported, and the Codex fixture added (QC-01 to QC-19; `helper/Fixtures/codex-app-server.sanitized.json`, byte-identical to the reference sample).
- AC-001: every quota-core test case has a passing Swift equivalent (`NormalizeQuotaCoreTests.swift`).
- AC-002: the Codex fixture normalizes to one 7d window, 24% left, resetting 2026-12-10T07:38:22Z ("the Codex fixture is one 7d window ...").
- AC-003: no data reports stale and an expired window is detectable ("a provider with no data is stale", "an expired window is detectable").

## Changed Files

- `helper/Sources/LimitsCore/Model/JSONValue.swift`, `UsageWindow.swift`, `ProviderSnapshot.swift`
- `helper/Sources/LimitsCore/Normalize/Windows.swift` (also `Timestamps`), `CodexNormalizer.swift`,
  `ClaudeNormalizer.swift`, `CodexBarNormalizer.swift`, `ColorState.swift` (also `DurationFormat`),
  `Staleness.swift`, `Backoff.swift`, `ProviderSummary.swift`
- `helper/Tests/LimitsCoreTests/NormalizeQuotaCoreTests.swift` (QC-01 to QC-19)
- `helper/Tests/LimitsCoreTests/NormalizeBehaviourTests.swift` (acceptance and edge cases)
- `helper/Fixtures/codex-app-server.sanitized.json`

No existing file changed; `Package.swift` needed no edit (tests find fixtures via `#filePath`).

## Verification

Run from `/Users/dan/limits/worktrees/li-40j/helper`.

- First verification command: `swift test --filter Normalize`: failed, 41 tests,
  3 issues, all wrong expectations in new edge-case tests (a window of unknown
  length sorts after a scoped 7d window, as the reference sort does; ISO parsing
  keeps microseconds). The expectations were corrected; no source change.
- `swift test --filter Normalize` again: passed, 41 tests in 11 suites.
- `swift build`: passed.
- Final proof command: `swift test`: passed, 44 tests in 13 suites (the 41
  Normalize tests plus the existing CZlib and Placeholder suites).

## Remaining Risks

- Key order: JavaScript visits JSON keys in server order; `JSONValue` objects
  are Swift dictionaries. The Codex normalizer visits the `codex` bucket first,
  then other limit IDs alphabetically; the Claude normalizer visits `five_hour`,
  `seven_day`, then other keys alphabetically. Only ties in the sort (same
  scoping and length) and which bucket's `planType` wins can differ from the
  reference, and the output is now deterministic.
- Deliberate input differences from JavaScript `Number()`/`Date.parse`: booleans
  and empty strings are not 0; a numeric `resets_at` in the Claude shapes is read
  as Unix seconds; a non-integral window length is treated as unknown.
- `ColorState` keeps the reference's colour names although the display is 1-bit;
  the renderer (li-z75) maps them to marks.
- `CodexBarNormalizer` and `DurationFormat` exist for test parity and have no
  production caller yet.
- `PlaceholderTests.swift` was left in place to avoid touching files other items may edit.
