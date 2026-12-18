# Data sources

Where Limits gets each number, how often, and what it keeps. The display can't sign in to anything, so a helper on the Mac collects the usage from tools that are already signed in there. What leaves the Mac is summarised in [privacy.md](privacy.md).

The collection logic is ported from [touchbar-layers](https://github.com/Genesius001/touchbar-layers) (MIT, read at commit 39b9b2f): its normalization (`lib/quota-core.mjs`), Codex app-server client (`ai-quota.mjs`), status-line hook (`scripts/claude-statusline.mjs`) and probe (`scripts/claude-probe.py`). See [NOTICE](../NOTICE).

| Provider | Source | Default | Cost | Code |
| --- | --- | --- | --- | --- |
| Codex (ChatGPT plans) | `codex app-server` | On | Free | `CodexAppServerProvider` |
| Claude (Pro/Max) | Claude Code's status line | On, once you install the status line | Free | `limits-statusline`, `ClaudeStatusLineProvider` |
| Claude | Background probe | Off | About 144 tiny requests a day at 10 minutes | `ClaudeProbeProvider` |
| Claude | `GET /api/oauth/usage` | Off | Free; reads a Keychain token; undocumented | `ClaudeOAuthUsageProvider` |

The code lives in `helper/Sources/LimitsCore/Providers/`.

## When Limits collects

The collector runs every 5 minutes, when the Mac wakes, when the status-line cache changes, and on **Refresh Now**. It asks the enabled providers at the same time and merges the results into `snapshots.json`:

- A success replaces that provider's windows.
- A failure keeps the last windows and records the error and its time, so the menu keeps the last numbers and the display marks that provider's dials stale rather than showing nothing.

Calls that reach a provider's servers (Codex and the usage endpoint) are at least 5 minutes apart, with 15 seconds of slack. After an HTTP 429 the wait doubles each time, up to 60 minutes, and a `Retry-After` from the server is honoured. Reading the local status-line cache is free and is not limited.

## Codex: `codex app-server`

Codex has a local JSON-RPC server that answers with the signed-in account's rate limits.

1. **Find `codex`:** on `PATH`, then `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`, `/Applications/Codex.app/Contents/Resources/codex`, `/opt/homebrew/bin/codex` and `/usr/local/bin/codex`. (`limits-cli collect --codex PATH` uses a given one instead.)
2. **Ask:** start `codex app-server` with standard input and output as pipes, and exchange newline-delimited JSON-RPC: `initialize` (with `clientInfo.name` `limits`), the `initialized` notification, then `account/rateLimits/read` with id 2. Give up after 20 seconds.
3. **Read:** the result has either `rateLimitsByLimitId` (one bucket per limit) or a single `rateLimits` bucket. Each bucket has `primary` and `secondary` windows with `usedPercent`, `windowDurationMins` and `resetsAt` (Unix seconds), plus `planType`. Windows are told apart by their length, never by their slot. Limits keeps the windows and the plan type; it never reads the account ID or anything else.

Codex answers with its own sign-in and may contact OpenAI to do so, which is why these calls obey the 5-minute minimum.

Errors in the menu: "Codex CLI not found", "Codex not signed in" (the read failed or returned no windows), "Codex did not answer in time", "Codex could not start".

## Claude: the status line (default)

Claude Code passes a JSON document on standard input to the command in its `statusLine` setting every time it draws the status line, which happens as it replies. That JSON includes `rate_limits.five_hour` and `rate_limits.seven_day`, each with `used_percentage` and `resets_at` (Unix seconds). This is the only place Claude Code reports usage locally.

**Install.** With your consent during setup, Limits edits `~/.claude/settings.json`:

1. It saves the existing `statusLine` value, byte for byte, to `claude-statusline-original.json`.
2. It points `statusLine` at `Limits.app/Contents/Helpers/limits-statusline` (`{"type": "command", "command": "…"}`).
3. Only the bytes of the `statusLine` member change, so the rest of the file keeps its formatting and key order. Installing then uninstalling with no edits in between gives back the same bytes.

**Each run of `limits-statusline`:**

1. Reads Claude Code's JSON from standard input.
2. Writes only `five_hour` and `seven_day`, each with only `used_percentage` and `resets_at`, plus `capturedAt`, to `claude-statusline.json` (mode 0600, written to a temporary file and renamed). An input with no rate limits leaves the last good cache in place.
3. If you had a status line before, runs it with `/bin/sh -c`, gives it the same input, and passes its output and exit code back to Claude Code. If it fails to start or takes more than 2 seconds, or there was none, prints a short line such as `Claude · 5h 83% · 7d 80%` (percent left).

A failure to write the cache never breaks your status line.

**Reading.** `ClaudeStatusLineProvider` reads the cache whenever the file changes. The data's time is `capturedAt`, so the menu says "Last Claude Code reply at …".

**Limits of this source.** It updates only while you use Claude Code. Usage on claude.ai and in the Claude desktop app counts against the same limits, and appears at Claude Code's next reply. A `statusLine` set in a project's `.claude/settings.json` overrides the user-wide one, so usage in that project is not captured; v1 edits only the user-wide file.

**Uninstall** puts the saved value back, or removes the key if Limits added the only one. It acts only while `statusLine` still points at Limits; if something else changed it, Limits leaves it alone and says so.

## Claude: background probe (opt-in)

To keep the status line fresh when you aren't using Claude Code, the probe makes Claude Code draw it:

- Every 10 minutes (or 15, 30 or 60) while the Mac is awake, it starts `claude --model haiku x` in a pseudo-terminal in `~/Library/Application Support/Limits/probe`, with a clean environment (`HOME`, `USER`, `LOGNAME`, `TMPDIR` and the language variables only), so no API key or other setting leaks in.
- It looks for `claude` on `PATH`, then in `~/.local/bin`, `~/.claude/local`, `/opt/homebrew/bin` and `/usr/local/bin`.
- It accepts the first-run theme picker with Return and declines other offers with Escape (at most 8 keys a run). It never answers a login or folder-trust prompt; it stops and reports it.
- It stops when the status-line cache changes, or after 120 seconds.
- It does nothing unless the Limits status line is installed, since a reply would not reach the cache.

At 10 minutes that is about 144 small requests a day to the smallest Claude model, counted against your quota. Settings shows the cost for the chosen interval.

## Claude: usage endpoint (opt-in)

`GET https://api.anthropic.com/api/oauth/usage`, the endpoint behind Claude Code's `/usage`. It is **undocumented** and may change or stop working without notice. touchbar-layers chose not to use it; its parser already handled the response, and Limits ports that parser.

- **Token:** read at call time from the login Keychain's generic-password item `Claude Code-credentials`: the JSON field `claudeAiOauth.accessToken`, and `claudeAiOauth.expiresAt` when present. The refresh token is ignored. macOS asks your permission the first time.
- **Request:** `Authorization: Bearer <token>` and `anthropic-beta: oauth-2025-04-20`, over an ephemeral connection with no disk cache, cookies or credential storage, with a 20-second timeout.
- **Response:** keyed windows such as `five_hour`, `seven_day` and `seven_day_opus`, each with `utilization` and `resets_at`, or a `limits` array. A `five_hour_` or `seven_day_` prefix gives the window's length and the rest of the key its scope, so model-specific windows show with a scope label.
- **Never stored:** the token is dropped after the request and never written, logged or refreshed. An expired token reports "Claude Code sign-in expired: open Claude Code" until Claude Code refreshes it.

While this opt-in is on, it replaces the status line as Claude's source.

## Not used in v1

- **CodexBar** (`codexbar usage --provider <p> --format json`), which covers many more providers. Limits ports its normalizer and tests, but has no CodexBar provider yet.
- Other providers (Gemini, Cursor, GitHub Copilot and others) each need their own source.

## Adding a provider

A provider is a type that conforms to `UsageProvider` in `helper/Sources/LimitsCore/Collect/UsageProvider.swift`:

```swift
public protocol UsageProvider: Sendable {
    var id: String { get }            // the settings and snapshots.json key, such as "codex"
    var obeysBackoff: Bool { get }    // true when calls reach the provider's servers
    func fetch() async -> ProviderFetchResult
}
```

`fetch()` returns either a `ProviderSnapshot` (windows built with `Windows.make`, which clamps, labels and computes percent left, plus an optional plan name) or a failure code. Register it in `UsageProviders.enabled` and give it a display name and default setting. The push policy and Bluetooth code don't change. The display draws a provider's logo under each of its dials; a provider without one in `ProviderLogo` (see `helper/scripts/gen-provider-logos.sh`) gets its name there instead.

## How numbers are shown

These rules come from touchbar-layers' `quota-core.mjs`:

- **Percent left:** `100 − clamp(used, 0, 100)`, rounded to 0.1. Never percent used.
- **Labels:** by length, not position: 300 minutes is `5h`, 10080 is `7d`, otherwise `Nd`, `Nh` or `Nm`. Model or limit scopes add a prefix. Unscoped windows sort first, then by length.
- **Stale in the menu and status line** (`~`): no data, or data older than 30 minutes. A failed poll alone doesn't make fresh data stale.
- **Expired** (`—`): the window's reset time has passed.
- **`N/A`:** the provider has never reported. Limits never shows 100% for missing data.

The display marks staleness differently, because nothing on it shows a time. A dial there is **stale** (a black pill, no needle, no number) only when Limits cannot update it: the provider's latest collection failed (the snapshot keeps an error until the next success), or Limits is about to stop updating the display, before the Mac sleeps and when Limits quits. Age alone never makes a dial stale, so a Claude Code that has been quiet for hours still shows its latest numbers.

## Delivery to the display: OpenDisplay over Bluetooth LE

The renderer draws the dashboard at the paired display's size, in black and white, and the helper pushes it with the OpenDisplay protocol:

- **Discovery:** displays whose advertised name starts with "OD" or whose manufacturer data uses company ID `0x2446`. GATT service and characteristic `0x2446`.
- **Config read** (`0x0040`): read when you pair and cached. Limits uses the `0x20` display packet: width, height, rotation, colour scheme, transmission modes and frame layout. It refuses non-monochrome schemes, non-linear frame layouts and unknown reserved bytes rather than guess.
- **Frame:** 1 bit per pixel, most significant bit first, 1 for white, rows padded to whole bytes, rotated to the panel's native orientation.
- **Upload:** `0x0070` start, `0x0071` data in chunks of at most 230 bytes (fewer on a smaller MTU), `0x0072` end with a full refresh, then wait for `0x0073` (done) or `0x0074` (busy timeout). zlib compression (window of 512 bytes) is used only when the display says it supports it. On "panel busy", Limits retries once after 5 seconds.
- **Security:** claimed or encrypted displays are reported in plain language and not retried; v1 does not implement OpenDisplay's AES sessions.

The protocol details Limits relies on, with their sources in the firmware headers, are in [opendisplay-protocol.md](opendisplay-protocol.md). The Swift code is tested byte for byte against reference vectors generated with [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay) (see `spike/`).
