# Dashboard snapshots

Golden PNGs for `DashboardRenderer` (`helper/Sources/LimitsCore/Render`), checked by `RenderSnapshotTests` in `helper/Tests/LimitsCoreTests/RenderDashboardTests.swift`. Each file is `dashboard-<state>-<W>x<H>.png`, an 8-bit grayscale PNG that holds only black (0) and white (255) pixels. The test decodes it, thresholds it at 128, and compares it pixel for pixel with a fresh render.

Each provider shows only its account-wide `5h` and `7d` windows, as its plan has them, so `two`, `fresh`, `three` and `four` cover every combination. Scoped windows (`Opus 7d`, `Spark 5h`) are never drawn.

| State | What it shows |
| --- | --- |
| `two` | Weekly-only plans on both sides (Claude Ultra, Codex Pro): Claude 7d, Codex 7d. Two dials. |
| `fresh` | The approved design: Claude 5h 58% left and 7d 82%, Codex 7d 35%. Three dials, a logo under each. |
| `three` | Claude 7d only (Ultra), Codex 5h and 7d (Plus): three dials. |
| `four` | Both providers with a 5-hour window too: four dials. |
| `one` | Only Codex enabled: one dial. |
| `stale` | Codex's latest collection failed: its dial has no needle and a black `stale` pill. Claude Code has been idle for three hours and is not stale. |
| `allStale` | The screen pushed before sleep and quit: every dial stale. |
| `expired` | Claude's 5-hour window reset 20 minutes ago: `—` and no needle. |
| `na` | No provider has ever had data: `N/A` above each logo, never 0% or 100%. |

Each state is drawn at 400×300 (the CrowPanel 4.2"), 800×480 (the 4.26" kit), and both in portrait (300×400, 480×800), where the providers stack in rows. The inputs are fixed in `DashboardFixtures` (Thursday 2026-12-10 10:41 AM), and nothing on the screen depends on the clock or the Mac's locale.

The plan asks for a human to review these once and then freeze them. Dan approved the dial design on 2026-12-17 from mockups (`plans/epaper-usage-display/design/`); these renders of it still need his look on glass. When a drawing change is intended, bump `DashboardLayout.version` (it is part of the content hash) and re-record them:

```sh
cd helper && LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot
```

Then look at every changed image before committing it. When a snapshot differs, the test writes the actual image to `$TMPDIR/limits-render-snapshots/` and reports how many pixels differ.

Numbers use DIN Alternate Bold and labels Avenir Next (both ship with macOS); shapes, logos and text are antialiased and then thresholded at 128. A macOS update that changes those fonts would change these images. If that happens, re-record them and review the changes.
