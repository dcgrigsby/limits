---
schema: gc.build.implementation-summary.v1
title: "li-hqm: Snapshot and settings stores"
workflow:
  id: li-naip
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-hqm
step_bead: li-upe5
worktree: /Users/dan/limits/worktrees/li-hqm
base_revision: 722e7bef951f311ccec71b539460a10bc7778f65
implementation_commit: aa80183cdb0738a8a8b58ab15a2771074ee5eff1
created_at: "2026-12-10T17:45:00Z"
trace:
  upstream:
    - path: beads/li-hqm
      hash: "bead:li-hqm"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: helper/Sources/LimitsCore/Store/AtomicFile.swift
      hash: "sha256:1bfbb1c4490cea4d33058f217f007ed372f61b4caf4e6d7a7eaaec4b287c49c7"
    - path: helper/Sources/LimitsCore/Store/SnapshotStore.swift
      hash: "sha256:a9971719f208deedb48d016f5c3ac257f5a14f8ffea8d0d789f9e42851544d84"
    - path: helper/Sources/LimitsCore/Store/Settings.swift
      hash: "sha256:04b1f96f304763f06e74e29c504998204d9bff42ab7a0316be26af88d8b29f56"
    - path: helper/Sources/LimitsCore/Store/SettingsStore.swift
      hash: "sha256:d9f09f3b26525d579f42967d0f8455c5dea48018d24eddb8c66391e34813b43f"
    - path: helper/Tests/LimitsCoreTests/StoreTests.swift
      hash: "sha256:2652b667e684fbfe549a4fb9c29e0709e07ba51df4d0953477f922bfbfd8d674"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-hqm: Snapshot and settings stores

## Summary

Adds `LimitsCore/Store`: `AtomicFile` (temp file, fsync, rename, mode 0600,
directories 0700), `SnapshotStore` with the plan's merge rule, and
`SettingsStore` with a schema version and a migration hook. Both stores take an
injectable root directory that defaults to `~/Library/Application Support/Limits/`.
Implementation commit aa80183cdb0738a8a8b58ab15a2771074ee5eff1 on base 722e7bef951f311ccec71b539460a10bc7778f65.

## Intended Behavior

- `AtomicFile.write` creates the parent directory (0700), writes a
  `.<name>.<uuid>.tmp` file opened with `O_EXCL` and mode 0600 (also set with
  `fchmod` against the umask), fsyncs, and renames over the target. On failure
  the temp file is removed and the old file is untouched. `readIfPresent`
  returns `nil` for a missing file. The status-line tee can reuse it.
- Merge rule (`ProviderSnapshot.merging`): a success replaces windows, plan and
  fetchedAt, clears error and errorAt, and updates `source` when given; a failure
  keeps windows, plan, fetchedAt and source, and sets error and errorAt.
- `SnapshotStore` keeps `snapshots.json` as `{schemaVersion: 1, providers: {id: snapshot}}`.
  `recordSuccess` / `recordFailure` read, merge and write under a lock. A missing,
  corrupt or other-version file loads as empty (it is a cache), and the next
  record replaces it. Dates are ISO 8601 with milliseconds.
- `LimitsSettings`: `providers` (ordered `ProviderSetting` with `id`, `enabled`,
  `hiddenWindowIDs`; default Claude then Codex, both enabled), `optIns`
  (`claudeProbe`, `claudeOAuth`, both false by default), `pairedDevice`
  (CoreBluetooth `identifier` UUID, `name`, `displayConfig` cache) and
  `schemaVersion` (current 1). Missing keys decode to their defaults.
- `SettingsStore.load()` never writes and never throws for bad content. It
  returns the settings and an outcome: `missing`, `loaded`, `migrated(from:)`
  or `reset(reason)`, plus `needsSave`. An older (or unversioned, treated as 0)
  file runs `SettingsMigrations` steps one version at a time; no path, a failing
  step, undecodable output, a newer version or unreadable JSON resets to the
  defaults. `save` stamps the current version; `update` loads, changes, saves.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

- REQ-001: SnapshotStore and SettingsStore in `LimitsCore/Store`.
- REQ-002: atomic JSON writes (temp then rename) with mode 0600 under Application Support/Limits.
- REQ-003: root directory injectable for tests (`init(root:)`).
- REQ-004: merge rule for success and failure.
- REQ-005: settings content (enabled flags and order, opt-ins off by default, paired device with cached display config, schemaVersion with migration hook).
- AC-001: mode 0600 and atomic replacement are tested (`Store: atomic files`, mode checks in both store suites).
- AC-002: merge semantics tested (`Store: snapshot merge rule`, `Store: SnapshotStore`).
- AC-003: settings round-trip, migration, and safe resets tested (`Store: SettingsStore`).

## Changed Files

- `helper/Sources/LimitsCore/Store/AtomicFile.swift` (new: `LimitsDirectory`, `AtomicFile`, shared JSON coders)
- `helper/Sources/LimitsCore/Store/SnapshotStore.swift` (new: merge rule, `SnapshotStore`)
- `helper/Sources/LimitsCore/Store/Settings.swift` (new: `LimitsSettings`, `ProviderSetting`, `OptIns`, `PairedDevice`, `CachedDisplayConfig`)
- `helper/Sources/LimitsCore/Store/SettingsStore.swift` (new: `SettingsMigrations`, load outcomes, `SettingsStore`)
- `helper/Tests/LimitsCoreTests/StoreTests.swift` (new: 21 tests in 4 suites)

No existing file changed.

## Verification

Run from `/Users/dan/limits/worktrees/li-hqm/helper`.

- `swift build`: first failed on a `Date.ISO8601FormatStyle` member lookup; fixed by qualifying the type. Then passed.
- First verification command: `swift test --filter Store`: passed, 21 tests in 4 suites.
- `swift build --build-tests`: no warnings in the new files.
- Final proof command: `swift test`: passed, 65 tests in 17 suites.

## Remaining Risks

- `CachedDisplayConfig` stores only pixel width, height, rotation, the raw
  config bytes and the read time, because the OpenDisplay config parser
  (li-eg8 / core-opendisplay-protocol) does not exist yet. That item may want to
  replace it with `ODConfig`; the raw bytes let it reparse without a re-read.
- `hiddenWindowIDs` was added for the "hide windows" requirement although the
  bead did not ask for it.
- Locking is per store instance (`NSLock`); two processes writing
  `snapshots.json` at once can lose one update (each write is still atomic).
  The app is the only writer of snapshots in the plan.
- A settings file from a newer build resets to defaults in memory; `load()`
  does not overwrite it, but a caller that saves after `needsSave` will.
- Test temp directories are not removed after the run.
