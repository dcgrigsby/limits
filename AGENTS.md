# Agent notes for Limits

## Building with Gas City: integrate each layer (mayor)

Gas City's `build-from-convoy` workflow (drain policy `separate`, `push=false`) leaves each passed item in a detached worktree under `worktrees/<bead>` and never merges it into `master`. New items branch from `master`, so an item whose dependency isn't on `master` fails with `dependency_not_integrated` or `source_anchor_not_ready`. Dan chose (2026-12-10) to have the mayor integrate after every run.

Trigger: a `build-from-convoy` run on this rig has closed.

1. Read the run's `plans/epaper-usage-display/build/final-report-<run>.md` and implementation summary to see which items passed review.
2. In a scratch worktree off `master`, merge each passed item's worktree head (fast-forward if possible, otherwise a conflict-free `--no-ff` merge). Stop and report any real conflict instead of resolving it by guesswork.
3. Verify the merge: `cd helper && swift build && swift test`. If `spike/` changed, also run `cd spike && uv run python gen_golden_vectors.py` and check that `git diff --exit-code -- helper/Fixtures/opendisplay` is clean.
4. Fast-forward `master` to the verified merge and push.
5. Move any leftover item worktree that has no commits of its own onto the new `master` (`git -C worktrees/<bead> checkout --detach master`), because the prepare step reuses existing worktrees as they are.
6. Shortcut: when a layer's items have passed and every remaining item depends on them, don't wait about an hour for the run's review. First check that no item whose dependencies are already met is still being implemented: a run can start an item from its dependency's commit, so it may be working legitimately. Then integrate (steps 2–5) and run `/Users/dan/gas-city/assets/scripts/mayor-retire-run.py limits <run-id>`. It prints a plan and refuses while any item is in progress; add `--apply` to act. It force-closes the run and its items, marks the drain failed, and clears the drain's `gc.exclusive_drain_reservation` on member beads; without that cleanup, the next run fails at once with `exclusive_reservation_conflict`. Save any uncommitted work left in an item worktree before resetting it. The next run's review covers what landed.
7. Relaunch the same convoy with the same `--var` set (see `plans/epaper-usage-display/tasks.md`). Repeat until every item in the convoy is closed.

## Gate wrappers in `.gc/scripts`

`.gc/scripts/` is tracked on purpose. Gas City runs build gates (`.gc/scripts/checks/*.sh`) from inside each item's worktree, with `HOME` set to the city directory and a minimal `PATH`. The wrappers find the installed gascity pack under `~/.gc/cache/repos` and run it with `bin/python3`, a `uv` shim that supplies PyYAML. The shim removes its own directory from `PATH` and refuses to re-enter itself, because `uv` once found it as `python3` and recursed without end. If a gate hangs, check `pgrep -f "with pyyaml"`.
