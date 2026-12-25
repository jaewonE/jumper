# Jumper: reference

The details behind the [README](README.md), for people and coding agents who write actions or work on the code. To contribute, see [CONTRIBUTING.md](CONTRIBUTING.md).

- [Keys and search](#keys-and-search)
- [Actions](#actions): file format, how a script runs, `make` and the AI tools
- [Build from source](#build-from-source)

## Keys and search

| Key | Search | Action pinned | Running / making | Output |
|---|---|---|---|---|
| <kbd>Enter</kbd> | open the first result | run the action | – | copy the selected line; with no line, run again |
| <kbd>⌘</kbd> <kbd>Enter</kbd> | web search | – | – | – |
| <kbd>Tab</kbd> | complete and pin an action | – | – | – |
| <kbd>↑</kbd> <kbd>↓</kbd> | move | – | – | move between lines |
| <kbd>⌫</kbd> | delete | unpin when the input is empty | – | delete |
| <kbd>Esc</kbd> | clear, then close | unpin | cancel | clear the output |

- Results: exact name, then prefix / initials (`vsc`) / contained, then scattered letters (`cat` → ChatGPT), then "Search the web". Within a group, the apps you used on the most days in the last 90 days come first (macOS's own launch records plus Jumper's).
- <kbd>Enter</kbd> searches the web only when no app or action matches at all; <kbd>⌘</kbd> <kbd>Enter</kbd> searches the web straight away.
- Output: click a line to copy it; <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> copies all. Long lines wrap so the whole line stays visible.
- Hangul is matched jamo by jamo, so `계산기` stays in the results at every keystroke (`ㄱ`, `계`, `곗`, `계사`, …). Apps are found by their English and Korean names whatever the language setting.

### App grid

Before anything is typed, the launcher shows every app by name, six to a row. Click one to open it. The grid goes away at the first character or when an action is pinned, and comes back when the field is empty. The arrow keys do not move in it. Turn it off with Settings → General → **Show all apps before typing**.

### Position

Settings → General → **Open launcher at**:

- **Top center** (default): on the screen with the mouse, centred, with the launcher's top edge a third of the way down. It returns there each time it opens, even after being dragged.
- **Last position**: where it was when it last closed, also after a restart. If that place is no longer on a screen, it opens at the top centre.

### Settings and the menu bar

Settings opens from the menu bar icon, with <kbd>F3</kbd> while the launcher is open (the first screen shows **F3 settings** beside Tab; click it too), with <kbd>⌘</kbd> <kbd>,</kbd>, or by opening Jumper again from Finder. The menu bar icon can be turned off in Settings → General.

On Mac keyboards F3 is Mission Control unless you hold <kbd>fn</kbd>. While the launcher is open, Jumper asks macOS for the Mission Control key as well and gives it back when the launcher closes; if macOS keeps it, use <kbd>fn</kbd> <kbd>F3</kbd> or <kbd>⌘</kbd> <kbd>,</kbd>.

### Language

Settings → General → **Language**: English (the default, whatever the system language) or 한국어. It takes effect at once in the launcher, Settings and the menu bar menu, and decides which name of an app is shown. Names and descriptions of actions already registered are not changed.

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
| `name` | yes | – | What you type and Tab to. Unique, ignoring case. `make` is built in. |
| `runner` | yes | – | `bash`, `python` (`python3` from PATH, or the path set in Settings) or `executable` (the file's shebang). |
| `entry` | yes | – | A file in the folder, or an absolute path (`~` allowed). Files added in Settings are run from where they are, not copied. |
| `input` | no | `optional` | `none`, `optional` or `required`. |
| `timeout` | no | `30` | Seconds. |
| `description` | no | – | Shown under the name. |
| `icon` | no | – | An SF Symbols name. |
| `color` | no | accent colour | The icon colour, `#RRGGBB`. Very light or dark colours are drawn a little darker or lighter so the icon stays visible; the file keeps what you chose. |
| `enabled` | no | `true` | Set to `false` to hide the action from the launcher without deleting it. |
| `schema` | no | `1` | Format version. |
| `origin`, `prompt` | no | – | Written by Jumper: where the action came from, and the `make` prompt. |

A missing or malformed optional field takes its default. Keys Jumper does not know are kept when Settings saves the file. Icon and colour can also be picked in Settings → Actions: click the icon for a colour wheel, brightness, suggested colours and HEX, or a searchable SF Symbols grid (English names and terms, and common Korean words such as 영상, 음악, 폴더). Each action can also be turned on or off with its checkbox in Settings → Actions. Folders that cannot be loaded, or whose name another folder already uses, are listed with the reason in Settings → Actions.

How a script runs:

- The whole input is passed as **one argument** (`$1`, `sys.argv[1]`), line breaks included (pasted line breaks show as ⏎ in the field); empty input means no argument. Nothing is assembled into a shell string, so quotes and `;` are safe.
- `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` are added to `PATH`. The working directory is the script's folder.
- Output keeps the window open and shows one line per row, wrapping long lines so nothing is cut off. A clean exit with no output closes the window. A failure shows stderr.
- The limit is 30 seconds (per action) and 1 MB of output. Past it, or on <kbd>Esc</kbd>, the script and everything it started are stopped.

### `make`

Type `make`, press <kbd>Tab</kbd>, describe the action, press <kbd>Enter</kbd>. Jumper asks the AI tool chosen in **Settings → AI** for a script, checks its syntax (`bash -n` or Python's `ast.parse`, with one retry), registers it with a name, icon and colour, **runs it once without input**, and shows the AI's answer with the result. It is not run if it needs input, or if you turn off running new actions in Settings → AI.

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

> **Warning: a new action runs before you read it.** It runs with your user's rights. If you ask for "an action that empties Downloads", Downloads is emptied right away. The rules given to the AI forbid deleting files, sending data elsewhere and admin rights unless you asked for them, but that is not a guarantee. Turn off **Run actions right after make** in Settings → AI to read the code first (Settings → Actions → Open code).

## Permissions

Jumper does not need Accessibility or Input Monitoring permission. An action's script may touch protected folders or other apps; macOS then asks for permission in Jumper's name.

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

`JUMPER_CONFIG_DIR=/some/folder` makes Jumper use another folder than `~/.config/jumper`, for trying actions without touching your own.

Layout: `Jumper/Core` (app index, matching, Hangul, usage, launcher state, colours, symbols), `Jumper/Actions` (store, Tab completion, runner, `make`) and `Jumper/AI` (providers, model lists, Python check) have no UI and are covered by `JumperTests`. `Jumper/Panel` is the launcher window, `Jumper/Settings` the settings window.
