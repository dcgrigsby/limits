---
schema: gc.build.implementation-summary.v1
workflow:
  id: li-ma7c
  formula: build-from-convoy
producer:
  stage: prepare-review
  step: li-bq7y
  session: gc-wisp-v37xj
written: 2026-12-10T02:05Z
status: failed
drain:
  control: li-98vx
  policy: separate
  formula: do-work
  state: failed
  items: 12
  passed: 0
review_base: master e9a0ca5 (no implementation commits)
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-dzk, li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-56s, li-an0, li-eg8, li-498, li-v28, li-qx6]
  previous_runs:
    - root: li-4c6
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary.md
    - root: li-3sm
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-3sm.md
---

# Implementation summary: build-from-convoy li-ma7c (convoy li-v5f)

This is the third run. The earlier runs were li-4c6 (`implementation-summary.md`)
and li-3sm (`implementation-summary-li-3sm.md`). The base commit e9a0ca5 tracks
`.gc/scripts`, so worktrees now carry the gate wrappers, which fixes the li-3sm
worktree-path failure. The gate still fails, though, for a new reason given below.

## Result: no reviewable implementation

Drain li-98vx ended with `gc.drain_state=failed`. All 12 items failed
(outcome_kind=fail, item_outcome_fail), and every member bead is still open. Master
(e9a0ca5) has no implementation commits, so the review suffix has no code on the
base branch to review.

| # | Member | Item root | What happened | Evidence |
|---|--------|-----------|---------------|----------|
| 0 | li-dzk | li-w5q3 | prepare-worktree li-98pe **passed**. Implement attempts li-540k, li-ntbj and li-kvzk each **passed**, but the gate failed all 3 times, so ralph li-nkpo closed fail at 3/3. close-source-anchor li-u8ue failed with upstream_implement_failed, and the anchor was left open. | `worktrees/li-dzk` (detached) has implementation commit 5348585 and HEAD fb983fe (summary, attempt 3). Neither is on master. Summary: `worktrees/li-dzk/plans/epaper-usage-display/build/task-li-dzk-summary.md` (sha256:c1d6518e…f8d0). The validator exited 0 with HOME set. |
| 1 | li-40j | li-gji3 | prepare-worktree li-t3x1 failed with source_anchor_not_ready. Implement failed. | none |
| 2 | li-hqm | li-1ooq | prepare-worktree li-jjq0 failed with source_anchor_not_ready (li-40j ← li-dzk). Implement failed. | none |
| 3 | li-rbm | li-wlc6 | prepare-worktree li-5ltm failed with source_anchor_not_ready. Implement failed. | none |
| 4 | li-zuc | li-tzgt | prepare-worktree li-s3d6 failed with source_anchor_not_ready. Implement failed. | none |
| 5 | li-z75 | li-7amj | prepare-worktree li-nexh failed with source_anchor_not_ready. Implement failed. | none |
| 6 | li-56s | li-kf8j | prepare-worktree li-hy47 failed with source_anchor_not_ready. Implement failed. | Commit 60b3f64 from an earlier run is still in `worktrees/li-56s` (detached). This run did not adopt it. |
| 7 | li-an0 | li-p4gb | prepare-worktree li-09sa failed with source_anchor_not_ready. Implement failed. | none |
| 8 | li-eg8 | li-zsry | prepare-worktree li-s1sp failed with source_anchor_not_ready. Implement failed. | none |
| 9 | li-498 | li-dmmb | prepare-worktree li-inwo failed with source_anchor_not_ready. Implement failed. | none |
| 10 | li-v28 | li-bmto | prepare-worktree li-2ykx failed with source_anchor_not_ready. Implement failed. | none |
| 11 | li-qx6 | li-25lq | prepare-worktree li-eupa failed with source_anchor_not_ready. Implement failed. | none |

## Root cause

The controller dispatcher runs exec gates without `HOME` in their environment. The
gate wrapper `.gc/scripts/checks/build-artifact-valid.sh` calls
`.gc/scripts/pack-dir.sh`, which globs `"$HOME"/.gc/cache/repos/*/gascity/assets/scripts`.
With HOME unset, that glob becomes `/.gc/...` and matches nothing. All three gate
attempts in li-nkpo failed this way:

```
gate wrapper: gascity pack scripts not found under ~/.gc/cache/repos
```

As a result the li-dzk source anchor was never closed. Every other item depends on
li-dzk, directly or through other items, so each one failed prepare-worktree with
source_anchor_not_ready, and then implement failed with work_dir_missing. On
2026-12-10 at 02:05Z, `pack-dir.sh` was still unpatched in the rig root.

## What the review suffix should do

- Review subject: none. No implementation from this run is on master.
- If review runs, it should report **blocked**, not changes_required. fix-loop-base
  has no implementation evidence to repair against.
- The review and finalize gates use the same `.gc/scripts` wrappers, so they will
  fail the same way under a HOME-less dispatcher.

## Restart

1. Fix `.gc/scripts/pack-dir.sh` so it works without HOME, then commit it to master.
   For example: `GCH="${GC_HOME:-${HOME:-$(eval echo "~$(id -un)")}/.gc}"`, then glob
   under `$GCH`. To verify, run
   `env -i PATH=/usr/bin:/bin GC_BEAD_ID=<step> bash .gc/scripts/checks/build-artifact-valid.sh`.
2. Re-run build-from-convoy against li-v5f. li-dzk commit 5348585 has already been
   verified (`swift build` and `swift test`) and can be adopted.
