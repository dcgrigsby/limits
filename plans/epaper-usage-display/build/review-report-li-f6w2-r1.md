---
schema: gc.build.review.v1
workflow:
  id: li-f6w2
  formula: build-from-convoy
methodology:
  pack: gascity
  name: review
producer:
  formula: fix-loop-base
  stage: re-review
  attempt: 1
  step: li-i10c
status: approved
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-498]
    - path: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-f6w2.md
      hash: sha256:e1740bbfe6c4ae33e3e676bd850cd230907ca71f18f9aa75292f435fca798984
    - path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-f6w2.md
      hash: sha256:caf020127140753a8d214427c7ae7590fed0dd621a85f7a19e91364b91dcf7ed
    - path: /Users/dan/limits
      hash: git:c08aff9
    - path: /Users/dan/limits/worktrees/li-498
      hash: git:bccf696
  coverage:
    - id: li-498
      status: covered
      rationale: Implemented in worktrees/li-498 (c08aff9..bccf696). Review findings F1, F2 and F3 are fixed in bccf696, each with a regression test that mirrors the reviewer's probe. F5 is fixed too, and F4 is carried to li-zd2. 204 tests pass.
---

# Re-review after fix attempt 1: build-from-convoy li-f6w2 (convoy li-v5f)

- Repair step: li-i10c (build-from-convoy.repair-review). The fix-loop-base loop ran inline: plan, apply, then re-review, in attempt 1 of 10.
- review_mode: agent, interaction_mode: interactive. No questions were asked.
- Review base: master c08aff9. Review subject: li-498 in `worktrees/li-498`, range c08aff9..bccf696. The original implementation is ea6a731, its summary is 51063aa, and the review fixes are bccf696.
- Previous report: `review-report-li-f6w2.md` (verdict changes_required, unresolved F1, F2 and F3).

## Verdict

**approved.**

Each finding the previous review left open is fixed locally in `PushPolicy.swift` and `PushCoordinator.swift`, and each fix has a test that fails on 51063aa and passes on bccf696. Nothing has been added outside the li-498 scope, and the plan has not drifted.

## Findings

| # | Severity | Finding | Status | Evidence |
|---|----------|---------|--------|----------|
| F1 | major | Lag pushes were not rate-limited and repeated while the frame stayed old. | fixed | `decide` takes the frame's `updatedAt`. `.updatedLag` fires only when the shown time lags and the offered frame does not lag, that is, when it is within `maximumUpdatedLag` of now. New table rows: re-offering the shown frame at 30:01 gives `.skip(.unchanged)`; a frame drawn 30:01 ago gives `.skip(.unchanged)`; a frame drawn exactly 30:00 ago gives `.push(.updatedLag)`. Coordinator test "Evaluating a stale frame again and again pushes it once" mirrors probe A: three `evaluate()` calls give `.skipped(.unchanged)`, then a fresh render pushes once, for 2 uploads in total, down from 4. |
| F2 | minor | A dropped first-collection trigger stayed pending and later let a content change skip the 5-minute interval. | fixed | `PushState.recordUnchanged()` clears `firstCollectionPending`, and the coordinator calls it on every `.unchanged` skip. Coordinator test "A first collection the display already shows…" mirrors probe B: h2 at +2 min now gives `.skipped(.minimumInterval(until: t0+300))`, with 1 upload. A `PushState` test covers the same sequence at the policy level. |
| F3 | minor | A trigger raised during an upload was lost when the upload succeeded. | fixed | The coordinator snapshots `state.pending` (wake, `wakeCount`, first collection) when it decides. `recordPush(…covering:)` clears only the triggers in that snapshot, and clears wake only when no newer wake arrived. Coordinator test "A wake during an upload stays pending…" mirrors probe C: after the hanging upload is released, `wakePending == true`, and the next offer of the unchanged frame gives `.pushed(.wake)`. A `PushState` test covers a second wake arriving during an upload that was decided for the first. |
| F4 | info | App-layer risks (no caller yet, NSWorkspace sleep state, no re-render before a deferred push, `PushState` not persisted). | carried to li-zd2 | Unchanged. The F1 fix makes the policy safe even if the app calls `evaluate()` after wake or at `retryAt`, but the app should still offer a fresh render there. |
| F5 | nit | `run()` had an unreachable branch. | fixed | `run()` now switches on the decision, and the switch is exhaustive. |
| F6 | info | New observation: `recordUnchanged()` also spends the first-collection trigger when the caller re-evaluates a frame from before the collection with the same hash, before it offers the fresh render. The fresh render, if its content changed, then waits for the 5-minute interval. | accepted | The coordinator's documented contract is to offer a freshly rendered frame after each collection, so this order does not occur in normal use. Recorded for li-zd2 alongside F4. Not a blocker. |

Unresolved findings: none. F4 and F6 are informational and carried to li-zd2.

API change: `PushPolicy.decide` gained a required `updatedAt:` parameter. Its only callers are `PushCoordinator` and the tests, both updated. `recordPush`'s new `covering:` parameter defaults to "everything pending now", which keeps the old behaviour for direct callers.

Fix-attempt count: 1 of 10.

### Coverage

| ID | Status |
| --- | --- |
| li-498 | covered |

## Verification

All checks ran on 2026-12-10 at about 18:35Z in `/Users/dan/limits/worktrees/li-498` at bccf696.

- `cd helper && swift build`: "Build complete!", with no warnings in `Push/`.
- `swift test`: **204 tests in 35 suites passed**, up from 199. The new tests are three coordinator regressions (F1, F2, F3) and two `PushState` tests. The "Push policy" decision table grew from 30 to 33 rows.
- The three new coordinator tests, run against the 51063aa sources in a scratch `git archive` export, all fail (11 issues), so the regressions are real. The two new `PushState` tests use the new API and could not be run against the old code.
- `git merge-tree --write-tree master bccf696`: exit 0, so the range merges cleanly. Master is still c08aff9.
- The item summary `task-li-498-summary.md` has a new "Review fixes" section, committed in bccf696.
- Integration onto master is still the mayor's job (AGENTS.md, "integrate each layer"). The head to merge is now **bccf696**, not 51063aa.
