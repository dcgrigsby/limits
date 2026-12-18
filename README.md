# Limits

A desk e-paper display for AI subscription usage. For each subscription (Claude and Codex in v1), Limits shows a fuel-gauge dial for every limit window, with the percent left, and marks a dial stale when it can no longer update it. A small macOS menu-bar helper collects the usage on your Mac and pushes the rendered screen to an [OpenDisplay](https://opendisplay.org) e-paper display over Bluetooth LE.

![The Limits dashboard as rendered for a 400×300 display: three fuel-gauge dials, Claude 5h at 58% left and 7d at 82% with the Claude logo under each, and Codex 7d at 35% with the ChatGPT logo](helper/Fixtures/render/dashboard-fresh-400x300.png)

*The dashboard at 400×300, as the renderer draws it for the reference display (a test snapshot with sample numbers). Every number is percent **left**: a dial reads like a fuel gauge, full at F and empty at E.*

**Status:** early development. The helper builds and its tests pass, but there is no signed download yet, and the reference display (the CrowPanel 4.2") still needs its OpenDisplay port. See [What works today](#what-works-today).

## What it shows

- One dial per account-wide limit window the plan has: `5h` then `7d`, or `7d` alone, so two to four dials with both providers on. Model-scoped windows, such as a weekly Opus limit, are not drawn; the menu still lists them. Dials sit side by side, with the provider's logo under each: the Claude mark for Claude, the ChatGPT mark for Codex. A provider turned off in Settings is not drawn.
- Each dial is a fuel gauge: the needle sweeps from E (empty, lower left, with a heavy band for the last 20%) to F (full, lower right), and the percent left is printed large below it.
- No header, clock, reset times or plan names: the screen shows only what you need at a glance.
- A dial reads **stale** (a black pill, no needle, no number) when Limits cannot update it: the provider's latest check failed, or the Mac is asleep, or Limits has quit. Just before the Mac sleeps and when Limits quits, it sends a screen with every dial stale; on wake the numbers come back. An idle Claude Code is not stale: its numbers are simply the latest.
- `—` marks a window whose reset time has passed with no newer data, and `N/A` means a provider has never reported. Limits never pretends you have 100%.

The Claude and ChatGPT logos are Anthropic's and OpenAI's marks, taken from their macOS apps. Using them on a display you build for yourself is fine; selling pre-flashed or pre-built units with them needs Anthropic's and OpenAI's permission.

## Install

**Once a release exists** (no terminal needed):

1. Download `Limits.dmg` from the project's GitHub Releases page (a Homebrew cask is planned too).
2. Drag Limits to Applications and open it. It lives in the menu bar.
3. Follow the setup window. [docs/setup.md](docs/setup.md) walks through each step.

No release exists yet: Limits needs an Apple Developer ID to be signed and notarized (see [helper/scripts/RELEASE-SIGNING.md](helper/scripts/RELEASE-SIGNING.md)).

**From source, today** (macOS 14 or later, Xcode 16 or later):

```sh
cd helper
swift build
swift test
./scripts/build-app.sh       # builds and ad-hoc signs build/Limits.app
open build/Limits.app
```

An ad-hoc-signed app runs on the Mac that built it. Move it to `/Applications` before you run setup: the Claude status line points at the copy of `limits-statusline` inside the app, so moving the app afterwards stops Claude collection (and hides your own status line, if Limits was passing one through).

## Supported displays

Limits drives any black-and-white display running OpenDisplay firmware 3.x over Bluetooth LE. Details and flashing steps are in [docs/devices.md](docs/devices.md).

| Display | Size | Status |
| --- | --- | --- |
| Elecrow CrowPanel ESP32 4.2" E-Paper HMI (reference, about $27) | 400×300 | Needs the OpenDisplay port, which is planned but not done yet |
| Seeed OpenDisplay 4.26" Mono Kit | 800×480 | Ships with OpenDisplay; nothing to flash |
| Other OpenDisplay displays with a monochrome panel | varies | Should work; not tested |

Colour and grayscale panels, Wi-Fi displays (TRMNL and its self-hosted server protocol), and shelf labels are not supported in v1.

## Privacy in brief

- Everything runs on your Mac. Limits has no server and no account.
- It reads usage from tools already on your Mac: the Codex app-server, and Claude Code's status line. Two opt-ins, both off by default, make Claude data fresher: a background probe that spends a small amount of your Claude quota, and Claude's usage endpoint, which reads Claude Code's sign-in token from the Keychain at call time.
- Only a picture of the dashboard goes to the display: dials, the time left until each limit resets, percentages and provider logos. Credentials never leave your Mac and are never stored by Limits.
- Uninstall restores your Claude Code status line and deletes everything Limits wrote.

The full list of what is read, written and sent is in [docs/privacy.md](docs/privacy.md); how each source works is in [docs/data-sources.md](docs/data-sources.md).

## What works today

- The helper: collection from Codex and the Claude status line, both opt-ins, rendering, the OpenDisplay protocol and Bluetooth push, the menu-bar app, onboarding, pairing, and uninstall. These are covered by unit and golden-vector tests.
- Not yet checked on real hardware: pairing and pushing to a physical display, legibility at arm's length, and behaviour across Mac sleep and wake.
- Not yet built: the CrowPanel port, a signed and notarized release, and hiding individual windows (Settings can hide and reorder whole providers).

## Repository layout

- `helper/`: the Swift package for macOS 14 and later. It holds the `LimitsCore` and `LimitsBLE` libraries, the `LimitsApp` menu-bar app, and the `limits-statusline` and `limits-cli` tools.
- `spike/`: a Python project built on `py-opendisplay` that generates the golden vectors and pushes test images to real hardware.
- `docs/`: [setup](docs/setup.md), [devices](docs/devices.md), [privacy](docs/privacy.md), [data sources](docs/data-sources.md) and [OpenDisplay protocol notes](docs/opendisplay-protocol.md).
- `plans/`: requirements, research and the implementation plan.

## Building

You need Xcode 16 or later (Swift 6).

```sh
cd helper
swift build
swift test
```

`limits-cli` (`swift run limits-cli --help`) collects, renders and pushes from the terminal, for development and QA.

## Credits and licence

MIT; see [LICENSE](LICENSE). Limits ports its usage normalization, Codex app-server client, Claude Code status-line hook and optional probe from [touchbar-layers](https://github.com/Genesius001/touchbar-layers) by Genesius001 (MIT); see [NOTICE](NOTICE). Thanks also to [OpenDisplay](https://opendisplay.org) and its reference client [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay).

Claude, Codex, ChatGPT, OpenDisplay, Elecrow and Seeed are trademarks of their owners. Limits is not affiliated with them; the names only describe compatibility.
