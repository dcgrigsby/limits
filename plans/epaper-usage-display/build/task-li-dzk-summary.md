---
schema: gc.build.implementation-summary.v1
title: "li-dzk: Swift package skeleton, licence, CI"
workflow:
  id: li-kquy
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 3
status: approved
source_anchor: li-dzk
step_bead: li-mt3s
prior_step_beads: [li-xr3, li-384b, li-540k, li-ntbj, li-kvzk, li-yy09, li-01s7]
worktree: /Users/dan/limits/worktrees/li-dzk
base_revision: 0e1a5fb66191b590e18fb6a3765d45aa973b7b24
created_at: "2026-12-09T20:58:00Z"
updated_at: "2026-12-10T03:00:00Z"
trace:
  upstream:
    - path: beads/li-dzk
      hash: "bead:li-dzk"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, REQ-009]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:0e1a5fb66191b590e18fb6a3765d45aa973b7b24"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:0e1a5fb66191b590e18fb6a3765d45aa973b7b24"
    - path: .gitignore
      hash: "sha256:2e0da6175e0649ad218ec64fbb8f7d21443573499f57ee6b8b804cc98f7acc5e"
    - path: .github/workflows/ci.yml
      hash: "sha256:f7ab1373a3be0aece100ea29267d3cfd5b5c549d340323e2ee3ad645ee26bd14"
    - path: LICENSE
      hash: "sha256:fcd4e693c648feb48e3d9b34f025f4d9c78e511f22ab8a5e0640e8aeb6a19ba1"
    - path: NOTICE
      hash: "sha256:fca28b02a35989925b64baa85098e81c090cc3a761d2a6a6ddc4b8a09126e018"
    - path: README.md
      hash: "sha256:29552b43b3763a6724e0fb4233d84b50c3076ae0bcf38a0cd3faf2b9ec0ccaf6"
    - path: helper/Package.swift
      hash: "sha256:2eddbef0a4a8157b8745a4066c611064f6889f7149d61809073660354079887d"
    - path: helper/Sources/CZlib/module.modulemap
      hash: "sha256:6428e9a18fd7035ba979644d6cb4b1e3460d8f6658dc1043436335bed4537ec0"
    - path: helper/Sources/CZlib/shim.h
      hash: "sha256:4f94fbee0b433f1db12a8e7c360ab157035923628b14e9033b3ee6f47db779ca"
    - path: helper/Sources/LimitsCore/LimitsInfo.swift
      hash: "sha256:cb5acc466b5dad146047cdb367bc60bae5ea15b54268f5fde7ac548b0085473b"
    - path: helper/Sources/LimitsBLE/LimitsBLE.swift
      hash: "sha256:ec1151cb0ca31b33ab14d71814fd5afe72a388be6b6840c90eb8da09dfdbce9c"
    - path: helper/Sources/LimitsApp/LimitsMenuBarApp.swift
      hash: "sha256:2b7a70f89864baf5f3700a62b992e93bec347f341bec664994db284748c8e332"
    - path: helper/Sources/limits-statusline/main.swift
      hash: "sha256:c3ae789188a7a8a0cdaff287e864b944926f31dec737eb7c907034ebd6a879c1"
    - path: helper/Sources/limits-cli/main.swift
      hash: "sha256:1d54fe48aea6239983ca1286ac99ebb556f1e5de902c3177469243da139c4f0f"
    - path: helper/Tests/LimitsCoreTests/PlaceholderTests.swift
      hash: "sha256:a19621219ed66a3e18b869bbd17397577dba0ce4293c28f35ca15a27c51012e3"
    - path: helper/Tests/LimitsCoreTests/CZlibTests.swift
      hash: "sha256:8f3c8a92936196ec2d3b1e9abe9c1eba1b121609bcc0383f938cada91e3c62aa"
  coverage:
    - id: REQ-001
      status: covered
    - id: REQ-002
      status: covered
    - id: REQ-003
      status: covered
    - id: REQ-004
      status: covered
    - id: REQ-005
      status: covered
    - id: REQ-006
      status: covered
    - id: REQ-007
      status: covered
    - id: REQ-008
      status: not_applicable
      rationale: "The package has no dependencies, and SwiftPM writes Package.resolved only when a package has dependencies."
    - id: REQ-009
      status: out_of_scope
      rationale: "Fixtures/, scripts/build-app.sh, spike/, firmware/, docs/ and the LimitsCore subfolders belong to later beads (core-normalize, core-spike-project, app-build-script, app-docs and others). Git does not track empty folders."
---

# Implementation summary: li-dzk, Swift package skeleton, licence, CI

## Summary

This step created `helper/` as a SwiftPM package, plus the repository's licence, notice, README stub, `.gitignore` additions and CI workflow. The package has every target the bead names. With Swift 6.4.2 (Xcode 27.2), `swift build` and `swift test` pass in `helper/`: a placeholder test and two zlib tests. One of the zlib tests calls `deflateInit2` through CZlib with windowBits 9 and inflates the result again. The source changes are in commit `e3c9de2` on the detached worktree at `/Users/dan/limits/worktrees/li-dzk`, now based on `0e1a5fb` (which makes the `.gc/scripts` gate wrappers independent of `HOME` and `PATH`).

## Intended Behavior

**Package (`helper/Package.swift`).** It uses swift-tools-version 6.0, so Swift 6 language mode is on by default. The package is named `Limits`, targets macOS 14 and has no dependencies. Its products are the three executables `LimitsApp`, `limits-statusline` and `limits-cli`. Its targets:

- **CZlib.** A system-library target. `module.modulemap` links `z` and exports `shim.h`, which includes the SDK's `<zlib.h>`. zlib's `deflateInit2` and `inflateInit2` are function-like macros that Swift cannot call, so the shim adds `czlib_deflateInit2` and `czlib_inflateInit2`, inline wrappers that take the same parameters. The OpenDisplay encoder will use them to deflate with windowBits 9, a 512-byte window.
- **LimitsCore.** A library that depends on CZlib. For now its only symbol is `LimitsInfo.version` (`0.1.0-dev`). The type is not called `LimitsCore`, because a type with the same name as its module breaks module-qualified lookups.
- **LimitsBLE.** Depends on LimitsCore and imports CoreBluetooth. It has no symbols until app-ble-transport adds `ODBLETransport`.
- **LimitsApp.** An executable: a placeholder SwiftUI `MenuBarExtra` that shows the version and a Quit item.
- **limits-statusline.** An executable that prints `Limits <version>`. core-claude-statusline-tee replaces it with the tee.
- **limits-cli.** An executable that answers `--version` and `--help`. Anything else prints usage on stderr and exits 64 (`EX_USAGE`). It already depends on LimitsBLE, as the plan's layout says, so app-ble-transport can add `devices` and `push` without touching the manifest.
- **LimitsCoreTests.** Swift Testing tests that depend on LimitsCore and CZlib:
  - A placeholder test checks that LimitsCore links and reports a version.
  - The CZlib round-trip test deflates a 400×300 MONO frame (15,000 bytes) with `czlib_deflateInit2(level 9, Z_DEFLATED, windowBits 9, memLevel 8)`. It checks that the zlib header's CMF byte is `0x18` (CM 8, CINFO 1: a 512-byte window) and that the header checksum is valid. Then it inflates the stream with `czlib_inflateInit2(windowBits 9)` and checks that the bytes match the input.
  - A negative test shows why the window matters: a stream deflated with the default 32 KB window (CMF `0x78`) is rejected with `Z_DATA_ERROR` by an inflate limited to 512 bytes.

**Repository root.**

- **LICENSE.** MIT, copyright 2026 Dan Grigsby, taken from the repository's git `user.name`.
- **NOTICE.** Credits touchbar-layers, read at `39b9b2fe7ccf3048a6a0f5384458e1bf2a3e8d0a`, and names the files Limits ports or reuses. All of those paths were checked to exist at that commit. It reproduces touchbar-layers' MIT licence in full, with its copyright line "Copyright (c) 2026 Genesius001", as fetched from GitHub.
- **README.md.** A stub covering what Limits is, its status, the repository layout, how to build, and the licence.
- **.gitignore.** The beads and Gas City entries are kept. It adds SwiftPM and Xcode output (`.build/`, `.swiftpm/`, `/helper/Packages/`, `xcuserdata/`, `DerivedData/`, `.netrc`) and Python files (`.venv/`, `__pycache__/`, `*.py[cod]`). It also adds release artifacts (`/dist/`, `*.app/`, `*.dmg`, `*.pkg`, `*.xcarchive/`, `*.dSYM/`, `*.dSYM.zip`) and `.DS_Store`. It deliberately does not ignore `build/` or `*.bin`, because `plans/*/build/` summaries and `helper/Fixtures/**/*.bin` golden vectors must stay tracked.
- **.github/workflows/ci.yml.** Runs on push, pull_request and workflow_dispatch, with read-only `contents` permission and cancellation of superseded runs per ref. One `macos-latest` job (30-minute timeout) runs in `helper/`: check out with `actions/checkout@v5`, print the toolchain, `swift build`, then `swift test`.

| ID | Requirement | Status | Evidence |
| --- | --- | --- | --- |
| REQ-001 | helper/ is a SwiftPM package with swift-tools-version 6.0 and platforms macOS 14 | covered | helper/Package.swift |
| REQ-002 | Targets CZlib (system library whose module.modulemap links libz), LimitsCore, LimitsBLE, LimitsApp, limits-statusline, limits-cli (executables) and LimitsCoreTests | covered | helper/Package.swift, helper/Sources/, helper/Tests/; clean build compiles all of them |
| REQ-003 | swift build and swift test succeed in helper/ with a placeholder test | covered | Final proof: exit 0, 3 tests in 2 suites passed |
| REQ-004 | A LimitsCore test calls deflateInit2 through CZlib with windowBits 9 and inflates the result again | covered | CZlibTests.windowBits9RoundTrip |
| REQ-005 | LICENSE (MIT), NOTICE (touchbar-layers attribution, MIT) and README.md (stub) exist | covered | LICENSE, NOTICE, README.md |
| REQ-006 | .gitignore covers .build/, .venv/ and release artifacts | covered | .gitignore; git check-ignore results below |
| REQ-007 | .github/workflows/ci.yml runs swift build and swift test in helper/ on a macOS runner | covered | .github/workflows/ci.yml; parsed with PyYAML (not run on GitHub: no remote) |
| REQ-008 | Package.resolved from the plan's layout | not_applicable | No dependencies, so SwiftPM writes no Package.resolved |
| REQ-009 | The rest of the plan's layout (Fixtures/, scripts/, spike/, firmware/, docs/, LimitsCore subfolders) | out_of_scope | Owned by later beads |

## Changed Files

Modified:

- `.gitignore`: adds the Swift, Python, release-artifact and macOS sections.

Added:

- `.github/workflows/ci.yml`
- `LICENSE`
- `NOTICE`
- `README.md`
- `helper/Package.swift`
- `helper/Sources/CZlib/module.modulemap`
- `helper/Sources/CZlib/shim.h`
- `helper/Sources/LimitsCore/LimitsInfo.swift`
- `helper/Sources/LimitsBLE/LimitsBLE.swift`
- `helper/Sources/LimitsApp/LimitsMenuBarApp.swift`
- `helper/Sources/limits-statusline/main.swift`
- `helper/Sources/limits-cli/main.swift`
- `helper/Tests/LimitsCoreTests/PlaceholderTests.swift`
- `helper/Tests/LimitsCoreTests/CZlibTests.swift`
- `plans/epaper-usage-display/build/task-li-dzk-summary.md` (this summary)

## Verification

All commands ran inside the worktree; `pwd -P` was `/Users/dan/limits/worktrees/li-dzk` before each one.

**Workflow li-kquy, attempt 3 (step li-mt3s, 2026-12-10 03:00Z).** The attempt 2 gate (validation loop li-c9fv) recorded `{"action":"fail","attempt":"2","outcome":"fail"}` in `gc.attempt_log`, with no validation error text. A gate trace from the attempt 2 run shows the controller runs the gate with `HOME=/Users/dan/gas-city`. The first `python3` call (the `.gc/scripts/bin/python3` uv shim) took 88 s (02:48:22 to 02:49:50) and returned an empty value. That fits a cold uv cache under that HOME (`/Users/dan/gas-city/.cache/uv`). It is a gate-environment problem, not a defect in this summary. That cache is now populated. This attempt made no source changes and updated only this summary's attempt metadata and this entry.

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete! (0.99 sec)", then "✔ Test run with 3 tests in 2 suites passed after 0.003 seconds".
- Gate under the controller's environment: `env -i HOME=/Users/dan/gas-city GC_HOME=/Users/dan/.gc PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin GC_BEAD_ID=li-mt3s .gc/scripts/checks/build-artifact-valid.sh` from the worktree: exit 0 in 0.9 s.
- Final proof command: `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`, then the same gate command. **Result: pass.** The clean build had 0 warnings, then "Build complete!", then "✔ Test run with 3 tests in 2 suites passed after 0.004 seconds", and `final proof exit=0`. The gate printed "build artifact valid: schema=gc.build.implementation-summary.v1", exit 0 in 0.7 s.

**Workflow li-kquy, attempt 2 (step li-01s7, 2026-12-10 02:55Z).** The attempt 1 gate (validation loop li-c9fv) recorded `{"action":"timeout","attempt":"1","outcome":"timeout"}` in `gc.attempt_log`: the 5-minute check timed out, and it reported no validation error. Run by hand, the same check finishes in 1–3 seconds with exit 0, so the timeout looks environmental, on the dispatcher side. This attempt changed no source and recomputed every `sha256` hash in `trace.upstream` (all 15 match). It updated only this summary's attempt and step ids and added this record. Unresolved: the cause of the dispatcher-side timeout. At 02:46:30Z another session added debug tracing to this worktree's copy of `.gc/scripts/checks/build-artifact-valid.sh`. That tracing appends stderr to a scratchpad log, and the edit is left uncommitted and untouched.

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete! (0.81 sec)", then "✔ Test run with 3 tests in 2 suites passed after 0.005 seconds".
- Gate timing: `GC_BEAD_ID=li-01s7 .gc/scripts/checks/build-artifact-valid.sh` from the rig root took 1.1 s, exit 0. `env -i PATH=<bd dir>:/usr/bin:/bin GC_BEAD_ID=li-01s7 bash /Users/dan/limits/.gc/scripts/checks/build-artifact-valid.sh </dev/null` from the worktree took 2.5 s, exit 0.
- Final proof command: `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`, then the gate from the rig root. **Result: pass.** The clean build printed "Build complete! (14.46 sec)", then "✔ Test run with 3 tests in 2 suites passed after 0.005 seconds", `final proof exit=0`. A rerun without pipes gave build+test exit 0. The gate (`GC_BEAD_ID=li-01s7 .gc/scripts/checks/build-artifact-valid.sh`, rig root) exited 0.

**Workflow li-kquy, attempt 1 (step li-yy09, 2026-12-10 02:50Z).** The worktree is now based on `0e1a5fb`, which fixes the gate wrapper's dependence on `HOME` and `PATH` (the cause of every earlier gate failure). The source commit is `e3c9de2`, the li-dzk change replayed onto that base. Every `sha256` hash in `trace.upstream` was recomputed and still matches. This attempt changed no source; it updated only this summary's workflow, attempt, step and base ids.

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete! (1.86 sec)", then "✔ Test run with 3 tests in 2 suites passed after 0.005 seconds".
- Final proof command: `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`. **Result: pass**, `final proof exit=0`, 0 warnings in the build log, "Build complete! (16.70 sec)", "✔ Test run with 3 tests in 2 suites passed after 0.004 seconds".
- Gate: `GC_BEAD_ID=li-yy09 .gc/scripts/checks/build-artifact-valid.sh` from the worktree and the rig root: **pass**, exit 0 from both. With no `HOME` (`env -i PATH=/opt/homebrew/bin:/usr/bin:/bin GC_BEAD_ID=li-yy09 bash .gc/scripts/checks/build-artifact-valid.sh`): **pass**, exit 0. With `bd` off `PATH` the check exits 1 with "bd is required on PATH", so the dispatcher's `PATH` must still include `bd`.

**Workflow li-w5q3, attempt 3 (step li-kvzk, 2026-12-10 01:42Z).** The attempt 2 gate failed the same way as attempt 1 (`gc.attempt_log` on li-nkpo: "gate wrapper: gascity pack scripts not found under ~/.gc/cache/repos"), not with a validation error. `.gc/scripts/pack-dir.sh` is still unchanged in both the rig root and this worktree, so it still relies on `$HOME`. This attempt changed no source and updated only this summary's attempt and step ids.

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete!", then "✔ Test run with 3 tests in 2 suites passed".
- Gate reproduction: `env -i PATH=/usr/bin:/bin GC_BEAD_ID=li-kvzk bash .gc/scripts/checks/build-artifact-valid.sh` exits 1 with the same wrapper error. With `HOME` set it validates this summary (see the final proof).
- Final proof command: `GC_BEAD_ID=li-kvzk .gc/scripts/checks/build-artifact-valid.sh` from the worktree and the rig root (`gc.work_dir` on li-w5q3). **Result: pass**, exit 0 from both.

**Workflow li-w5q3, attempt 2 (step li-ntbj, 2026-12-10 01:55Z).** The attempt 1 gate failed with "gate wrapper: gascity pack scripts not found under ~/.gc/cache/repos". That is not a validation error in this summary: the dispatcher runs exec gates without `HOME`, so `.gc/scripts/pack-dir.sh` cannot find the pack. Running `env -i PATH=... GC_BEAD_ID=li-540k bash .gc/scripts/checks/build-artifact-valid.sh` reproduces the error, and adding `HOME` makes it exit 0. This attempt changed no source; it updated only this summary's attempt and step ids and the risk below. The human has been sent the diagnosis and a tested fix.

**Re-run for workflow li-w5q3 (step li-540k, attempt 1, 2026-12-10 01:40Z).** The li-smtn run's implement gate was quarantined because the gate path resolved against this worktree, which had no `.gc/`. The rig now tracks `.gc/scripts` (base `e9a0ca5`), and prepare-worktree li-98pe passed with this worktree. This run made no source changes. It re-verified `5348585` on the new base and updated this summary's workflow ids, base revision and the `.gitignore` hash (the new base adds the `.gc/*` / `!.gc/scripts/` / `worktrees/` entries).

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete! (2.28 sec)", then "✔ Test run with 3 tests in 2 suites passed after 0.005 seconds".
- Final proof command: `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`. **Result: pass**, `final proof exit=0`, 0 warnings in the build log, "Build complete!" twice, "✔ Test run with 3 tests in 2 suites passed after 0.004 seconds".

**Re-run for workflow li-smtn (step li-384b, 2026-12-10).** The first workflow (li-teb) produced commit `af9467f`, but its implement gate failed because the rig had no `.gc/scripts/` at the time, so the source anchor stayed open. The rig now has the gate script. This run made no source changes; it re-verified `af9467f` and updated only this summary's workflow ids.

- First verification command: `cd helper && swift build && swift test`. **Result: pass.** "Build complete!", then "✔ Test run with 3 tests in 2 suites passed".
- Final proof command: `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`. **Result: pass**, `final proof exit=0` (details under the final proof below, re-run on 2026-12-10).

The record of the original (li-teb) run follows.

**First verification command:** `cd helper && swift build && swift test`

- **Result: pass.** `swift build` printed "Build complete! (47.27 sec)".
- `swift test` printed "✔ Test run with 3 tests in 2 suites passed after 0.007 seconds". The three tests were the placeholder, the windowBits 9 round trip and the 32 KB-window rejection.
- This run did not capture the exit codes, because the shell was zsh, where bash's `PIPESTATUS` is empty. Both commands still printed success, and the final proof below records exit 0.

**Other checks:**

- **Clean `swift build` with the full log:** exit 0, 0 warnings.
- **Built executables:**

  | Command | Output | Exit |
  | --- | --- | --- |
  | `limits-cli --version` | `limits-cli 0.1.0-dev` | 0 |
  | `limits-cli --help` | usage | 0 |
  | `limits-cli`, no arguments | usage on stderr | 64 |
  | `limits-statusline` | `Limits 0.1.0-dev` | 0 |

- **SwiftPM's native build system** (`swift build` and `swift test` with `--build-system native` and a scratch path, standing in for older CI toolchains): build exit 0 and test exit 0, with 3 tests passed. The only warning was the deprecation notice for that flag.
- **SF Symbol:** `NSImage(systemSymbolName: "gauge.with.dots.needle.33percent")` resolves, so the placeholder menu-bar item is visible.
- **`ci.yml`** parses with PyYAML. Its triggers are push, pull_request and workflow_dispatch; the job runs on `macos-latest` in `helper/`, and its run steps are `swift build` and `swift test`.
- **`git check-ignore`:**
  - Ignored, as intended: `helper/.build`, `helper/.swiftpm/`, `spike/.venv/`, `__pycache__/`, `dist/`, `*.app/`, `*.dmg`, `*.xcarchive/`, `helper/Packages/` and `.DS_Store`.
  - Not ignored, as intended: `helper/Fixtures/**/*.bin` and `*.png`, `plans/epaper-usage-display/build/*.md`, `spike/pyproject.toml`, `spike/uv.lock` and `docs/`.

**Final proof command:** `rm -rf helper/.build && (cd helper && swift build && swift test); echo "final proof exit=$?"`

- **Result: pass.** `final proof exit=0`, with 0 warnings in the log.
- "Build complete!" was printed twice, once for the build and once for the test build.
- XCTest reported "Executed 0 tests, with 0 failures", which is expected because the tests use Swift Testing.
- Swift Testing reported "✔ Test run with 3 tests in 2 suites passed after 0.010 seconds".

## Remaining Risks

- **CI has not run.** The repository has no GitHub remote (the plan's open question 1), so `.github/workflows/ci.yml` was checked only by parsing it as YAML and reading it. actionlint is not installed.
- **The CI toolchain may differ from the local one.** `macos-latest` floats, and its default Xcode may ship an older Swift than the local 6.4.2 (Xcode 27.2). Code that passes locally could then fail in CI. If that happens, pin the runner or select an Xcode version.
- **Later beads need new test targets.** For example, app-ble-transport verifies with `swift test --filter BLE`, so it must add a test target to `helper/Package.swift`, which is not in its file list.
- **Bin paths differ by build system.** The local toolchain builds with swiftbuild, which puts products in `.build/out/Products/Debug`, not `.build/debug`. Scripts such as `scripts/build-app.sh` should get the path from `swift build --show-bin-path` instead of hard-coding it.
- **NOTICE describes ports that haven't happened yet.** It describes the touchbar-layers ports that the later core beads perform. Update it if the ported set changes.
- **The LICENSE copyright holder came from git.** It is the git `user.name` (Dan Grigsby). Change it if the project should name a different holder, such as "the Limits contributors".
- **Resolved: the gate environment.** Base `0e1a5fb` makes `.gc/scripts/pack-dir.sh` and the `python3` wrapper work without `HOME` or `PATH`, so the dispatcher's gate now reaches the validator. Earlier workflows (li-teb, li-smtn, li-w5q3) failed only on that.
- **Resolved since the first run:** `.gc/` (except `.gc/scripts/`) and `worktrees/` are now git-ignored by the base commit `e9a0ca5`, outside this bead's commit.
