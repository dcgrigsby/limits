# Setting up Limits

This is the app path: from a downloaded Limits.app to a working display, with no terminal. It takes about 10 minutes. (Until a signed release exists, build the app from source first; see the [README](../README.md#install).)

## Before you start

- A Mac with macOS 14 (Sonoma) or later and Bluetooth.
- At least one provider, signed in on this Mac:
  - **Codex** (ChatGPT plans): the Codex CLI, the ChatGPT desktop app or the Codex app. Sign in once (in the CLI that is `codex login`).
  - **Claude** (Pro or Max): Claude Code, signed in. Usage on claude.ai and in the Claude desktop app counts against the same limits, and shows up the next time Claude Code replies.
- A display running OpenDisplay, powered on and within Bluetooth range of the Mac (the same desk or room). See [devices.md](devices.md). You can also set up Limits without a display and use only the menu bar.

## 1. Install

1. Open `Limits.dmg` and drag **Limits** to **Applications**.
2. Open Limits from Applications. It has no Dock icon; it appears in the menu bar, and the setup window opens.

Keep Limits in Applications. The Claude status line points at a small program inside the app, so moving the app after setup stops Claude collection.

## 2. Welcome: check your providers

The first screen checks what is on this Mac:

| Message | What to do |
| --- | --- |
| Codex found and signed in. | Nothing. |
| Codex CLI not found. | Install Codex if you want its limits shown, then click **Check Again**. |
| Codex found but not signed in. | Sign in to Codex once, then click **Check Again**. |
| Claude Code found. | Nothing. |
| Claude Code not found. | Install and use Claude Code if you want Claude shown. |

Click **Continue**. You can turn either provider off later in Settings.

## 3. Claude Code status line

Claude Code reports your usage limits only to its status line, so Limits asks to set Claude Code's `statusLine` setting (in `~/.claude/settings.json`) to a small Limits command.

- If you already have a status line, it keeps showing: Limits saves it, runs it and passes its output through.
- Only the `statusLine` setting changes; the rest of the file stays as it was.
- **Uninstall Limits…** puts your original status line back.

Click **Install Status Line** to agree, or **Not Now** to skip (Claude then shows `N/A`). Claude's numbers appear after Claude Code's next reply.

A status line set in a project's own `.claude/settings.json` overrides the user-wide one, so Claude usage is not captured while you work in that project. Limits v1 changes only the user-wide setting.

## 4. Bluetooth

Click **Allow Bluetooth**, then **OK** in the macOS prompt. If you clicked **Don't Allow** earlier, click **Open System Settings**, turn Limits on under Privacy & Security > Bluetooth, and click **Check Again**.

No display yet? Click **Skip Display Setup**. You can pair one later with **Set Up Limits…** in the menu, or **Pair a Display…** in Settings.

## 5. Pair your display

1. Turn the display on and keep it near the Mac.
2. Limits lists the OpenDisplay displays it can hear, with their names and signal strength (strong, good or weak).
3. Click **Pair** next to yours. Limits reads the display's size and rotation and sends the first image. A full refresh takes about 20 seconds.

Pairing never asks for a Wi-Fi network, a password or a server address. If your display is not listed, check that it is on, close to the Mac, and not connected to another app (OpenDisplay accepts one Bluetooth connection at a time).

## 6. All set

The last screen shows the paired display and its size. Click **Done**.

Limits checks for new usage every 5 minutes, when the Mac wakes, and whenever Claude Code updates its status line. It sends a new image when the numbers change (at most every 5 minutes), after the Mac wakes, and at least every 30 minutes while the Mac is awake. Each dial shows the percent **left**, like a fuel gauge.

A dial shows **stale** (no needle, no number) whenever Limits cannot update it. If a provider's latest check fails (for example, Codex's app-server cannot be reached), its dials turn stale until a check works again. Just before the Mac sleeps, and when you quit Limits, it sends a screen with every dial stale, so a display left alone never shows old numbers as if they were current. Sleep and quitting wait up to 20 seconds for that image. When the Mac wakes, the real numbers come back with the next image. A quiet Claude Code is not stale: Claude's numbers are the latest Claude Code reported. If the display is out of range at sleep or quit time, it keeps the last image it got.

## The menu

The menu-bar icon opens a menu with each provider's status, the last push, and when Limits last checked. It also has:

- **Refresh Now** (⌘R): collect again now. Providers that contact a server are still asked at most every 5 minutes; when one has to wait, the menu shows "Next server check at …".
- **Settings…** (⌘,).
- **Set Up Limits…** or **Pair a Display…**: reopens the setup window.
- **Uninstall Limits…** and **Quit Limits**.

## Settings

- **Providers:** turn Claude and Codex on or off, and change their order with the arrows. The display and the menu use this order. (Hiding single windows, such as only Claude's 7-day window, is not available yet.)
- **Fresher Claude data (optional):** the background probe and the Claude usage endpoint. Both are off by default; see [privacy.md](privacy.md#opt-ins-and-what-they-cost) before turning one on.
- **Display:** the paired display, **Forget**, and **Pair a Display…**.
- **General:** **Open at Login**. If macOS needs your approval, a **Login Items…** button opens System Settings.

## Uninstalling

Choose **Uninstall Limits…** from the menu and confirm. Limits:

1. puts your Claude Code status line back as it was (or removes the setting if Limits added the only one); if something else has changed it since, Limits leaves it alone and says so;
2. stops opening at login;
3. deletes its settings and data (`~/Library/Application Support/Limits/`) and its logs (`~/Library/Logs/Limits/`);
4. moves Limits to the Trash and quits.

The display keeps showing its last image until you push something else to it or reflash it.

## Troubleshooting

| The menu or setup says | What to do |
| --- | --- |
| Codex CLI not found | Install Codex (CLI, ChatGPT app or Codex app). |
| Codex not signed in | Sign in to Codex once (`codex login` in the CLI, or sign in in the app). |
| Codex did not answer in time / Codex could not start | Open Codex once to check it works, then **Refresh Now**. |
| Claude status line not installed | Choose **Set Up Limits…** (or **Back** in the setup window) and install it. |
| No Claude data yet: use Claude Code once | The status line is installed, but Claude Code has not replied since. Use Claude Code once. |
| Rate-limited: retrying at 11:05 | A provider asked Limits to slow down. Limits waits as told. |
| Display not in range | Turn the display on or move it closer. Limits tries again at the next push. |
| … is claimed or encrypted, which Limits v1 cannot use | The display requires an owner's key. Reset it with OpenDisplay's tools, then pair again. |
| … reports a size Limits cannot draw for | The display's configuration is not a plain black-and-white panel; see [devices.md](devices.md#what-a-display-needs). |
