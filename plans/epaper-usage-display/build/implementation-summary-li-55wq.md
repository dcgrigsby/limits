---
schema: gc.build.implementation-summary.v1
workflow:
  id: li-55wq
  formula: build-from-convoy
producer:
  stage: prepare-review
  step: li-q1wj
  session: gc-wisp-nyc02
written: 2026-12-10T03:25Z
status: failed
drain:
  control: li-a9iw
  policy: separate
  formula: do-work
  state: failed
  items: 12
  passed: 2
review_base: master 192caeb (no implementation commits on master)
review_subject:
  - item: li-dzk
    worktree: /Users/dan/limits/worktrees/li-dzk
    range: 192caeb..f961009
    implementation_commit: 0c991a3
    summary: /Users/dan/limits/worktrees/li-dzk/plans/epaper-usage-display/build/task-li-dzk-summary.md
    summary_hash: sha256:8b3329f7e9c244a1cb898deaf70522881aeb03ce992a5d8100129aa2818a94a8
  - item: li-56s
    worktree: /Users/dan/limits/worktrees/li-56s
    range: 192caeb..7133c2e
    implementation_commit: 0324d21
    summary: /Users/dan/limits/worktrees/li-56s/plans/epaper-usage-display/build/task-li-56s-summary.md
    summary_hash: sha256:72d6ac3164fe228f6af9dce1a5e08059db360a5520902223802cba405a794166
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
    - root: li-ma7c
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-ma7c.md
---

# Implementation summary: build-from-convoy li-55wq (convoy li-v5f)

This is the fourth run. The li-ma7c gate blocker (`pack-dir.sh` needed HOME) is
fixed on master by 0e1a5fb and 192caeb, and this run's gates passed. The upstream
artifacts have the same hashes as in li-ma7c.

## Result: 2 of 12 items passed, nothing integrated

Drain li-a9iw ended with `gc.drain_state=failed`: 2 items passed and 10 failed.
The two items that passed (li-dzk and li-56s) are closed, but their commits exist
only in detached worktrees. Master (192caeb) has no implementation commits. The
other 10 members are still open.

| # | Member | Item root | Outcome | What happened |
|---|--------|-----------|---------|---------------|
| 0 | li-dzk | li-kquy | **pass** | Swift package skeleton, licence, CI. Commit 0c991a3 plus summary commits up to f961009, in `worktrees/li-dzk` (detached). Not on master. |
| 1 | li-40j | li-x35a | fail | prepare-worktree li-2k4c failed with `dependency_not_integrated`: li-dzk is closed pass, but 0c991a3 is not an ancestor of master 192caeb, so a new worktree has no `helper/` and `swift test` cannot run. Implement li-zdrk failed 3/3 (work_dir_missing). |
| 2 | li-hqm | li-yanj | fail | prepare li-lgse: source_anchor_not_ready (waits on li-40j). Implement failed work_dir_missing. |
| 3 | li-rbm | li-p888 | fail | prepare li-6mts: source_anchor_not_ready (li-40j). Implement failed work_dir_missing. |
| 4 | li-zuc | li-rl66 | fail | prepare li-0m69: source_anchor_not_ready (li-40j). Implement failed work_dir_missing. |
| 5 | li-z75 | li-wxz6 | fail | `worktrees/li-z75` was created at bare master 192caeb. Implement li-zc0k failed 3/3 with `dependency_not_integrated` (no `helper/`, so 0c991a3 is needed on master). This worktree has no commits. |
| 6 | li-56s | li-p8ku | **pass** | Python spike project and golden vectors. Commit 0324d21, re-verified as 7133c2e, in `worktrees/li-56s` (detached, based on 192caeb). Not on master. |
| 7 | li-an0 | li-qxiq | fail | prepare li-ughz: source_anchor_not_ready (li-z75). Implement failed work_dir_missing. |
| 8 | li-eg8 | li-xhsn | fail | prepare li-1n0u: source_anchor_not_ready (li-an0). Implement failed work_dir_missing. |
| 9 | li-498 | li-ckci | fail | prepare li-pmqo: source_anchor_not_ready (li-eg8, li-hqm, li-z75). Implement failed work_dir_missing. |
| 10 | li-v28 | li-5tmo | fail | prepare li-tz3q: source_anchor_not_ready (li-z75, li-rbm, li-hqm, li-zuc). Implement failed work_dir_missing. |
| 11 | li-qx6 | li-vbhx | fail | prepare li-ckrw: source_anchor_not_ready (li-zuc). Implement failed work_dir_missing. |

Each failed item's close-source-anchor step also failed with
upstream_implement_failed, and its anchor is still open.

## Root cause

With `push=false` and drain policy `separate`, nothing merges a passed item's
worktree commits into the base branch. Dependent items create their worktrees from
launcher HEAD (master), so they never see their dependencies' code. li-dzk is the
root of the dependency chain (helper/ Swift package), so li-40j failed with
`dependency_not_integrated` and every downstream item cascaded into
source_anchor_not_ready. li-56s has no in-convoy dependency, so it passed on its
own.

## What the review suffix should do

- Review subject: the two passed items, read from their worktrees. Use
  `git -C worktrees/li-dzk diff 192caeb..f961009` and
  `git -C worktrees/li-56s diff 192caeb..7133c2e`, and the per-item summaries
  listed in `review_subject` above. Master has nothing to review.
- The other 10 tasks (li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-an0, li-eg8, li-498,
  li-v28, li-qx6) have no implementation. They are not code findings for
  fix-loop-base to repair. Report them as blocked.
- The overall verdict cannot be pass: 10 of 12 decomposition items are
  unimplemented.

## Restart

1. Integrate the passed work into master: merge or cherry-pick li-dzk 0c991a3 (and
   its summary commits, if wanted) and li-56s 0324d21/7133c2e. Then verify with
   `cd helper && swift build && swift test`, and with the li-56s spike checks in
   its task summary.
2. Re-run build-from-convoy against li-v5f. li-dzk and li-56s are closed, so the
   drain should start at li-40j.
3. Longer term, this rig needs integration between dependent items, such as a
   merge-to-base step after each passed item, or worktrees created from the
   dependency's commit. Without it, every separate-policy drain over a dependency
   chain will stall after the first layer.
