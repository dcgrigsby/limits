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
| Panel | 4.2", 400×300, black and white (SSD1683 driver) |
| Board | ESP32-S3-WROOM-1-N8R8, Wi-Fi and Bluetooth LE 5 |
| Case and controls | White acrylic case; back, home and boot buttons; a rotary switch; a TF card slot |
| Power | USB-C. It has a 2.2–3.7 V battery connector but ships without a battery |
| Price and where to buy | About $27 from Elecrow; single units on Amazon (ASIN B0G43FCHFX, also sold as Ideaqux B0HJ8JM4JQ); bulk from Elecrow's AliExpress store |

**Status: not usable with Limits yet.** OpenDisplay does not support this board today. Adding it is part of Limits v1 and has not been done: the work is a board preset (pins, the e-paper power-enable pin, buttons and the rotary switch) and a display preset for OpenDisplay's existing `s3-n8r8` firmware build, offered upstream to OpenDisplay. Until it lands, use a Seeed OpenDisplay kit, or another display that already runs OpenDisplay.

Run it on USB power. How much power Bluetooth listening draws on the ESP32-S3 has not been measured, so battery life is unknown.

### Flashing the CrowPanel (once the port exists)

These are the planned steps. They will be confirmed on hardware and written up with the port, including the exact preset name and file to download.

1. Connect the CrowPanel to the Mac with a USB-C data cable.
2. Flash OpenDisplay's `s3-n8r8` build. The easiest way will be OpenDisplay's browser-based flasher and configuration tool (the Toolbox, at [opendisplay.org](https://opendisplay.org)) in Chrome or Edge: pick the CrowPanel 4.2" preset, connect, and flash. If the board does not show up, put it in download mode, usually by holding **BOOT** while you plug in the USB cable (check Elecrow's wiki for this board).
3. Apply the CrowPanel display preset in the same tool, if it is not applied with the firmware.
4. The display restarts and advertises over Bluetooth as an OpenDisplay device. Pair it from Limits; see [setup.md](setup.md#5-pair-your-display).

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

No display has been tested end to end with Limits yet. The checklist for that test (pairing without a terminal or Wi-Fi details, pushes after a change, keeping the last screen across Mac sleep, range, legibility at arm's length, and USB current) will record its results here.
