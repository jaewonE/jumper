# Jumper: reference

The details behind the [README](README.md), for people and coding agents who write actions, write routines, or work on the code. To contribute, see [CONTRIBUTING.md](CONTRIBUTING.md).

- [Keys and search](#keys-and-search)
- [Actions](#actions): file format, how a script runs, `make` and the AI tools
- [Routines](#routines): folder layout, schedules, missed runs, alerts and `.jumper/` state
- [Build from source](#build-from-source)

## Keys and search

| Key | First screen | Search | Action pinned | Running / making | Output / routine result |
|---|---|---|---|---|---|
| <kbd>Enter</kbd> | open alert, run/pin action, or open app | open app, run/pin action, view routine result, or search web | run the action (or `make`) | – | copy the selected line; for actions with no line selected, run again |
| <kbd>⌘</kbd> <kbd>Enter</kbd> | – | web search | – | – | rerun a pinned routine immediately |
| <kbd>Tab</kbd> | pin the default action (from anywhere on the first screen) | complete and pin an action, or view a routine's result | – | – | – |
| <kbd>↑</kbd> <kbd>↓</kbd> | move between input, alert, action strip and app grid | move in results | – | – | move between output lines |
| <kbd>←</kbd> <kbd>→</kbd> | move caret on input; move along action strip or grid row below input | move caret | move caret | – | – |
| <kbd>⌫</kbd> | dismiss focused failure alert | delete | unpin (restoring name) when input is empty | – | clear action output; unpin routine (restoring name) |
| <kbd>Esc</kbd> | return selection to input; close when on input | clear, then close | unpin | cancel | clear action output; unpin routine to first screen |

- Every hint pill in the footer is clickable and runs the same key/command path as pressing that shortcut, keeping keyboard focus in the query field.
- Results: exact name, then prefix / initials (`vsc`) / contained, then scattered letters (`cat` → ChatGPT), then "Search the web". Within a group, the items you used on the most days in the last 90 days come first (macOS's own launch records plus Jumper's).
- <kbd>Tab</kbd> looks for a whole name or alias, then a name that starts with the query, then an alias that does, then either containing it: with the alias `tube` on `youtube`, `tu` <kbd>Tab</kbd> pins `youtube` unless a name starts with `tu`.
- <kbd>Enter</kbd> searches the web only when no app, action or routine matches at all; <kbd>⌘</kbd> <kbd>Enter</kbd> searches the web straight away.
- Output: click a line to copy it; <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> copies all. Long lines wrap so the whole line stays visible.
- Hangul is matched jamo by jamo, so `계산기` stays in the results at every keystroke (`ㄱ`, `계`, `곗`, `계사`, …). Apps are found by their English and Korean names whatever the language setting. Arrow keys are never intercepted while an input method is composing text.

### First screen

Before anything is typed, the launcher shows up to three sections from top to bottom:

1. **Routine alert banner** (when present): a soft-red failure banner (with separate dismiss `×` and body buttons) or a soft-blue success banner (no `×`). See [Results and alerts](#results-and-alerts).
2. **Action strip**: enabled actions only (`make` and routines excluded), sorted once when the launcher opens by 90-day run count (descending), then last used time (descending), then name (ascending). Scrolls horizontally with a trackpad or a standard mouse wheel. Actions whose script file is missing show an orange warning icon. Clicking or pressing <kbd>Enter</kbd> uses the same activation path as search results (`none`/`optional` runs immediately; `required` pins).
3. **App grid**: installed apps sorted by display name, six to a row. Click one or press <kbd>Enter</kbd> to open it. The grid shrinks vertically so the alert and action strip fit without overflowing the screen, while the launcher's top edge stays fixed. Turn the grid off with Settings → General → **Show all apps before typing** (the alert banner and action strip still appear when the grid is off).

Keyboard selection on the first screen moves with the arrow keys while text focus stays in the query field (the insertion caret hides whenever selection is below the input):

- <kbd>↓</kbd> and <kbd>↑</kbd> step only through sections that are present.
- In the app grid, <kbd>↓</kbd> moves 6 tiles down (clamping to the last tile when the last row is shorter, and staying put on the last row). <kbd>←</kbd> and <kbd>→</kbd> stop at the ends of the action strip and each grid row without wrapping.
- <kbd>↑</kbd> from the grid's first row returns to the last selected action chip; <kbd>↓</kbd> from any action chip lands on the first app tile.
- Typing, pasting, pinning/unpinning, reopening the launcher, or a list shrinking past the selected index returns selection to the input field. <kbd>Esc</kbd> returns to the input first, then closes on a second <kbd>Esc</kbd>.

### Position

Drag the launcher by the query bar (while it has no text, or beside the text) or by an empty part of the footer.

Settings → General → **Open launcher at**:

- **Top center** (default): on the screen with the mouse, centred, with the height the first screen leaves free split 1:2 above and below it. It returns there each time it opens, even after being dragged.
- **Last position**: where it was when it last closed, also after a restart. If that place is no longer on a screen, it opens at the top centre.

### Settings and the menu bar

Settings opens from the menu bar icon, with <kbd>F3</kbd> while the launcher is open (the first screen shows **F3 settings** beside Tab; click it too), with <kbd>⌘</kbd> <kbd>,</kbd>, or by opening Jumper again from Finder. The menu bar icon can be turned off in Settings → General.

On Mac keyboards F3 is Mission Control unless you hold <kbd>fn</kbd>. While the launcher is open, Jumper asks macOS for the Mission Control key as well and gives it back when the launcher closes; if macOS keeps it, use <kbd>fn</kbd> <kbd>F3</kbd> or <kbd>⌘</kbd> <kbd>,</kbd>.

### Language

Settings → General → **Language**: English (the default, whatever the system language) or 한국어. It takes effect at once in the launcher, Settings and the menu bar menu, and decides which name of an app is shown. Names and descriptions of actions and routines already registered are not changed.

### Hotkey

The default is <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Space</kbd>. To use <kbd>⌘</kbd> <kbd>Space</kbd>, turn off **Show Spotlight search** in System Settings → Keyboard → Keyboard Shortcuts → Spotlight, then pick it in Jumper's Settings or menu bar menu.

## Actions

Each action is a folder in `~/.config/jumper/actions/`:

```
~/.config/jumper/
  config.json
  usage.json
  actions/
    youtube/
      action.json
      main.py
  routines/
    daily-fx/
      routine.json
      main.sh
      .jumper/
        state.json
        output.json
```

```json
{
  "schema": 1,
  "name": "youtube",
  "description": "Open YouTube, or search it",
  "icon": "play.rectangle.fill",
  "color": "#FF0000",
  "input": "optional",
  "runner": "python",
  "entry": "main.py",
  "timeout": 30
}
```

The `youtube` action is put in once, the first time Jumper runs. After that it is an ordinary action: edit or delete it (it does not come back). If you already had an action or folder called `youtube`, it is left alone.

Only `name`, `runner` and `entry` are required; `{"name": "hi", "runner": "bash", "entry": "main.sh"}` is a complete action.

| Field | Required | Default | Meaning |
|---|---|---|---|
| `name` | yes | – | What you type and Tab to. Unique across actions and routines, ignoring case. `make` is built in. |
| `aliases` | no | – | Other names to find it by, e.g. `["tube", "yt"]`. Each must be unique among all names and aliases. Also set in Settings, separated by commas. |
| `runner` | yes | – | `bash`, `python` (`python3` from PATH, or the path set in Settings) or `executable` (the file's shebang). |
| `entry` | yes | – | A file in the folder, or an absolute path (`~` allowed). Files added in Settings are run from where they are, not copied. |
| `input` | no | `optional` | `none`, `optional` or `required`. |
| `timeout` | no | `30` | Seconds (`60` for routines). |
| `description` | no | – | Shown under the name. |
| `icon` | no | – | An SF Symbols name. |
| `color` | no | accent colour | The icon colour, `#RRGGBB`. Very light or dark colours are drawn a little darker or lighter so the icon stays visible; the file keeps what you chose. |
| `enabled` | no | `true` | Set to `false` to hide an action from the launcher without deleting it (for routines, pauses automatic scheduling). |
| `schema` | no | `1` | Format version. |
| `origin`, `prompt` | no | – | Written by Jumper: where the item came from, and the `make` prompt. |

A missing or malformed optional field takes its default. Keys Jumper does not know are kept when Settings saves the file. Icon and colour can also be picked in Settings → Actions: click the icon for a colour wheel, brightness, suggested colours and HEX, or a searchable SF Symbols grid (English names and terms, and common Korean words such as 영상, 음악, 폴더). Each action can also be turned on or off with its checkbox in Settings → Actions. Folders that cannot be loaded, or whose name another folder already uses, are listed with the reason in Settings → Actions.

How a script runs:

- The whole input is passed as **one argument** (`$1`, `sys.argv[1]`), line breaks included (pasted line breaks show as ⏎ in the field); empty input means no argument. Nothing is assembled into a shell string, so quotes and `;` are safe.
- `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` are added to `PATH`. The working directory is the script's folder.
- Output keeps the window open and shows one line per row, wrapping long lines so nothing is cut off. A clean exit with no output closes the window. A failure shows stderr.
- The limit is 30 seconds by default (per action; configurable 1–3600 s in Settings) and 1 MB of output. Past it, or on <kbd>Esc</kbd>, the script and everything it started are stopped.

### `make`

Press <kbd>Tab</kbd> on the first screen (Settings → Actions → **Default action** is `make` unless you choose another action, which Tab then pins) or type `make` and press <kbd>Tab</kbd>, describe what you want, and press <kbd>Enter</kbd>. Jumper asks the AI tool chosen in **Settings → AI** for a script, checks its syntax (`bash -n` or Python's `ast.parse`, with one retry), registers it with a name, icon and colour, **runs it once without input**, and shows the AI's answer with the result.

- **Action vs routine**: in launcher `make`, the AI sets `kind` to `"routine"` only when your request explicitly asks for repeating or scheduled runs; otherwise it creates an `"action"`. **Settings → Actions** always creates an action (saved without running), and **Settings → Routines** always creates a routine. New routines are saved paused (`enabled: false`) and enable scheduling only when their first run succeeds (if auto-run is off, they stay paused without running).
- **Runtime-error retry**: when **Run right after make** is on and the first run fails with a retryable runtime error (non-zero exit code, terminating signal, timeout, or 1 MB output limit — not user cancellation or setup/launch failures such as missing `python3` or a non-executable file), `make` asks the AI **once** to fix the script, sending the original prompt, the previous script, the failure reason, and up to the last 4,000 characters of stderr (or stdout if stderr is empty). The fixed script goes through one syntax check (no further AI call if syntax fails), atomically replaces the script file, and runs once more. It does not run at all if an action has `input: "required"`, or if **Run right after make** is off in Settings → AI.

Settings → AI goes top to bottom:

1. **Python**: found automatically or chosen by hand; it must run and print its version before the next step opens. (`/usr/bin/python3` is only run if the command line tools are installed, so the macOS install dialog never pops up.)
2. **Provider**: one of Claude (`claude`), ChatGPT (`codex`) or Gemini (`agy`). A tool that is not installed cannot be chosen; its path can be set by hand.
3. **Model**: a model line without its version (Sonnet, Sol, Neon, …) and a reasoning level. **Check connection** sends one short request; the choice is saved only if it succeeds, otherwise the previous one stays.

Once a provider is saved, a suggestion card appears below it to create an action that asks that provider directly and shows the answer.

`make` then calls the newest model of that line (Claude Code resolves its aliases itself; for codex and agy Jumper reads `codex debug models` / `agy models`). If the list cannot be read, the last model that worked is used. Jumper never switches to another model on its own; a missing tool, a login problem, a usage limit, an unusable model and a timeout each get their own message and an **Open AI Settings** button. Nothing is called while you only search, and no list is read until you choose in Settings → AI. Each tool uses your own account and plan. Everything else works without any of them.

The calls (stdin closed, run in an empty temporary folder that is removed afterwards):

```
claude -p "<text>" --model <alias> --effort <level> --safe-mode --tools "" --no-session-persistence \
  --output-format json --json-schema '<schema>' --system-prompt '<rules>'
codex exec --skip-git-repo-check --ephemeral --ignore-user-config --ignore-rules --no-subagents -s read-only \
  -m <id> -c model_reasoning_effort=<level> --output-schema <file> -o <file> "<rules + text>"
agy -p "<rules + text>" --model <id> --output-format json --json-schema '<schema>' --sandbox --disable-slash-commands
```

No option that approves permissions automatically is used. What these flags do **not** prevent: codex and agy still run as agents in a sandbox and may **read** files your user can read (codex's sandbox is read-only, agy's limits its terminal); agy's own settings, plugins and MCP servers are not turned off, since it has no flag for that; codex may still read its global instructions file; all three use their logged-in account and send your text to their service.

> **Warning: a new action or routine runs before you read it, and may retry once on error.**
> - It runs with your user's rights. If you ask for "an action that empties Downloads", Downloads is emptied right away. The rules given to the AI forbid deleting files, sending data elsewhere and admin rights unless you asked for them, but that is not a guarantee.
> - **If the first run fails partway through and retries, the earlier part of the script can execute a second time** (side effects from the first attempt are not rolled back).
> - **On retry, the generated script and the error output (up to 4,000 characters of stderr/stdout) are sent to your chosen AI provider.**
> - Turn off **Run right after make** in Settings → AI to read the code first (Settings → Actions / Routines → **Open code**).

## Routines

Each routine is a folder in `~/.config/jumper/routines/` with a `routine.json`, a script file, and a `.jumper/` state folder:

```
~/.config/jumper/routines/
  daily-fx/
    routine.json
    main.sh
    .jumper/
      state.json
      output.json
```

`routine.json` uses the same fields as `action.json`, except `input` is `"none"`, the default `timeout` is `60` seconds (configurable 1–3600 s in Settings → Routines), and an optional `schedule` object defines when it runs:

```json
{
  "schema": 1,
  "name": "daily-fx",
  "description": "Check USD/KRW rate every morning",
  "icon": "dollarsign.circle",
  "color": "#2E7D32",
  "input": "none",
  "runner": "bash",
  "entry": "main.sh",
  "timeout": 60,
  "schedule": { "type": "calendar", "unit": "day", "every": 1, "time": "09:00" }
}
```

### `schedule` formats

All calendar schedules use local time on the Gregorian calendar (`time` is 24-hour `"HH:mm"`). On DST spring-forward gaps the next valid local instant is used; on DST fall-back repeats the routine runs once on the first occurrence.

- **Every day**: `{"type": "calendar", "unit": "day", "every": 1, "time": "09:00"}`
- **Every N days** (`every` ≥ 2, `anchor` is `"YYYY-MM-DD"`): `{"type": "calendar", "unit": "day", "every": 3, "anchor": "2026-12-29", "time": "09:00"}`
- **Weekly** (`weekday`: `1` = Sunday … `7` = Saturday): `{"type": "calendar", "unit": "week", "weekday": 2, "time": "09:00"}`
- **Monthly** (`day`: `1`…`31`, clamped to the last day of shorter months): `{"type": "calendar", "unit": "month", "day": 31, "time": "09:00"}`
- **Yearly** (`month`: `1`…`12`, `day`: `1`…`31`; Feb 29 clamps to Feb 28 in non-leap years): `{"type": "calendar", "unit": "year", "month": 1, "day": 1, "time": "09:00"}`
- **Interval after the last run** (`minutes` ≥ 1): `{"type": "interval", "minutes": 60}`
- **No schedule**: omit `schedule` (or set it to `null`).

### Enabling, scheduling and missed runs

- **On / off (`enabled`)**: for routines, `enabled` only controls automatic scheduling. A routine with `enabled: false` (or no `schedule`) is paused, but **still appears in search** so you can inspect its last result and run it manually (<kbd>⌘</kbd> <kbd>Enter</kbd> in the launcher or **Run now** in Settings → Routines). Routines added from a file start with no schedule and `enabled: false`; picking a schedule turns scheduling on, while editing an already-paused routine's schedule keeps it paused.
- **Missed runs** (`missedRoutines` in `config.json`, or **Missed runs** in Settings → Routines): a routine due within the last **5 minutes** runs immediately. Past 5 minutes it is treated as missed:
  - `"runOnce"` (default): runs once after a **15-second** grace delay following app launch or Mac wake from sleep (and when a wall-clock timer fires more than 60 seconds late).
  - `"skip"`: skips the missed occurrence and waits for the next scheduled time.
- Routines run only while Jumper is open and never wake a sleeping Mac. Changing a routine's schedule resets its cadence from the current time.
- **One at a time**: scheduled runs are queued in due-time order and executed serially with `.utility` QoS and 250 ms polling. Direct runs (<kbd>⌘</kbd> <kbd>Enter</kbd> or **Run now**) bypass the scheduled queue. A routine never runs twice at once: while it runs it cannot be opened or rerun in the launcher.
- **Running chips**: routines run beside the launcher, so search, apps, actions and other routines keep working. Each running routine is a chip above the footer with its elapsed time and a `×` to cancel it; the chip itself does not react to clicks. Rerunning returns to the first screen. When a launcher rerun ends, its chip shows success or failure and opens the result when clicked; it goes away once opened or when the launcher closes.
- **Time and output limits**: default 60 seconds (per routine) and 1 MB of output, using process-group cancellation on timeout or Cancel. On app quit, active runs are cancelled and waited on for up to 2 seconds.

### Name collisions

Names and aliases of actions and routines, and the built-in `make`, share one case-insensitive namespace:

- Creating a routine whose name matches an existing action appends `-routine` (then `-routine-2`, …) and shows a notice.
- Creating a routine whose name matches another routine, or creating an action whose name matches any action or routine, appends `-2`, `-3`, ….
- Using a name or alias in Settings that another action or routine already has, as its name or an alias, is rejected.
- An alias edited on disk that is already in use is ignored and listed under **Not shown**.
- If folders on disk collide when Jumper reloads, the action wins and the routine folder is hidden and listed under **Not shown** in Settings → Routines.

### Results and alerts

- Opening a routine in the launcher shows its saved output (or `No output.` / `Not run yet.`), with a read-only header showing the last run time and next scheduled run. Press <kbd>⌘</kbd> <kbd>Enter</kbd> to run it again immediately.
- **Only scheduled runs create alerts.** Direct runs update the saved output and last status without creating alerts; user-cancelled runs leave the saved output and alerts untouched (and mark that scheduled occurrence handled).
- **Failure alerts** take precedence over success alerts and remain across reopens and restarts until dismissed (`×` button or <kbd>⌫</kbd> when focused) or until Settings → Routines is opened on screen. Dismissing `×` only acknowledges failures up to the timestamp shown on that banner; failures that happen afterwards appear next time. Clicking or pressing <kbd>Enter</kbd> on a failure banner opens Settings → Routines with the most recently failed routine expanded. Failure banners stay visible while typing a search query and hide while pinned, running, making, or viewing output.
- **Success alerts** appear only on the empty first screen and vanish permanently once you start typing after seeing them. Consuming a success alert (or successes hidden behind a visible failure banner) happens only once the banner is actually visible on screen, subtracting only the shown count up to its snapshot timestamp so newer runs are preserved for the next open. Clicking a single-routine success opens its result; clicking a multi-routine success opens Settings → Routines.

### `.jumper/` files

- `<routine>/.jumper/state.json`: tracks `enabledAt`, `lastSchedule`, `lastProcessedScheduledAt`, `lastStartedAt`, `lastFinishedAt`, `lastStatus`, `lastError`, `unseenFailure`, and `unseenSuccess`. Loaded into memory once so opening the launcher does not read `state.json` from disk on the main thread; success-alert consumption writes back asynchronously on a utility queue.
- `<routine>/.jumper/output.json`: stores the last non-cancelled run's `stdout`, `stderr`, `error`, `startedAt`, `finishedAt`, and `succeeded` (each stream clamped to 1 MB UTF-8). Read only when opening the routine's result or expanding it in Settings → Routines.
- If either file is corrupted, Jumper preserves it as `<name>.broken-<yyyyMMdd-HHmmss>` before resetting.

## Permissions

Jumper does not need Accessibility or Input Monitoring permission. An action's or routine's script may touch protected folders or other apps; macOS then asks for permission in Jumper's name.

**Full Disk Access** is the exception: macOS never asks for it and does not list Jumper by itself. It is needed only by scripts that read other apps' data (KakaoTalk chats, Mail, Messages). When a result names the permission, or a run fails with `Operation not permitted` or `authorization denied`, and Jumper does not have it, a **Set up…** button appears beside the result (also in Settings → General). It opens the right page of System Settings with a small window holding Jumper's icon to drag into the list; the window notices when access is on and offers to run the stopped routine again.

- `make` does not send such a failure to the AI for a fix, since no change to the script can help.
- Releases are ad-hoc signed, so macOS ties the permission to one exact build. After updating Jumper, remove it from the list with **−** and drag it in again.
- A script that needs it should exit non-zero and mention `Full Disk Access` in its output.

> Another Mac app called Jumper (a video search tool) exists. If both are installed, they both want `/Applications/Jumper.app`.

## Build from source

Requires macOS 14 or later and Xcode 15 or later. Nothing else: `Jumper.xcodeproj` is committed, and the one dependency, [HotKey](https://github.com/soffes/HotKey), is fetched by Xcode.

```bash
git clone https://github.com/jaewonE/jumper.git
cd jumper
xcodebuild -project Jumper.xcodeproj -scheme Jumper -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Jumper.app
```

Or open `Jumper.xcodeproj` in Xcode and run.

| Task | Command |
|---|---|
| Tests | `xcodebuild -project Jumper.xcodeproj -scheme Jumper -derivedDataPath build test` |
| Universal DMG, ad-hoc signed | `scripts/make-dmg.sh` → `dist/Jumper-<version>.dmg` |
| Regenerate the project after editing `project.yml` | `xcodegen generate` ([XcodeGen](https://github.com/yonaskolb/XcodeGen)) |
| Redraw the placeholder icon | `swift scripts/make-icon.swift` |

`JUMPER_CONFIG_DIR=/some/folder` makes Jumper use another folder than `~/.config/jumper`, for trying actions and routines without touching your own.

Layout:
- `Jumper/Core`: app index, matching, Hangul, usage, launcher state, colours, symbols, config, and `RoutineSchedule` (no UI, covered by `JumperTests`).
- `Jumper/Actions`: action/routine store, Tab completion, process/action runner, `make`, `RoutineScheduler`, and `RoutineState` (no UI, covered by `JumperTests`).
- `Jumper/AI`: providers, model lists, connection setup, and Python check (no UI, covered by `JumperTests`).
- `Jumper/Panel`: launcher window, `FirstScreen` (alert banner, action strip, app grid), query field, output pane, and animator.
- `Jumper/Settings`: settings window, General, Actions, `RoutinesPage`, AI, About, and icon/colour picker.
- `Jumper/App`: entry point, coordinator, hotkey, menu bar, F3 media key, localization (`L10n`), and self-test.
