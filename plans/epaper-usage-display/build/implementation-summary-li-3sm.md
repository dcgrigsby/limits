---
schema: gc.build.implementation-summary.v1
workflow:
  id: li-3sm
  formula: build-from-convoy
producer:
  stage: prepare-review
  step: li-5m9
  session: gc-wisp-dnhc6
written: 2026-12-10T01:36Z
status: failed
drain:
  control: li-0ba
  policy: separate
  formula: do-work
  state: failed
  items: 12
  passed: 0
review_base: master 3e124c2 (no implementation commits)
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-dzk, li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-56s, li-an0, li-eg8, li-498, li-v28, li-qx6]
  previous_run:
    root: li-4c6
    summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary.md
---

# Implementation summary: build-from-convoy li-3sm (convoy li-v5f)

This is the second run. The first run was li-4c6, and its summary is
`implementation-summary.md`. That run failed because the rig had no `.gc/scripts`.
The rig now has `/Users/dan/limits/.gc/scripts/checks/`, but the gate still fails, for
the reason given below.

## Result: no reviewable implementation

Drain li-0ba ended with `gc.drain_state=failed`. All 12 items failed
(outcome_kind=fail, item_outcome_fail), and every member bead is still open. Master
(3e124c2) has no implementation commits. The review suffix has no code subject to
review on the base branch.

| # | Member | Item root | What happened | Evidence |
|---|--------|-----------|---------------|----------|
| 0 | li-dzk | li-smtn | Implement li-384b **passed**, but the gate li-qdyj was quarantined (control_dispatch_error). close-source-anchor li-xnpf failed (upstream_implement_failed), so the anchor was left open. | Commits af9467f and d13574d (summary) are in `worktrees/li-dzk` (detached). Summary: `worktrees/li-dzk/plans/epaper-usage-display/build/task-li-dzk-summary.md` (sha256:c0c7ee2a…7b15). `swift build` and `swift test` passed, per li-384b. |
| 1 | li-40j | li-cpvf | prepare-worktree li-6g6k failed with source_anchor_not_ready (blocked by li-dzk). 3 implement attempts failed with work_dir_missing. | none |
| 2 | li-hqm | li-cma6 | prepare-worktree li-ph19 failed with source_anchor_not_ready. Implement failed. | none |
| 3 | li-rbm | li-btyi | prepare-worktree li-i9ov failed with source_anchor_not_ready (li-40j ← li-dzk). Implement failed. | none |
| 4 | li-zuc | li-jhcz | prepare-worktree li-ried failed with source_anchor_not_ready (li-40j ← li-dzk). Implement failed. | none |
| 5 | li-z75 | li-hnr7 | prepare-worktree li-kgg2 failed with source_anchor_not_ready. Implement failed. | none |
| 6 | li-56s | li-m0jd | prepare-worktree li-0eba failed with source_anchor_not_ready (blocked by li-dzk). Implement li-m04x failed 3 of 3 attempts. | Commit 60b3f64 from the earlier run is still in `worktrees/li-56s` (detached). Its summary is `worktrees/li-56s/plans/epaper-usage-display/build/task-li-56s-summary.md`. This run did not adopt either. |
| 7 | li-an0 | li-7cpq | prepare-worktree li-81bo failed with source_anchor_not_ready. Implement failed. | none |
| 8 | li-eg8 | li-uz2c | prepare-worktree li-zl3w failed with source_anchor_not_ready. Implement failed. | none |
| 9 | li-498 | li-sgk8 | prepare-worktree li-y2f7 failed with source_anchor_not_ready. Implement failed. | none |
| 10 | li-v28 | li-q05g | prepare-worktree li-t7dj failed with source_anchor_not_ready. Implement failed. | none |
| 11 | li-qx6 | li-85fw | prepare-worktree li-c43q failed with source_anchor_not_ready (li-zuc ← li-40j ← li-dzk). Implement failed. | none |

## Root cause

The gate's check path is relative: `.gc/scripts/checks/build-artifact-valid.sh`. The
controller resolves that path against the item's **work_dir**, which is the worktree,
and not against the rig root:

```
resolving gate condition path: lstat /Users/dan/limits/worktrees/li-dzk/.gc: no such file or directory
```

`.gc/` is gitignored (commit 3e124c2), so new worktrees never contain it. The gate
for li-dzk was quarantined even though its implementation and summary were valid.
As a result the li-dzk source anchor was never closed. Every other item depends on
li-dzk, directly or through other items, so each one failed prepare-worktree with
source_anchor_not_ready, and then implement failed with work_dir_missing.

## What the review suffix should do

- Review subject: none. No implementation from this run is on master.
- If review runs, it should report **blocked**, not changes_required. fix-loop-base
  has no implementation evidence to repair against.
- The review and finalize gates use the same relative `.gc/scripts` check path.
  They will pass only if they run with the rig root as work_dir.

## Restart

1. Make the gate check path resolve inside worktrees. Either the controller resolves
   `.gc` against the rig root, or each worktree gets `.gc/scripts` (for example, a
   symlink to `/Users/dan/limits/.gc` created by prepare-worktree).
2. Re-run build-from-convoy against li-v5f. The li-dzk worktree commits af9467f and
   d13574d already pass verification and can be adopted. li-56s commit 60b3f64 can be
   adopted or redone.
