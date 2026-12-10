---
schema: gc.build.final-report.v1
workflow:
  id: li-0sl4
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
    - path: /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-0sl4.md
      hash: sha256:24dc41121ae8511b9cbbfd213b11907efeb4d636a9fdfaf56e870c7458fbbfad
    - path: /Users/dan/limits/plans/epaper-usage-display/build/repair-review-li-0sl4.md
      hash: sha256:0c1adba03fa1e2916263e74b5173a2edc9804ea10d003740562426175da261ee
    - path: /Users/dan/limits
      hash: git:a2f6dcc
  coverage:
    - id: li-dzk
      status: out_of_scope
      rationale: Closed and integrated on master a2f6dcc by an earlier run; not in this run's drain manifest.
    - id: li-40j
      status: out_of_scope
      rationale: Closed and integrated on master a2f6dcc by an earlier run; not in this run's drain manifest.
    - id: li-56s
      status: out_of_scope
      rationale: Closed and integrated on master a2f6dcc by an earlier run; not in this run's drain manifest.
    - id: li-hqm
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-rbm
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-zuc
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-z75
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-an0
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-eg8
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-498
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-v28
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
    - id: li-qx6
      status: blocked
      rationale: Drain li-0o4z failed exclusive_reservation_conflict (stale holder li-a85u) before any row started; not implemented this run.
---

# Final report: build-from-convoy li-0sl4 (convoy li-v5f)

## Summary

**Blocked.** This run implemented nothing. Implementation drain li-0o4z failed at once with
`exclusive_reservation_conflict` on li-hqm. The holder is li-a85u, a drain from the earlier run
li-9lx0, which is closed but still has `gc.drain_state=expanded`. All 9 manifest rows stayed
`pending`. prepare-review li-8z1l closed `fail/no_implementation_evidence`. The review verdict
is `blocked` (F1, F2), and repair-review li-gr23 recorded `gc.build.repair_status=blocked`
with 0 of 10 fix attempts.

Master stays at a2f6dcc and holds li-dzk, li-56s and li-40j, which earlier runs integrated.

- Entrypoint: `build-from-convoy`, started from the existing convoy li-v5f.
- Upstream stages skipped because their artifacts already existed: requirements, plan, and
  decomposition and bead creation. No plan-review artifact was recorded.

## Outcome

- Terminal outcome: `gc.outcome=fail`, `gc.build.status=blocked`, `gc.failure_class=implementation_drain_failed`
- Implementation status: failed (drain li-0o4z, 0 of 9 rows started). No implementation summary
  was written for this run.
- Review verdict: blocked. Unresolved findings: F1 (stale reservation), F2 (9 items unimplemented).
- Repair status: blocked (`review_blocked_stale_drain_reservation`), 0 fix attempts.
- Publish authorization: `push=false`, `open_pr=false`. Publish must no-op.
- Restart: `gc.restart.entrypoint=build-from-convoy`. Implementation must run before any review.

Next action (mayor/human):
1. Release li-a85u's stale exclusive reservations by moving its drain_state to a terminal value
   or clearing the reservation with the gascity tooling.
2. Run `git -C worktrees/li-z75 checkout --detach master`, because its HEAD 66f7f6e has no
   commits of its own.
3. Relaunch build-from-convoy on li-v5f with the same --var set (see tasks.md).

## Artifacts

| Artifact | Path |
|----------|------|
| Requirements | /Users/dan/limits/plans/epaper-usage-display/requirements.md |
| Plan | /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md |
| Plan review | none recorded |
| Decomposition | /Users/dan/limits/plans/epaper-usage-display/tasks.md |
| Implementation convoy | li-v5f (drain li-0o4z, failed) |
| Implementation summary | none (the drain failed before any row started) |
| Review report | /Users/dan/limits/plans/epaper-usage-display/build/review-report-li-0sl4.md |
| Repair-review handoff | /Users/dan/limits/plans/epaper-usage-display/build/repair-review-li-0sl4.md |
| Final report | /Users/dan/limits/plans/epaper-usage-display/build/final-report-li-0sl4.md |

Drift: none could be assessed, because this run added no code to the review base.

### Coverage

| ID | Status |
|----|--------|
| li-dzk | out_of_scope |
| li-40j | out_of_scope |
| li-56s | out_of_scope |
| li-hqm | blocked |
| li-rbm | blocked |
| li-zuc | blocked |
| li-z75 | blocked |
| li-an0 | blocked |
| li-eg8 | blocked |
| li-498 | blocked |
| li-v28 | blocked |
| li-qx6 | blocked |

Per-item rationale is in the frontmatter.

## Remaining Risks

- Until li-a85u's reservation is released, every relaunch on li-v5f will fail the same way.
- A force-closed run can leave drain reservations behind. Releasing them should become part of
  the early-retire shortcut in AGENTS.md (step 6).
- Unresolved ambiguity: the workflow still routes review, repair-review and finalize after the
  drain and prepare-review fail.

## Verification

- `bd show li-0o4z`: closed, fail/hard, exclusive_reservation_conflict, owner li-a85u, subject li-hqm.
- `git rev-parse --short master`: a2f6dcc.
- No builds or tests were run, because nothing new reached the review base.
