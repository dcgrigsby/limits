---
schema: gc.build.repair.v1
workflow:
  id: li-f6w2
  formula: build-from-convoy
producer:
  stage: repair-review
  step: li-i10c
status: approved
review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-f6w2.md
final_review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-f6w2-r1.md
review_verdict: approved
review_fix_formula: fix-loop-base
review_fix_attempts: 1
max_iterations: 10
---

# Repair-review: li-f6w2 (convoy li-v5f)

Approved after 1 of 10 fix attempts. fix-loop-base ran inline in this step: plan, apply fixes, re-review.

| Attempt | Fixed | Commit | Verification | Verdict | Report |
|---------|-------|--------|--------------|---------|--------|
| 1 | F1, F2, F3, F5 | bccf696 in `worktrees/li-498` | `swift build && swift test`: 204 tests passed. The 3 new coordinator regressions fail on 51063aa. | approved | `review-report-li-f6w2-r1.md` |

- F1: lag pushes happen only when the offered frame ends the lag, so evaluating a stale frame again no longer refreshes the panel.
- F2: an `.unchanged` skip spends a pending first-collection trigger.
- F3: a push clears only the triggers that were pending when it was decided, using a `wakeCount` snapshot.
- F5: `run()` uses an exhaustive switch.
- F4 and F6 (new and informational) are carried to li-zd2. The app should offer a fresh render after wake, at `retryAt` and after each collection.

Integration (mayor, per AGENTS.md): merge the li-498 worktree head **bccf696** into master. `git merge-tree --write-tree master bccf696` is clean.
