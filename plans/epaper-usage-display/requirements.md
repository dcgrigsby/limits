---
plan_slug: epaper-usage-display
phase: requirements
rig: limits
rig_root: /Users/dan/limits
artifact_root: /Users/dan/limits/plans
status: draft
created_at: 2026-12-09T15:58:00Z
updated_at: 2026-12-09T15:58:00Z
---

# Requirements: Limits, a desk e-paper display for AI subscription usage

## Problem Statement

People who pay for several AI subscriptions, such as Claude Pro/Max and ChatGPT plans with Codex, keep asking the same question: "how much do I have left, and when does it reset?" The answers are scattered across settings pages, CLIs and status lines, and each provider shows them differently. touchbar-layers answers the question on a MacBook Touch Bar, but only for Claude and Codex, and only on Macs that have a Touch Bar. Nothing gives an always-on, at-a-glance view on any desk.

## Solution

A small, inexpensive, off-the-shelf e-paper display sits on the desk. For each AI subscription it shows the percent remaining in each limit window, the time until that window resets, and how fresh the data is. A helper on the user's computer collects the usage from local sources, renders the screen, and delivers it to the display. The project is open source. Anyone can install it without cloning a repo, use it with a compatible display they already own, or buy a ready-to-use display pre-flashed by the project.

## User Stories

1. **At-a-glance usage.** As a subscriber, I glance at the display and see how much of each subscription I have left.
   - Every window each provider reports is shown, for example Claude 5-hour and weekly and Codex weekly, plus a 5-hour window on plans that have one.
   - Each window shows percent **left** (never percent used), a bar, and the time until reset.
   - The screen shows when the data was last updated. It marks stale data, and windows whose reset time has passed, so old numbers never look current.
   - A provider with no data yet shows `N/A`. The display never pretends you have 100%.
   - Text and bars are readable from about arm's length on a 7.5", 800×480, monochrome panel.

2. **Install without cloning.** As a subscriber, I install the helper with one download and no build step.
   - A single signed and notarized install (an app download or a package-manager install) sets the helper up and starts it at login.
   - On first run it detects which provider tools are installed and signed in, and shows which providers are working and why any are not.
   - An uninstall removes everything the helper added, including any changes it made to provider tools' settings.

3. **Out of the box with a pre-flashed display.** As a buyer of a display pre-flashed by the project, I go from unboxing to a working screen in about 10 minutes without a terminal.
   - Out of the box, the display shows plain-language setup instructions.
   - The helper's interface guides pairing with the display.
   - If the display cannot get updates, it says so in plain language. It never shows a cryptic error, and it never blanks the last good screen.

4. **Bring your own display.** As a maker who already owns a compatible e-paper display, I can use it by following documented steps that need no firmware toolchain.
   - At least one supported path uses existing open firmware, with no custom build.
   - The docs list supported displays, their resolutions, and how to connect each one.

5. **Privacy and trust.** As a privacy-conscious user, I can see exactly what the helper reads and sends.
   - The core feature works without any cloud service run by the project. Usage data stays on my computer and my local link to the display.
   - Provider credentials never leave the computer and are never stored on the display.
   - Only labels, percentages and reset times are sent to the display. The docs list every source the helper reads.

6. **Don't waste my limits.** As a subscriber, I don't want the display to use up my quota.
   - Any collection method that spends provider quota is opt-in and documented, and its frequency can be configured.
   - Provider calls are rate-limited: at least 5 minutes apart, with exponential backoff after HTTP 429 that honours `Retry-After`.

7. **Choose what's shown.** As someone with several subscriptions, I choose which providers and windows appear, and in what order.
   - v1 supports Claude (Pro/Max) and Codex (ChatGPT plans).
   - Providers plug in through a documented adapter interface, so others can be added without changing the renderer or the delivery code.
   - Settings let me hide, show and reorder providers and windows.

8. **Produce units to sell.** As the seller, I can source and prepare displays at small scale.
   - The reference display can be bought singly on Amazon and in bulk on AliExpress or from the vendor.
   - Flashing and provisioning a unit is a repeatable, scripted procedure with a quick QA check.
   - Shipped units comply with the firmware's license (a source offer) and use branding that does not trade on others' trademarks.

## Out Of Scope

- The display signing in to AI providers directly. Credentials stay on the computer.
- A hosted cloud relay or any paid service run by the project. Possible later.
- Custom hardware: PCBs, enclosure manufacturing, or new radio certification.
- Electronic shelf labels driven through OpenEPaperLink access points, and stock-firmware BLE shelf labels. Possible later adapters.
- Providers other than Claude and Codex in v1. They stay possible through the adapter interface.
- A helper for Windows or Linux in v1. Default: macOS first.
- Touch or interactive dashboards. Device buttons beyond a "refresh now" action are out.

## Other Notes

- **Sourcing rule (from the user, 2026-12-09).** Prefer hardware that can be bought singly on Amazon and then in bulk from AliExpress or similar.
- **Reference hardware (to be confirmed).** Research recommends the Seeed Studio reTerminal E1001: about $79 to $90, Amazon B0FRFHVHNZ, Seeed's official AliExpress stores, 7.5" 800×480 4-gray, Wi-Fi and BLE, battery, case and stand. See `research.md`.
- **The device can't authenticate itself.** Usage comes from local tools (the Codex app-server and Claude Code's status line) or from a token in the Keychain, so a helper on the computer is required. See `research.md`.
- **Starting point.** touchbar-layers (MIT) at <https://github.com/Genesius001/touchbar-layers> shows the data sources, normalization, colour thresholds, staleness and backoff rules. `research.md` summarizes them. Reuse it with attribution.
- **Licences.** Candidate firmware (TRMNL and OpenDisplay) is GPL-3.0. Shipping pre-flashed units means offering the matching source.
- **Decisions still to make, one at a time:**
  1. How the screen reaches the display in v1: BLE push, Wi-Fi pull, or both. The trade-offs are in `research.md`.
  2. How Claude usage is collected. One option is Claude Code's status line plus an optional probe, which needs no token but spends a little quota. The other is the OAuth usage endpoint, which reads the Keychain token, spends no quota, and returns more data.
  3. Whether a macOS-only helper is right for v1.
  4. Which providers beyond Claude and Codex are must-haves, and when.
  5. Whether to sell pre-flashed units at v1 launch or later.
  6. The product name. "Limits" is the working name.
