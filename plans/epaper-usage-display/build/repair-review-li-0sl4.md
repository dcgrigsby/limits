---
schema: gc.build.repair.v1
workflow:
  id: li-0sl4
  formula: build-from-convoy
producer:
  stage: repair-review
  step: li-gr23
status: blocked
review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-0sl4.md
review_verdict: blocked
review_fix_formula: fix-loop-base
review_fix_attempts: 0
max_iterations: 10
restart_entrypoint: build-from-review
---

# Repair-review: li-0sl4 (convoy li-v5f)

Not attempted. The review verdict is **blocked**, not changes_required. This run
added no implementation to the review base (master a2f6dcc), so fix-loop-base has
nothing to repair. No fix attempts were run (0 of 10).

Unresolved findings: F1, F2 (see the review report).

Root cause (from the review report): drain li-a85u, left by the earlier run li-9lx0,
is closed but still has `gc.drain_state=expanded`. It therefore still holds
exclusive reservations on convoy members. The new drain li-0o4z failed with
`exclusive_reservation_conflict` on li-hqm before any row started, so all 9 open
items (li-hqm, li-rbm, li-zuc, li-z75, li-an0, li-eg8, li-498, li-v28, li-qx6)
stayed pending.

Restart (mayor/human, outside fix-loop scope):
1. Release li-a85u's stale reservations by setting its drain_state to a terminal
   value or clearing the reservation with the gascity tooling.
2. Move worktrees/li-z75 onto current master
   (`git -C worktrees/li-z75 checkout --detach master`), as AGENTS.md step 5 says.
3. Relaunch `build-from-convoy` on li-v5f with the same --var set (see tasks.md).
   It must run the implementation before `build-from-review` can approve.
