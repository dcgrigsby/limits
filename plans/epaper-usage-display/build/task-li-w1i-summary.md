---
schema: gc.build.implementation-summary.v1
title: "li-w1i: README and user docs"
workflow:
  id: li-srnfp
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-w1i
step_bead: li-smvui
worktree: /Users/dan/limits/worktrees/li-w1i
base_revision: a110987
implementation_commit: 1d9a3c7ff0abb8d3e99e5f1256b12300d04f4830
created_at: "2026-12-10T19:33:42Z"
trace:
  upstream:
    - path: beads/li-w1i
      hash: "bead:li-w1i"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, AC-001, AC-002, VER-001]
    - path: plans/epaper-usage-display/requirements.md
      hash: "git:a110987"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:a110987"
    - path: README.md
      hash: "sha256:160bfc5db97dab6a305395591e00b98878e5f8c07e33e397e83ee1c01fd59d49"
    - path: docs/setup.md
      hash: "sha256:9778cc1e16aeaadda8d68f9b0c8d85e8ccd78a4af9179b3e75647fbbfe4186bd"
    - path: docs/devices.md
      hash: "sha256:e5277326ba79e27baa289458dd9f02be4a3cd6ad94b89d21a02e17dd8a6abda3"
    - path: docs/privacy.md
      hash: "sha256:6f5e8d6987f49a04fa6ac137352baee0040062a87014e1073e93dde11d00788f"
    - path: docs/data-sources.md
      hash: "sha256:694ae685268f3d66cea6c4f2115f28c32389a9eea1cf1998644782e96648a53d"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: VER-001, status: covered}
---

# li-w1i: README and user docs

## Summary

Wrote the user-facing documentation for Limits v1 in the item worktree, as one commit (`1d9a3c7`) on top of `master` at `a110987`:

- `README.md`: what Limits is, the rendered 400×300 dashboard (the committed renderer snapshot `helper/Fixtures/render/dashboard-fresh-400x300.png`, so it stays in step with the renderer), what the screen shows, install (release path without a terminal, plus build-from-source today), supported displays, a privacy summary, an honest "what works today" list, layout, building, credits and trademarks.
- `docs/setup.md`: the terminal-free app path, step by step through the real onboarding screens (providers, status line consent, Bluetooth, pairing, done), the menu, Settings, uninstall and a troubleshooting table built from the app's actual status strings.
- `docs/devices.md`: what a display needs, the CrowPanel 4.2" reference (specs, sourcing, status: OpenDisplay port not done yet, planned flashing steps), the Seeed OpenDisplay 4.26" kit, other OpenDisplay displays, and what is out of scope for v1.
- `docs/privacy.md`: everything that leaves the Mac, every source read, every file written (with modes), credential handling, the opt-ins and their costs, rate limits, unencrypted Bluetooth, and removal.
- `docs/data-sources.md`: the Codex app-server, the Claude status line (install, tee, read, uninstall), the probe, the OAuth usage endpoint, CodexBar (not used), the `UsageProvider` adapter interface, display rules, and OpenDisplay delivery, linking the existing `docs/opendisplay-protocol.md`.

Every factual claim was checked against the code at `a110987` (provider sources, `ClaudeSettingsInstaller`, `StatusLineTee`, `LimitsUninstaller`, `UninstallFlow`, `OnboardingView`/`OnboardingModel`, `SettingsView`, `ProviderStatus`, `PushPolicy`, `ODUploader`), not only against the plan.

## Intended Behavior

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| AC-001 | covered |
| AC-002 | covered |
| VER-001 | covered |

- REQ-001: README.md has what it is, a screenshot of the rendered dashboard, install, supported displays and a privacy summary.
- REQ-002: docs/devices.md covers the CrowPanel 4.2" reference, Seeed OpenDisplay kits, other OpenDisplay devices and flashing steps.
- REQ-003: docs/setup.md exists and walks the setup.
- REQ-004: docs/privacy.md lists every source read, what is sent to the display, credential handling and opt-in costs.
- REQ-005: docs/data-sources.md covers the Codex app-server, the Claude status line, the probe, the OAuth endpoint and the protocol notes.
- REQ-006: touchbar-layers is credited in README.md and docs/data-sources.md, pointing at NOTICE.
- AC-001: privacy.md has a "What leaves the Mac" table and a "What Limits reads" table covering all four collection paths, Bluetooth advertisements, the display config, `~/.claude/settings.json` and the Keychain item.
- AC-002: devices.md lists supported devices; setup.md documents the app path entirely through the app's UI (the only terminal mentions are optional Codex sign-in and the probe's folder-trust prompt, both outside the default path).
- VER-001: manual review of the Markdown (read-through of every file plus a relative-link and anchor check); see Verification.

## Changed Files

- `README.md` (rewritten from the skeleton)
- `docs/setup.md` (new)
- `docs/devices.md` (new)
- `docs/privacy.md` (new)
- `docs/data-sources.md` (new)

`docs/opendisplay-protocol.md` is unchanged and linked from data-sources.md and the README.

## Verification

- First verification command: `python3 /private/tmp/claude-501/s/782946238788/scratchpad/checklinks.py .` (run from the worktree; checks every relative link and `#anchor` in README.md and docs/*.md, skipping code blocks). Result: pass, "checked 24 relative links in 6 files, 0 problems".
- Claims checked against source with targeted `grep`/`sed` reads of the files listed in Summary. Three draft claims were corrected as a result: the OAuth opt-in replaces the status line rather than falling back to it (`UsageProviders.enabled`); `esptool` is not a `spike/` dependency; the README no longer says re-running setup repairs a moved app (`refreshStatusLine` treats any `limits-statusline` path as installed).
- Final proof command: `cd /Users/dan/limits/worktrees/li-w1i && python3 /private/tmp/claude-501/s/782946238788/scratchpad/checklinks.py . && git diff --stat a110987..HEAD -- . ':!plans'` (after both commits). Result: pass; link check "checked 24 relative links in 6 files, 0 problems", and outside `plans/` the item changes only README.md and the four new docs/ files (5 files, 449 insertions, 3 deletions).
- No Swift code changed, so `swift build`/`swift test` were not rerun; master at `a110987` was verified by the mayor's integration.

## Remaining Risks

- Not reviewed in a rendered Markdown viewer by a human; the bead's verification is "manual: review rendered markdown". The image path and tables were checked structurally only.
- Hardware claims are unverified: no display has been tested end to end (li-4v9, li-7w1 open). The CrowPanel flashing steps are the plan's intended procedure, marked as planned; they must be replaced with confirmed steps (preset name, Toolbox flow, download-mode buttons) when li-2kx lands.
- The release install path (DMG on GitHub Releases, Homebrew cask) describes a release that does not exist yet (no Developer ID, no remote). The README says so.
- Code gaps the docs state plainly rather than hide: hiding single windows is in the settings model (`hiddenWindowIDs`) but not in the UI or renderer; v1 writes no log files although uninstall removes `~/Library/Logs/Limits/`.
- Doc/code mismatch found, not fixed (out of this item's file boundary): `ClaudeOAuthUsageProvider`'s doc comment says the status line "remains the fallback", but `UsageProviders.enabled` uses the OAuth provider instead of the status line while the opt-in is on. The user docs describe the code's actual behaviour.
- Moving Limits.app after installing the status line breaks Claude collection and the user's passed-through status line; setup's status-line step then still reports "installed". Documented as "keep Limits in Applications"; a code fix would belong to the onboarding item.
