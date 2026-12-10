---
schema: gc.build.review.v1
workflow:
  id: li-22fco
  formula: build-from-convoy
methodology:
  pack: gascity
  name: review
producer:
  formula: build-from-convoy
  stage: review
  attempt: 1
status: approved
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-w1i]
    - path: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-22fco.md
      hash: sha256:8072c00a2259f713a815c079fe7b2fb0e74023f55206603bc2b9db952652e4e5
    - path: /Users/dan/limits
      hash: git:a110987
    - path: /Users/dan/limits/worktrees/li-w1i
      hash: git:9868563
  coverage:
    - id: li-w1i
      status: covered
      rationale: README.md and docs/setup.md, devices.md, privacy.md and data-sources.md cover every item in the bead, and both acceptance criteria are met. Spot checks of about 40 claims against the code at a110987 found one wrong menu label (F1, minor). Links are clean. The work merges into master without conflicts.
---

# Implementation review: build-from-convoy li-22fco (convoy li-1ad)

- Review step: li-uady4 (attempt 1), logical li-6qkor
- Reviewer: gc-wisp-ln9z3u (gc.implementation-reviewer), 2026-12-10T19:50Z
- review_mode: agent, interaction_mode: interactive. No questions were asked and no files in the item were changed. Ambiguity is recorded below.
- Review base: master a110987.
- Review subject: li-w1i "README and user docs", read from its detached worktree `worktrees/li-w1i`. The range is a110987..9868563: implementation 1d9a3c7, plus summary commit 9868563. It contains docs only, with no Swift or `spike/` changes.
- Previous review reports: `review-report.md` (li-4c6), `review-report-li-ma7c.md`, `review-report-li-55wq.md`, `review-report-li-0sl4.md` and `review-report-li-f6w2.md` / `-r1`.

## Verdict

**approved.**

The docs cover everything the li-w1i bead asks for:

- **README:** what Limits is, the rendered-dashboard screenshot (`helper/Fixtures/render/dashboard-fresh-400x300.png`; the alt text matches the image), install for release and from source, supported displays, a privacy summary, and credit to touchbar-layers.
- **devices.md:** the CrowPanel 4.2" reference, the Seeed kit, other OpenDisplay devices, and flashing steps that are clearly marked as planned.
- **setup.md**, **privacy.md** (every source read, what goes to the display, credential handling, opt-in costs) and **data-sources.md** (Codex app-server, status line, probe, OAuth endpoint, protocol notes).

Both acceptance criteria are met:

1. privacy.md has a "What leaves the Mac" table and a "What Limits reads" table that together list every data source.
2. setup.md walks the app path with no terminal. The terminal appears only as an optional alternative (`codex login`) or for the probe opt-in's one-time folder trust, and the docs say so.

The docs are accurate where I checked them against the code:

- menu labels and shortcuts (⌘R, ⌘,);
- onboarding button and message strings;
- error strings in the menu and troubleshooting tables;
- signal-strength words;
- backoff: 5 minutes, 15 s slack, doubling to 60 minutes, honouring `Retry-After`;
- probe: `haiku`, 120 s, at most 8 keys, `probe/` with mode 0700;
- OAuth: Keychain item `Claude Code-credentials`, the `anthropic-beta` header;
- status line: mode 0600 cache and the fallback-line format;
- BLE: 230-byte chunks, a 512-byte zlib window, one retry after 5 s on busy;
- the `~/Library/Logs/Limits` folder;
- the collection triggers.

The one defect is a wrong menu label in setup.md (F1). It is one sentence and does not block integration. Nothing here needs the human.

## Findings

| # | Severity | Finding | Evidence | Fix handoff |
|---|----------|---------|----------|-------------|
| F1 | minor | setup.md step 4 says that after **Skip Display Setup** you "can pair one later with **Pair a Display…** in the menu". With no display paired, the menu item is labelled **Set Up Limits…**. **Pair a Display…** appears in the menu only once a display is paired, and in Settings > Display. A user who skipped pairing will look for a menu item that does not exist. | `LimitsMenuBarApp.swift:74`: `model.settings.pairedDevice == nil ? "Set Up Limits…" : "Pair a Display…"`. The app's own text agrees with the code: `OnboardingView.swift:179` says "pair a display later with Set Up Limits… in the menu". | One-line doc fix in `docs/setup.md` §4, for example "You can pair one later with **Set Up Limits…** in the menu, or **Pair a Display…** in Settings." It can go in with the integration or in a later docs touch-up. A fix loop is not needed. |
| F2 | info | The "Remaining Risks" in the item summary are accurate and are outside this item: the `ClaudeOAuthUsageProvider` comment versus `UsageProviders.enabled` (the docs follow the code: OAuth replaces the status line), status-line breakage when the app is moved (the docs warn about it), the release path that does not exist yet (the docs say so), and hardware claims that have not been verified (marked as planned or untested). | `task-li-w1i-summary.md`, "Remaining Risks". | Carry forward. The code-comment mismatch and the app-move breakage belong to follow-up code beads, not to the docs. |
| F3 | info | The bead's verification is "manual: review rendered markdown". This review read the Markdown source and checked links and anchors, but did not view it in a renderer. The tables and code fences are well formed. | See Verification. | Human: glance at the README on GitHub after integration. |

Unresolved findings: F1 (minor, non-blocking), and F3 (needs a human look at the rendered Markdown). F2 is carried forward.

Drift observations: there is no plan drift. The plan's layout puts `README.md` at the root and the docs under `docs/`. The bead asked for exactly these five files plus credits, and the implementation adds nothing beyond them except the item summary. The docs describe v1 behaviour as built at a110987 rather than as planned. Where the code differs from the plan, they follow the code and label the gap. For example, hiding single windows is "not available yet", and the CrowPanel port is "planned but not done".

Unresolved ambiguity: the review subject sits in a detached worktree, not on master, as the implementation summary states. Under the rig's AGENTS.md process, the mayor integrates it after this run. F1 is minor enough that `approved` was chosen over `changes_required`, so a fix loop is not spent on one sentence.

Fix-attempt count: 0. No review-fix loop has run for li-22fco.

### Coverage

| ID | Status |
| --- | --- |
| li-w1i | covered |

## Verification

All checks ran on 2026-12-10 at about 19:45Z, read-only against `worktrees/li-w1i` (HEAD 9868563, clean) and master a110987.

- `git log a110987..HEAD` in the worktree lists 2 commits: 1d9a3c7 (docs) and 9868563 (summary). `git diff --stat`: 6 files, 563 insertions and 3 deletions.
- `git merge-tree --write-tree master 9868563`: exit 0, so the range merges without conflicts.
- `git diff --check a110987..HEAD`: no whitespace errors.
- Relative-link and anchor check over README.md and docs/*.md: 24 links, 0 broken. This matches the implementer's result.
- The referenced files exist: `helper/Fixtures/render/dashboard-fresh-400x300.png`, `helper/scripts/build-app.sh`, `helper/scripts/RELEASE-SIGNING.md`, `LICENSE`, `NOTICE` (touchbar-layers MIT), `docs/opendisplay-protocol.md`.
- Claims were checked against the source by grep. The files checked:
  - `LimitsApp/LimitsMenuBarApp.swift`, `OnboardingView.swift`, `SettingsView.swift`, `AppModel.swift`, `LoginItem.swift`;
  - `LimitsCore/Normalize/Backoff.swift`, `Providers/*`, `OpenDisplay/ODFrameEncoder.swift`, `ODUploader.swift`, `Store/AtomicFile.swift`;
  - the status-line cache writer.

  Only F1 differed from the code.
- No build or tests were run, because no code changed.
