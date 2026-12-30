# Supported displays

Limits pushes a finished black-and-white image to the display over Bluetooth LE, using the open [OpenDisplay](https://opendisplay.org) firmware (3.x) and its protocol. Any display that runs OpenDisplay with a monochrome panel should work; the displays below are the ones the project targets.

Prices and stock were checked on 2026-12-09 and change often.

## What a display needs

- **OpenDisplay firmware 3.x**, reachable over Bluetooth LE. The display advertises a name starting with "OD", or OpenDisplay's manufacturer ID (`0x2446`).
- **A monochrome panel** (OpenDisplay colour scheme MONO). Limits v1 refuses grayscale and colour schemes rather than guess, and draws 1 bit per pixel.
- **A linear frame layout** in the display's configuration, which is what OpenDisplay's presets use.
- **No claim and no encryption.** Limits v1 does not support OpenDisplay's optional AES sessions; a claimed display refuses it, and Limits says so.
- **Bluetooth range** of the Mac: the same desk or room. Limits connects only to push, so the display is free between pushes.

Limits reads the display's size and rotation when you pair it and draws for that size. The layout is designed at 400×300 and scales up to 800×480.

## Elecrow CrowPanel ESP32 4.2" E-Paper HMI (reference display)

| | |
| --- | --- |
| Panel | 4.2", 400×300, black and white. Hardware V1.0 uses an SSD1683 driver; V1.2 (a green circular sticker on the board, and what Amazon shipped in December 2026) uses a UC8276C |
| Board | ESP32-S3-WROOM-1-N8R8, Wi-Fi and Bluetooth LE 5 |
| Case and controls | White acrylic case; back, home and boot buttons; a rotary switch; a TF card slot |
| Power | USB-C. It has a 2.2–3.7 V battery connector but ships without a battery |
| Price and where to buy | About $27 from Elecrow; single units on Amazon (ASIN B0G43FCHFX, also sold as Ideaqux B0HJ8JM4JQ); bulk from Elecrow's AliExpress store |

**Status: works with Limits' fork of OpenDisplay; not upstream yet.** The board preset (index 46: pins, the e-paper power-enable pin, buttons and the rotary switch) and two display presets for OpenDisplay's existing `s3-n8r8` firmware build are on branch `feat/crowpanel-42-presets` of [dcgrigsby/Firmware_Unified](https://github.com/dcgrigsby/Firmware_Unified): index 57 for the V1.0 SSD1683 panel and index 58 for the V1.2 UC8276C panel. The V1.2 preset draws correctly in full and fast refresh (tested 2026-12-17). The V1.0 preset has not been on a panel. Offering them upstream to OpenDisplay is still to do.

To tell the revisions apart without opening the case, compare the factory app partition with Elecrow's two factory images (their repository's `factory_firmware/`): the V1.2 unit's matched the green-sticker image byte for byte.

Run it from a USB charger or a battery, not from a computer's USB port. Plugged into a Mac, the board starts twice in quick succession (most likely its CH340 USB-serial chip resets it as the Mac connects), and OpenDisplay reads two quick starts on an unclaimed display as its "set me up" gesture: it shows its SETUP MODE screen and refuses changes for 10 minutes. On a phone charger it starts once and keeps the dashboard (seen 2026-12-18). The computer is needed only for flashing; Limits updates the display over Bluetooth. How much power Bluetooth listening draws on the ESP32-S3 has not been measured, so battery life is unknown.

### Flashing the CrowPanel

The browser route below is the plan for users; it waits on the presets reaching OpenDisplay's Toolbox. The terminal route after it is what was done on 2026-12-17.

1. Connect the CrowPanel to the Mac with a USB-C data cable.
2. Flash OpenDisplay's `s3-n8r8` build. The easiest way will be OpenDisplay's browser-based flasher and configuration tool (the Toolbox, at [opendisplay.org](https://opendisplay.org)) in Chrome or Edge: pick the CrowPanel 4.2" preset, connect, and flash. If the board does not show up, put it in download mode, usually by holding **BOOT** while you plug in the USB cable (check Elecrow's wiki for this board).
3. Apply the CrowPanel display preset in the same tool, if it is not applied with the firmware.
4. The display restarts and advertises over Bluetooth as an OpenDisplay device. Pair it from Limits; see [setup.md](setup.md#5-pair-your-display).

What the terminal route needed on the V1.2 unit:

- **Back up first.** `uvx esptool --port /dev/cu.usbserial-* read-flash 0 ALL backup.bin` keeps the factory firmware. The board's CH340 USB-serial chip dropped data at 921600 and 460800 baud, and once at 115200 on an 8 MB read, so read in 256 KB pieces at 115200 and retry a piece that fails (esptool checks each piece's MD5). The V1.2 unit's factory image, its chunks and `chunked-read.sh` are kept locally in `device-backups/crowpanel42/`, outside Git.
- **Erase, then write** the merged image at offset 0 (`erase-flash`, then `write-flash 0x0 opendisplay-s3-n8r8-merged.bin`, at 115200). The factory layout leaves data where OpenDisplay keeps its factory config.
- **Wait out claim mode.** An erased board boots into OpenDisplay 3.0's fresh claim mode: it advertises with the claim-mode flag and refuses uploads for 10 minutes, then reboots into normal mode, unclaimed. Writing a config during that window starts another 10 minutes.
- **Write the config** with `opendisplay write-config <file> --device <address>`: board 46 with display 58 for V1.2.
- **Keep the last screen across power cycles.** Set `transmission_modes` to `0x99` in that config (the preset's `0x19` plus bit 7, OpenDisplay's `CLEAR_ON_BOOT`, also called `no_boot_text`). Without it, every power-up redraws OpenDisplay's information screen over the dashboard, because ESP32 builds do not store the last image; Limits only pushes again when the numbers change. With it, the firmware leaves the panel alone at boot, and the e-paper keeps the last dashboard with no power at all. Set on the V1.2 unit on 2026-12-18.

On 2026-12-30, Dan asked for the dashboard to survive a reconnect that triggered SETUP MODE. The [CrowPanel firmware patch](https://github.com/dcgrigsby/Firmware_Unified/commit/83e24ee233f7f430ad68727ec5da93ba63ef3a3e) keeps the dashboard visible during a short power-cycle gesture that would otherwise show SETUP MODE. Initial setup and requested pairing codes still display. A gesture can still pause uploads until the 10-minute setup window ends.

From a terminal, the same image can be built with ESP-IDF v5.5.4 (`./build.sh s3-n8r8` in OpenDisplay's `Firmware_Unified/targets/esp32-idf`, inside the `espressif/idf:v5.5.4` Docker image) and written at offset 0 with `esptool`, then configured with `opendisplay write-config` from [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay). The `spike/` project in this repository already provides `py-opendisplay` through `uv run`; `uvx esptool` runs `esptool` without installing it.

OpenDisplay firmware is GPL-3.0. Anyone who ships pre-flashed units must offer the matching source.

## Seeed OpenDisplay 4.26" Mono Kit

| | |
| --- | --- |
| Panel | 4.26", 800×480, black and white (optional 4-level gray, which Limits does not use) |
| Board | nRF52840, Bluetooth LE only |
| Power | 2000 mAh battery (Seeed quotes about 2 years at 15-minute updates); case included |
| Price and where to buy | $39.90 from Seeed; also in Seeed's AliExpress store (listed higher); not on Amazon |

**Status: should work today; not yet tested on hardware.** It ships with OpenDisplay installed, so there is nothing to flash. Turn it on and pair it from Limits.

If you set the kit to 4-level gray with Seeed's or OpenDisplay's tools, set it back to monochrome for Limits.

## Other OpenDisplay displays

OpenDisplay runs on many boards: other Seeed OpenDisplay kits, the reTerminal E1001/E1003 and sticky, the XIAO 7.5" ePaper Panel, Waveshare boards and more. See OpenDisplay's [hardware guide](https://opendisplay.org/what-hardware-to-buy.html) and its [hardware matrix](https://github.com/OpenDisplay/Firmware_Unified/blob/main/docs/HARDWARE_MATRIX.md).

To use one:

1. Flash OpenDisplay 3.x and apply your board's preset with the OpenDisplay Toolbox, following OpenDisplay's instructions for that board. No firmware toolchain is needed for boards that have a preset.
2. Choose a monochrome panel configuration.
3. Pair it from Limits.

These have not been tested with Limits. Colour panels (such as the reTerminal E1002) are refused in v1. If you try one, please report what happened.

## Not supported in v1

- **Wi-Fi displays** using TRMNL firmware and its self-hosted server protocol (BYOS). This is the planned next transport; the CrowPanel 4.2" already has a TRMNL firmware target.
- **Electronic shelf labels**, whether through OpenEPaperLink access points or vendor Bluetooth protocols.
- **Grayscale and colour rendering**, fast and partial refresh, and OpenDisplay encryption.

## Hardware test status

No display has been tested end to end with Limits.app yet. The checklist for that test (pairing without a terminal or Wi-Fi details, pushes after a change, keeping the last screen across Mac sleep, range, legibility at arm's length, and USB current) will record its results here.

**Bluetooth push from macOS (2026-12-17, CrowPanel 4.2 V1.2, OpenDisplay 3.0.0 `s3-n8r8` from the fork).** `spike/push_test_image.py` on Dan's Mac, through bleak and CoreBluetooth, uploading uncompressed with the plain `0x0070`-`0x0072` upload, as Limits v1 does:

| | Full refresh (test card) | Fast refresh |
| --- | --- | --- |
| Connect | 4.95 s | 2.19 s |
| Config read | 0.51 s | 0.51 s |
| Upload (START to END ACK) | 2.14 s | 1.24 s |
| Refresh (END ACK to done) | 1.23 s | 1.23 s |
| On glass | test card correct, F upright top-left | clean, no ghosting |

The session and the config read are in `helper/Fixtures/opendisplay/captured/` (`crowpanel-upload.txt`, `crowpanel.json`).

The Swift stack then did the same through `limits-cli push --render`, Limits' own Bluetooth and rendering code: it read the real config (with the UC8276C drive packets), sent a 15,000-byte frame as zlib in 4 DATA chunks (732 bytes), and the refresh finished in 4.5 s. The usage screen drew correctly and was readable.
