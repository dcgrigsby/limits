---
schema: gc.build.review.v1
workflow:
  id: li-f6w2
  formula: build-from-convoy
methodology:
  pack: gascity
  name: review
producer:
  formula: build-from-convoy
  stage: review
  attempt: 1
status: changes_required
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
    - path: /Users/dan/limits
      hash: git:c08aff9
    - path: /Users/dan/limits/worktrees/li-498
      hash: git:51063aa
  coverage:
    - id: li-498
      status: covered
      rationale: Implemented and reviewed in worktrees/li-498 (c08aff9..51063aa, implementation ea6a731). Both acceptance criteria are met and 199 tests pass, but F1 (an updated-lag push has no rate limit and repeats while the frame stays old) needs a fix before integration. F2 and F3 are minor.
---

# Implementation review: build-from-convoy li-f6w2 (convoy li-v5f)

- Review step: li-ev3f (attempt 1), logical li-kmxy
- Reviewer: gc-wisp-502uw1 (gc.implementation-reviewer), 2026-12-10T18:35Z
- review_mode: agent, interaction_mode: interactive. No questions were asked and no code was changed. Ambiguity is recorded below.
- Review base: master c08aff9.
- Review subject: li-498 "Push policy and coordinator", read from its detached worktree `worktrees/li-498` as `implementation-summary-li-f6w2.md` directs. The range is c08aff9..51063aa: implementation ea6a731, plus summary commit 51063aa.
- Previous review reports: `review-report.md` (li-4c6), `review-report-li-ma7c.md`, `review-report-li-55wq.md` and `review-report-li-0sl4.md`.

## Verdict

**changes_required.**

li-498 matches the plan's "Data flow" step 3 and meets both acceptance criteria:

- The decision table covers every trigger and the 5-minute boundary, with 4:59 skipping and 5:00 pushing.
- No decision is made while the Mac is asleep.

The code is clear, the tests are thorough, and the full suite passes in a clean export.

One defect should be fixed before the work reaches master. That is F1: the "Updated" lag trigger has no rate limit and does not check that the push actually reduces the lag. A probe showed three back-to-back full refreshes on three `evaluate()` calls. F2 and F3 are small state-bookkeeping gaps of the same kind. Each finding is local to `PushPolicy.swift` and `PushCoordinator.swift` and can be fixed and tested there, so this is fix-loop work. Nothing here needs the human.

## Findings

| # | Severity | Finding | Evidence | Fix handoff |
|---|----------|---------|----------|-------------|
| F1 | major | Lag pushes are not rate-limited and can repeat with no end. `decide` sets `lagging` from `state.shownUpdatedAt` alone. `.updatedLag`, like `.wake` and `.firstCollection`, is exempt from the minimum interval. When the latest frame's own `updatedAt` is more than 30 minutes old, `recordPush` writes that same old time back into `shownUpdatedAt`. The display stays "lagging", so every later `evaluate()` or re-offer of that frame does another full refresh. This happens when collections keep failing and the app keeps re-evaluating, when the caller follows `.busy` or `retryAt` with `evaluate()`, or when wake is handled with `evaluate()` instead of a fresh render. It costs e-paper wear, battery and BLE time, and the screen does not improve. | Probe A in a clean export of 51063aa: offer frame h1 at t0, advance 31 min, then call `evaluate()` three times. The result was `pushed("Updated" time behind)` ×3, for 4 uploads in total. `PushPolicy.swift`, `decide`: `lagging = state.shownUpdatedAt.map { abs(now - $0) > maximumUpdatedLag }`, and the minimum-interval check applies only when `trigger == .contentChanged`. | fix-loop: pass the frame's `updatedAt` into `decide`, or as part of a frame value. Treat lag as a trigger only when pushing would reduce it, that is, when the frame's `updatedAt` is newer than `shownUpdatedAt` and itself within `maximumUpdatedLag` of `now`. Optionally also apply the minimum interval to `.updatedLag`. Add decision-table rows and a coordinator test: evaluating a stale frame twice uploads at most once. |
| F2 | minor | A first-collection trigger that was dropped stays pending, and it later lets a content change skip the 5-minute interval. When the display already shows the hash, `decide` drops `.firstCollection`, but `firstCollectionPending` is cleared only by a successful push. The next change of content is then labelled `.firstCollection` and pushed at once, even inside 5 minutes of the last push. | Probe B: push h1 before any collection, `collectionFinished(success: true)`, offer h1 at +1 min (`skipped(unchanged)`), then offer h2 at +2 min. The result was `pushed(after the first collection)`, a second push 2 minutes after the first. | fix-loop: clear `firstCollectionPending` when the frame offered after the first collection already matches `lastPushedHash`. The coordinator can do this on an `.unchanged` skip, or `PushState` can do it in a `recordSkip`. Alternatively, count the trigger only on the first decision after `recordCollection`. Add a decision-table or coordinator test for this sequence. |
| F3 | minor | A trigger raised during an upload is lost when that upload succeeds. `recordPush` clears `wakePending` and `firstCollectionPending` without checking whether they were set after the upload was decided. If the Mac wakes while a pre-sleep upload is still running (F4 in the item summary: uploads are not cancelled at sleep), the success clears the wake. An unchanged frame after wake is then skipped, and the display keeps showing the pre-sleep "Updated" time until the 30-minute lag fires. | Probe C: a hanging upload of h1, then `systemDidWake()`, release the upload, then offer h1 at +1 min. The result was `skipped(unchanged)`, with `wakePending == false` and 1 upload. | fix-loop: take a snapshot of the pending triggers (or a generation counter) when the decision is made, and have `recordPush` clear only the triggers that the pushed decision covered. Add a coordinator test that uses `StubUploader.hang`. |
| F4 | info | The item summary's remaining risks are accurate and are left to li-zd2, the menu-bar app: nothing calls the coordinator yet; `isAsleep` must come from NSWorkspace will-sleep and did-wake; there is no re-render before a deferred push; `PushState` is not persisted. | `task-li-498-summary.md`, "Remaining Risks". | Carry into li-zd2. The app should offer a freshly rendered frame, not call `evaluate()`, after wake and at `retryAt`. That is also what keeps F1 from triggering. |
| F5 | nit | `PushCoordinator.run()` has a branch that cannot be reached: after `guard case .push`, the `else` path returns `.noFrame` when the decision is not `.skip`. A `switch` on `decision` would make it exhaustive. | `PushCoordinator.swift`, in `run()`. | Optional, during the F1 fix. |

Unresolved findings: F1, F2 and F3, all fix-loop scope. F4 is carried to li-zd2, and F5 is optional.

Drift observations: there is no plan drift. The files sit in `helper/Sources/LimitsCore/Push/` as the plan's layout lists. The triggers, the 5-minute and 30-minute thresholds, the never-while-asleep rule and the full refresh all match "Data flow" step 3 and the li-498 bead. Choices the implementer made beyond the plan, all recorded in the item summary and all reasonable:

- the minimum interval runs from when a push was decided, not when its upload ended;
- a failed attempt makes every trigger wait 5 minutes;
- a security refusal blocks pushes until `clearBlock()` or `forgetDisplay()`;
- the lag is measured in both directions;
- a first-collection push is dropped when the display already shows that hash (F2 is a defect in this choice).

Unresolved ambiguity: li-498 is marked `covered` because the work is implemented and meets its acceptance criteria. The verdict is still `changes_required` because of F1. The review subject is in a detached worktree, not on master, as the implementation summary states, so the mayor integrates it after the fix loop.

Fix-attempt count: 0. No review-fix loop has run for li-f6w2.

### Coverage

| ID | Status |
| --- | --- |
| li-498 | covered |

## Verification

All checks ran on 2026-12-10 at about 18:31Z, in a clean `git archive 51063aa` export in the session scratchpad. The worktree was not touched.

- `cd helper && swift build`: "Build complete!"
- `swift test`: 199 tests in 35 suites passed, including the "Push policy" decision table (30 rows) and the "Push coordinator" scenarios.
- Probes: one extra test file, `ReviewProbeTests.swift`, existed only in the scratch export and was not committed. `swift test --filter ReviewProbe` ran 3 tests, and each printed the outcome cited in the Findings table: probe A for F1, probe B for F2 and probe C for F3.
- `git -C worktrees/li-498 status --short`: clean. HEAD is 51063aa.
- `git merge-base --is-ancestor ea6a731 master`: exit 1, so the commit is not on master yet. `git merge-tree --write-tree master 51063aa`: exit 0, so it merges without conflicts.
- `ODUploadError.isSecurityRefusal` exists in `ODUploader.swift:117`, and `ODUploader` conforms to `PushUploading` without changes.
- `DisplayState.now` is the draw time (`DisplayState.swift:25-27`), so frames from a normal render have a fresh `updatedAt`. F1 needs a caller that re-evaluates an old frame, and the coordinator's own API invites that through `.busy` and `retryAt`.
