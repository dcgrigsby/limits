---
schema: gc.build.review.v1
workflow:
  id: li-4c6
  formula: build-from-convoy
methodology:
  pack: gascity
  name: review
producer:
  formula: build-from-convoy
  stage: review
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
    - path: /Users/dan/limits
      hash: git:0835c87
  coverage:
    - id: li-dzk
      status: blocked
      rationale: Commit af9467f exists only in worktrees/li-dzk (detached) and is not on master; its implement gate was quarantined because .gc/scripts is missing.
    - id: li-40j
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-hqm
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-rbm
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-zuc
      status: blocked
      rationale: prepare-worktree failed with source_anchor_not_ready, and every implement attempt failed with work_dir_missing.
    - id: li-z75
      status: blocked
      rationale: prepare-worktree failed with source_anchor_not_ready, and implement failed with work_dir_missing.
    - id: li-56s
      status: blocked
      rationale: Commit 60b3f64 exists only in worktrees/li-56s (detached) and is not on master; its implement gate was quarantined because .gc/scripts is missing.
    - id: li-an0
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-eg8
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-498
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-v28
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
    - id: li-qx6
      status: blocked
      rationale: The drain item failed with no work_dir; nothing was implemented.
---

# Implementation review: build-from-convoy li-4c6 (convoy li-v5f)

- Review step: li-r84 (logical li-agd), iteration 1, attempt 1
- Reviewer: gc-wisp-s52zw (gc.implementation-reviewer), 2026-12-09
- review_mode: agent, interaction_mode: interactive (I asked no questions; open ambiguity is recorded below)
- Subject: none. master is at 0835c87, which has no implementation commits.

## Verdict

**blocked.** No implementation exists to review. The implementation drain li-61u closed with
`gc.outcome=fail` and `gc.drain_state=failed`, and all 12 items failed. The upstream prepare-review
step li-z7r also closed with `gc.outcome=fail` (`upstream_implement_failed`). Review fixes cannot
unblock this, because there is no code on the review base to fix. The blocker is an infrastructure gap
in the rig, and only the human can fix it.

## Findings

| # | Severity | Finding | Evidence | Fix handoff |
|---|----------|---------|----------|-------------|
| F1 | blocker | The rig has no `.gc/scripts/checks/build-artifact-valid.sh`. Every implement gate is quarantined with `control_dispatch_error`, including gates whose implement steps passed. | `ls /Users/dan/limits/.gc/scripts` reports no such directory. The script exists only in the gascity pack cache (`assets/scripts/checks/build-artifact-valid.sh`). | The human adds `.gc/scripts/checks/` (or a pack link) to the rig, with a python3 that has PyYAML on PATH. A review-fix loop cannot do this. |
| F2 | blocker | All 12 convoy members are unimplemented on master. Source anchors were never closed, so the failure cascaded through dependent items as `source_anchor_not_ready`. | `implementation-summary.md` table. `git merge-base --is-ancestor` reports that af9467f and 60b3f64 are not on master. | Re-run build-from-convoy against li-v5f after F1 is fixed. |
| F3 | info | Two items produced work that can be reused but has not been reviewed: li-dzk (af9467f) and li-56s (60b3f64). Both sit in detached worktrees. | `worktrees/li-dzk` and `worktrees/li-56s`, each with a clean status at its commit. | On the rerun, reuse or redo these commits. Review them once they reach the review base. |
| F4 | info | The review and finalize gates for this workflow use the same missing script path. The gate on this step will probably quarantine too, even with a valid report. | Step metadata on li-r84: `gc.build.artifact_schema=gc.build.review.v1`. | This is the same fix as F1. I validated this report by hand with the pack-cache script (see Verification). |

Drift observations: none could be assessed, because there is no code to compare against the plan or
the decomposition.

Unresolved ambiguity: the workflow routed this review step even though prepare-review failed. I
treated the missing subject as a `blocked` verdict instead of a task failure, so this step's outcome
is `pass` and its verdict is `blocked`. Whether a failed prepare-review should short-circuit the
review stage is a question about the formula, and it is left for the human.

Fix-attempt count: 0. No review-fix loop has run.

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

## Verification

- `git log --oneline -1 master` gives 0835c87 (rig setup and plans only).
- `git merge-base --is-ancestor af9467f master` and the same check for `60b3f64` both report that the commit is not an ancestor of master.
- `bd show li-61u` reports status closed, `gc.outcome=fail`, and `gc.drain_state=failed`.
- `ls /Users/dan/limits/.gc/scripts` reports no such file or directory.
- I validated this report against `gc.build.review.v1` with the pack-cache `validate_build_artifact.py`.
- I ran no builds or tests, because there is no implementation on the review base.
