<p align="center">
  <img src="Jumper/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="Jumper icon">
</p>

<h1 align="center">Jumper</h1>

<p align="center">
  <strong>A small macOS launcher: apps, web search, and script actions you can make with Claude, ChatGPT or Gemini.</strong>
</p>

<p align="center">
  English &middot; <a href="README.ko.md">한국어</a>
</p>

---

<p align="center">
  <img src="docs/demo.gif" width="680" alt="make creates a YouTube action from a description, then the action searches YouTube for Never Gonna Give You Up">
</p>

Spotlight on the Mac is heavy, and when its cache goes wrong it can fail to find even the apps you have installed. Jumper is the answer to that: a launcher written only in Swift that finds apps and runs the actions you want, light and fast.

Jumper opens with a hotkey and does three things:

1. **Open apps** by their English or Korean name. Hangul is matched jamo by jamo, so `계산기` stays in the results at every keystroke (`ㄱ`, `계`, `곗`, `계사`, …).
2. **Search the web** in your default browser when nothing matches.
3. **Run actions**: press <kbd>Tab</kbd> to pin an action, type its input, press <kbd>Enter</kbd>. Add an action from a script file, or type `make` <kbd>Tab</kbd> and describe it, and the AI tool you chose (Claude Code, Codex CLI or Antigravity CLI) writes it. A `youtube` action comes with Jumper.

There is no clipboard history, no snippets, no AI chat and no auto-update.

## Install

Download `Jumper-<version>.dmg` from the releases page and drag Jumper to Applications.

The app is **not notarized** (it is signed ad-hoc). The first time you open it, macOS blocks it: open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Jumper.

Jumper does not need Accessibility or Input Monitoring permission. An action's script may touch protected folders or other apps; macOS then asks for permission in Jumper's name.

> Another Mac app called Jumper (a video search tool) exists. If both are installed, they both want `/Applications/Jumper.app`.

## Use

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

### Settings and the menu bar

Settings opens from the menu bar icon, with <kbd>F3</kbd> while the launcher is open (the first screen shows **F3 settings** beside Tab; click it too), with <kbd>⌘</kbd> <kbd>,</kbd>, or by opening Jumper again from Finder. The menu bar icon can be turned off in Settings → General.

On Mac keyboards F3 is Mission Control unless you hold <kbd>fn</kbd>. While the launcher is open, Jumper asks macOS for the Mission Control key as well and gives it back when the launcher closes; if macOS keeps it, use <kbd>fn</kbd> <kbd>F3</kbd> or <kbd>⌘</kbd> <kbd>,</kbd>.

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

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

Jumper uses [HotKey](https://github.com/soffes/HotKey) by Sam Soffes, under the MIT License (Copyright (c) 2017–2019 Sam Soffes). Its licence text ships in the app (Settings → About → Third-party notices).
