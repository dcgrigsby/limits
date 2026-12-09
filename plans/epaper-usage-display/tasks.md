---
plan_slug: epaper-usage-display
phase: tasks
rig: limits
rig_root: /Users/dan/limits
artifact_root: /Users/dan/limits/plans
requirements_file: /Users/dan/limits/plans/epaper-usage-display/requirements.md
implementation_plan_file: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
status: created
created_at: '2026-12-09T17:10:00Z'
updated_at: '2026-12-09T18:34:52Z'
created_beads_at: '2026-12-09T18:34:52Z'
---

# Tasks: Limits v1

Every bead refers to `plans/epaper-usage-display/implementation-plan.md` (called "the plan" below) and `requirements.md`. The reference code is touchbar-layers (MIT) at <https://github.com/Genesius001/touchbar-layers>, read at commit 39b9b2f. Port its logic and tests; do not vendor the code.

## Convoy `core`: Swift core library (agents, no hardware)

| Key | Title | Depends on |
|---|---|---|
| core-skeleton | Swift package skeleton, licence, CI | none |
| core-normalize | Usage models and normalization (port quota-core) | core-skeleton |
| core-store | Snapshot and settings stores | core-normalize |
| core-provider-codex | Codex app-server provider | core-normalize |
| core-claude-statusline-tee | Claude status-line tee and provider | core-normalize |
| core-claude-settings-installer | Install and uninstall the Claude statusLine | core-claude-statusline-tee |
| core-renderer | Dashboard renderer and 1-bit packing | core-normalize |
| core-spike-project | Python spike project and golden vectors | core-skeleton |
| core-opendisplay-protocol | OpenDisplay commands, config parser, frame encoder | core-spike-project, core-renderer |
| core-opendisplay-uploader | OpenDisplay upload state machine | core-opendisplay-protocol |
| core-push-policy | Push policy and coordinator | core-renderer, core-store, core-opendisplay-uploader |
| core-cli | Developer CLI: collect and render | core-provider-codex, core-claude-statusline-tee, core-renderer, core-store |

## Convoy `app`: menu-bar app and BLE (agents; hardware checks are manual)

| Key | Title | Depends on |
|---|---|---|
| app-ble-transport | CoreBluetooth OpenDisplay transport and CLI push | core-opendisplay-uploader |
| app-menubar | Menu-bar app, collector, settings, login item | core-push-policy, core-provider-codex, core-claude-statusline-tee |
| app-build-script | Build and sign Limits.app | app-menubar |
| app-pairing-onboarding | Onboarding, pairing, uninstall | app-ble-transport, app-menubar, core-claude-settings-installer |
| app-claude-probe | Opt-in Claude probe | app-menubar |
| app-claude-oauth | Opt-in Claude OAuth usage provider | app-menubar |
| app-docs | README and user docs | app-pairing-onboarding |

## Convoy `hardware`: human in the loop (do not dispatch to agents)

| Key | Title | Depends on |
|---|---|---|
| hw-buy | Buy the CrowPanel 4.2" (and optionally a known-good OpenDisplay kit) | none |
| hw-ble-spike | BLE push from macOS on real hardware | hw-buy, core-spike-project |
| hw-firmware-port | Port OpenDisplay to the CrowPanel 4.2" | hw-buy |
| hw-upstream-pr | Offer the CrowPanel port upstream | hw-firmware-port |
| hw-e2e-checklist | End-to-end hardware checklist | hw-firmware-port, app-pairing-onboarding, app-build-script |

Only the `core` and `app` convoys go to the `implement` workflow. The `hardware` beads are for Dan. An agent can help with drafting, but flashing, measuring and anything outward-facing (forks, PRs, purchases) need Dan.

## Bead Creation Payload

```yaml
target_rig: limits
labels:
  - plan:epaper-usage-display
convoys:
  - key: core
    title: "Limits v1: Swift core library"
    description: >-
      LimitsCore and its executables: models, normalization, providers, stores,
      renderer, the OpenDisplay protocol and uploader, and push policy. All of it
      is testable with swift test and needs no hardware. See implementation-plan.md
      in plans/epaper-usage-display.
    labels:
      - convoy:core
    beads:
      - key: core-skeleton
        title: "Swift package skeleton, licence, CI"
        type: chore
        priority: P1
        description: >-
          Create helper/ as a SwiftPM package (swift-tools-version 6.0, platforms
          macOS 14). Add targets CZlib (a system-library target whose
          module.modulemap links libz), LimitsCore, LimitsBLE, LimitsApp
          (executable), limits-statusline (executable), limits-cli (executable) and
          LimitsCoreTests. Follow the plan's "Repository layout". At the repo root,
          add README.md (a stub), LICENSE (MIT), NOTICE (attribution for
          touchbar-layers, MIT), a .gitignore covering .build/, .venv/ and
          release artifacts, and .github/workflows/ci.yml (macOS runner: swift
          build and swift test in helper/).
        acceptance_criteria:
          - "swift build and swift test succeed in helper/ with a placeholder test"
          - "A LimitsCore test calls deflateInit2 through CZlib with windowBits 9 and inflates the result again"
          - "LICENSE, NOTICE, README.md, .gitignore and .github/workflows/ci.yml exist"
        files:
          - helper/Package.swift
          - helper/Sources/CZlib/module.modulemap
          - LICENSE
          - NOTICE
          - README.md
          - .gitignore
          - .github/workflows/ci.yml
        verification:
          - "cd helper && swift build && swift test"
      - key: core-normalize
        title: "Usage models and normalization (port quota-core)"
        type: feature
        priority: P1
        dependencies: [core-skeleton]
        description: >-
          Port touchbar-layers lib/quota-core.mjs to Swift in LimitsCore/Model and
          LimitsCore/Normalize: UsageWindow (id, label, minutes, scope, usedPercent,
          remainingPercent, resetsAt), ProviderSnapshot (windows, plan, fetchedAt,
          error, errorAt, source), CodexNormalizer (rateLimitsByLimitId or
          rateLimits, primary and secondary windows, resetsAt in Unix seconds),
          ClaudeNormalizer (status-line rate_limits plus the /api/oauth/usage shapes,
          including the limits[] array), window labels (300 is 5h, 10080 is 7d,
          otherwise Nd, Nh or Nm), clamping to 0-100, remaining rounded to 0.1,
          dedupe, sorting (unscoped first, then by length), colour state (above 60,
          30-60, 10-30, below 10, stale), Staleness (stale after 30 minutes or with
          no data; expired once resetsAt has passed) and Backoff (at least 5 minutes
          with 15 s of slack; double up to 60 minutes; honour Retry-After). Port
          every case in test/quota-core.test.mjs. Add
          docs/samples/codex-app-server.sanitized.json as
          helper/Fixtures/codex-app-server.sanitized.json.
        acceptance_criteria:
          - "Every touchbar-layers quota-core test case has an equivalent passing Swift test"
          - "The Codex fixture normalizes to a single 7d window with 24% remaining and resetsAt 2026-12-10T07:38:22Z"
          - "A provider with no data reports stale, and an expired window is detectable"
        files:
          - helper/Sources/LimitsCore/Model/
          - helper/Sources/LimitsCore/Normalize/
          - helper/Tests/LimitsCoreTests/
          - helper/Fixtures/codex-app-server.sanitized.json
        verification:
          - "cd helper && swift test --filter Normalize"
      - key: core-store
        title: "Snapshot and settings stores"
        type: feature
        priority: P2
        dependencies: [core-normalize]
        description: >-
          Add SnapshotStore and SettingsStore in LimitsCore/Store, writing JSON
          atomically (temp file then rename) with mode 0600 under
          ~/Library/Application Support/Limits/. Make the root directory
          injectable for tests. Merge rule: a success replaces windows, plan and
          fetchedAt and clears the error; a failure keeps the last windows and
          sets error and errorAt. Settings hold the providers' enabled flags and
          order, the opt-ins (probe and OAuth, both off by default), the paired
          device (CoreBluetooth identifier, name, cached display config) and a
          schemaVersion with a migration hook.
        acceptance_criteria:
          - "Files are created with mode 0600 and written atomically"
          - "Merge semantics match the plan and are covered by tests"
          - "Settings round-trip, and an unknown older schemaVersion migrates or resets safely"
        files:
          - helper/Sources/LimitsCore/Store/
        verification:
          - "cd helper && swift test --filter Store"
      - key: core-provider-codex
        title: "Codex app-server provider"
        type: feature
        priority: P1
        dependencies: [core-normalize]
        description: >-
          Implement CodexAppServerProvider. Find codex on PATH, then at
          /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex, then
          /Applications/Codex.app/Contents/Resources/codex, then
          /opt/homebrew/bin/codex and /usr/local/bin/codex; allow an override in
          settings. Spawn "codex app-server" with Process and stdio pipes, send
          initialize (with clientInfo name "limits"), then initialized, then
          account/rateLimits/read with id 2, parsing newline-delimited JSON. Give
          up after 20 s. Map failures to codex_not_found, spawn_failed, exited,
          timeout, init_failed, rpc_error and no_windows. Discard accountId. For
          tests, use a fake codex executable (a script in the test bundle) that
          answers from the fixture.
        acceptance_criteria:
          - "The fake app-server's fixture response produces normalized windows"
          - "Each error path maps to its documented code, with no hang beyond the timeout"
          - "No account identifiers are stored"
        files:
          - helper/Sources/LimitsCore/Providers/CodexAppServerProvider.swift
          - helper/Tests/LimitsCoreTests/
        verification:
          - "cd helper && swift test --filter Codex"
      - key: core-claude-statusline-tee
        title: "Claude status-line tee and provider"
        type: feature
        priority: P1
        dependencies: [core-normalize]
        description: >-
          Implement the limits-statusline executable from the plan's section
          "Claude Code status line". It reads Claude Code's statusLine JSON from
          stdin and writes only rate_limits (five_hour and seven_day, each with
          used_percentage and resets_at) plus capturedAt to
          ~/Library/Application Support/Limits/claude-statusline.json (0600,
          atomic). If claude-statusline-original.json holds a previous command, run
          it with /bin/sh -c, pass the same stdin, and forward its stdout and exit
          code, with a 2 s timeout. Otherwise print "Claude · 5h NN% · 7d NN%"
          (percent left) or the model name. Also implement
          ClaudeStatusLineProvider, which reads that cache, normalizes it, and uses
          capturedAt as fetchedAt. Never read or store any other input field.
        acceptance_criteria:
          - "Only rate_limits and capturedAt are written to the cache"
          - "With an original command configured, its output and exit code pass through unchanged, using the same stdin"
          - "A slow original command is cut off at 2 s, and the fallback line is printed"
          - "The provider reports no_statusline_yet when the cache is missing"
        files:
          - helper/Sources/limits-statusline/
          - helper/Sources/LimitsCore/Providers/ClaudeStatusLineProvider.swift
        verification:
          - "cd helper && swift test --filter StatusLine"
      - key: core-claude-settings-installer
        title: "Install and uninstall the Claude statusLine"
        type: feature
        priority: P1
        dependencies: [core-claude-statusline-tee]
        description: >-
          Add ClaudeSettingsInstaller in LimitsCore. Install: read
          ~/.claude/settings.json (or treat it as empty), save any existing
          statusLine value verbatim to claude-statusline-original.json, set
          statusLine to {"type":"command","command":"<path to limits-statusline>"}
          and write back atomically, keeping all other keys. Uninstall: only if
          statusLine still points at Limits, restore the saved value (or remove the
          key if there was none) and delete the backup; otherwise report
          "modified by someone else" and change nothing. Inject the home directory
          for tests. User-scope settings only.
        acceptance_criteria:
          - "Installing then uninstalling restores settings.json byte-for-byte when no other edits happened"
          - "An existing custom statusLine is preserved, and the tee runs it"
          - "Uninstall leaves the file untouched when statusLine no longer points at Limits"
        files:
          - helper/Sources/LimitsCore/Providers/ClaudeSettingsInstaller.swift
        verification:
          - "cd helper && swift test --filter SettingsInstaller"
      - key: core-renderer
        title: "Dashboard renderer and 1-bit packing"
        type: feature
        priority: P1
        dependencies: [core-normalize]
        description: >-
          Implement DashboardLayout, DashboardRenderer and MonoBitmap in
          LimitsCore/Render, following the plan's "Data flow", step 2. The
          baseline is 400x300, scaling up to 800x480. Header: "Limits" and
          "Updated h:mm AM". One block per provider. Each window row: label,
          percent left (large), a bar (outline plus fill), and the reset as a
          clock time ("3:20 PM", or "Thu 3:20 PM" beyond 24 hours), so it stays
          correct on a screen that has not refreshed. Markers: "~" for stale, "—"
          for expired, N/A for never having data. Draw with CoreGraphics into
          8-bit gray with text antialiasing off, then threshold. MonoBitmap packs
          1 bit per pixel, most significant bit first, 0 for black and 1 for
          white, pads rows to whole bytes, and supports rotation 0, 90, 180 and
          270. Provide a stable content hash. Add golden PNG snapshot tests for
          fresh, stale, expired, N/A and many-windows states at both sizes, and a
          way to re-record them.
        acceptance_criteria:
          - "Snapshot tests pass for all listed states at 400x300 and 800x480"
          - "MonoBitmap bit order, row padding and rotations are covered by tests"
          - "Reset times render as clock times in the user's locale and time zone"
        files:
          - helper/Sources/LimitsCore/Render/
          - helper/Fixtures/render/
        verification:
          - "cd helper && swift test --filter Render"
      - key: core-spike-project
        title: "Python spike project and golden vectors"
        type: chore
        priority: P1
        dependencies: [core-skeleton]
        description: >-
          Create spike/ as a uv project: .python-version 3.13, pyproject.toml,
          uv.lock, and py-opendisplay pinned to 8.13.x (MIT). Add
          gen_golden_vectors.py, which deterministically writes to
          helper/Fixtures/opendisplay/:
          (a) MONO frame bytes from py-opendisplay prepare_image, with no
          dithering, for fixed test images at 400x300 and 800x480 and the
          supported rotations;
          (b) the full command sequence for an upload (0x0070, then 0x0071
          chunks, then 0x0072 full), uncompressed and with zlib window_bits 9;
          (c) a config-read response split into chunks, with its CRC16-CCITT
          and the parsed 0x20 display fields.
          Also add push_test_image.py, which scans for OpenDisplay devices and
          uploads a PNG; it is for the hardware spike. Use uv run; install
          nothing globally.
        acceptance_criteria:
          - "uv run python gen_golden_vectors.py regenerates identical files on a second run"
          - "The vectors and a README describing them are committed"
          - "push_test_image.py --help works without hardware"
        files:
          - spike/pyproject.toml
          - spike/uv.lock
          - spike/.python-version
          - spike/gen_golden_vectors.py
          - spike/push_test_image.py
          - helper/Fixtures/opendisplay/
        verification:
          - "cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay"
      - key: core-opendisplay-protocol
        title: "OpenDisplay commands, config parser, frame encoder"
        type: feature
        priority: P1
        dependencies: [core-spike-project, core-renderer]
        description: >-
          Implement ODCommand, ODConfig and ODFrameEncoder in
          LimitsCore/OpenDisplay, following the plan's "Current System"
          (OpenDisplay protocol). Opcodes are 2 bytes big-endian. Replies are
          "00 cmd" for success and "FF cmd err" for failure, with error decoding
          including FE and FD (claim mode and claimed). Config read 0x0040:
          reassemble chunks, drop repeats, check CRC16-CCITT, and parse the 0x20
          display packet (pixel_width, pixel_height, rotation, color_scheme,
          transmission_modes, partial_update_support). The frame encoder takes a
          MonoBitmap and produces MONO frame bytes and upload payloads, with zlib
          window_bits 9 through CZlib when transmission_modes allows it, and data
          chunks of 230 bytes or a smaller limit. First settle the documented
          conflicts (config chunk size; whether the device ends an uncompressed
          upload by itself) against opendisplay_protocol.h and
          opendisplay_structs.h in OpenDisplay/Firmware_Unified, and record the
          answers in docs/data-sources.md or a protocol note.
        acceptance_criteria:
          - "Swift output matches the golden vectors byte-for-byte (frames, command sequences, config parsing)"
          - "zlib output inflates correctly with window bits 9"
          - "The protocol conflicts are resolved, with the source of each answer cited"
        files:
          - helper/Sources/LimitsCore/OpenDisplay/
        verification:
          - "cd helper && swift test --filter OpenDisplay"
      - key: core-opendisplay-uploader
        title: "OpenDisplay upload state machine"
        type: feature
        priority: P1
        dependencies: [core-opendisplay-protocol]
        description: >-
          Implement the ODTransport protocol (write data; notifications as an
          AsyncStream; connect and disconnect) and ODUploader. Sequence: connect,
          enable notifications, optional READ_IDENT 0x0046 with a 2 s wait, config
          read (cached per device), 0x0070 start, 0x0071 chunks, 0x0072 end, then
          wait for 0x0073. Timeouts: 10 s start, 30 s per chunk, 90 s end, 130 s
          refresh. On panel busy (FF 70 09 00), retry once after 5 s. Claim-mode
          or claimed responses stop with a clear error. A disconnect mid-transfer
          fails this attempt; the next attempt restarts from the beginning. Add a
          FakeTransport for tests.
        acceptance_criteria:
          - "Fake-transport tests cover the normal path, the busy retry, each error code, each timeout and a disconnect mid-transfer"
          - "Only one command is in flight at a time"
        files:
          - helper/Sources/LimitsCore/OpenDisplay/ODUploader.swift
          - helper/Sources/LimitsCore/OpenDisplay/ODTransport.swift
        verification:
          - "cd helper && swift test --filter Uploader"
      - key: core-push-policy
        title: "Push policy and coordinator"
        type: feature
        priority: P2
        dependencies: [core-renderer, core-store, core-opendisplay-uploader]
        description: >-
          Implement PushPolicy and PushCoordinator, following the plan's "Data
          flow", step 3. Push when the content hash changes and at least 5
          minutes have passed since the last push, right after wake, after the
          first successful collection, and when the shown "Updated" time would be
          more than 30 minutes behind. Never push while asleep. Always use a full
          refresh in v1. Inject the clock and the sleep state for tests.
        acceptance_criteria:
          - "Decision-table tests cover every trigger and the 5-minute minimum interval"
          - "No push decision is made while the system is asleep"
        files:
          - helper/Sources/LimitsCore/Push/
        verification:
          - "cd helper && swift test --filter Push"
      - key: core-cli
        title: "Developer CLI: collect and render"
        type: feature
        priority: P2
        dependencies: [core-provider-codex, core-claude-statusline-tee, core-renderer, core-store]
        description: >-
          Add limits-cli with two commands. "collect --once" runs the enabled
          providers, merges them into the store, and prints a per-provider
          summary. "render --out FILE.png [--size WxH] [--rotation N]" renders the
          current snapshots, also writing the packed 1-bit frame next to the PNG.
          Leave the devices and push commands to app-ble-transport.
        acceptance_criteria:
          - "collect --once works against the fake Codex app-server and a sample status-line cache"
          - "render writes a PNG and a .bin frame of the expected size"
        files:
          - helper/Sources/limits-cli/
        verification:
          - "cd helper && swift run limits-cli render --out .build/limits-test.png --size 400x300"
  - key: app
    title: "Limits v1: menu-bar app and BLE"
    description: >-
      The CoreBluetooth transport, the SwiftUI menu-bar app, onboarding and
      pairing, the app bundle build, the opt-in Claude collectors, and docs.
      Checks that need a real display are listed as manual verification. See
      implementation-plan.md.
    labels:
      - convoy:app
    beads:
      - key: app-ble-transport
        title: "CoreBluetooth OpenDisplay transport and CLI push"
        type: feature
        priority: P1
        dependencies: [core-opendisplay-uploader]
        description: >-
          Implement ODBLETransport in LimitsBLE with CBCentralManager. Scan, and
          match devices by local name prefix "OD" or by manufacturer data with
          company ID 0x2446, without requiring the service UUID in the
          advertisement. Connect, discover service and characteristic 0x2446,
          enable notifications, and write chunks of min(230,
          maximumWriteValueLength(for: .withoutResponse) - 2) bytes. Keep a device
          registry keyed by CoreBluetooth identifier. Add "limits-cli devices" and
          "limits-cli push --device ID --image FILE.png" (or "--render"). Write
          unit tests for advertisement parsing and device matching. Manual
          verification needs a display.
        acceptance_criteria:
          - "Advertisement parsing and matching are unit-tested"
          - "Manual: limits-cli devices lists a powered-on OpenDisplay device, and push shows the image"
        labels:
          - needs-hardware
        files:
          - helper/Sources/LimitsBLE/
          - helper/Sources/limits-cli/
        verification:
          - "cd helper && swift test --filter BLE"
          - "manual: swift run limits-cli devices; swift run limits-cli push --device <id> --render"
      - key: app-menubar
        title: "Menu-bar app, collector, settings, login item"
        type: feature
        priority: P1
        dependencies: [core-push-policy, core-provider-codex, core-claude-statusline-tee]
        description: >-
          Build LimitsApp as a SwiftUI MenuBarExtra (LSUIElement). Add a
          Collector actor that runs every 5 minutes, on
          NSWorkspace.didWakeNotification, and when the status-line cache file
          changes (DispatchSource), calling the enabled providers concurrently
          with backoff. The menu shows each provider's plain-language state, from
          the plan's "Error handling", plus the last push time and a "Refresh
          now" item. Settings let the user enable, disable and reorder providers
          and set the opt-ins, which are off by default. Use SMAppService for the
          login item. Wire the PushCoordinator, but without a paired device until
          app-pairing-onboarding lands.
        acceptance_criteria:
          - "The app runs as a menu-bar-only app and shows provider states from live collection"
          - "The login item can be toggled and persists across restarts"
          - "The collector respects backoff and re-collects on wake"
        files:
          - helper/Sources/LimitsApp/
        verification:
          - "cd helper && swift build"
          - "manual: run the built app and check the menu states"
      - key: app-build-script
        title: "Build and sign Limits.app"
        type: chore
        priority: P1
        dependencies: [app-menubar]
        description: >-
          Write helper/scripts/build-app.sh. It builds in release mode, assembles
          Limits.app (Contents/MacOS/LimitsApp, an Info.plist with
          CFBundleIdentifier, the version, LSUIElement true and
          NSBluetoothAlwaysUsageDescription), embeds limits-statusline at
          Contents/Helpers/limits-statusline, and signs ad hoc (codesign
          --sign -) with a hardened-runtime-ready entitlements file. Document
          the Developer ID signing and notarization steps for later (notarytool);
          do not run them.
        acceptance_criteria:
          - "The script produces build/Limits.app, which launches as a menu-bar app"
          - "codesign --verify --deep --strict passes for the ad-hoc build"
          - "The Helpers binary is present and executable"
        files:
          - helper/scripts/build-app.sh
          - helper/Resources/Info.plist
          - helper/Resources/Limits.entitlements
        verification:
          - "cd helper && ./scripts/build-app.sh && codesign --verify --deep --strict build/Limits.app"
      - key: app-pairing-onboarding
        title: "Onboarding, pairing, uninstall"
        type: feature
        priority: P1
        dependencies: [app-ble-transport, app-menubar, core-claude-settings-installer]
        description: >-
          First-run onboarding. Detect the providers (Codex found and signed in;
          Claude Code present). Explain the Claude status-line change and install
          it only with consent, using ClaudeSettingsInstaller. Request Bluetooth
          permission, with a link to System Settings if it is denied. Scan and
          pair a display (a list of nearby OpenDisplay devices with name and
          signal strength), cache its config, and do a first push. Add
          "Uninstall Limits…", which restores the status line, unregisters the
          login item, deletes Application Support and Logs, and moves the app to
          the Trash. Pairing never asks for Wi-Fi details.
        acceptance_criteria:
          - "Onboarding completes without a terminal"
          - "The Claude status line is installed only after explicit consent, and uninstall restores the original"
          - "Manual: pairing and a first push work on a real display"
        labels:
          - needs-hardware
        files:
          - helper/Sources/LimitsApp/
        verification:
          - "cd helper && swift build"
          - "manual: run onboarding end to end with a display"
      - key: app-claude-probe
        title: "Opt-in Claude probe"
        type: feature
        priority: P2
        dependencies: [app-menubar]
        description: >-
          Implement ClaudeProbeProvider, a Swift port of touchbar-layers
          scripts/claude-probe.py. Off by default. When enabled, every 10 minutes
          use forkpty to run "claude --model haiku" with a one-letter prompt in
          ~/Library/Application Support/Limits/probe. Use a clean environment.
          Accept the default theme screen with Return, and decline other offers
          with Escape. Never answer login or folder-trust prompts; report
          not_logged_in or folder_not_trusted instead. Stop at 120 s or when the
          status-line cache updates. The settings screen explains that this
          spends about 144 small requests a day.
        acceptance_criteria:
          - "Off by default, and its quota cost is explained in Settings"
          - "Login and trust prompts are reported, never answered"
          - "The cadence is configurable"
        files:
          - helper/Sources/LimitsCore/Providers/ClaudeProbeProvider.swift
        verification:
          - "cd helper && swift test --filter Probe"
      - key: app-claude-oauth
        title: "Opt-in Claude OAuth usage provider"
        type: feature
        priority: P3
        dependencies: [app-menubar]
        description: >-
          Implement ClaudeOAuthUsageProvider. Off by default, and enabled only
          after the user explicitly agrees to Keychain access. Read Claude Code's
          OAuth access token from the Keychain at call time, call GET
          https://api.anthropic.com/api/oauth/usage, and normalize with
          ClaudeNormalizer. Never store, log or refresh the token. Respect
          Backoff (429 and Retry-After). Document that the endpoint is
          undocumented and may change. Lowest priority; this can move past v1.
        acceptance_criteria:
          - "Off by default, with consent text shown before the first Keychain access"
          - "The token is never written to disk or logs (verified by a test with a fake Keychain)"
          - "429 responses back off correctly"
        files:
          - helper/Sources/LimitsCore/Providers/ClaudeOAuthUsageProvider.swift
        verification:
          - "cd helper && swift test --filter OAuth"
      - key: app-docs
        title: "README and user docs"
        type: task
        priority: P2
        dependencies: [app-pairing-onboarding]
        labels:
          - docs
        description: >-
          Write README.md (what it is, a screenshot of the rendered dashboard,
          install, supported displays, privacy summary) and docs/devices.md
          (CrowPanel 4.2" reference, Seeed OpenDisplay kits, other OpenDisplay
          devices, flashing steps). Also docs/setup.md, docs/privacy.md (every
          source read, what is sent to the display, credential handling, opt-in
          costs) and docs/data-sources.md (Codex app-server, the Claude status
          line, the probe, the OAuth endpoint, plus the protocol notes). Credit
          touchbar-layers.
        acceptance_criteria:
          - "Docs list every data source and what leaves the computer"
          - "Supported devices and setup steps are documented without a terminal for the app path"
        files:
          - README.md
          - docs/
        verification:
          - "manual: review rendered markdown"
  - key: hardware
    title: "Limits v1: hardware (human in the loop)"
    description: >-
      Purchases, on-device tests, the OpenDisplay firmware port for the CrowPanel
      4.2", and the end-to-end hardware checklist. Owned by Dan. Do not dispatch
      these to implementation workflows. Anything outward-facing (forks, PRs,
      purchases) needs Dan.
    labels:
      - convoy:hardware
      - human
    beads:
      - key: hw-buy
        title: "Buy the CrowPanel 4.2 (and optionally a known-good OpenDisplay kit)"
        type: task
        priority: P1
        description: >-
          Buy one Elecrow CrowPanel ESP32 4.2-inch E-Paper HMI Display on Amazon
          (ASIN B0G43FCHFX, about $27-35). Optional: one Seeed OpenDisplay 4.26"
          Mono Kit from seeedstudio.com ($39.90). It ships with OpenDisplay, so it
          can test the Mac side before the CrowPanel port is ready.
        acceptance_criteria:
          - "The CrowPanel 4.2 has arrived; the optional kit is ordered or explicitly skipped"
      - key: hw-ble-spike
        title: "BLE push from macOS on real hardware"
        type: task
        priority: P1
        dependencies: [hw-buy, core-spike-project]
        description: >-
          From the Mac, run "cd spike && uv run python push_test_image.py"
          against an OpenDisplay device: the Seeed kit, or the CrowPanel after
          hw-firmware-port. Record how long the push and the refresh take,
          confirm that bleak/CoreBluetooth works on this Mac, and capture a real
          config read into helper/Fixtures/opendisplay/ as an extra golden case.
        acceptance_criteria:
          - "An image is pushed from macOS and appears on the display"
          - "Push and refresh times and the captured config are recorded in firmware/README.md or the spike README"
        labels:
          - needs-hardware
      - key: hw-firmware-port
        title: "Port OpenDisplay to the CrowPanel 4.2"
        type: feature
        priority: P1
        dependencies: [hw-buy]
        description: >-
          Follow the plan's section "Firmware: CrowPanel 4.2 OpenDisplay port".
          Confirm with Dan before forking OpenDisplay/Firmware_Unified to his
          account. Then add a board preset (elecrow-crowpanel-42: target esp32,
          the display pins, the e-paper power-enable pin and binary_inputs for
          the buttons and rotary switch), a display preset (400x300 MONO SSD1683)
          and, if missing, a panel entry; register the indexes; and run the
          generators and tests. Build s3-n8r8 with ESP-IDF v5.5.4 in the
          espressif/idf:v5.5.4 Docker image, flash it with uv run esptool, and
          apply the preset. Verify on the device: full and fast refresh, buttons,
          and idle current over USB. Pin sources are Elecrow's wiki and examples
          and bb_epaper's EPD_CROWPANEL42; verify each pin. Record the results in
          firmware/README.md and glass_reports.yaml.
        acceptance_criteria:
          - "The CrowPanel 4.2 runs OpenDisplay s3-n8r8 with the new presets and shows an image pushed from macOS"
          - "Preset generators and tests pass in the fork"
          - "On-device results are recorded"
        labels:
          - needs-hardware
      - key: hw-upstream-pr
        title: "Offer the CrowPanel port upstream"
        type: task
        priority: P2
        dependencies: [hw-firmware-port]
        description: >-
          With Dan's go-ahead, open a pull request from the fork to
          OpenDisplay/Firmware_Unified. Follow its CONTRIBUTING, and include the
          generated output and the on-device report. Track review feedback.
        acceptance_criteria:
          - "The PR is opened, or a decision not to upstream is recorded"
      - key: hw-e2e-checklist
        title: "End-to-end hardware checklist"
        type: task
        priority: P1
        dependencies: [hw-firmware-port, app-pairing-onboarding, app-build-script]
        description: >-
          On a built Limits.app with the CrowPanel 4.2, check that onboarding
          and pairing need no terminal and no Wi-Fi details. Check that pushes
          appear after a change; that the display keeps its last screen with the
          "Updated" time across a Mac sleep and wake; and range across the desk
          and room. Check that the Claude status line keeps working before and
          after install and uninstall. Check legibility at arm's length and USB
          current draw. Record the results in docs/devices.md or the firmware
          README.
        acceptance_criteria:
          - "Every checklist item passes or has a filed bug bead"
        labels:
          - needs-hardware
```

## Created Beads

| Key | Kind | Bead ID | Title |
|---|---|---|---|
| core | convoy | li-v5f | Limits v1: Swift core library |
| app | convoy | li-1ad | Limits v1: menu-bar app and BLE |
| hardware | convoy | li-3so | Limits v1: hardware (human in the loop) |
| core-skeleton | bead | li-dzk | Swift package skeleton, licence, CI |
| core-normalize | bead | li-40j | Usage models and normalization (port quota-core) |
| core-store | bead | li-hqm | Snapshot and settings stores |
| core-provider-codex | bead | li-rbm | Codex app-server provider |
| core-claude-statusline-tee | bead | li-zuc | Claude status-line tee and provider |
| core-claude-settings-installer | bead | li-qx6 | Install and uninstall the Claude statusLine |
| core-renderer | bead | li-z75 | Dashboard renderer and 1-bit packing |
| core-spike-project | bead | li-56s | Python spike project and golden vectors |
| core-opendisplay-protocol | bead | li-an0 | OpenDisplay commands, config parser, frame encoder |
| core-opendisplay-uploader | bead | li-eg8 | OpenDisplay upload state machine |
| core-push-policy | bead | li-498 | Push policy and coordinator |
| core-cli | bead | li-v28 | Developer CLI: collect and render |
| app-ble-transport | bead | li-f97 | CoreBluetooth OpenDisplay transport and CLI push |
| app-menubar | bead | li-zd2 | Menu-bar app, collector, settings, login item |
| app-build-script | bead | li-c9d | Build and sign Limits.app |
| app-pairing-onboarding | bead | li-r37 | Onboarding, pairing, uninstall |
| app-claude-probe | bead | li-oo2 | Opt-in Claude probe |
| app-claude-oauth | bead | li-co4 | Opt-in Claude OAuth usage provider |
| app-docs | bead | li-w1i | README and user docs |
| hw-buy | bead | li-xle | Buy the CrowPanel 4.2 (and optionally a known-good OpenDisplay kit) |
| hw-ble-spike | bead | li-4v9 | BLE push from macOS on real hardware |
| hw-firmware-port | bead | li-2kx | Port OpenDisplay to the CrowPanel 4.2 |
| hw-upstream-pr | bead | li-apt | Offer the CrowPanel port upstream |
| hw-e2e-checklist | bead | li-7w1 | End-to-end hardware checklist |
