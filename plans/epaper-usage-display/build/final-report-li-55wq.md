---
schema: gc.build.final-report.v1
workflow:
  id: li-55wq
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
    - path: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-55wq.md
      hash: sha256:cca10b51204970f925f9e2e21372a4b83e9cb61e78b12fa347994a14a2c1be08
    - path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-55wq.md
      hash: sha256:c4bf75f07d44fcdca7b62e840d33d451c7793955c0c4177d50a5ca2a1c888983
    - path: /Users/dan/limits/plans/epaper-usage-display/build/repair-review-li-55wq.md
      hash: sha256:0453e922215b08a47c005f743ff9650bea8d2b5f04e8ca31b88e799682eb893f
    - path: /Users/dan/limits
      hash: git:192caeb
    - path: /Users/dan/limits/worktrees/li-dzk
      hash: git:f961009
    - path: /Users/dan/limits/worktrees/li-56s
      hash: git:7133c2e
  coverage:
    - id: li-dzk
      status: covered
      rationale: Passed and approved in review (implementation 0c991a3, worktree head f961009); swift build and swift test pass. Not on master yet.
    - id: li-40j
      status: blocked
      rationale: dependency_not_integrated (li-dzk not on master), then work_dir_missing 3/3.
    - id: li-hqm
      status: blocked
      rationale: source_anchor_not_ready (li-40j), then work_dir_missing.
    - id: li-rbm
      status: blocked
      rationale: source_anchor_not_ready (li-40j), then work_dir_missing.
    - id: li-zuc
      status: blocked
      rationale: source_anchor_not_ready (li-40j), then work_dir_missing.
    - id: li-z75
      status: blocked
      rationale: Worktree at bare master with no helper/; implement failed 3/3 with dependency_not_integrated.
    - id: li-56s
      status: covered
      rationale: Passed and approved in review (implementation 0324d21, worktree head 7133c2e); vectors regenerate byte-identical. Not on master yet.
    - id: li-an0
      status: blocked
      rationale: source_anchor_not_ready (li-z75), then work_dir_missing.
    - id: li-eg8
      status: blocked
      rationale: source_anchor_not_ready (li-an0), then work_dir_missing.
    - id: li-498
      status: blocked
      rationale: source_anchor_not_ready (li-eg8, li-hqm, li-z75), then work_dir_missing.
    - id: li-v28
      status: blocked
      rationale: source_anchor_not_ready (li-z75, li-rbm, li-hqm, li-zuc), then work_dir_missing.
    - id: li-qx6
      status: blocked
      rationale: source_anchor_not_ready (li-zuc), then work_dir_missing.
---

# Final report: build-from-convoy li-55wq (convoy li-v5f)

## Summary

**Blocked.** This is the fourth run of convoy li-v5f (Limits v1, 12 items), after li-4c6,
li-3sm and li-ma7c. The HOME problem in the gate wrappers that stopped li-ma7c is fixed (0e1a5fb,
192caeb), and this time two items passed: li-dzk (Swift package skeleton) and li-56s (Python spike
and golden vectors). Review approved both. The other 10 items failed. li-dzk's commits stay in
the detached worktree `worktrees/li-dzk`, because a `separate` drain with `push=false` never merges
them into master. Every item that depends on `helper/` then started from bare master 192caeb, and
the rest of the chain failed with source_anchor_not_ready.

- Entrypoint: `build-from-convoy`, started from the existing convoy li-v5f.
- Skipped upstream stages, because their artifacts already existed: requirements, plan,
  decomposition and bead creation. No plan-review artifact was recorded for this run.

## Outcome

- Terminal outcome: `gc.outcome=fail`, `gc.build.status=blocked`,
  `gc.failure_class=implementation_drain_failed` (reason `dependency_not_integrated`).
- Implementation: drain li-a9iw failed. 2 of 12 passed (li-dzk, li-56s) and 10 failed.
- Review verdict: `blocked`. Unresolved findings: F1 (10 of 12 unimplemented), F2 (passed work not
  on master) and F3 (a separate drain never integrates). F4 is deferred to hw-ble-spike, and F5 to
  F7 are informational.
- Repair: `gc.build.repair_status=blocked`. No fix-loop-base attempts ran (0 of 10), because no
  finding is a code defect.
- Publish authorization: `push=false`, `open_pr=false`. Publish must do nothing.
- Restart: `gc.restart.entrypoint=build-from-convoy`. Repair-review recorded `build-from-review`,
  as its contract requires. This report changes the root's entrypoint to `build-from-convoy`,
  because 10 items still need implementation before a review can pass. `build-from-review` applies
  only after they exist.

Next action for the human:

1. Merge li-dzk (f961009, or only 0c991a3) and li-56s (7133c2e, or only 0324d21) into master. The
   review confirmed that `git merge-tree --write-tree f961009 7133c2e` merges cleanly.
2. Verify with `cd helper && swift build && swift test`, then
   `cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay`.
3. Re-run build-from-convoy on li-v5f. li-dzk and li-56s are closed, so the drain should start at
   li-40j and li-z75.
4. Until F3 is fixed in the formula (a merge-to-base step after each passed item, or dependent
   worktrees created from the dependency's commit), expect to integrate by hand after each layer of
   dependencies.

## Artifacts

| Artifact | Path |
|----------|------|
| Requirements | /Users/dan/limits/plans/epaper-usage-display/requirements.md |
| Plan | /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md |
| Plan review | none recorded |
| Decomposition | /Users/dan/limits/plans/epaper-usage-display/tasks.md |
| Implementation convoy | li-v5f (drain li-a9iw) |
| Implementation summary | /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-55wq.md |
| Review report | /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-55wq.md |
| Repair-review handoff | /Users/dan/limits/plans/epaper-usage-display/build/repair-review-li-55wq.md |
| Final report | /Users/dan/limits/plans/epaper-usage-display/build/final-report-li-55wq.md |

Implementation evidence: `worktrees/li-dzk` (192caeb..f961009) and `worktrees/li-56s`
(192caeb..7133c2e), both detached.

Drift: li-dzk matches the plan's repository layout. li-56s matches the task spec, with one
exception: its config-read vectors are synthetic rather than captured from hardware (F4, deferred to
hw-ble-spike).

### Coverage

| ID | Status |
|----|--------|
| li-dzk | covered |
| li-40j | blocked |
| li-hqm | blocked |
| li-rbm | blocked |
| li-zuc | blocked |
| li-z75 | blocked |
| li-56s | covered |
| li-an0 | blocked |
| li-eg8 | blocked |
| li-498 | blocked |
| li-v28 | blocked |
| li-qx6 | blocked |

The frontmatter gives each item's rationale. "Covered" means the item was implemented and approved
in its worktree. It is not on master yet.

## Remaining Risks

- li-dzk and li-56s exist only in detached worktrees. If those worktrees are cleaned up before the
  merge, the commits can be lost. Their SHAs are recorded here and in the review report.
- `worktrees/li-z75` exists at bare master with no commits. A re-run must not reuse it as if it
  held work.
- Each failed item left its source anchor open (close-source-anchor failed with
  upstream_implement_failed). A re-run must not trip over these stale anchors and item roots.
- F5: the encoder for core-opendisplay-protocol must use zlib level 6 and memLevel 8 to match the
  `.zlib` vectors byte for byte. Otherwise it should inflate its own output and compare.
- F6: `spike/odspike.py` uses py-opendisplay's private `_get_packet_size`. Re-check the vectors
  after any relock.
- Unresolved ambiguity, carried from earlier runs: the formula routes review, repair-review and
  finalize even after the implementation drain fails. Whether a failed drain should go straight to
  finalize is a question for the formula owner.

## Verification

- At this stage, `git rev-parse --short master` returned 192caeb, and
  `git merge-base --is-ancestor` returned 1 for both 0c991a3 and 0324d21, so neither is on master.
- Upstream hashes were computed with `shasum -a 256` at this stage.
- Item-level verification (swift build and test, vector regeneration, offline push check) is the
  reviewer's. See the Verification section of the review report.
