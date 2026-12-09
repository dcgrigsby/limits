---
plan_slug: epaper-usage-display
phase: implementation-plan
rig: limits
rig_root: /Users/dan/limits
artifact_root: /Users/dan/limits/plans
requirements_file: /Users/dan/limits/plans/epaper-usage-display/requirements.md
status: approved
created_at: 2026-12-09T16:50:00Z
updated_at: 2026-12-09T17:00:00Z
---

# Implementation Plan: Limits, a desk e-paper display for AI subscription usage

## Summary

v1 has three deliverables:

1. **Limits.app.** A macOS 14+ menu-bar helper written in Swift (user decision, 2026-12-09). It collects Claude and Codex usage locally, renders a 1-bit dashboard sized to the paired display, and pushes it over Bluetooth LE with the OpenDisplay protocol.
2. **CrowPanel 4.2" support in OpenDisplay.** Board and display presets that let the Elecrow CrowPanel ESP32 4.2" run the stock OpenDisplay `s3-n8r8` firmware. The work goes into a fork of `OpenDisplay/Firmware_Unified` and is offered upstream.
3. **A hardware test first.** Hardware the user buys is used to check the risky parts before the app depends on them: BLE push from macOS, the firmware port, and legibility. The test uses a small Python project built on `py-opendisplay`.

Agents can build the core library without hardware, because it is tested against byte-for-byte reference vectors generated with `py-opendisplay`. The parts that need hardware are separate, human-in-the-loop work.

## Current System

- **The `limits` repo** holds only beads scaffolding and `plans/`. It has no source code and no git remote. Its default branch is `master`.
- **touchbar-layers (MIT)**, read at 39b9b2f, is the reference for data collection:
  - `lib/quota-core.mjs` has the normalization: clamping, window labels, sorting, dedupe, colour state, staleness, expiry and backoff. Port it to Swift.
  - `test/quota-core.test.mjs` has the test cases to port.
  - `ai-quota.mjs` is the Codex app-server client: spawn `codex app-server`, send `initialize`, then `initialized`, then `account/rateLimits/read` with id 2, with a 20 s timeout. It also reads Claude's status-line cache and merges results: a success replaces the windows, and a failure keeps the last windows and sets an error.
  - `scripts/claude-statusline.mjs` is the status-line hook. `scripts/claude-probe.py` is the optional probe.
  - `docs/samples/codex-app-server.sanitized.json` is a fixture.
- **OpenDisplay protocol** (opendisplay.org/protocol; revision 2.9 per standard.html):
  - **GATT:** service and characteristic `0x2446`, with write, write-without-response and notify.
  - **Discovery:** the advertised name starts with "OD", or the manufacturer data uses company ID `0x2446`.
  - **Framing:** commands are a 2-byte big-endian opcode plus payload. Replies arrive only by notification: `00 <cmd>` for success, `FF <cmd> <err>` for failure. One command may be in flight at a time.
  - **Config read** (`0x0040`): chunked, reassembled, checked with CRC16-CCITT. The `0x20` display packet gives `pixel_width`, `pixel_height`, `rotation`, `color_scheme`, `transmission_modes` and `partial_update_support`.
  - **Upload:** `0x0070` start (a 4-byte little-endian `uncompressed_size` prefix means zlib), then `0x0071` data in chunks of 230 bytes or fewer, then `0x0072` end (byte 0: 0 = full refresh, 1 = fast). The device answers `0x0073` when done or `0x0074` on a busy timeout.
  - **Timeouts:** 10 s for start, 30 s per chunk, 90 s for end, 130 s for the refresh result. On panel busy (`FF 70 09 00`), retry after at least 5 s.
  - **zlib:** a 512-byte window (`window_bits = 9`), allowed only when `transmission_modes` bit 0 or 1 is set.
  - **MONO pixels:** 1 bit per pixel, most significant bit first. 0 is black and 1 is white. Rows are padded to whole bytes. Rotation and frame layout come from the config.
  - **Optional extras:** partial update (`0x0076`, using etags) and optional AES-128 sessions (`0x0050`, CMAC/CCM).
  - **Conflicts to settle against `opendisplay_protocol.h` before coding:** the config chunk size (100 vs 512 bytes) and whether a device ends an uncompressed upload by itself.
- **py-opendisplay 8.13.1** (MIT, Python 3.13+, built on bleak) is the reference client. It provides `prepare_image(image, config=...)`, which returns the frame bytes, and `dev.display.show(...)`, plus a CLI: `opendisplay scan|info|upload|write-config`.
- **Firmware_Unified (GPL-3.0)**:
  - **Toolchain:** ESP-IDF pinned to v5.5.4 (`targets/esp32-idf/.idf_version`). Build with `cd targets/esp32-idf && ./build.sh s3-n8r8`; output goes to `release/`, as a merged image flashed at offset 0.
  - **Presets:** board presets live in `presets/simple_config/boards/<id>.yaml` (pins, `binary_inputs`, `power_defaults`) and display presets in `presets/simple_config/displays/<id>.yaml`. Indexes are recorded, append-only, in `index_registry.json`.
  - **Panels:** defined in `panels/panels.yaml` and `panels/panel_ids.json`.
  - **Generators and checks:** `presets/tools/gen_simple_config.py` and `panels/tools/gen_all.py` generate output; `tests/presets/test_simple_config.py` and `tests/panels/test_panels.py` check it. On-glass checks are recorded in `glass_reports.yaml` and `docs/HARDWARE_VERIFICATION_CHECKLIST.md`.
- **CrowPanel 4.2"**: an ESP32-S3-WROOM-1-N8R8 module (which matches `s3-n8r8`), a 400×300 SSD1683 panel, buttons plus a rotary switch, and a battery connector. In TRMNL firmware, `src/board_config.cpp` row `crowpanel42` takes its pins from bb_epaper's `EPD_CROWPANEL42` panel preset, and its wake button is GPIO2. Confirm the e-paper power-enable pin and the button pins against Elecrow's wiki and example code.
- **Claude Code** passes JSON on stdin to the `statusLine` command set in `~/.claude/settings.json`. That JSON includes `rate_limits.five_hour` and `rate_limits.seven_day`, each with `used_percentage` and `resets_at` in Unix seconds.

## Proposed Implementation

### Repository layout

```
limits/
  README.md  LICENSE (MIT)  NOTICE (touchbar-layers attribution)  .gitignore
  helper/                          Swift package, swift-tools-version 6.0, platforms: macOS 14
    Package.swift  Package.resolved
    Sources/CZlib/                 system-library target (module.modulemap → libz) for deflateInit2(windowBits: 9)
    Sources/LimitsCore/            library: no UI, no CoreBluetooth; fully unit-tested
      Model/        UsageWindow, ProviderSnapshot, ProviderID, DisplayState
      Normalize/    Windows (clamp, label, sort, dedupe), CodexNormalizer, ClaudeNormalizer, Staleness, Backoff
      Providers/    Provider (protocol), CodexAppServerProvider, ClaudeStatusLineProvider,
                    ClaudeProbeProvider (opt-in), ClaudeOAuthUsageProvider (opt-in, last), ProviderRegistry
      Store/        SnapshotStore (atomic JSON, 0600), SettingsStore
      Render/       DashboardLayout, DashboardRenderer (CoreGraphics → 8-bit gray → threshold), MonoBitmap (pack, rotate)
      OpenDisplay/  ODCommand (opcodes, encode/decode), ODConfig (0x20 parser, CRC16-CCITT reassembly),
                    ODFrameEncoder (MONO, zlib), ODUploader (start/data/end state machine), ODTransport (protocol)
      Push/         PushPolicy, PushCoordinator
    Sources/LimitsBLE/             CoreBluetooth ODTransport: scan, connect, notify, write, MTU check, device registry
    Sources/LimitsApp/             SwiftUI MenuBarExtra app: status menu, Settings, Pairing, onboarding, SMAppService login item
    Sources/limits-statusline/     Claude Code statusLine tee (CLI)
    Sources/limits-cli/            developer/QA CLI: collect, render, push, devices
    Tests/LimitsCoreTests/         unit, golden-vector and snapshot tests
    Fixtures/                      codex-app-server.sanitized.json, statusline samples, golden frames/packets/PNGs
    scripts/build-app.sh           assemble and codesign Limits.app (ad hoc locally, Developer ID in release)
  spike/                           uv project (.python-version 3.13, pyproject.toml, uv.lock, .venv)
    push_test_image.py             push a PNG to an OpenDisplay device from macOS
    gen_golden_vectors.py          emit reference frames and command sequences for the Swift tests
  firmware/README.md               CrowPanel port: fork link, build/flash steps, pin sources, on-glass results
  docs/                            devices.md, setup.md, privacy.md, data-sources.md
```

Use SwiftPM rather than an Xcode project, so agents and CI build with `swift build` and `swift test`. `scripts/build-app.sh` wraps the `LimitsApp` executable into `Limits.app`. Its `Info.plist` sets `LSUIElement` and `NSBluetoothAlwaysUsageDescription`, and it embeds `limits-statusline` under `Contents/Helpers/`. touchbar-layers' `scripts/build-app.sh` is the precedent.

### Data flow

1. **Collect.** A `Collector` actor runs every 5 minutes, on wake (`NSWorkspace.didWakeNotification`), and when the status-line cache file changes (a `DispatchSource` file watch). It calls the enabled providers concurrently:
   - **`CodexAppServerProvider`.** Find `codex` on `PATH`, else in `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`, `/Applications/Codex.app/Contents/Resources/codex`, or the Homebrew paths. Spawn `codex app-server` with `Process` and pipes, use JSON-RPC as touchbar-layers does, and give up after 20 s. Normalize with `CodexNormalizer`, which ports `normalizeCodex`. Discard the account ID.
   - **`ClaudeStatusLineProvider`.** Read `~/Library/Application Support/Limits/claude-statusline.json` and normalize with `ClaudeNormalizer`, which ports `claudeStatuslineToUsage` and `normalizeClaude`. The data's freshness is its `capturedAt`.
   - **`ClaudeProbeProvider`** (off by default). A Swift port of `claude-probe.py`: every 10 minutes, `forkpty` runs `claude --model haiku` with a one-letter prompt in `~/Library/Application Support/Limits/probe`. It never answers login or folder-trust prompts itself.
   - **`ClaudeOAuthUsageProvider`** (off by default, built last). Read Claude Code's OAuth token from the Keychain only after explicit consent, then call `GET https://api.anthropic.com/api/oauth/usage`. Its parser is already in `normalizeClaude`.

   Results merge into `SnapshotStore` with touchbar-layers' rule: a success replaces the windows, and a failure keeps the last windows and records the error and its time. Every provider call obeys `Backoff`: at least 5 minutes apart, with 15 s of slack, and after a 429 the wait doubles up to 60 minutes, honouring `Retry-After`.
2. **Render.** `DisplayState` (the snapshots plus "now") goes through `DashboardLayout`, sized to the paired device's `pixel_width`, `pixel_height` and `rotation` from `ODConfig`.
   - **Baseline:** 400×300, which scales up to 800×480.
   - **Header:** "Limits" and "Updated 10:41 AM".
   - **Per provider:** a block with the name and plan.
   - **Per window:** a row with the label (`5h`, `7d`, or a scope), percent left in large type, a bar (outline plus fill), and the reset time as a clock time ("3:20 PM", or "Thu 3:20 PM" if it is more than 24 hours away). This follows requirement 1: reset times must stay correct when the screen has not refreshed.
   - **Markers:** `~` for stale, `—` for an expired window, and `N/A` when there has never been data.
   - **Drawing:** `DashboardRenderer` draws with CoreGraphics into 8-bit grayscale at integer font sizes, with antialiasing off for text, then thresholds the result.
   - **Packing:** `MonoBitmap` packs 1 bit per pixel, most significant bit first, with 0 for black, padded rows, and the device's rotation applied.
   - **Hash:** a content hash of the frame drives `PushPolicy`.
3. **Push.** `PushPolicy` pushes when the content hash changes and at least 5 minutes have passed since the last push. It also pushes right after wake and after the first successful collection, and when the shown "Updated" time would be more than 30 minutes behind. It never pushes while the Mac is asleep. v1 always uses a full refresh; fast and partial refresh come later.
4. **Upload.** `ODUploader` drives an `ODTransport`:
   1. Connect, retrying with backoff.
   2. Enable notifications.
   3. Optionally send `READ_IDENT` (`0x0046`) and wait up to 2 s.
   4. Read the config (`0x0040`) and cache it per device.
   5. Send `0x0070` start, then `0x0071` chunks, with zlib when allowed, then `0x0072`.
   6. Wait for `0x0073`. On panel busy, retry once after 5 s.
   7. Disconnect.
   
   A disconnect mid-transfer restarts the whole upload on the next attempt. Claimed or encrypted devices produce a plain-language error. Encryption is not supported in v1.
5. **BLE.** `LimitsBLE.ODBLETransport` uses `CBCentralManager`:
   - **Scan and match:** scan for service `0x2446`, then match on a local name starting with "OD" or on manufacturer data with company `0x2446`, without requiring the service UUID in the advertisement.
   - **Writes:** chunk size is the smaller of 230 and `maximumWriteValueLength(for: .withoutResponse) − 2`.
   - **Device registry:** stores the paired peripheral's CoreBluetooth identifier, which is per-Mac, and the device's name.

### Claude Code status line (`limits-statusline`)

- **Install (onboarding, with the user's consent):**
  1. Read `~/.claude/settings.json`.
  2. Save any existing `statusLine` value verbatim to `claude-statusline-original.json`.
  3. Set `statusLine` to `{ "type": "command", "command": "<Limits.app>/Contents/Helpers/limits-statusline" }`.
  4. Write the file back atomically, keeping its formatting where practical.
- **At run time:**
  1. Read the JSON from stdin.
  2. Write only `rate_limits` and `capturedAt` to the cache, with mode 0600, atomically.
  3. If an original command exists, run it with `/bin/sh -c`, pass the same stdin, and forward its stdout and exit code, with a 2 s timeout.
  4. Otherwise print a minimal line such as `Claude · 5h 83% · 7d 80%`.
  
  This keeps the user's own status line. touchbar-layers refused to install when one existed.
- **Uninstall:** restore the original value, or remove the key if there was none. Do this only if `statusLine` still points at Limits; otherwise warn and leave it alone.
- **Scope:** v1 covers user-scope settings only. Project-level `statusLine` overrides are documented as a limitation.

### Firmware: CrowPanel 4.2" OpenDisplay port

1. **Fork.** Fork `OpenDisplay/Firmware_Unified`. This is an outward-facing action, so confirm with the user first.
2. **Board preset.** Add `presets/simple_config/boards/elecrow-crowpanel-42.yaml`:
   - `target: esp32`.
   - The `display` pins: `sck`, `mosi`, `cs`, `dc`, `rst` and `busy`.
   - The e-paper power-enable pin, using `power_defaults` or `aux_pin_*`, whichever the preset schema supports.
   - `binary_inputs` for the home and exit buttons and the rotary switch.
3. **Display preset.** Add `displays/elecrow-crowpanel-42-ssd1683.yaml`: 400×300, `color_scheme` MONO, `partial_update_support`, and the drive reference. If the panel database lacks this panel, also add an entry to `panels/panels.yaml` and `panels/panel_ids.json`.
4. **Register and test.** Take the next free indexes in `index_registry.json`, run both generators and both test suites, and commit the sources and generated output together.
5. **Build and flash.**
   - **Build:** `./build.sh s3-n8r8` with ESP-IDF v5.5.4, inside the `espressif/idf:v5.5.4` Docker image so nothing is installed globally.
   - **Flash:** write the merged image at offset 0 with `uv run esptool` from `spike/`.
   - **Configure:** apply the preset with the Toolbox or with `opendisplay write-config`.
6. **Verify on glass.** Check full and fast refresh, buttons, and idle current over USB. Record the results in `glass_reports.yaml` and in `firmware/README.md`, then open the upstream PR.

Pin sources are Elecrow's wiki and example code plus bb_epaper's `EPD_CROWPANEL42`. Every pin is treated as unverified until it is checked on hardware.

### Error handling

- **Providers** report plain-language states in the menu: "Codex CLI not found", "Codex not signed in", "Claude status line not installed", "No Claude data yet: use Claude Code once", "Rate-limited: retrying at 11:05".
- **BLE** states include:
  - Bluetooth permission denied: onboarding with a link to System Settings.
  - Device not found: shows "Display not in range", retried on the next push.
  - Busy: one retry, then the next cycle.
  - Claimed or encrypted device: tells the user and gives no retry loop.
- **The display is never blanked.** Only complete frames are sent, and the firmware keeps the last image.

### Persistence

Files go in `~/Library/Application Support/Limits/`:
- `settings.json`: providers on or off and their order, opt-ins, the paired device ID and name, the cached `ODConfig`, and a schema version.
- `snapshots.json`.
- `claude-statusline.json`.
- `claude-statusline-original.json`.
- `probe/`.

Logs go in `~/Library/Logs/Limits/`. Every file is written atomically with mode 0600. No secrets are stored, because the opt-in OAuth provider reads the Keychain at call time and keeps nothing.

### Distribution

- **Development builds:** `scripts/build-app.sh` produces an ad-hoc-signed app.
- **Release:** Developer ID signing and notarization with `notarytool`, packaged as a DMG on GitHub Releases plus a Homebrew cask. A GitHub Actions macOS runner builds and tests every push; the release workflow signs and notarizes using repository secrets.
- **Uninstall:** "Uninstall Limits…" restores the status line, unregisters the login item, deletes Application Support and Logs, and moves the app to the Trash.

## Testing

- **Unit tests** (`swift test` in `helper/`):
  - All touchbar-layers `quota-core` test cases, ported.
  - The Codex fixture.
  - Staleness and expiry.
  - Backoff and `Retry-After` handling.
  - `PushPolicy` decisions.
  - Settings schema migration.
  - The status-line tee: stdin to cache, forwarding to the original command, the timeout, and the case with no original command.
- **Golden vectors.** `spike/gen_golden_vectors.py` uses py-opendisplay to emit three things for fixed 400×300 and 800×480 test frames:
  - **Frame bytes:** output of `prepare_image` with no dithering.
  - **The upload sequence:** the full command sequence, uncompressed and zlib with `window_bits = 9`.
  - **Config parsing:** reassembly of a captured config read.
  
  The Swift tests compare byte for byte, and zlib output is checked by decompressing it with Python `zlib` at `wbits = 9`.
- **Uploader state machine.** A `FakeTransport` covers the normal path, busy then retry, every documented error code, each timeout, and a disconnect mid-transfer.
- **Renderer snapshots.** Golden PNGs at 400×300 and 800×480 for fresh, stale, expired, `N/A`, and many-windows states. A human reviews them once and they are then frozen.
- **Hardware checklist** (needs a device, done by a human): pairing, a push and its refresh time, Mac sleep and wake, range, the status line before and after install and uninstall, and battery or USB current.
- **CI** runs `swift build` and `swift test` on macOS for every push once a remote exists.

## Rollout

Groups of beads (convoys) for `tasks.md`:

- **Convoy A, core (agents, no hardware):** package skeleton and CI; models and normalization with the ported tests; the Codex and Claude status-line providers; `SnapshotStore`; the renderer with snapshots; `MonoBitmap`; the OpenDisplay encoder, config parser and uploader with golden vectors; the `spike/` uv project and golden-vector generator.
- **Convoy B, app (agents; depends on A):** `LimitsBLE`; the `LimitsApp` menu, settings, pairing and onboarding; the `limits-statusline` tee with install and uninstall; `PushCoordinator`; `build-app.sh`; the probe opt-in; the OAuth opt-in last; docs.
- **Convoy C, hardware (human in the loop; can start now):**
  1. Buy a CrowPanel 4.2" on Amazon (B0G43FCHFX). Optionally buy a Seeed OpenDisplay 4.26" kit as hardware known to work.
  2. Run the BLE push test from macOS.
  3. Do the firmware port and verify it on glass.
  4. Open the upstream PR.
  5. Run the end-to-end hardware checklist once Convoy B lands.
- **Later (not v1):** TRMNL BYOS over Wi-Fi, more providers, OpenDisplay encryption, fast and partial refresh, battery operation, Windows or Linux helpers, and provisioning pre-flashed units for sale.

## Open Questions

1. **GitHub remote.** Should agents create a remote for `limits`, as `dcgrigsby/limits`, public or private? Without one, workflows can still commit locally, but CI, pull requests and publishing cannot run.
2. **Apple Developer ID.** Signing and notarization need an Apple Developer Program membership. Until one exists, builds are ad-hoc signed and users must approve them manually, which falls short of requirement 2.
3. **Firmware fork.** Fork `OpenDisplay/Firmware_Unified` under the user's account when Convoy C reaches the port?
4. **Licence for Limits.** The default is MIT, matching touchbar-layers.
5. **OpenDisplay encryption.** The default is to defer it: displays accept unauthenticated pushes from anyone nearby, which is low risk for a usage display.
