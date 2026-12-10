# Implementation summary: build-from-convoy li-4c6 (convoy li-v5f)

- Written: 2026-12-09T23:47Z by gc-wisp-r9g8h (gc.run-operator, step prepare-review li-z7r)
- Drain control: li-61u (policy separate, formula do-work); gc.drain_state=failed, gc.outcome=fail
- Base: master at 0835c87, which has no implementation commits
- Requirements: /Users/dan/limits/plans/epaper-usage-display/requirements.md
- Plan: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
- Decomposition: /Users/dan/limits/plans/epaper-usage-display/tasks.md

## Result: no reviewable implementation

All 12 drain items failed (outcome_kind=fail, item_outcome_fail). Every member bead is still open,
and no item reached master.

| # | Member | Title | Item root | Evidence |
|---|--------|-------|-----------|----------|
| 0 | li-dzk | Swift package skeleton, licence, CI | li-teb | Implement passed. Commit af9467f is in worktrees/li-dzk (detached). Summary: worktrees/li-dzk/plans/epaper-usage-display/build/task-li-dzk-summary.md. The gate failed (control_dispatch_error: .gc/scripts missing). Source anchor left open. |
| 1 | li-40j | Usage models and normalization | li-ewz | Failed, no work_dir |
| 2 | li-hqm | Snapshot and settings stores | li-z5l | Failed, no work_dir |
| 3 | li-rbm | Codex app-server provider | li-4p5 | Failed, no work_dir |
| 4 | li-zuc | Claude status-line tee and provider | li-021 | prepare-worktree failed with source_anchor_not_ready. All 3 implement attempts failed with work_dir_missing. |
| 5 | li-z75 | Dashboard renderer and 1-bit packing | li-37l | prepare-worktree failed with source_anchor_not_ready. Implement failed with work_dir_missing. |
| 6 | li-56s | Python spike project and golden vectors | li-5p5 | Implement passed. Commit 60b3f64 is in worktrees/li-56s (detached). Summary: worktrees/li-56s/plans/epaper-usage-display/build/task-li-56s-summary.md. The gate failed (control_dispatch_error: .gc/scripts missing). |
| 7 | li-an0 | OpenDisplay commands, config parser, frame encoder | li-chu | Failed, no work_dir |
| 8 | li-eg8 | OpenDisplay upload state machine | li-94j | Failed, no work_dir |
| 9 | li-498 | Push policy and coordinator | li-c25 | Failed, no work_dir |
| 10 | li-v28 | Developer CLI: collect and render | li-amc | Failed, no work_dir |
| 11 | li-qx6 | Install and uninstall the Claude statusLine | li-cqi | Failed, no work_dir |

## Root cause

The do-work implement gates check `.gc/scripts/checks/build-artifact-valid.sh` relative to the rig,
but `/Users/dan/limits/.gc/scripts` does not exist. That script exists only in the gascity pack cache.
Every gate is therefore quarantined with control_dispatch_error, even after its implement step passes.
Because of that, the source anchors for li-dzk and li-56s were never closed, so dependent items failed
prepare-worktree with source_anchor_not_ready. The cascade took down all 12 items.

The review suffix has the same gate path (review and finalize steps), so it would also fail until the
rig has `.gc/scripts/checks/build-artifact-valid.sh` and a python3 that has PyYAML.

## Restart

1. The human adds `.gc/scripts/checks/build-artifact-valid.sh` to the rig.
2. Re-run build-from-convoy against li-v5f. The worktree commits af9467f (li-dzk) and 60b3f64 (li-56s) can be reused or redone.
