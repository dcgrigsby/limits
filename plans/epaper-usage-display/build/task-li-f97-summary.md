---
schema: gc.build.implementation-summary.v1
title: "li-f97: CoreBluetooth OpenDisplay transport and CLI push"
workflow:
  id: li-r9n9
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-f97
step_bead: li-c52h
worktree: /Users/dan/limits/worktrees/li-f97
base_revision: bccf696
implementation_commit: a1546b10c863ffbaf45a45dd28b51a4cdf90dfc4
created_at: "2026-12-10T18:57:00Z"
trace:
  upstream:
    - path: beads/li-f97
      hash: "bead:li-f97"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, AC-001, AC-002]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:bccf696"
    - path: helper/Sources/LimitsBLE/ODAdvertisement.swift
      hash: "sha256:713ab50639a089c4c71f6403e8d10ab097ad62e377b97294b147bb1571d051ae"
    - path: helper/Sources/LimitsBLE/ODDeviceRegistry.swift
      hash: "sha256:1074afb469a772bf6b5971ad543e1427b3aaa851d50765490a20c379adb9c2fe"
    - path: helper/Sources/LimitsBLE/ODBLECentral.swift
      hash: "sha256:8589989293f1b9ce2e0fdfd6cd2a56444879f6013bb8f8d8b9d1d6af304a5885"
    - path: helper/Sources/LimitsBLE/ODBLETransport.swift
      hash: "sha256:2c75897e20b90da2ec786925e1fd56c77ccd8ba0a3c85c91eb0256ce95f082ed"
    - path: helper/Sources/LimitsBLE/BLEPendingOperations.swift
      hash: "sha256:a6a33803799c2ecf91da04d74465777d148439f06b9f8bc455957458abbbd638"
    - path: helper/Sources/limits-cli/DevicesCommand.swift
      hash: "sha256:a794197716f442b06ad04eaac37ba2202534adb8793771904782c66becafbd1e"
    - path: helper/Sources/limits-cli/PushCommand.swift
      hash: "sha256:b1fb7e9648ff661b89a4d03465837dc7b552e6f1976c46d5fef8c07231f5a704"
    - path: helper/Sources/limits-cli/main.swift
      hash: "sha256:23e28be7467df308a5b888f7acd1d357b28291babd1c208c9a9bbdea91343028"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODTransport.swift
      hash: "sha256:b389b6cc761a7fd82d02af015526d68b5041fa6e61b835a7a3ae134b5445496d"
    - path: helper/Package.swift
      hash: "sha256:fd937e186d6c127a9d817db6808f60b245d3ffe727693a0d9360c38c20cd8312"
    - path: helper/Tests/LimitsBLETests/ODAdvertisementTests.swift
      hash: "sha256:155464ccec184fbf125f89bbe2bff9437923f8506ee0ff365d30f3cd8bd25807"
    - path: helper/Tests/LimitsBLETests/ODDeviceMatchingTests.swift
      hash: "sha256:6e865d62d4cb4433478e609b0212397ef42b35f73cb27975d9637f9aa34538a1"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: AC-001, status: covered}
    - id: AC-002
      status: deferred
      rationale: "Needs an OpenDisplay on the bench (label needs-hardware). No display was in range of the build Mac; the scan, matching and not-found paths were exercised on the real radio instead."
---

# li-f97: CoreBluetooth OpenDisplay transport and CLI push

## Summary

This change fills in `LimitsBLE`, step 5 ("BLE") of the plan's data flow. It also adds the `devices` and `push` commands to `limits-cli`, so a display can be driven from a terminal through the same `ODUploader` the app will use.

- **`ODBLETransport`** is the CoreBluetooth `ODTransport`. It connects, discovers service and characteristic `0x2446`, enables notifications and writes. Each Bluetooth step has its own timeout, because CoreBluetooth never times out a connection attempt by itself.
- **`ODBLECentral`** owns the single `CBCentralManager`. It handles Bluetooth state (denied, off, unsupported), scanning, peripheral lookup and routing connection events to transports.
- **`ODDeviceRegistry`** holds the devices seen, keyed by CoreBluetooth identifier. It merges an advertisement with its scan response.
- **`ODScanAdvertisement`, `ODDeviceMatcher`, `ODAdvertisement` and `ODBLEWrites`** are pure code that the unit tests cover. They read CoreBluetooth's advertisement dictionary, decide whether a peripheral is an OpenDisplay, parse the manufacturer payload (legacy and v1 layouts, as py-opendisplay does), and choose the chunk size and write type.
- **`BLEPendingOperations`** turns delegate callbacks into `async` waits, each with a timeout and support for cancellation.
- **`ODTransportError`** in LimitsCore now has a `description`. Without it, `ODUploadError.connectFailed` printed `connectFailed("...")` instead of a sentence.

## Intended Behavior

| Area | Behavior |
| --- | --- |
| Scan | `scanForPeripherals(withServices: nil)` with duplicates allowed. A peripheral matches when its advertised local name (or cached GAP name) starts with "OD", its manufacturer data starts with company ID `0x2446` (little-endian), or it lists service `0x2446`. The service UUID is never required. |
| Advertisement | Manufacturer payload after the company ID. **v1** (14 bytes): battery in 10 mV units (9 bits), temperature `(°C+40)*2`, and the status bits reboot, claim mode (bit 2), session required (bit 3) and loop counter. **Legacy** (11 bytes): accepted only with signature `02 36 00 6c 00 c3 01`. A payload that still starts with the company ID (13 or 16 bytes) is also accepted. |
| Registry | Keyed by `CBPeripheral.identifier`. Name, manufacturer data and RSSI from separate sightings merge. RSSI 127 (unavailable) keeps the last reading. Devices are listed strongest signal first. `resolve` takes a full identifier, a unique identifier prefix, or an exact name, ignoring case. |
| Connect | `locate` finds the peripheral in this process's scans, else through `retrievePeripherals(withIdentifiers:)`, else by scanning for up to 15 s. Then it connects (15 s), discovers the service and the characteristic (10 s each), and fails with "no service" or "no characteristic" when either is missing. |
| Notify | The `AsyncStream` exists before `setNotifyValue(true)`, so no early reply is lost. The stream finishes on disconnect, on Bluetooth power-off, or on `disconnect()`, which the uploader reads as a dropped link. |
| Write | DATA (`00 71`) goes as write-without-response when the characteristic allows it, waiting for `canSendWriteWithoutResponse` or `peripheralIsReady`. Other commands use write-with-response and wait for the ATT confirmation, as py-opendisplay does. A characteristic with a single write type uses it for everything. A write longer than `maximumWriteValueLength` is refused. |
| Chunk size | `maximumDataChunk()` = `min(230, maximumWriteValueLength(for: <DATA write type>) - 2)`, and at least 1. That type is `.withoutResponse` whenever the characteristic supports it. |
| `limits-cli devices [--scan S]` | Scans for S seconds (default 5, at most 120). Prints one line per device: identifier, name, dBm, battery volts, and the flags `[paired, claim mode, claimed, no display config]`. Bluetooth denied or off gives a plain sentence and exit 1. |
| `limits-cli push` | `--device` takes a UUID, or a name or identifier prefix found in a 5 s scan. Without it, the paired device from settings.json is used. `--image FILE.png` must be the display's logical size, and a mismatch prints both sizes with a hint. `--render` draws the stored snapshots at the logical size and rotation the display reports. `--no-compress` disables zlib. The upload is a full refresh through `ODUploader`. If the device is not advertising, push fails once after a 15 s search instead of going through the uploader's three connection attempts. |

## Changed Files

- `helper/Sources/LimitsBLE/ODAdvertisement.swift` (new): identifiers, `ODScanAdvertisement`, `ODMatchReasons`, `ODDeviceMatcher`, `ODAdvertisement`, `ODBLEWrites`.
- `helper/Sources/LimitsBLE/ODDeviceRegistry.swift` (new): `ODDiscoveredDevice`, `ODDeviceRegistry`.
- `helper/Sources/LimitsBLE/ODBLECentral.swift` (new): `ODBLEError`, `ODBLECentral`.
- `helper/Sources/LimitsBLE/ODBLETransport.swift` (new): `ODBLETransport` and its `Timing`.
- `helper/Sources/LimitsBLE/BLEPendingOperations.swift` (new): async waits for delegate callbacks.
- `helper/Sources/LimitsBLE/LimitsBLE.swift` (deleted): the placeholder.
- `helper/Sources/limits-cli/DevicesCommand.swift` and `PushCommand.swift` (new); `main.swift` (commands and usage).
- `helper/Sources/LimitsCore/OpenDisplay/ODTransport.swift`: `ODTransportError: CustomStringConvertible`.
- `helper/Package.swift`: new `LimitsBLETests` test target.
- `helper/Tests/LimitsBLETests/ODAdvertisementTests.swift` and `ODDeviceMatchingTests.swift` (new): 26 tests in 4 suites.

## Coverage

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| AC-001 | covered |
| AC-002 | deferred |

- **REQ-001:** scan and match by "OD" name or company `0x2446`, without the service UUID. `ODDeviceMatcher`, `ODBLECentral.scan`.
- **REQ-002:** connect, discover `0x2446`, enable notifications. `ODBLETransport.connect` and `enableNotifications`.
- **REQ-003:** chunks of `min(230, maximumWriteValueLength(.withoutResponse) - 2)`. `ODBLEWrites.dataChunkSize`, `maximumDataChunk()`.
- **REQ-004:** device registry keyed by CoreBluetooth identifier. `ODDeviceRegistry`.
- **REQ-005:** `limits-cli devices`.
- **REQ-006:** `limits-cli push --device ID --image FILE.png` or `--render`.
- **REQ-007:** unit tests for advertisement parsing and device matching.
- **AC-001:** parsing and matching are unit-tested. `swift test --filter BLE` passes.
- **AC-002:** manual check that `devices` lists a powered-on display and `push` shows the image. Deferred: no OpenDisplay was in range (the item is labelled needs-hardware).

## Verification

First verification command (from the worktree, `helper/`): `swift test --filter BLE`. **Pass**: 26 tests in 4 suites (advertisement parsing, device matching, device registry, write sizing).

Real-radio checks on the build Mac (no OpenDisplay in range, `LIMITS_SUPPORT_DIR` set to a scratch folder):

- `limits-cli devices --scan 4` waited for Bluetooth power-on, scanned, printed "No OpenDisplay devices found in 4 s…" and exited 0. A temporary debug line, since reverted, showed about 12 real peripherals received, including Apple 0x004C, a "velotric_774A" bike, a Samsung TV and an iPhone. All were correctly rejected, and several of them are now negative test cases.
- `limits-cli push --device <unknown UUID> --render` exited 1 after 16 s with "Display not in range: No OpenDisplay … was seen nearby."
- `push --device OD-nothere --render` exited 1 with "no OpenDisplay named or starting with …".
- Usage errors exit 64 for: no paired device and no `--device`; `--image` together with `--render`; neither `--image` nor `--render`; `--scan 0`; an unknown option. A missing image file exits 1 before Bluetooth starts.

Final proof command: `cd helper && swift build && swift test`. **Pass**: the build has no warnings, all 204 tests in 35 suites pass, and the 26 tests in the 4 BLE suites pass.

## Remaining Risks

- **Not run against a display.** Connect, service discovery, notifications, write-without-response pacing and a full upload are untested on hardware. The manual check (AC-002) is still open: run `swift run limits-cli devices`, then `swift run limits-cli push --device <id> --render`.
- **Write type is an assumption.** DATA goes without response and everything else with response, following py-opendisplay. If a firmware drops write-without-response chunks, `ODBLEWrites.writeType` is the one place to change.
- **Bluetooth permission for the CLI.** It worked from this agent's terminal without an embedded Info.plist, because macOS attributes the permission to the terminal app. A terminal that has never been granted Bluetooth sees the system prompt on first use, and "denied" prints the System Settings path.
- **Slow failure in the app.** When a display is absent, each of `ODUploader`'s three connection attempts spends up to 15 s scanning (about 50 s in all). The CLI avoids this by checking once first. The app's push coordinator (li-r37 onboarding and pairing) may want to do the same, or shorten `ODBLETransport.Timing.locate`.
- **Pairing is out of scope.** No settings are written. The registry is in memory only, and storing the paired identifier and name in settings.json belongs to li-r37.
