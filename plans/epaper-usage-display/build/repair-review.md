---
schema: gc.build.repair.v1
workflow:
  id: li-4c6
  formula: build-from-convoy
producer:
  stage: repair-review
  step: li-7ig
status: blocked
review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report.md
review_verdict: blocked
review_fix_formula: fix-loop-base
review_fix_attempts: 0
max_iterations: 10
restart_entrypoint: build-from-review
---

# Repair-review: li-4c6 (convoy li-v5f)

Not attempted. The review verdict is **blocked**, not changes_required, and no
implementation exists on the review base (master 0835c87): drain li-61u failed
all 12 items. fix-loop-base has no implementation evidence to repair against,
so no fix attempts were run (0 of 10).

Unresolved findings: F1, F2, F3, F4 (see review report).

Root cause (from the review report): the rig has no `.gc/scripts`, so the
implement gates resolving `.gc/scripts/checks/build-artifact-valid.sh` are
quarantined (review step li-agd failed the same way). The worktree commits for
li-dzk (af9467f) and li-56s (60b3f64) are not on master.

Restart: after the rig's `.gc/scripts` gap is fixed, restart from
`build-from-convoy` (implementation must run first), then `build-from-review`.
