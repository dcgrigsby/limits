---
schema: gc.build.repair.v1
workflow:
  id: li-55wq
  formula: build-from-convoy
producer:
  stage: repair-review
  step: li-2lm0
status: blocked
review_report_path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-55wq.md
review_verdict: blocked
review_fix_formula: fix-loop-base
review_fix_attempts: 0
max_iterations: 10
restart_entrypoint: build-from-review
---

# Repair-review: li-55wq (convoy li-v5f)

Not attempted. The review verdict is **blocked**, not changes_required. No
finding is a code defect that fix-loop-base could repair, so no fix attempts
were run (0 of 10).

The two passed items, li-dzk (0c991a3, worktree head f961009) and li-56s
(0324d21, worktree head 7133c2e), were approved in review and need no changes.
The other 10 items have no implementation.

Unresolved findings (see review report): F1, F2, F3.

- F1: 10 of 12 items are unimplemented (drain li-a9iw failed).
- F2: the passed work is not on master. Rechecked at this step: master is
  192caeb, and `git merge-base --is-ancestor` returns 1 for both 0c991a3 and
  0324d21.
- F3: a `separate` drain with `push=false` never integrates a passed item, so
  dependents start from master without `helper/`.

Restart:

1. Human: merge li-dzk (f961009) and li-56s (7133c2e) into master. The
   reviewer confirmed that `git merge-tree --write-tree f961009 7133c2e` merges
   cleanly. Then run `cd helper && swift build && swift test`, and
   `cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay`.
2. Re-run `build-from-convoy` on li-v5f. The drain should start at li-40j and
   li-z75.
3. Then run `build-from-review`.

Expect to integrate by hand between dependency layers until F3 is fixed in the
formula.
