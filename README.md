# Claude Usage Widget

A Windows tray widget for tracking Claude Code Pro's 5h and weekly quota, plus
an estimated USD cost for the current month.

## Screenshots

<table>
<tr>
<td align="center"><b>Tray icon</b><br>(compact, updates live)</td>
<td align="center"><b>Detail panel</b><br>(click the icon to open)</td>
</tr>
<tr>
<td align="center"><img src="docs/tray-icon.png" width="100" alt="Tray icon with two usage bars"></td>
<td align="center"><img src="docs/detail-panel.png" width="220" alt="Detail panel showing 5h, weekly, estimated and real cost"></td>
</tr>
</table>

*Sample data shown above — not a real account's numbers.* Regenerate these
with `python tools_screenshot.py` (renders straight from the same drawing
code via PIL — no screen capture involved, so it never risks grabbing
whatever else is on your screen).

## How it works

- `statusline_writer.py` is registered as the `statusLine` command in
  `~/.claude/settings.json`. Every time Claude Code renders the status line
  during an active session, it passes `rate_limits.five_hour` and
  `rate_limits.seven_day` via stdin — this script just caches that in
  `~/.claude/usage-cache.json`. That's the official mechanism, no network call
  involved.
- `tray_widget.py` is the process that sits in the tray. It reads the local
  cache every ~20s (pure file read, no network). When the cache goes stale, it
  makes **one single network call** every `NETWORK_POLL_INTERVAL_SECONDS`
  (currently 2 minutes) — never more often than that, whether the previous
  call succeeded or not — to `https://api.anthropic.com/api/oauth/usage`,
  using the OAuth token Claude Code itself already keeps in
  `~/.claude/.credentials.json`. That same response carries both the
  5h/weekly numbers and the real usage credits (CR$), so one call covers both.
  (Why the cooldown exists: an earlier version had two independent checkers
  hammering this endpoint every ~20s with no cooldown at all, which got
  Anthropic to return 429/Too Many Requests. We tested 2 minutes afterward and
  it didn't reproduce the problem — but if Anthropic ever starts returning 429
  at that cadence too, the widget respects the `Retry-After` header it sends
  back and waits exactly that long before trying again.)
- Separately, it scans local session logs (`~/.claude/projects/**/*.jsonl`) to
  add up tokens consumed in the current calendar month and estimate a cost in
  USD at public API pricing (see `pricing.py`) — that's **CEC$** (Estimated
  Consumption Cost). This is incremental — it only reads the new bytes
  appended to each file on every pass, never reprocesses everything from
  scratch.
- **Automatic token refresh**: Claude Code's `accessToken` expires every few
  hours. If a usage call comes back with 401 (expired token), the widget uses
  the `refreshToken` already sitting in `~/.claude/.credentials.json` to get a
  new one (the same OAuth flow Claude Code itself uses) and rewrites the file
  with the new tokens before retrying. It always makes a backup
  (`.credentials.json.bak`) before overwriting. If the refresh itself also
  fails (e.g. the refresh token has fully expired, which takes much
  longer — weeks), only then does opening Claude Code fix it.

## Risks you should know about

- **The fallback endpoint (`/api/oauth/usage`) isn't officially documented by
  Anthropic.** It's the same mechanism community tools (e.g.
  `claude-code-statusline`) already use, but it could change or stop working
  without notice. If that happens, the widget shows "—" instead of a number —
  it doesn't crash.
- **CEC$ (Estimated Consumption Cost) is an estimate**, computed by applying
  the public per-token API price to the tokens found in your local logs.
  **It is not your real Pro subscription bill**, which is a flat monthly fee.
  It's only a reference to gauge whether you're consuming a lot or a little
  relative to what you'd pay on pay-as-you-go API pricing.
- **CR$ (Real Cost) is the actual figure** — it comes from your account's
  `spend` field, the same one shown under Settings → Usage. It stays at 0
  while usage credits are disabled; if you enable them and start spending
  beyond the Pro plan, it reflects the real amount charged.
- **Token refresh touches Claude Code's real login file**
  (`~/.claude/.credentials.json`). The refresh endpoint is also undocumented,
  and the refresh token is single-use (every renewal issues a new one) — that's
  why the widget always rewrites the file immediately after a successful
  refresh, so Claude Code's own next refresh attempt never gets handed a dead
  refresh token. If anything goes wrong mid-write, there's a
  `.credentials.json.bak` of the previous state.
- Prices in `pricing.py` were checked in July 2026 — including Sonnet 5's
  launch discount, which only applies until 2026-08-31. If Anthropic changes
  pricing, update that file (check anthropic.com/pricing).

## Running manually (dev mode)

```powershell
pip install -r requirements.txt
python tray_widget.py
```

## Making it start automatically

Running it manually only lasts until you close it or reboot — for it to come
back on its own after every login, add a shortcut to the Startup folder
(`Win+R` → `shell:startup` → Enter opens that folder). Two ways to do it:

**Option A — straight to the script (quicker, good while you're still tweaking
the code):** requires Python to stay installed, but any future edit to
`tray_widget.py` takes effect the next time it starts, no rebuild needed.

```powershell
$WshShell = New-Object -ComObject WScript.Shell
$startupDir = [Environment]::GetFolderPath('Startup')
$Shortcut = $WshShell.CreateShortcut((Join-Path $startupDir "ClaudeUsageWidget.lnk"))
$Shortcut.TargetPath = (Get-Command pythonw).Source
$Shortcut.Arguments = '"' + (Join-Path $PWD "tray_widget.py") + '"'
$Shortcut.WorkingDirectory = "$PWD"
$Shortcut.Save()
```

**Option B — compiled `.exe` (no Python needed on the machine, but has to be
rebuilt after code changes):**

```powershell
.\build.ps1
```

This produces `dist\claude-usage-widget.exe`. Create a shortcut to that file
in the Startup folder the same way (or just drag it there in Explorer).

Either way, only one instance runs at a time **per account** (see below) — if
an instance for that same account is already running and something (you, or
Windows Startup) tries to open it again, it just warns and exits instead of
stacking up duplicate tray icons.

## Restarting it

If the tray icon disappears (this can happen after the PC sleeps/wakes for a
long stretch, or if `explorer.exe` restarts — the process itself is usually
still alive, just orphaned from the notification area) or you just want to
force a clean reload, run `restart_widgets.bat`. It stops only the widget's
own processes (matched by command line, so it won't touch anything else
Python-related you have running) and starts every `run_*.bat` in the folder
back up.

## Tracking more than one account

If you use more than one Claude account on the same PC (e.g. personal +
work), one widget instance per account works out of the box — the same code,
just pointed at a different account each time via environment variables. No
code changes, no separate copies of the project.

**How account isolation works**: Claude Code CLI itself supports the
`CLAUDE_CONFIG_DIR` environment variable to keep an account's credentials,
settings, and session logs in a completely separate folder (this is how you'd
already be switching between accounts without constantly logging in and out).
This widget reads that same variable — every file it touches (`CACHE_PATH`,
`CREDENTIALS_PATH`, `PROJECTS_DIR`, the lock file, the debug log) is derived
from it, so pointing two instances at two different `CLAUDE_CONFIG_DIR`
folders gives each one its own fully independent state, automatically.

Three environment variables control an instance:

| Variable | Purpose | Default |
|---|---|---|
| `CLAUDE_CONFIG_DIR` | Which account's config/credentials/logs to read | `~/.claude` |
| `CLAUDE_USAGE_WIDGET_LABEL` | Text shown in the tooltip, panel header, and notification titles | *(none)* |
| `CLAUDE_USAGE_WIDGET_COLOR` | Hex color for the bar borders, so two tray icons don't look identical | `#DA7756` (Claude orange) |

Two ready-made launchers do this for a personal + work setup:

- **`run_personal.bat`** — default account (`~/.claude`), labeled "Personal".
- **`run_work.bat`** — set `CLAUDE_CONFIG_DIR` to a second account's folder
  (edit the path inside the file to match yours), labeled "Work", with a
  different border color.

Run both (or double-click both) and you get two independent tray icons, each
showing that account's real 5h/weekly/CEC$/CR$. To have both start
automatically, put a shortcut to *each* `.bat` file in the Startup folder
(same `shell:startup` folder from the section above) instead of a single
shortcut straight to `tray_widget.py`.

If your other account is only ever used via `claude` with `CLAUDE_CONFIG_DIR`
set (no separate app/browser session), that's all you need — this widget
already covers the "5h/weekly quota is combined across every client for that
account" case the same way it does for the default one.

## Usage

- **Tray icon**: two compact vertical bars (5h and weekly), color shifts from
  green to red as consumption rises. Hover for a tooltip:
  `5h | S | CEC$ | CR$`.
- **Click the icon** (or right-click → Details): opens a panel with the two
  full-size bars, "5h"/"S" labels, and the CEC$/CR$ lines each with a small
  caption underneath. Click anywhere on the panel (or outside it) to close it.
- **Notifications**: a Windows toast whenever either window crosses 50%, 75%,
  90%, or 100%. Each threshold fires at most once until that window actually
  resets (detected by usage dropping back down, not by trusting the
  undocumented endpoint's reset timestamp — see `check_thresholds` in
  `tray_widget.py` for why).

## Language

The widget detects the Windows UI language (`GetUserDefaultUILanguage`) once,
on startup — currently only `pt` and `en` are supported (see `i18n.py`); any
other Windows language falls back to English. If you change the Windows
language, just reopen the widget to pick up the new one. To add a language,
add an entry to the `STRINGS` dictionary in `i18n.py` with the same keys that
already exist.

## Security (no personal key ever ships with the code)

Nothing here has an API key, token, or password written into the source:

- The `OAUTH_CLIENT_ID` in `tray_widget.py` is public — it's the same client
  id Claude Code CLI itself uses, it's not a secret and doesn't identify you.
- The real token (`accessToken`/`refreshToken`) only ever exists in
  `~/.claude/.credentials.json`, **outside the project folder**, read at
  runtime. If you hand this folder to someone (zip, USB drive, GitHub —
  whatever), it doesn't carry that file along, and the other person wouldn't
  get access to your account just from the code.
- Every state/cache/log file the widget creates (`usage-cache.json`,
  `usage-widget-state.json`, etc.) also lives in `~/.claude/`, never inside
  the project folder — so copying/sharing the `claude-usage-widget/` folder
  never drags any of your usage data along with it.
- A `.gitignore` is already set up as an extra safety net in case a
  credentials-like file ever ends up in this folder by mistake.

## Sharing it with other people

Since each person has their own `~/.claude/.credentials.json` and their own
logs, the code already works for anyone with Claude Code Pro on Windows with
no changes needed — whoever runs it sees their own account's numbers, not
yours. Two ways to hand it off:

- **Just the folder/zip** (simplest): the other person runs `pip install -r
  requirements.txt` then `python tray_widget.py`, or you hand them the `.exe`
  built by `build.ps1` (then they don't even need Python installed).
- **Git repository** (good for going public or keeping several people
  updated easily): `git init` this folder — the `.gitignore` already guards
  against a credentials file being committed by accident.

## State files (all under `~/.claude/` — or whichever `CLAUDE_CONFIG_DIR` is active — none of them need to be versioned)

- `usage-cache.json` — last known quota data (statusline or fallback).
- `usage-credits-cache.json` — last known real usage-credits data (CR$).
- `usage-widget-state.json` — incremental read offsets for the logs, plus
  accumulated cost for the month, per file.
- `usage-widget.lock` — single-instance lock.
- `usage-widget-debug.log` — only gets lines when something fails silently
  (e.g. the fallback API being unavailable). Empty means everything's fine.
