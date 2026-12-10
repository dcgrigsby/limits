---
schema: gc.build.implementation-summary.v1
title: "li-c9d: Build and sign Limits.app"
workflow:
  id: li-ic13
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-c9d
step_bead: li-d6fv
worktree: /Users/dan/limits/worktrees/li-c9d
base_revision: fc25544
implementation_commit: b7f8a3c48f17176bd3a1cc8270a779a888c5f973
created_at: "2026-12-10T19:20:00Z"
trace:
  upstream:
    - path: beads/li-c9d
      hash: "bead:li-c9d"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:fc25544"
    - path: helper/scripts/build-app.sh
      hash: "sha256:fcdf2546514f53127152571402ddd5403edd2ad468617469064bd975af99503f"
    - path: helper/Resources/Info.plist
      hash: "sha256:445890fd55abcaf19ff6ce0f38a3112a924e395f2741fe23638b42ee84b3265d"
    - path: helper/Resources/Limits.entitlements
      hash: "sha256:a121dd2dde203464b076f731aaa71b11c7e068f06a2ae855896ea049cf0dd2bd"
    - path: helper/scripts/RELEASE-SIGNING.md
      hash: "sha256:c7286ef4b678c40eb50308dde31b9fb26308a497607265bbf02096c2caf59b1f"
    - path: helper/Package.swift
      hash: "sha256:2e29c5ff5270cfd6347f36823034bf40019ad06ae656461fa9560545f9bc22ac"
    - path: .gitignore
      hash: "sha256:661f9cde45112fbd4077a193e4225844e96da0ea3d330b8f2a6b95043fda4759"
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

# li-c9d: Build and sign Limits.app

## Summary

`helper/scripts/build-app.sh` turns the Swift package into `helper/build/Limits.app`. It builds `LimitsApp` and `limits-statusline` with `swift build -c release`, assembles a fresh bundle, fills the Info.plist template, and signs ad hoc with the hardened runtime and an entitlements file. `helper/scripts/RELEASE-SIGNING.md` writes down the Developer ID signing, `notarytool` submission, stapling and DMG steps for when a Developer Program membership exists; none of them were run.

## Intended Behavior

| Area | Behavior |
| --- | --- |
| Build | `swift build -c release --product LimitsApp` and `--product limits-statusline`; binaries come from `--show-bin-path`. Host architecture only. |
| Bundle | `build/Limits.app` is removed and rebuilt each run: `Contents/MacOS/LimitsApp`, `Contents/Helpers/limits-statusline` (mode 755), `Contents/Info.plist`, `Contents/PkgInfo`, empty `Contents/Resources`. This matches the path `ClaudeSettingsInstaller` documents for the statusLine command. |
| Info.plist | From `helper/Resources/Info.plist`. `CFBundleIdentifier` = `LIMITS_BUNDLE_ID` (default `com.limits.Limits`, following the existing `com.limits.ble.central` queue label). `CFBundleShortVersionString` = `LIMITS_VERSION` or `LimitsInfo.version` with the `-dev` suffix dropped (0.1.0). `CFBundleVersion` = `LIMITS_BUILD_NUMBER` or the git commit count. `LSUIElement` true, `NSBluetoothAlwaysUsageDescription`, `LSMinimumSystemVersion` 14.0. |
| Entitlements | `helper/Resources/Limits.entitlements`: only `com.apple.security.device.bluetooth` (effective only if the app is ever sandboxed). No hardened-runtime exceptions and no `get-task-allow`, so the same file is valid for notarization. |
| Signing | Inside out: the helper (`--identifier com.limits.Limits.statusline`), then the bundle, both `--force --options runtime --entitlements`. Identity `LIMITS_SIGN_IDENTITY`, default `-` (ad hoc); a real identity also gets `--timestamp`. The script ends with `codesign --verify --deep --strict`. |
| Output | `/helper/build/` is git-ignored. |

## Changed Files

- `helper/scripts/build-app.sh` (new, executable): build, assemble and sign.
- `helper/Resources/Info.plist` (new): Info.plist template.
- `helper/Resources/Limits.entitlements` (new): hardened-runtime-ready entitlements.
- `helper/scripts/RELEASE-SIGNING.md` (new): Developer ID and notarization steps for later.
- `helper/Package.swift`: comment now says build-app.sh wraps LimitsApp (no build change).
- `.gitignore`: ignore `/helper/build/`.

## Coverage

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

- **REQ-001:** release build and assembly of `Limits.app` with `Contents/MacOS/LimitsApp`. `build-app.sh`.
- **REQ-002:** Info.plist with `CFBundleIdentifier`, version, `LSUIElement` true and `NSBluetoothAlwaysUsageDescription`. `Resources/Info.plist` plus the plutil fill-in.
- **REQ-003:** `limits-statusline` embedded at `Contents/Helpers/limits-statusline`.
- **REQ-004:** ad hoc signing (`codesign --sign -`) with a hardened-runtime-ready entitlements file. `codesign -dv` shows `flags=0x10002(adhoc,runtime)` for app and helper.
- **REQ-005:** Developer ID and notarytool steps documented, not run. `RELEASE-SIGNING.md`.
- **AC-001:** the built app launches as a menu-bar app: `open -n --env LIMITS_SUPPORT_DIR=<scratch> build/Limits.app` ran for 10 s, `lsappinfo` reported `ApplicationType = UIElement` for `com.limits.Limits`, and the first collection wrote `settings.json` and `snapshots.json` to the scratch folder. The process was then killed.
- **AC-002:** `codesign --verify --deep --strict build/Limits.app` passes.
- **AC-003:** `test -x build/Limits.app/Contents/Helpers/limits-statusline` passes.

## Verification

All commands ran inside `/Users/dan/limits/worktrees/li-c9d`.

- First verification command: `cd helper && ./scripts/build-app.sh && codesign --verify --deep --strict build/Limits.app`: **pass** (release build 174 s, "build-app: built .../Limits.app (com.limits.Limits 0.1.0 build 61)", verify exit 0).
- Inspection: `codesign -dv` on app and helper (identifiers `com.limits.Limits` and `com.limits.Limits.statusline`, flags adhoc,runtime); `codesign -d --entitlements -` shows the bluetooth key; `plutil -p` shows the filled-in keys; `plutil -lint` passes on both resource files.
- Launch check (AC-001): pass, as described in Coverage.
- Final proof command, after committing `b7f8a3c`: `cd helper && ./scripts/build-app.sh && codesign --verify --deep --strict build/Limits.app && test -x build/Limits.app/Contents/Helpers/limits-statusline`: **pass** (build-app exit 0, FINAL_VERIFY_PASS, HELPER_EXECUTABLE).
- Not run here: `swift test`. No Swift source changed (Package.swift only had a comment edited); the release build parsed the manifest and compiled every product the app needs.

## Remaining Risks

- An ad hoc signature works only on the building Mac; other Macs need the Developer ID and notarization steps (plan open question 2).
- The bundle ID `com.limits.Limits` is a placeholder until a real one is chosen; changing it later resets the user's Bluetooth permission and login item. Override with `LIMITS_BUNDLE_ID`.
- The build is host-architecture only (arm64 here); a universal release build is documented but not scripted.
- Each ad hoc rebuild changes the code signature, so macOS may ask for Bluetooth permission again after a rebuild.
- The launch check did not exercise Bluetooth, pairing or the login item (no paired device in the scratch folder); those belong to the end-to-end hardware checklist (li-7w1).
- `RELEASE-SIGNING.md` has not been tested against Apple's notary service.
