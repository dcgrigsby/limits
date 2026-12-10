---
schema: gc.build.repair.v1
workflow:
  id: li-ma7c
  formula: build-from-convoy
producer:
  stage: repair-review
  step: li-kdn3
status: blocked
review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-ma7c.md
review_verdict: blocked
review_fix_formula: fix-loop-base
review_fix_attempts: 0
max_iterations: 10
restart_entrypoint: build-from-review
---

# Repair-review: li-ma7c (convoy li-v5f)

Not attempted. The review verdict is **blocked**, not changes_required, and no
implementation exists on the review base (master e9a0ca5): drain li-98vx failed
all 12 items. fix-loop-base has no implementation evidence to repair against,
so no fix attempts were run (0 of 10).

Unresolved findings: F1, F2 (see review report).

Root cause (from the review report): exec gates run by the control dispatcher
have no HOME, so `.gc/scripts/pack-dir.sh` globs `/.gc/cache/repos/...` and the
gate wrapper fails ("gascity pack scripts not found under ~/.gc/cache/repos").
The li-dzk implement gate failed 3/3, its source anchor stayed open, and the 11
dependent items hit source_anchor_not_ready. The review gate (li-5vnz) failed
3/3 the same way. As of this step pack-dir.sh is still unfixed (line 3 uses
bare `$HOME`).

Restart: after pack-dir.sh falls back when HOME is unset (e.g.
`GCH="${GC_HOME:-${HOME:-$(eval echo "~$(id -un)")}/.gc}"`), re-run
`build-from-convoy` on li-v5f (implementation must run first), then
`build-from-review`.
