# Limits

A desk e-paper display for AI subscription usage. For each subscription (Claude and Codex in v1), Limits shows a fuel-gauge dial for every limit window, with the percent left, and marks a dial stale when it can no longer update it. A small macOS menu-bar helper collects the usage on your Mac and pushes the rendered screen to an [OpenDisplay](https://opendisplay.org) e-paper display over Bluetooth LE.

Inspired by [touchbar-layers](https://github.com/Genesius001/touchbar-layers) by Genesius001, which shows the same Claude and Codex limits on the MacBook Touch Bar. Limits started as a port of its usage collection to a desk display.

![The Limits dashboard as rendered for a 400×300 display: three fuel-gauge dials, Claude 5h at 58% left and 7d at 82% with the Claude logo under each, and Codex 7d at 35% with the ChatGPT logo](helper/Fixtures/render/dashboard-fresh-400x300.png)

*The dashboard at 400×300, as the renderer draws it for the reference display (a test snapshot with sample numbers). Every number is percent **left**: a dial reads like a fuel gauge, full at F and empty at E.*

**Status:** early development. The helper builds, its tests pass and it drives a real CrowPanel 4.2" display, but there is no signed download yet and the CrowPanel support is in a fork of OpenDisplay, not upstream. See [What works today](#what-works-today).

## Build your own

What you need:

- **A Mac** running macOS 14 or later, with Bluetooth, and Claude Code and/or Codex signed in.
- **The display: an [Elecrow CrowPanel ESP32 4.2" E-Paper HMI](https://elecrow.com/wiki/CrowPanel_ESP32_E-paper_4.2-inch_HMI_Display.html)** (400×300 black-and-white, ESP32-S3, about $27 from Elecrow; also on Amazon). Two hardware revisions exist: V1.0 (SSD1683 panel) and V1.2 (UC8276C panel, a green circular sticker on the board). Limits has been tested on V1.2; [docs/devices.md](docs/devices.md) says how to tell them apart.
- **A battery.** The CrowPanel ships without one. To run it away from a USB cable, add a single-cell 3.7 V LiPo with a 2-pin SH1.0 plug; the board charges it over USB-C. Check the polarity before you plug it in, because LiPo plug wiring varies. Battery life has not been measured yet. Without a battery, run it from a USB-C phone charger. Don't leave it plugged into the Mac: the Mac's USB connection restarts it into OpenDisplay's setup mode (see [docs/devices.md](docs/devices.md#elecrow-crowpanel-esp32-42-e-paper-hmi-reference-display)).
- **A USB-C data cable**, once, to flash the firmware.

Then:

1. Flash OpenDisplay firmware with the CrowPanel presets from Limits' fork, [dcgrigsby/Firmware_Unified](https://github.com/dcgrigsby/Firmware_Unified) (branch `feat/crowpanel-42-presets`). [docs/devices.md](docs/devices.md#flashing-the-crowpanel) has the steps, including backing up the factory firmware.
2. Build and install Limits (below), then pair the display in its setup window.

Any other OpenDisplay display with a black-and-white panel should also work; see [Supported displays](#supported-displays).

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
| Elecrow CrowPanel ESP32 4.2" E-Paper HMI (reference, about $27; battery not included) | 400×300 | Works with Limits' fork of OpenDisplay (V1.2 tested); not upstream yet |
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
- On real hardware: the CrowPanel 4.2" (V1.2) draws Limits' screens pushed over Bluetooth. Still to check end to end: pairing from the app without a terminal, legibility at arm's length, behaviour across Mac sleep and wake, and power draw on battery.
- Not yet done: getting the CrowPanel presets into upstream OpenDisplay, a signed and notarized release, and hiding individual windows (Settings can hide and reorder whole providers).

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

[Apache License 2.0](LICENSE); see also [NOTICE](NOTICE). Limits ports its usage normalization, Codex app-server client, Claude Code status-line hook and optional probe from [touchbar-layers](https://github.com/Genesius001/touchbar-layers) by Genesius001 (MIT; its notice is kept in NOTICE). Thanks also to [OpenDisplay](https://opendisplay.org) and its reference client [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay).

Claude, Codex, ChatGPT, OpenDisplay, Elecrow and Seeed are trademarks of their owners. Limits is not affiliated with them; the names only describe compatibility.
