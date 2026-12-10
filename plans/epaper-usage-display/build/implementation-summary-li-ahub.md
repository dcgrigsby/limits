---
schema: gc.build.implementation-summary.v1
workflow:
  id: li-ahub
  formula: build-from-convoy
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: build-from-convoy
  stage: prepare-review
  attempt: 1
  step: li-kyjn
  session: gc-wisp-2szsmt
written: 2026-12-10T19:32Z
status: partial
drain:
  control: li-zhoc
  policy: separate
  formula: do-work
  state: failed
  items: 6
  passed: 5
  failed: 1
review_base: master fc25544
review_subject:
  - item: li-c9d
    item_root: li-ic13
    worktree: /Users/dan/limits/worktrees/li-c9d
    range: fc25544..932f17f
    implementation_commit: b7f8a3c48f17176bd3a1cc8270a779a888c5f973
    summary: /Users/dan/limits/worktrees/li-c9d/plans/epaper-usage-display/build/task-li-c9d-summary.md
    summary_hash: sha256:b22ca7b2be3f4bd91166f45e700df146b3be1976b136525b3850b74b0b0063e2
  - item: li-r37
    item_root: li-xtrh
    worktree: /Users/dan/limits/worktrees/li-r37
    range: fc25544..b900adb
    implementation_commit: 1e71e5eecc5f5ede754971017287a9f1adead7c8
    summary: /Users/dan/limits/worktrees/li-r37/plans/epaper-usage-display/build/task-li-r37-summary.md
    summary_hash: sha256:fe35cb31f55a77a2771d1a344d58858014e8425090666f81e09d446ef6a05b1a
  - item: li-co4
    item_root: li-rtec
    worktree: /Users/dan/limits/worktrees/li-co4
    range: fc25544..370ed43
    implementation_commit: 748c7dd03e955cf5ddf9a1b4f84a685840286c6b
    summary: /Users/dan/limits/worktrees/li-co4/plans/epaper-usage-display/build/task-li-co4-summary.md
    summary_hash: sha256:4525c780053695b9c1ecef948209fd09e475edebc6b8539f56c58b01deaf4fba
  - item: li-oo2
    item_root: li-x4tfl
    worktree: /Users/dan/limits/worktrees/li-oo2
    range: fc25544..3f335bc
    implementation_commit: c235a972f6c950241d97c27e1ed6f008ff07a6d0
    summary: /Users/dan/limits/worktrees/li-oo2/plans/epaper-usage-display/build/task-li-oo2-summary.md
    summary_hash: sha256:842208e026f0056880068bfad502d56f2bed7eb4f499b71186a1c444b682500f
  - item: li-5ey0
    item_root: li-s7uur
    worktree: /Users/dan/limits/worktrees/li-5ey0
    range: fc25544..6c6957f
    implementation_commit: 493da31193b40baffd8b6c05037c4e878ba8f425
    summary: /Users/dan/limits/worktrees/li-5ey0/plans/epaper-usage-display/build/task-li-5ey0-summary.md
    summary_hash: sha256:8e8d60f0d693b008e6815b4ce98e6f0324c7c92f58b4f33ff44179c67793e96e
failed_items:
  - item: li-w1i
    item_root: li-1koro
    failure_reason: dependency_not_integrated
    failure_step: li-wpt5p
    detail: li-r37 (b900adb) is not on master fc25544, so prepare-worktree created no worktree; implement attempts li-xu9uj, li-3fb8g, li-59vq8 and li-ttarv failed work_dir_missing; close-source-anchor li-4ojuh failed and anchor li-w1i is still open.
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-c9d, li-r37, li-co4, li-oo2, li-w1i, li-5ey0]
  coverage:
    - {id: li-c9d, status: covered}
    - {id: li-r37, status: covered}
    - {id: li-co4, status: covered}
    - {id: li-oo2, status: covered}
    - {id: li-5ey0, status: covered}
    - {id: li-w1i, status: not_implemented, reason: dependency_not_integrated}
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
---

# Implementation summary: build-from-convoy li-ahub (convoy li-1ad)

## Summary

Drain li-zhoc (policy `separate`, formula `do-work`) covered six members of
convoy li-1ad, "Limits v1: menu-bar app and BLE". It ended with
`gc.drain_state=failed` because one item failed: five passed and one failed.

| # | Member | Item root | Outcome | Evidence |
|---|--------|-----------|---------|----------|
| 0 | li-c9d Build and sign Limits.app | li-ic13 | pass | impl b7f8a3c, summary 932f17f in `worktrees/li-c9d` |
| 1 | li-r37 Onboarding, pairing, uninstall | li-xtrh | pass | impl 1e71e5e, summary b900adb in `worktrees/li-r37` |
| 2 | li-co4 Opt-in Claude OAuth usage provider | li-rtec | pass | impl 748c7dd, summary 370ed43 in `worktrees/li-co4` |
| 3 | li-oo2 Opt-in Claude probe | li-x4tfl | pass | impl c235a97, summary 3f335bc in `worktrees/li-oo2` |
| 4 | li-w1i README and user docs | li-1koro | **fail** | prepare-worktree li-wpt5p: `dependency_not_integrated`, because li-r37 is not on master. No worktree and no commits. Anchor li-w1i is still open. |
| 5 | li-5ey0 Fix race in Collector concurrentAndInFlight test | li-s7uur | pass | impl 493da31, summary 6c6957f in `worktrees/li-5ey0` |

All five passed worktrees are detached and based on master fc25544, and each is
clean. None of the five ranges is on master yet, because the `separate` drain
policy leaves them in the item worktrees. Review each range on its own against
fc25544.

## Intended Behavior

- **li-c9d**: `helper/scripts/build-app.sh` builds a release `Limits.app`,
  bundles `Info.plist` and entitlements, and signs it ad hoc. A release-signing
  note and a `.gitignore` entry come with it.
- **li-r37**: first-run onboarding (provider detection, BLE pairing, a cached
  device config), a `PushController` in the app, and "Uninstall Limits", which
  restores the user's Claude `settings.json` byte for byte. It adds `AtomicFile`
  and changes `PushCoordinator` so an adopted push is not re-sent.
- **li-co4**: an opt-in `ClaudeOAuthUsageProvider`, off by default. While it is
  off, the Keychain is never read.
- **li-oo2**: an opt-in `ClaudeProbeProvider` that runs `claude` on a pty at a
  configurable cadence (10, 15, 30 or 60 minutes, never under 5).
- **li-5ey0**: a test-only fix for the race in the `CollectorTests`
  concurrent/in-flight test.

## Changed Files

- li-c9d: `.gitignore`, `helper/Package.swift` (a comment only),
  `helper/Resources/Info.plist`, `helper/Resources/Limits.entitlements`,
  `helper/scripts/build-app.sh`, `helper/scripts/RELEASE-SIGNING.md`
- li-r37: `helper/Sources/LimitsApp/{AppEnvironment,AppModel,Bluetooth,LimitsMenuBarApp,OnboardingModel,OnboardingView,OnboardingWindow,PushController,SettingsView,UninstallFlow}.swift`,
  `helper/Sources/LimitsCore/Push/PushCoordinator.swift`,
  `helper/Sources/LimitsCore/Setup/{LimitsUninstaller,PairedDevice+Config,ProviderDetection}.swift`,
  `helper/Sources/LimitsCore/Store/{AtomicFile,Settings}.swift`,
  `helper/Tests/LimitsCoreTests/SetupTests.swift`
- li-co4: `helper/Sources/LimitsApp/{AppModel,SettingsView}.swift`,
  `helper/Sources/LimitsCore/Collect/{ProviderStatus,UsageProvider}.swift`,
  `helper/Sources/LimitsCore/Providers/ClaudeOAuthUsageProvider.swift`,
  `helper/Tests/LimitsCoreTests/ClaudeOAuthUsageProviderTests.swift`
- li-oo2: `helper/Sources/LimitsApp/{AppModel,SettingsView}.swift`,
  `helper/Sources/LimitsCore/Providers/ClaudeProbeProvider.swift`,
  `helper/Sources/LimitsCore/Store/Settings.swift`,
  `helper/Tests/LimitsCoreTests/ClaudeProbeTests.swift`
- li-5ey0: `helper/Tests/LimitsCoreTests/CollectorTests.swift`

Each item also adds its own `plans/epaper-usage-display/build/task-<id>-summary.md`.

## Verification

These results are reported by the implementers in their item summaries. This
handoff step checked that every commit and summary exists, that each worktree
is clean, and that each summary hash matches what is recorded above. It did not
rerun any tests.

- li-c9d: the release build passed. `swift test` was not run, because no Swift
  source changed.
- li-r37: `swift test --filter Setup` passed (10 tests). The full `swift test`
  passed 225 of 226. The one failure is the Collector race that li-5ey0 fixes,
  and it also fails on fc25544.
- li-co4: `swift test --filter OAuth` passed (12 tests) after two fixture fixes.
- li-oo2: `swift test --filter Probe` passed (22 tests) after fixes.
- li-5ey0: `swift test --filter Collector` passed 30 times in a row, and the full
  `swift test` passed. On fc25544 the same filter failed 8 times out of 10.

## Remaining Risks

- **Integration conflicts:** li-r37, li-co4 and li-oo2 all edit
  `LimitsApp/AppModel.swift` and `LimitsApp/SettingsView.swift`, and li-r37 and
  li-oo2 both edit `LimitsCore/Store/Settings.swift`. Each was built alone on
  fc25544, so merging all three may conflict or need follow-up changes. Run the
  full test suite on the merged result, not just on each item.
- **li-w1i not implemented:** the README and user docs have to wait for the
  mayor to integrate li-r37 into master and launch another run (AGENTS.md,
  "integrate each layer").
- The full-suite pass for li-r37, li-co4 and li-oo2 depends on li-5ey0's test fix
  being merged with them.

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
