---
schema: gc.build.implementation-summary.v1
title: "li-z75: Dashboard renderer and 1-bit packing"
workflow:
  id: li-8wba
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-z75
step_bead: li-ss6r
worktree: /Users/dan/limits/worktrees/li-z75
base_revision: 722e7bef951f311ccec71b539460a10bc7778f65
implementation_commit: f14b72b866265802e6a8a684a91c2e33578bdd5b
created_at: "2026-12-10T17:45:00Z"
trace:
  upstream:
    - path: beads/li-z75
      hash: "bead:li-z75"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, REQ-009, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:722e7bef951f311ccec71b539460a10bc7778f65"
    - path: helper/Sources/LimitsCore/Model/DisplayState.swift
      hash: "sha256:d4ab13f8e75b1581cf73eac17c24c3c598b65268f07e277b73fb1c57c3e8ec66"
    - path: helper/Sources/LimitsCore/Render/DashboardContent.swift
      hash: "sha256:a90ae585aabc45689d91f20ad00684c71f48ed77e6baa2bc1be58b87086759a7"
    - path: helper/Sources/LimitsCore/Render/DashboardLayout.swift
      hash: "sha256:72e07be7ef46440611782883c79b8c15f1f0e0cc5b58b83a91ab4f44518cd331"
    - path: helper/Sources/LimitsCore/Render/DashboardRenderer.swift
      hash: "sha256:7b62093d285c81d2e1a824a2b98bb7f28ae779c156739bc1300d0169f8261225"
    - path: helper/Sources/LimitsCore/Render/MonoBitmap.swift
      hash: "sha256:119067ffd85dbda28569398f2dbfb99f9f2d7bc19b15aac26a80fb8347605e36"
    - path: helper/Tests/LimitsCoreTests/RenderDashboardTests.swift
      hash: "sha256:53e6e124f5fa67f9f9d0a637f3b1f177f577b559eb254c01386b538eb19a9e99"
    - path: helper/Tests/LimitsCoreTests/RenderMonoBitmapTests.swift
      hash: "sha256:438a5b45579c81257c5532a0a3ef6c54a1aa3d8656feb63ae6cbbea1a36ecc09"
    - path: helper/Fixtures/render/dashboard-expired-400x300.png
      hash: "sha256:07455b04af4638ac72db4d3033f72aa7af7ac2cdf3e08aba20ae993fe34e7c0f"
    - path: helper/Fixtures/render/dashboard-expired-800x480.png
      hash: "sha256:58bb5ae11b95e169999e5827a3dd424f6f475c79dc75e3efcd653335e10652c1"
    - path: helper/Fixtures/render/dashboard-fresh-400x300.png
      hash: "sha256:a9a126b55b47b68ff868e1db9c944f7154df99728a0c1c53f3e6388eb6e9679c"
    - path: helper/Fixtures/render/dashboard-fresh-800x480.png
      hash: "sha256:98cadb6254b4528651604d47971f87b54b9be4f6be54ad3fe7d88638956950b5"
    - path: helper/Fixtures/render/dashboard-many-400x300.png
      hash: "sha256:74b90cb4632b6ae8c027b1affd1f6a21d0e61142a1340eadb9d6e54b22b01f38"
    - path: helper/Fixtures/render/dashboard-many-800x480.png
      hash: "sha256:fb63144bc1770bef7273a4b2fbd91c145bc8d0ed0135bc06130d4791c29a3b73"
    - path: helper/Fixtures/render/dashboard-na-400x300.png
      hash: "sha256:7c54b0c0cf9274948fa343615240a14b2069bfe49813bc6fa356cbcafec77603"
    - path: helper/Fixtures/render/dashboard-na-800x480.png
      hash: "sha256:c8c388345c3a1720ecef0f4bce4254550ec0bdc6b76219cb63e652c5f13c2c97"
    - path: helper/Fixtures/render/dashboard-stale-400x300.png
      hash: "sha256:622061037419a51f9ae48654eb13ddf49cb0cc0a6bdbdb95c795f2be5e17bf03"
    - path: helper/Fixtures/render/dashboard-stale-800x480.png
      hash: "sha256:0960eedbb98e3a2ae108892f3edc99399dc31292a5bc50da093d86714339396b"
    - path: helper/Fixtures/render/README.md
      hash: "sha256:7fa609730595c21694bec811ff8b2f97ac59a63ecbc0fafcba0f3a96e44f8a50"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: REQ-008, status: covered}
    - {id: REQ-009, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-z75: Dashboard renderer and 1-bit packing

## Summary

Adds `LimitsCore/Render` and a `DisplayState` model, as described in the plan's "Data flow", step 2.

- `DashboardContent` turns a `DisplayState` into what the screen says. Each window gets its percent left, a bar fill and its reset as a clock time. The markers are `~` (stale), `—` (expired) and `N/A` (never had data).
- `DashboardLayout` places the content in whole pixels.
- `DashboardRenderer` draws it with CoreGraphics into 8-bit gray, with antialiasing off, then thresholds it to a `MonoBitmap`.
- `MonoBitmap` packs MONO frames and rotates them by 0, 90, 180 or 270 degrees clockwise.

Implementation commit `f14b72b` is in worktree `/Users/dan/limits/worktrees/li-z75`, on top of `722e7be`.

## Intended Behavior

- **Sizes (REQ-001):** the design baseline is 400×300. Lengths scale by `min(short/300, long/400)` in whole pixels and fonts are whole points, so 800×480 draws at 1.6×. Portrait canvases (300×400 and 480×800, for rotations 90 and 270) use the same scale as their landscape twins. `PanelRotation.logicalSize` gives the size to draw at for a panel's native size and rotation.
- **Header (REQ-002):** "Limits" on the left, "Updated h:mm AM" on the right, with a rule underneath.
- **Provider blocks (REQ-003):** each block has a heading with the name and the plan (capitalized). Each window row shows:
  - the label;
  - percent left in large bold type;
  - a bar (outline plus fill, in proportion to percent left);
  - the reset as a clock time: "3:20 PM" when it is at most 24 hours away, "Mon 9:00 AM" beyond that.

  Rows shrink to fit. When even the minimum row height does not fit, the last rows of the longest block are hidden and its heading says `+N more`.
- **Markers (REQ-004), the same rules as `ProviderSummary`:**
  - **Stale:** `~` before each percentage, a checkerboard (grey-looking) bar fill, and `~ as of 8:41 AM` in the heading (with the weekday if the data is more than a day old).
  - **Expired:** a window whose reset has passed shows `—` for the percentage and for the reset, and an outline-only bar.
  - **No data yet:** a provider that has never had windows shows `N/A` and "no data yet", never 100%.
- **Drawing (REQ-005):** the text is Helvetica and Helvetica-Bold at whole-point sizes, drawn with CoreText. Antialiasing, font smoothing and subpixel positioning are all off. The gray buffer is thresholded at 128.
- **Packing (REQ-006):** 1 bit per pixel, most significant bit first, 0 for black and 1 for white. Each row is padded to a whole byte with 0 bits. PBM (P4) read and write helps the tests and the CLI.
- **Rotation (REQ-007):** `PanelRotation` uses the `0x20` packet's quarter-turn index. `frame(rotation:)` rotates the logical image clockwise and packs it at the native size, following OpenDisplay rule 11.2 (9) as `helper/Fixtures/opendisplay/README.md` describes it.
- **Stable hash (REQ-008):**
  - `RenderedDashboard.contentHash` is a SHA-256 of the content and the canvas size. It includes `DashboardLayout.version` but leaves out the "Updated" clock, because PushPolicy has its own "more than 30 minutes behind" trigger for the clock, and counting the clock as a content change would push every 5 minutes.
  - `MonoBitmap.contentHash` is a SHA-256 of the size and the packed pixels, for frame identity.
- **Snapshots (REQ-009):** golden PNGs in `helper/Fixtures/render/` for the fresh, stale, expired, N/A and many-windows states at 400×300 and 800×480. Re-record them with `LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot`. A mismatch writes the actual image to `$TMPDIR/limits-render-snapshots/`.
- **Locale (AC-003):** `ClockFormat(locale:timeZone:)` defaults to the user's current locale and time zone. It uses the `jmm` and `EEEjmm` templates, so the hour cycle and weekday names follow the locale. ICU's narrow no-break space before AM/PM becomes an ordinary space, which Helvetica can draw.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| REQ-008 | covered |
| REQ-009 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

## Changed Files

- `helper/Sources/LimitsCore/Model/DisplayState.swift`: new. The providers in display order with their snapshots, `now`, and `staleAfter`.
- `helper/Sources/LimitsCore/Render/DashboardContent.swift`: new. `ClockFormat`, `DashboardContent` (text, markers, content hash).
- `helper/Sources/LimitsCore/Render/DashboardLayout.swift`: new. Geometry, scaling, fonts, row trimming, CoreText measuring and truncation.
- `helper/Sources/LimitsCore/Render/DashboardRenderer.swift`: new. CoreGraphics drawing, thresholding, `RenderedDashboard`, PNG encode and decode.
- `helper/Sources/LimitsCore/Render/MonoBitmap.swift`: new. `PanelRotation`, `MonoBitmap` (threshold, pack, unpack, rotate, hash, PBM).
- `helper/Tests/LimitsCoreTests/RenderMonoBitmapTests.swift`: new. Bit order, padding, rotations, threshold, hash, PBM, and the py-opendisplay golden frames.
- `helper/Tests/LimitsCoreTests/RenderDashboardTests.swift`: new. Clock formats, content markers, the content hash, layout bounds at four sizes, bar fill, overflow, frames, the PNG round trip, and snapshots.
- `helper/Fixtures/render/*.png` (10 files) and `helper/Fixtures/render/README.md`: new golden snapshots and how to re-record them.

## Verification

- First verification command: `cd helper && swift test --filter Render`. It failed as expected: the snapshot PNGs were not recorded yet, and the clock expectations differed only by ICU's U+202F before AM/PM. After the space normalization, every non-snapshot test passed. I recorded the snapshots with `LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot` and looked at the 400×300 fresh, many and expired images and the 800×480 stale, many and N/A images.
- `MonoBitmap` frames match `helper/Fixtures/opendisplay/frames/testcard-{400x300,800x480}-r{0,90,180,270}.bin` byte for byte (8 cases).
- Full suite: `cd helper && swift build && swift test`: build complete, and `✔ Test run with 69 tests in 18 suites passed`.
- Final proof command: `cd helper && swift test --filter Render`: `✔ Test run with 25 tests in 5 suites passed` (PASS).

## Remaining Risks

- **Human review still due:** the plan asks for a human to review the snapshots once before they are frozen. Only the implementing agent has looked at them so far, and `helper/Fixtures/render/README.md` says so.
- **Font changes:** the snapshots depend on Helvetica's outlines and hinting. A macOS update could change pixels and need a re-record. CI on a different macOS version could also differ.
- **Small text:** with antialiasing off, 11–13 pt text at 400×300 is legible, but some glyph spacing is uneven (for example "1:20"). Checking it on the real panel at arm's length is part of the hardware checklist.
- **Overflow:** at 400×300 the many-windows state hides one window (`+1 more`). Hiding and reordering windows in Settings (user story 7) is left to the settings work.
- **DisplayState ownership:** `DisplayState` lives in `Model/` because the plan lists it there. Later beads (push policy, CLI) should use it, not define their own.
- **Expired rows:** these show `—` for the reset, not the past reset time. That matches `ProviderSummary`, but it is a design choice the reviewer may want to revisit.
