# Dashboard snapshots

Golden PNGs for `DashboardRenderer` (`helper/Sources/LimitsCore/Render`), checked by `RenderSnapshotTests` in `helper/Tests/LimitsCoreTests/RenderDashboardTests.swift`. Each file is `dashboard-<state>-<W>x<H>.png`, an 8-bit grayscale PNG that holds only black (0) and white (255) pixels. The test decodes it, thresholds it at 128, and compares it pixel for pixel with a fresh render.

| State | What it shows |
| --- | --- |
| `fresh` | Claude (Max) and Codex (Plus), two windows each, all current. |
| `stale` | Claude's data is two hours old: `~` before each percentage, a checkerboard (grey) bar fill, and `~ as of 8:41 AM` in its heading. Codex is current. |
| `expired` | Claude's 5-hour window reset 20 minutes ago: `—` for the percentage and the reset, and an empty bar. |
| `na` | No provider has ever had data: `N/A` and "no data yet", never 100%. |
| `many` | Eight windows, including scoped ones (`Opus 7d`, `Spark 5h`). The last one does not fit, so the Codex heading says `+1 more`. |

Each state is drawn at 400×300 (the CrowPanel 4.2") and 800×480 (the 4.26" kit). The inputs are fixed in `DashboardFixtures`: Thursday 2026-12-10 10:41 AM in America/Chicago, formatted with the `en_US_POSIX` locale, so the images do not depend on the Mac's own settings.

The plan asks for a human to review these once and then freeze them. As of 2026-12-10 only the implementing agent has looked at them, so that review is still to do. When a drawing change is intended, bump `DashboardLayout.version` (it is part of the content hash) and re-record them:

```sh
cd helper && LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot
```

Then look at every changed image before committing it. When a snapshot differs, the test writes the actual image to `$TMPDIR/limits-render-snapshots/` and reports how many pixels differ.

The text uses Helvetica, drawn with antialiasing and font smoothing off. A macOS update that changes Helvetica's outlines or hinting would change these images. If that happens, re-record them and review the changes.
