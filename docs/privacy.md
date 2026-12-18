# Privacy

Limits runs entirely on your Mac. The project runs no server, has no accounts and collects no analytics. This page lists everything Limits reads, everything it writes, and everything that leaves the Mac. How each data source works is in [data-sources.md](data-sources.md).

## What leaves the Mac

| Where it goes | What is sent | When |
| --- | --- | --- |
| Your display, over Bluetooth LE | One black-and-white picture of the dashboard. It shows a dial per window with its label (such as `5h`) and percent left, the provider logos, and "stale" on dials Limits cannot update. No names, plans, times or account details. | At most every 5 minutes when the numbers change, after wake, at least every 30 minutes while awake, and once with every dial stale before sleep and on quit |
| Anthropic (`api.anthropic.com`) | Only with the **Claude usage endpoint** opt-in: one request carrying Claude Code's sign-in token, asking for your usage | Each collection, at most every 5 minutes |
| Anthropic, through Claude Code | Only with the **background probe** opt-in: Claude Code sends a one-letter prompt to the smallest model (`haiku`) under your account | Every 10 minutes by default |
| OpenAI, through Codex | Limits asks the Codex app-server on your Mac for your rate limits. Codex answers with its own sign-in and may contact OpenAI to do so. Limits sends Codex nothing about you. | At most every 5 minutes |

Nothing else leaves the Mac. Without the two opt-ins, Limits itself makes no internet connection at all.

The display stores only the last picture. It never receives credentials, tokens, account IDs or raw usage data, and it cannot sign in to anything.

### Bluetooth is not encrypted

Limits v1 does not use OpenDisplay's optional encryption. Someone within Bluetooth range could, with the right tools, read the dashboard picture as it is sent or push a different picture to your display. The picture holds only what you can already see on the screen, so the project judged this acceptable for v1.

## What Limits reads

| Source | What Limits reads | Opt-in? |
| --- | --- | --- |
| `codex app-server` (Codex CLI, ChatGPT app or Codex app) | Rate-limit windows: percent used, window length, reset time, plan type. The rest of the reply, including the account ID, is discarded. | On by default; turn Codex off in Settings |
| Claude Code's status line, through `limits-statusline` | From the JSON Claude Code passes to its status line: only `rate_limits.five_hour` and `rate_limits.seven_day`, each with `used_percentage` and `resets_at`. The model's display name is read only to print a fallback line when there are no limits; it is not stored. | Installed only when you click **Install Status Line** |
| `~/.claude/settings.json` | The `statusLine` setting, to install, check and remove the Limits status line | As above |
| macOS Keychain, item `Claude Code-credentials` | Claude Code's OAuth access token and its expiry. The refresh token and everything else in the item are ignored. macOS asks your permission the first time. | **Claude usage endpoint** opt-in only, after a consent screen |
| Claude Code's terminal output | The probe watches it only to recognise prompts (theme picker, login, folder trust) | **Background probe** opt-in only |
| Bluetooth advertisements | Names, signal strength and OpenDisplay data of nearby displays, while you pair or push | Needs your Bluetooth permission |
| Your display's configuration | Its size, rotation and panel type, read over Bluetooth when you pair | After pairing |

Limits does not read your prompts, code, conversations, files or browsing.

## What Limits writes on your Mac

All in `~/Library/Application Support/Limits/`, each file written atomically with mode `0600` (readable only by you):

| File | Contents |
| --- | --- |
| `settings.json` | Which providers are on and their order, the opt-ins and probe interval, whether setup is done, and the paired display: its Bluetooth identifier (assigned by this Mac), name, size, rotation and raw configuration |
| `snapshots.json` | Per provider: the windows (label, length, percent used and left, reset time), plan name, when the data was fetched, the last error code and its time, and rate-limit backoff state |
| `claude-statusline.json` | The two Claude windows (percent used and reset time) and when Claude Code reported them |
| `claude-statusline-original.json` | Your earlier `statusLine` setting, exactly as it was, so it can keep running and be restored |
| `probe/` | An empty working folder for the probe (mode `0700`) |

`~/Library/Logs/Limits/` is reserved for logs and deleted on uninstall; v1 writes no log files there.

Outside those folders, Limits changes one thing, with your consent: the `statusLine` setting in `~/.claude/settings.json`. Only that setting's bytes change; the rest of the file keeps its formatting.

When the probe runs, Claude Code keeps its own record of that one-letter session, as it does for any session.

## Credentials

- Limits never stores, logs or refreshes a provider credential.
- Codex and the Claude status line need no credential from Limits: the tools already signed in on your Mac answer for themselves.
- With the Claude usage endpoint opt-in, Limits reads Claude Code's access token from the Keychain at the moment it collects, sends it in one HTTPS request to `api.anthropic.com` (using a connection with no disk cache, cookies or credential storage), and drops it. When the token expires, Limits shows "Claude Code sign-in expired: open Claude Code" and waits for Claude Code to refresh it. Error messages never contain the token or the response body.
- The probe runs `claude` with a clean environment (your home folder, user name, temp folder and language settings only), so it uses Claude Code's own sign-in and never an API key from the environment.

## Opt-ins and what they cost

Both live under **Settings > Fresher Claude data (optional)** and are off by default. Without them, Claude's numbers update whenever Claude Code replies, which costs nothing.

**Background probe.** Every 10 minutes (or 15, 30 or 60, as you choose) while the Mac is awake, Limits runs `claude --model haiku x` in its `probe/` folder, so that Claude Code refreshes its status line. At 10 minutes that is about 144 tiny requests a day, counted against your Claude quota. It needs the Limits status line installed. It accepts Claude Code's first-run theme picker and declines other offers, but it never answers a login or folder-trust prompt: it stops and says so in Settings instead. The first time, Claude Code usually asks whether to trust the probe folder; Settings then tells you to run `claude` once in `~/Library/Application Support/Limits/probe` and trust it.

**Claude usage endpoint.** Asks `GET https://api.anthropic.com/api/oauth/usage`, the endpoint behind Claude Code's `/usage`, which can also report model-specific windows. It costs no quota, but it reads Claude Code's token from the Keychain (see Credentials), and the endpoint is undocumented: it may change or stop working without notice. While it is on, Claude's numbers come from the endpoint instead of the status line; if it stops working, the last numbers stay (and turn stale), and turning it off goes back to the status line.

## Rate limits

Every call that reaches a provider's servers (Codex, the usage endpoint) is at least 5 minutes apart. After an HTTP 429, Limits waits twice as long each time, up to 60 minutes, and honours the server's `Retry-After`. Reading the status-line cache is local and free, so it happens whenever the cache changes.

## Removing everything

**Uninstall Limits…** in the menu restores your status line, turns off Open at Login, deletes both folders above and moves the app to the Trash. See [setup.md](setup.md#uninstalling). If you turned on the usage endpoint, you can also remove Limits from the Keychain item's access list in Keychain Access.
