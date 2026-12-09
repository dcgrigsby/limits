# Limits

A desk e-paper display for AI subscription usage. For each subscription (Claude and Codex in v1), Limits shows the percent left in every limit window, when each window resets, and how fresh the numbers are. A small macOS menu-bar helper collects the usage on your Mac and pushes the rendered screen to an [OpenDisplay](https://opendisplay.org) e-paper display over Bluetooth LE.

**Status:** early development. Nothing here is ready to install yet.

## Repository layout

- `helper/`: the Swift package for macOS 14 and later. It holds the `LimitsCore` and `LimitsBLE` libraries, the `LimitsApp` menu-bar app, and the `limits-statusline` and `limits-cli` tools.
- `plans/`: requirements, research and the implementation plan.

## Building

You need Xcode 16 or later (Swift 6).

```sh
cd helper
swift build
swift test
```

## Licence

MIT; see [LICENSE](LICENSE). Limits ports logic from [touchbar-layers](https://github.com/Genesius001/touchbar-layers) (MIT); see [NOTICE](NOTICE).
