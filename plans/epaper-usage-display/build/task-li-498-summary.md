---
schema: gc.build.implementation-summary.v1
title: "li-498: Push policy and coordinator"
workflow:
  id: li-3hfm
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-498
step_bead: li-m1c6
worktree: /Users/dan/limits/worktrees/li-498
base_revision: c08aff9
implementation_commit: ea6a7310c20a6763fbd6007a4df4b1bc29996c76
created_at: "2026-12-10T18:26:17Z"
trace:
  upstream:
    - path: beads/li-498
      hash: "bead:li-498"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, AC-001, AC-002]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:c08aff9"
    - path: helper/Sources/LimitsCore/Push/PushPolicy.swift
      hash: "sha256:86bdc456eb5416d667f552eb557c23de6ca32fb7ff77ddfb3002f02118e51fd7"
    - path: helper/Sources/LimitsCore/Push/PushCoordinator.swift
      hash: "sha256:e8ff4c9ced1e67fff7372d38afcb94f7ac1839267fbf026c5e76a8802f8b8e03"
    - path: helper/Tests/LimitsCoreTests/PushPolicyTests.swift
      hash: "sha256:41165f8bda3e53d2e41f9d8e8fc47cf4ffd745fa02642eea561d67cf5f6c9131"
    - path: helper/Tests/LimitsCoreTests/PushCoordinatorTests.swift
      hash: "sha256:6dc12744eb684a8e669e382d6f9c294381a8e93ba3a8e8daed18ee1ccdcb794c"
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
---

# li-498: Push policy and coordinator

## Summary

This change adds `PushPolicy` and `PushCoordinator` in `helper/Sources/LimitsCore/Push/`. Together they implement step 3, "Push", of the plan's data flow, on top of li-z75's content hash and li-eg8's `ODUploader`.

- **`PushPolicy`** is a pure function. It takes the frame's content hash, the time, whether the Mac is asleep and a `PushState`, and returns `.push(trigger, refresh: .full)` or `.skip(reason)`.
- **`PushState`** records what the display shows: the last push time, the hash, the shown "Updated" time, the last failure, the pending wake and first-collection triggers, and a security block.
- **`PushCoordinator`** is an actor. It takes the clock (`now`) and the sleep state (`isAsleep`) as injected closures. It keeps the latest `PushFrame` and uploads one frame at a time through `PushUploading`, a protocol that `ODUploader` now conforms to.

## Intended Behavior

| Trigger | Rule |
| --- | --- |
| Content changed (`contentChanged`) | The hash differs from the hash on the display, or nothing has been pushed yet. It must be at least 5 minutes since the last successful push. |
| Wake (`wake`) | Pushes the next frame after `systemDidWake()` without waiting for the 5 minutes, even if the content is unchanged. |
| First collection (`firstCollection`) | The first successful collection since launch pushes without waiting for the 5 minutes. It is dropped when the display already shows that exact hash. |
| "Updated" lag (`updatedLag`) | Pushes when the shown "Updated" time is more than 30 minutes from now. |

- **Precedence:** when several triggers apply, the decision names wake first, then first collection, then content change, then lag.
- **Sleep:** while `isAsleep()` is true, no decision is made (`.skip(.asleep)`) and pending triggers wait.
- **Failures:** after a failed attempt, every trigger waits 5 minutes from that attempt (`.skip(.retryWait(until:))`), and pending triggers stay pending.
- **Security refusals:** a claim-mode, claimed or encrypted refusal (`ODUploadError.isSecurityRefusal`) blocks every push until `clearBlock()` or `forgetDisplay()`, so there is no retry loop.
- **Refresh:** v1 always uses `.full`.
- **Timing:** the 5-minute interval is measured from when a push was decided, not when its upload ended, so a 5-minute collector does not miss every other cycle. If the clock moves backwards, the interval does not hold pushes back.
- **Retries:** `.minimumInterval` and `.retryWait` skips carry `retryAt`. The coordinator sets no timers: the caller may call `evaluate()` at that time, or else the next collection asks again.
- **One upload at a time:** a frame offered during an upload returns `.busy` and is kept as the latest frame.

Ambiguities recorded, because headless mode cannot ask:

- The first-collection push is dropped when the display already shows that hash, to avoid two full refreshes in a row at launch.
- Lag is compared in both directions: a shown time more than 30 minutes in the future also pushes.

## Changed Files

- `helper/Sources/LimitsCore/Push/PushPolicy.swift` (new): `PushTrigger`, `PushSkipReason`, `PushDecision`, `PushState` and `PushPolicy`.
- `helper/Sources/LimitsCore/Push/PushCoordinator.swift` (new): `PushFrame`, `PushUploading` (and `ODUploader`'s conformance), `PushOutcome` and `PushCoordinator`.
- `helper/Tests/LimitsCoreTests/PushPolicyTests.swift` (new): the decision table, with 30 rows covering every trigger, the 5-minute boundary (4:59 skips, 5:00 pushes), the 30-minute lag boundary, sleep for every trigger, failures, blocks and a backwards clock. A test checks that every trigger appears in the table.
- `helper/Tests/LimitsCoreTests/PushCoordinatorTests.swift` (new): a scenario through launch, first collection, the minimum interval, lag, sleep and wake; never pushing while asleep with every trigger pending; the failure retry; the security block; one upload at a time; and an end-to-end run with `ODUploader` over `FakeTransport`, checking that the last write is a full-refresh END.

## Verification

- **First verification command:** `cd helper && swift test --filter Push`. It first failed with 1 test and 2 issues, because the scenario test expected the lag measured from the wrong frame's "Updated" time. After the test was fixed, the result was **pass**: 14 tests in 2 suites, with 30 decision-table cases.
- **Final proof command:** `cd helper && swift build && swift test` from `/Users/dan/limits/worktrees/li-498`. Result: **pass**. The build completed with no warnings in the new files, and 199 tests in 35 suites passed.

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

The IDs map to these requirements:

- **REQ-001:** push on a hash change at least 5 minutes after the last push.
- **REQ-002:** push right after wake.
- **REQ-003:** push after the first successful collection.
- **REQ-004:** push when the "Updated" time is more than 30 minutes behind.
- **REQ-005:** never push while asleep.
- **REQ-006:** always a full refresh in v1.
- **REQ-007:** the clock and sleep state are injected.
- **AC-001:** the decision-table tests cover every trigger and the 5-minute interval.
- **AC-002:** no decision is made while asleep.

## Remaining Risks

- **Not wired into the app:** nothing in the app uses the coordinator yet. The app layer must:
  - answer `isAsleep` from the `NSWorkspace` will-sleep and did-wake notifications;
  - call `systemDidWake()` and `collectionFinished(success:)`;
  - offer a freshly rendered frame after each collection and after wake.
- **Stale "Updated" time on deferred pushes:** `evaluate()` pushes the latest frame as it was offered, so a deferred push shows that frame's "Updated" time, which may be up to 5 minutes old. Re-rendering before a deferred push would fix this. The lag rule then measures from that older time.
- **Uploads are not cancelled at sleep:** an upload already running when the Mac goes to sleep is not cancelled by the coordinator.
- **State is not persisted:** `PushState` lives only in memory. After a restart, the first frame is treated as changed and pushed.

## Review fixes (build-from-convoy li-f6w2, repair step li-i10c, attempt 1)

The review (`review-report-li-f6w2.md`) asked for fixes to F1, F2 and F3. F5 was fixed along the way. F4 is still carried to li-zd2.

- **F1, lag pushes repeating:** `PushPolicy.decide` now takes the frame's `updatedAt`. Lag is a trigger only when the shown time is more than 30 minutes off and the offered frame is itself within 30 minutes of now, because pushing anything older would not end the lag. Re-evaluating an old frame now skips as `.unchanged` and does not cause a full refresh on every call. New decision-table rows cover the frame already shown, a frame 30:01 old, and a frame exactly 30:00 old.
- **F2, first-collection trigger left pending:** `PushState.recordUnchanged()` spends the trigger. The coordinator calls it on every `.unchanged` skip, so a later content change waits for the 5-minute interval.
- **F3, trigger lost during an upload:** `PushState.pending` takes a snapshot when the push is decided, and `recordPush(…covering:)` clears only the triggers in that snapshot. `wakeCount` keeps a second wake that arrives during an upload decided for the first one. Without a snapshot, `recordPush` covers everything pending, as before.
- **F5:** `PushCoordinator.run()` now uses an exhaustive `switch` on the decision.

Regression tests: three coordinator scenarios that mirror review probes A, B and C, plus two `PushState` tests. `cd helper && swift build && swift test` passed with 204 tests in 35 suites.
