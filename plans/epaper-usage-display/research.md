---
plan_slug: epaper-usage-display
phase: research
rig: limits
rig_root: /Users/dan/limits
artifact_root: /Users/dan/limits/plans
status: draft
created_at: 2026-12-09T15:58:00Z
updated_at: 2026-12-09T16:25:00Z
---

# Research: e-paper desk display for AI subscription usage

Research done 2026-12-09 by the mayor. Prices and stock were checked that day and change often.

## Summary

- **Reference device (user decision, 2026-12-09): Elecrow CrowPanel ESP32 4.2" E-Paper HMI Display.**
  - **Hardware:** 400×300 black-and-white panel (SSD1683 driver), ESP32-S3-WROOM-1-N8R8 with Wi-Fi and BLE 5, white acrylic case, back/home/boot buttons, a rotary switch, and a TF card slot.
  - **Power:** a 2.2 to 3.7 V battery connector, but no battery is included, so it runs on USB by default.
  - **Price and sourcing:** about $27 from Elecrow. Single units on Amazon (B0G43FCHFX); bulk from Elecrow's AliExpress store.
  - **Why it was chosen:** it fits the user's budget (about a third of the E1001's price, roughly $30) and size (credit card) constraints, added 2026-12-09.
- **Transport (user decision): Bluetooth push.** OpenDisplay does not support the CrowPanel yet, so v1 includes adding it. Its module matches OpenDisplay's existing `s3-n8r8` ESP32-S3 build target, and panels and pins are configuration. If the port stalls, TRMNL firmware already has a `CrowPanel42` build target, so Wi-Fi pull works today.
- **The same helper code supports any OpenDisplay display.** That includes the Seeed OpenDisplay 4.26" Mono Kit: $39.90 from Seeed, BLE only, 2000 mAh battery, shipped with OpenDisplay installed. It works today with no firmware work, but it is not sold on Amazon.
- **The device cannot fetch usage itself, so a local helper is required.** The numbers come from programs and sign-ins on the computer (see Data sources).
- **The first 7.5" survey is kept below for reference.** The reTerminal E1001 it recommended was dropped as too large and about three times the budget.

## Revised target: about $30, credit-card size (2026-12-09)

Constraints the user added on 2026-12-09: about a third of the E1001's price (roughly $30 a unit), and credit-card size. A credit card is 85.6 × 54 mm, which means panels of roughly 3.7" to 4.3". The Amazon-then-AliExpress sourcing rule still applies.

| Device | Price | Amazon / AliExpress | Display | Radio | Power and enclosure | Firmware support today | Notes |
|---|---|---|---|---|---|---|---|
| **Elecrow CrowPanel ESP32 4.2" E-Paper HMI (chosen)** | about $27 (Elecrow) | Yes: B0G43FCHFX, also rebadged as Ideaqux B0HJ8JM4JQ / Elecrow store | 4.2" 400×300 black and white (SSD1683); active area about 85 × 64 mm | ESP32-S3-WROOM-1-N8R8, Wi-Fi + BLE 5 | Acrylic case; battery connector (2.2 to 3.7 V) but no battery; buttons and a rotary switch; TF slot | TRMNL firmware (`CrowPanel42` target); Arduino, ESP-IDF, CircuitPython. **Not OpenDisplay yet** | Meets price, size and sourcing. BLE push needs the OpenDisplay port |
| Seeed OpenDisplay 4.26" Mono Kit | $39.90 (Seeed) | No / Seeed's AliExpress store, listed higher (about $60) | 4.26" 800×480, optional 4-gray | BLE only (nRF52840) | 2000 mAh (about 2 years at 15-minute updates), case | OpenDisplay preinstalled | BLE push works today and battery life is best, but it misses the price and Amazon rules |
| Waveshare ESP32-S3-ePaper-3.97 | $34.99 to $47.99 | Yes: B0GS8X3DM6 without battery, B0GS8YXDQN with battery / Waveshare store | 3.97" 800×480, 4 gray, 0.6 s partial refresh; active area 86.4 × 51.8 mm | ESP32-S3R8, Wi-Fi + BLE 5 | Optional battery; no case or stand; rotary switch | Arduino and ESP-IDF only. TRMNL's `WAVESHARE_397` target is a XIAO-driven panel, not this board | Sharpest screen, but needs firmware work for any transport. Out of stock at Waveshare on 2026-12-09 |
| Seeed reTerminal sticky | $39.90 early-bird; about €59 to €63 regular | Not checked | 3.97" 800×480, touch | ESP32-S3, Wi-Fi + BLE | 750 mAh, magnetic | OpenDisplay (`s3-n32r8-extuart`), TRMNL | Over budget at the regular price |
| 4.2" BLE shelf labels (Picksmart/Gicisky, Minew and others) | about $22 to $35 | Mixed | 400×300, often 3-color | BLE, vendor protocols | Coin cell, years | Reverse-engineered | Protocol risk; slow 3-color refresh |

### Porting the CrowPanel to OpenDisplay (to confirm in the spike)

- OpenDisplay 3.x drives panels from configuration. The init, refresh, waveform, busy and sleep sequences arrive in config packets, and panels are defined in `panels/panels.yaml`.
- Pins come from a board preset kept in the repo. A new MCU or memory layout needs a new build target.
- The CrowPanel's ESP32-S3-WROOM-1-N8R8 matches the existing `s3-n8r8` target. So the expected work is a board and display preset, plus an SSD1683 panel entry if one is missing, contributed upstream.
- The board's e-paper power-enable pin and button GPIOs also need mapping.
- Source: <https://opendisplay.org/protocol/adding-displays.html>, <https://github.com/OpenDisplay/Firmware_Unified/blob/main/docs/HARDWARE_MATRIX.md>

### First hardware spike (buy one CrowPanel 4.2" on Amazon)

1. Flash OpenDisplay's `s3-n8r8` build with a CrowPanel preset, then push a 400×300 image over BLE from macOS (`py-opendisplay` with bleak/CoreBluetooth).
2. As a fallback check, flash TRMNL firmware (`CrowPanel42`) and point it at a local stub server that implements BYOS.
3. Measure USB idle current while BLE is listening, and check whether a LiPo on the battery connector is practical.
4. Check that 1-bit text and bars at 400×300 are legible from desk distance.
5. Optional: buy one Seeed OpenDisplay 4.26" kit to test the helper's BLE push against hardware known to work.

## Data sources (from touchbar-layers, MIT)

Source: <https://github.com/Genesius001/touchbar-layers> (read at commit 39b9b2f, 2026-12-09). It covers **Claude and Codex only**.

| Provider | How touchbar-layers gets it | Data | Cost and caveats |
|---|---|---|---|
| Codex (ChatGPT plans) | Spawns `codex app-server` and talks JSON-RPC over stdio: `initialize`, then `initialized`, then `account/rateLimits/read` | One entry per limit: `primary` and `secondary` windows, each with `usedPercent`, `windowDurationMins` and `resetsAt` (Unix seconds). Also `planType`, `credits` and `rateLimitResetCredits` | Free. Needs the `codex` CLI or the ChatGPT/Codex app, signed in. Binary lookup: `PATH`, then `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`, then `/Applications/Codex.app/Contents/Resources/codex`, then Homebrew paths |
| Claude (Pro/Max) | Claude Code passes `rate_limits` on stdin to the configured status-line command. touchbar-layers installs a status-line script that saves only those numbers | `five_hour` and `seven_day`, each with `used_percentage` and `resets_at` (Unix seconds) | Free and passive while you use Claude Code. To keep the numbers fresh, touchbar-layers also runs a probe: every 10 minutes it starts `claude --model haiku` in a pseudo-terminal with a one-letter prompt. That is about 144 requests a day and spends a sliver of your limit. Its installer will not replace a status line you already have |
| Claude (alternative) | `GET /api/oauth/usage` | `five_hour`, `seven_day`, `seven_day_opus` and other windows, each with `utilization` and `resets_at`. Richer, including model-scoped windows | Needs Claude Code's OAuth token from the macOS Keychain. The endpoint is undocumented. touchbar-layers chose not to do this. Its parser already handles this response shape |
| Many providers | Optional CodexBar CLI: `codexbar usage --provider <p> --format json --json-only` | `primary`, `secondary` and `tertiary` windows | A third-party dependency. Useful for providers beyond Claude and Codex |

### Calculation rules worth keeping (from `lib/quota-core.mjs`)

- `remaining = 100 − clamp(used, 0, 100)`, rounded to 0.1. Always show percent **left**, never percent used.
- Label a window by its length, not its position: 300 min is `5h`, 10080 min is `7d`, otherwise `Nd`, `Nh` or `Nm`. Model or limit scopes get a prefix. Unscoped windows sort first, then by length.
- Colour by remaining: above 60 is green, 30 to 60 yellow, 10 to 30 orange, below 10 red. Grey means stale. On monochrome e-paper these become gray levels or patterns.
- **Stale** means no data, or data older than 30 minutes. A failed poll keeps the last values and records the error.
- **Expired** means the window's reset time has passed: show `—` for the time and mark it with `~`.
- Show `N/A` when there has never been any data. Never pretend 100%.
- Rate limiting: at least 5 minutes between provider calls (with 15 s of slack), and exponential backoff to 60 minutes after an HTTP 429, honouring `Retry-After`.
- The cache file is written atomically with mode `0600` and holds only percentages, reset times and labels.

### Why the device can't authenticate on its own

The Codex numbers come from a local app-server that uses the desktop sign-in. The Claude numbers come from Claude Code's status line, or from an OAuth token kept in the macOS Keychain. Copying long-lived OAuth refresh tokens onto a Wi-Fi gadget is a security risk, the endpoints are undocumented, and the Codex app-server exists only on the computer. A helper on the computer is required. A cloud relay could later let the display work away from that computer, at the cost of hosting and privacy.

### Not covered yet

Gemini / Antigravity, Cursor, OpenCode Go, DeepSeek, GitHub Copilot and others each need their own source research. CodexBar covers several of them.

## Device options: first 7.5" survey (superseded)

This was the survey before the budget and size constraints existed. The revised target above replaces it. The sourcing rule (from the user, 2026-12-09) is: single units on Amazon, then bulk from AliExpress or similar.

| Device | Price (single) | Amazon / AliExpress | Display | Radio | Power and enclosure | Firmware paths | Verdict |
|---|---|---|---|---|---|---|---|
| **Seeed reTerminal E1001** | $79 (Seeed), about $90 on Amazon | Yes (B0FRFHVHNZ) / Yes (Seeed stores) | 7.5" 800×480 mono, 4 gray | Wi-Fi + BLE 5 (ESP32-S3) | 2000 mAh, case and stand included | TRMNL firmware (browser flasher), OpenDisplay (browser Toolbox preset `reterminal-e1001`), ESPHome, Arduino/ESP-IDF | **Reference device** |
| Seeed reTerminal E1002 | about $99 | Yes (B0FW9XF6DG) / Yes | 7.3" Spectra 6 color | Same | Same | Same | Possible color model; a full refresh takes about 35 s |
| Seeed OpenDisplay 4.26" Mono Kit | $39.90 (Seeed), about $60 on AliExpress | Not found on Amazon / Yes | 4.26" 800×480 mono (4 gray optional) | BLE only (nRF52840) | 2000 mAh (about 2 years at 15-minute updates), 3D-printed case, no stand | OpenDisplay preinstalled | Cheapest enclosed BLE option, but it fails the Amazon rule today |
| TRMNL 7.5" OG DIY Kit | about $45 | Not checked / Yes | 7.5" 800×480 mono | Wi-Fi (XIAO ESP32-S3 Plus) | 2000 mAh, no enclosure | TRMNL firmware | For makers |
| Seeed XIAO 7.5" ePaper Panel | $69 to $85 | Not checked | 7.5" 800×480 | Wi-Fi (ESP32-C3) | Not checked | TRMNL, OpenDisplay, ESPHome | For makers |
| M5Stack PaperS3 | about $59 | Not confirmed / M5Stack store | 4.7" 960×540, 16 gray, touch | Wi-Fi + BLE | Battery, case | TRMNL firmware has a build target (`TRMNL_X_PAPERS3`) | Supported if you already own one |
| LilyGo T5 4.7" S3 Pro | $71 to $81 | Yes / LilyGo store | 4.7" 960×540, touch | Wi-Fi + BLE (+ LoRa) | Battery; 3D-printed case | TRMNL firmware has a build target (`TRMNL_X_LILYGO_T5PRO`) | Supported if you already own one |
| TRMNL (OG / X) | Not checked | trmnl.com | 7.5" / 10.3" | Wi-Fi | Yes | TRMNL | Owners point it at our helper (BYOS). Not something we resell |
| Shelf labels + OpenEPaperLink | Pre-flashed tags $19 to $22 (Tindie); access point kit about $25 to $40 | Mostly eBay and Tindie; used supply | 1.5" to 7.4" (a 4.2" tag is 400×300) | IEEE 802.15.4 via an access point | Coin cell, years | OpenEPaperLink firmware. Flashing needs a programmer unless bought pre-flashed | **Not for v1.** Needs an access point and flashing, supply is inconsistent, and pre-flashed sellers allow personal or DIY use only. Could be a later output adapter that uploads to the access point over HTTP |
| Stock-firmware BLE shelf labels (Gicisky/Picksmart, Zhsunyco, "7.5in Bluetooth 3-color" listings on Amazon) | Cheap | Yes / Yes | 2.1" to 10.2", often 3-color | BLE with vendor protocols | Coin cell | Reverse-engineered protocols through Home Assistant custom integrations; some need flashing | **Not for v1.** Each vendor's protocol is a risk, and 3-color refresh is slow. Could be a later adapter |
| Meeting-room door signs (for example Joan) | $500 and up | n/a | n/a | n/a | n/a | Closed | Too expensive and closed |

## Connectivity: BLE push vs Wi-Fi pull

| | BLE push (OpenDisplay) | Wi-Fi pull (TRMNL BYOS) |
|---|---|---|
| How it works | The helper finds the display over BLE and pushes an image it has already rendered and dithered. The protocol is documented (GATT service `0x2446`), with optional AES-128. Client library: `py-opendisplay` (MIT, Python 3.13+, BLE plus Wi-Fi LAN) | The helper runs an HTTP server with `/api/setup`, `/api/display` and `/api/log`. The display wakes every `refresh_rate` seconds, fetches JSON, then fetches a PNG or BMP: 800×480, at most 90 KB on the OG model, either a 1-bit BMP or a 2- or 4-gray PNG |
| Setup | No Wi-Fi password, no server URL, no firewall prompt. You pair from the helper | A captive portal on the device asks for Wi-Fi credentials and a custom server URL. The macOS firewall may prompt. A laptop's IP address changes, so it needs a stable name or a DHCP reservation. The firmware runs an mDNS responder; whether it can *resolve* a `.local` server URL is untested |
| When the Mac is asleep or away | The display keeps the last image and its "updated" timestamp. No error screen | Stock firmware keeps the last image through 12 failed check-ins (about 1 hour at 5-minute retries). Then it replaces the dashboard with an "unable to connect" screen until the helper is back (`lib/trmnl/include/refresh_interval.h`, `src/http_result_handling.cpp`). A small GPL fork would fix this |
| Range | Same desk or room as the computer | Anywhere on the LAN |
| Battery | nRF52840 kits last 1 to 2 years. On the E1001's ESP32-S3, BLE listening drain is unmeasured, so plan on USB power at a desk until it is measured | Deep sleep between check-ins: weeks to months on 2000 mAh |
| Maturity | Young. Firmware_Unified 3.x replaced the archived 2.x on 2026-12-01. Its README says the Wi-Fi/LAN transport has not been tested on hardware. One BLE connection at a time | Mature and actively developed (GPL-3.0). Browser flasher at trmnl.com/flash. **No TRMNL license is needed for BYOS** |
| Devices people already own | Seeed OpenDisplay kits, reTerminal E1001/E1002/E1003/sticky, XIAO 7.5", Waveshare PhotoPainter. Built into Home Assistant | The largest base of consumer e-ink dashboards: TRMNL OG/X, E1001/E1002/E1004, DIY kits, Waveshare, M5Paper/PaperS3, LilyGo T5 Pro, CrowPanel, and more |

**Recommendation (adopted 2026-12-09).** Use BLE push for the reference desk product, including pre-flashed units. Setup is the simplest, and the display behaves well when the Mac sleeps. Add TRMNL BYOS next for people with TRMNL-compatible devices. Both transports share one renderer. The CrowPanel 4.2" can run either firmware family: TRMNL today, and OpenDisplay after the port. If the port stalls, fall back to TRMNL firmware and Wi-Fi without changing hardware. The spike plan is under "Revised target" above.

## Open source and selling

- touchbar-layers is MIT licensed, so its logic can be reused with attribution.
- TRMNL firmware and OpenDisplay firmware are GPL-3.0. Shipping pre-flashed units means offering the matching source. That is easy for an open-source project. The helper can keep its own license as long as it is not linked into the firmware.
- Before selling, confirm FCC/CE implications of reselling a certified radio device with replacement firmware. ESP32-S3 module certification usually covers it, but get advice. For bulk, ask about Seeed's distribution and customization programs.
- Trademarks: Claude, Codex, ChatGPT and TRMNL belong to others. Use the names only to describe compatibility, don't imply affiliation, and don't use their logos without permission.

## Sources

- touchbar-layers: <https://github.com/Genesius001/touchbar-layers>
- TRMNL BYOS / BYOD/S docs: <https://docs.trmnl.com/go/diy/byos>, <https://docs.trmnl.com/go/diy/byod-s>, <https://docs.trmnl.com/go/diy/byod>
- TRMNL firmware (GPL-3.0): <https://github.com/usetrmnl/trmnl-firmware> (read at 709bf88, 2026-12-09)
- reTerminal E1001: <https://www.seeedstudio.com/reTerminal-E1001-p-6534.html>, <https://www.amazon.com/dp/B0FRFHVHNZ>, <https://www.aliexpress.com/item/1005010024295436.html>, <https://www.cnx-software.com/2025/09/06/reterminal-e1001-e1002-esp32-s3-monochrome-color-epaper-displays/>
- reTerminal E1002: <https://www.amazon.com/dp/B0FW9XF6DG>
- Elecrow CrowPanel 4.2": <https://www.amazon.com/dp/B0G43FCHFX>, <https://elecrow.com/wiki/CrowPanel_ESP32_E-paper_4.2-inch_HMI_Display.html>, <https://www.tindie.com/products/elecrow/crowpanel-esp32-42-e-paper-hmi-display-400300>
- Waveshare ESP32-S3-ePaper-3.97: <https://www.waveshare.com/esp32-s3-epaper-3.97.htm>, <https://www.amazon.com/dp/B0GS8X3DM6>
- Seeed reTerminal sticky: <https://www.cnx-software.com/2026/07/31/reterminal-sticky-3-97-inch-magnetic-touch-epaper-display-is-supported-by-four-open-source-firmware-projects/>
- OpenDisplay: <https://opendisplay.org/>, <https://opendisplay.org/what-hardware-to-buy.html>, <https://opendisplay.org/protocol/index.html>, <https://github.com/OpenDisplay/Firmware_Unified>, <https://github.com/OpenDisplay/py-opendisplay>, <https://www.home-assistant.io/integrations/opendisplay/>
- Seeed OpenDisplay kits: <https://www.seeedstudio.com/OpenDisplay-4-26-Mono-Kit-p-7032.html>, <https://wiki.seeedstudio.com/opendisplay_426_mono_kit/>, <https://www.cnx-software.com/2026/11/17/review-seeed-studio-4-26-mono-and-7-3-color-e-paper-kit-with-opendisplay-and-home-assistant/>
- TRMNL DIY kit and XIAO panel: <https://www.seeedstudio.com/TRMNL-7-5-Inch-OG-DIY-Kit-p-6481.html>, <https://www.seeedstudio.com/XIAO-7-5-ePaper-Panel-p-6416.html>
- M5PaperS3 and LilyGo: <https://docs.m5stack.com/en/core/PaperS3>, <https://lilygo.cc/products/t5-e-paper-s3-pro>
- OpenEPaperLink: <https://github.com/jjwbruijn/OpenEPaperLink/wiki/Building-an-Access-Point>, <https://www.tindie.com/products/youtechitfromhere/e-ink-diy-openepaperlink-hanshow-nebular-420/>
- BLE shelf labels: <https://github.com/magicus/ha-bleep>, <https://community.home-assistant.io/t/support-for-gicisky-e-ink-ble-esl-labels/778693>
