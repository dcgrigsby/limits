---
schema: gc.build.final-report.v1
workflow:
  id: li-4c6
  formula: build-from-convoy
methodology:
  pack: gascity
  name: build-from-convoy
producer:
  formula: build-from-convoy
  stage: finalize
  attempt: 1
status: blocked
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-dzk, li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-56s, li-an0, li-eg8, li-498, li-v28, li-qx6]
    - path: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary.md
      hash: sha256:6c93bda98db0981852cf605fb45f89a5421ddc1de7dbb9f386249caf991e2773
    - path: /Users/dan/limits/plans/epaper-usage-display/build/review-report.md
      hash: sha256:f06202002eeb86c1ca7a711eaaf45bdb68d18eafcde5c07b549d02a222029baf
    - path: /Users/dan/limits/plans/epaper-usage-display/build/repair-review.md
      hash: sha256:b2f8ddb13ab6994424eb74254ac4254cf457c45c221ec81113401d472ba2fdb9
    - path: /Users/dan/limits
      hash: git:0835c87
  coverage:
    - id: li-dzk
      status: blocked
      rationale: Commit af9467f is only in the detached worktree worktrees/li-dzk and is not on master.
    - id: li-40j
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-hqm
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-rbm
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-zuc
      status: blocked
      rationale: source_anchor_not_ready, then work_dir_missing.
    - id: li-z75
      status: blocked
      rationale: source_anchor_not_ready, then work_dir_missing.
    - id: li-56s
      status: blocked
      rationale: Commit 60b3f64 is only in the detached worktree worktrees/li-56s and is not on master.
    - id: li-an0
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-eg8
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-498
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-v28
      status: blocked
      rationale: The drain item failed with no work_dir.
    - id: li-qx6
      status: blocked
      rationale: The drain item failed with no work_dir.
---

# Final report: build-from-convoy li-4c6 (convoy li-v5f)

## Summary

**Blocked.** Limits v1 (convoy li-v5f, 12 items) was not implemented. Implementation drain li-61u
failed all 12 items, and master is still at 0835c87, which holds rig setup and plans only. The review
verdict is `blocked` because there was no subject to review. Repair-review (li-7ig) recorded
`gc.build.repair_status=blocked` and ran no fix-loop attempts (0 of 10).

- Entrypoint: `build-from-convoy`, started from the existing convoy li-v5f.
- Upstream stages skipped because their artifacts already existed: requirements, plan, and
  decomposition and bead creation. No plan-review artifact was recorded for this run.

## Outcome

- Terminal outcome: `gc.outcome=fail`, `gc.build.status=blocked`, `gc.failure_class=implementation_drain_failed`
- Implementation status: failed (drain li-61u: `gc.drain_state=failed`, 12 of 12 items failed)
- Review verdict: blocked. Unresolved findings: F1, F2, F3, F4.
- Repair status: blocked (`review_blocked_no_implementation_evidence`), with 0 fix attempts
- Publish authorization: `push=false`, `open_pr=false`. Publish must no-op.
- Restart: `gc.restart.entrypoint=build-from-convoy`, because implementation must run again before
  any review. `build-from-review` applies only after code exists on the review base.

Next action (human): F1 now appears fixed. As of 2026-12-09 18:05 CST, `/Users/dan/limits/.gc/scripts/checks/`
holds symlinks into the gascity pack cache, including `build-artifact-valid.sh`. Re-run
build-from-convoy against li-v5f. Before that, decide whether to reuse or discard the detached worktree
commits af9467f (li-dzk) and 60b3f64 (li-56s), and clean up the stale `worktrees/` entries.

## Artifacts

| Artifact | Path |
|----------|------|
| Requirements | /Users/dan/limits/plans/epaper-usage-display/requirements.md |
| Plan | /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md |
| Plan review | none recorded |
| Decomposition | /Users/dan/limits/plans/epaper-usage-display/tasks.md |
| Implementation convoy | li-v5f (drain li-61u) |
| Implementation summary | /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary.md |
| Review report | /Users/dan/limits/plans/epaper-usage-display/build/review-report.md |
| Repair-review handoff | /Users/dan/limits/plans/epaper-usage-display/build/repair-review.md |
| Final report | /Users/dan/limits/plans/epaper-usage-display/build/final-report.md |

Drift: none could be assessed, because there is no implementation.

### Coverage

| ID | Status |
|----|--------|
| li-dzk | blocked |
| li-40j | blocked |
| li-hqm | blocked |
| li-rbm | blocked |
| li-zuc | blocked |
| li-z75 | blocked |
| li-56s | blocked |
| li-an0 | blocked |
| li-eg8 | blocked |
| li-498 | blocked |
| li-v28 | blocked |
| li-qx6 | blocked |

## Remaining Risks

- The 12 member beads in li-v5f are still open, and their source anchors were never closed. A rerun
  must not trip over stale item roots or anchors.
- The detached worktrees hold commits that were never reviewed (af9467f, 60b3f64). They may diverge
  from a fresh run.
- The review step's gate (li-agd) is control-quarantined (`control_dispatch_error`). A
  rerun needs fresh control beads, not reuse of the quarantined ones.
- Unresolved ambiguity: the workflow kept routing review, repair-review and finalize after
  prepare-review failed. Whether a failed drain should short-circuit to finalize is a question about
  the formula, and it is left for the human.
