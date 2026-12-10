---
schema: gc.build.implementation-summary.v1
workflow:
  id: li-22fco
  formula: build-from-convoy
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: build-from-convoy
  stage: prepare-review
  attempt: 1
  step: li-rb7j7
  session: gc-wisp-6bf6av
written: 2026-12-10T19:40Z
status: approved
drain:
  control: li-r4hdz
  policy: separate
  formula: do-work
  state: succeeded
  items: 1
  passed: 1
  failed: 0
review_base: master a110987
review_subject:
  - item: li-w1i
    item_root: li-srnfp
    worktree: /Users/dan/limits/worktrees/li-w1i
    range: a110987..9868563
    implementation_commit: 1d9a3c7ff0abb8d3e99e5f1256b12300d04f4830
    summary: /Users/dan/limits/worktrees/li-w1i/plans/epaper-usage-display/build/task-li-w1i-summary.md
    summary_hash: sha256:fd44adbe1e7c77b8f4d5d8338b0347f4e1e5239e12de2d38e8e93e67b5f7d878
failed_items: []
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-w1i]
  coverage:
    - {id: li-w1i, status: covered}
  previous_runs:
    - root: li-4c6
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary.md
    - root: li-3sm
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-3sm.md
    - root: li-ma7c
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-ma7c.md
    - root: li-55wq
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-55wq.md
    - root: li-k046
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-k046.md
    - root: li-f6w2
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-f6w2.md
    - root: li-ahub
      summary: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-ahub.md
---

# Implementation summary: build-from-convoy li-22fco (convoy li-1ad)

## Summary

Drain li-r4hdz (policy `separate`, formula `do-work`) covered the one member of
convoy li-1ad, "Limits v1: menu-bar app and BLE", still open after run li-ahub:
li-w1i, which failed there with `dependency_not_integrated`. The mayor then
merged li-r37 and the other li-ahub items into master (a110987), and this run
passed. The drain ended with `gc.drain_state=succeeded`, and the convoy li-1ad
is now closed.

| # | Member | Item root | Outcome | Evidence |
|---|--------|-----------|---------|----------|
| 0 | li-w1i README and user docs | li-srnfp | pass | impl 1d9a3c7, summary 9868563 in `worktrees/li-w1i`; anchor closed by close-source-anchor li-w1y72 |

The worktree is detached at 9868563, based on master a110987, and clean. The
range is not on master yet, because the `separate` drain policy leaves it in the
item worktree. Review it against a110987.

## Intended Behavior

- **li-w1i**: user-facing documentation for Limits v1. `README.md` covers what
  Limits is, a screenshot of the rendered dashboard, install, supported
  displays, a privacy summary and credits. `docs/setup.md` walks setup through
  the app's own screens. `docs/devices.md` covers supported displays and
  flashing. `docs/privacy.md` lists what is read, what leaves the Mac, and
  credential handling. `docs/data-sources.md` covers each collection path and
  links the existing `docs/opendisplay-protocol.md`. The item summary maps
  REQ-001 to REQ-006, AC-001, AC-002 and VER-001 to these files.

## Changed Files

- `README.md` (rewritten from the skeleton)
- `docs/setup.md`, `docs/devices.md`, `docs/privacy.md`, `docs/data-sources.md` (new)
- `plans/epaper-usage-display/build/task-li-w1i-summary.md` (item summary)

In total 6 files, 563 insertions and 3 deletions. No Swift or `spike/` code changed.

## Verification

These results are reported by the implementer in the item summary. This handoff
step checked that both commits exist, that the worktree is clean, that the
summary hash matches the one recorded above, and that the source anchor li-w1i
is closed with `gc.outcome=pass`. It did not rerun any checks.

- A relative-link and anchor check over README.md and docs/*.md passed (24
  links in 6 files, 0 problems).
- Claims were checked against the code at a110987. Three draft claims were
  corrected as a result.
- `swift build` and `swift test` were not run, because no code changed.

## Remaining Risks

- No human has read the docs in a rendered Markdown viewer, which is what the
  bead's verification asks for.
- The hardware claims are unverified, because no display has been tested end
  to end. The CrowPanel flashing steps are marked as planned.
- The release install path (DMG, Homebrew cask) describes a release that does
  not exist yet. The README says so.
- The implementer found a doc/code mismatch and left it unfixed, because it is
  outside the item's files. The comment in `ClaudeOAuthUsageProvider` says the
  status line stays as the fallback, but `UsageProviders.enabled` replaces the
  status line with OAuth. The user docs follow the code.
- If Limits.app is moved after setup, the status line breaks while setup still
  reports it as "installed". The docs tell users to keep the app in
  Applications. The code fix belongs to the onboarding item.

## Review Configuration

- code_review_formula: review
- review_fix_formula: fix-loop-base
- implementation_formula: implement
- implementation_item_formula: do-work-item
- implementation_target: gc.implementation-worker
- review_mode: agent
- interaction_mode: interactive
- max_iterations: 10
- push: false, open_pr: false
