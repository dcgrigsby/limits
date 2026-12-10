---
schema: gc.build.implementation-summary.v1
title: "li-5ey0: fix race in Collector concurrentAndInFlight test"
workflow:
  id: li-s7uur
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-5ey0
step_bead: li-ishds
worktree: /Users/dan/limits/worktrees/li-5ey0
base_revision: fc25544
implementation_commit: 493da31193b40baffd8b6c05037c4e878ba8f425
created_at: "2026-12-10T19:20:00Z"
trace:
  upstream:
    - path: beads/li-5ey0
      hash: "bead:li-5ey0"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, AC-001, AC-002]
    - path: helper/Tests/LimitsCoreTests/CollectorTests.swift
      hash: "sha256:8daf418b21323a807b8360dc6d617bf4b2a84af61a12c9ae9606870790fd3f9c"
  coverage:
    - id: REQ-001
      status: covered
    - id: REQ-002
      status: covered
    - id: REQ-003
      status: covered
    - id: REQ-004
      status: covered
    - id: AC-001
      status: covered
    - id: AC-002
      status: covered
---

# li-5ey0: fix race in Collector concurrentAndInFlight test

## Summary

The test "providers run concurrently, and one still running is not called again" started its overlapping `collect()` as soon as the fast provider ("claude") had been *called*. At that point its result might not yet have been recorded, so the collector could still list "claude" as in flight and report `.inFlight` instead of `.collected`. On base `fc25544` the original test failed 8 of 10 runs here.

The fix is only in the test:

- `FakeProvider` takes an optional `returned` continuation and yields to it just before `fetch` returns.
- The test waits for the fast provider's first `fetch` to return. It then waits until `SnapshotStore` holds the "claude" snapshot. `Collector.record` removes the in-flight entry and writes the store in the same synchronous step on the actor, so once the snapshot exists, "claude" is no longer in flight. A signal from the provider alone would not be enough, because the actor records the result after `fetch` returns, and an overlapping call can run in between.
- It still waits for the slow provider ("codex") to be called. That provider stays gated until the test releases it.

`Collector` is unchanged. No sleeps were added. Every original assertion is kept, and `fast.callCount == 2` after the overlap was added.

## Intended Behavior

| Area | Behavior |
| --- | --- |
| Synchronisation | The overlapping `collect` starts only after the fast provider's first result has been recorded and while the slow provider is still blocked at its gate. |
| Assertions | The overlap reports `codex` as `.inFlight` and `claude` as `.collected`. Slow is called once and fast twice. After the gate is released, the first collection reports both as `.collected`. |
| Collector | No change to its semantics: a provider whose call is still running is not called again. |

## Changed Files

| File | Change |
| --- | --- |
| `helper/Tests/LimitsCoreTests/CollectorTests.swift` | `FakeProvider` gets a `returned` completion signal. `concurrentAndInFlight` waits for that signal and then for the recorded snapshot before it overlaps, and also checks the call counts. |
| `plans/epaper-usage-display/build/task-li-5ey0-summary.md` | This summary. |

## Coverage

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| AC-001 | covered |
| AC-002 | covered |

- REQ-001: The test waits until the fast provider's first collection has completed before the overlapping collect runs.
- REQ-002: The slow provider stays gated during the overlap.
- REQ-003: The assertions were not weakened (one was added), and no sleeps were added.
- REQ-004: Collector semantics are unchanged (no `helper/Sources` diff).
- AC-001: `swift test --filter Collector` passes 30 times in a row.
- AC-002: The full `swift test` passes.

## Verification

- Control (original test, base `fc25544`): `cd helper && for i in $(seq 1 10); do swift test --filter Collector; done` gave **8/10 failures**, which reproduces the race.
- First verification command: `cd helper && swift build --build-tests && swift test --filter Collector` **passed** (12 tests in 3 suites).
- Stress: `cd helper && for i in $(seq 1 30); do swift test --filter Collector || exit 1; done` **passed**, 0/30 failures.
- Final proof command: `cd helper && swift test` **passed** with exit 0 (216 tests in 38 suites, plus 26 tests in 4 suites).

## Remaining Risks

- The wait for the store is a `Task.yield()` poll, like the test's existing wait on `callCount`, and has no timeout. If the collector stopped recording results, the test would hang instead of failing. Collector already behaved this way before the change.
- The test relies on `Collector.record` removing the in-flight entry before it writes the store, in a single step on the actor. If `Collector` is restructured, this test's synchronisation needs another look.
