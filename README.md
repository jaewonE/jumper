<p align="center">
  <img src="Jumper/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="Jumper icon">
</p>

<h1 align="center">Jumper</h1>

<p align="center">
  <strong>A small macOS launcher: apps, web search, script actions and routines you can make with Claude, ChatGPT or Gemini.</strong>
</p>

<p align="center">
  English &middot; <a href="README.ko.md">한국어</a> &middot; <a href="https://jaewone.github.io/jumper/">Website</a>
</p>

---

<p align="center">
  <img src="docs/demo.gif" width="680" alt="make creates a YouTube action from a description, then the action searches YouTube for Never Gonna Give You Up">
</p>

Spotlight on the Mac is heavy, and when its cache goes wrong it can fail to find even the apps you have installed. Jumper is the answer to that: a launcher written only in Swift that finds apps and runs the actions and routines you want, light and fast.

## Install

1. Download the DMG from [the latest release](https://github.com/jaewonE/jumper/releases/latest) and drag Jumper to Applications.
2. Open it. macOS blocks it the first time because the app is not notarized: go to **System Settings → Privacy & Security** and click **Open Anyway**.

Needs macOS 14 or later, on Apple silicon or Intel.

## Usage

Press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Space</kbd> and type.

| To | Do this |
|---|---|
| Open an app | Click it in the grid, move with arrow keys, or type its English or Korean name: `calc`, `계산기`, `vsc` |
| Search the web | <kbd>⌘</kbd> <kbd>Enter</kbd>, or just <kbd>Enter</kbd> when nothing matches |
| Run an action | Click or arrow to it in the action strip, or type its name, <kbd>Tab</kbd>, your text, <kbd>Enter</kbd>: `youtube` <kbd>Tab</kbd> `lofi` |
| Check or rerun a routine | Type its name and press <kbd>Enter</kbd> (or <kbd>Tab</kbd>) to view the last result; press <kbd>⌘</kbd> <kbd>Enter</kbd> to run it again |
| Make an action or routine | Press <kbd>Tab</kbd> on the first screen (or type `make` <kbd>Tab</kbd>), then say what it should do |
| Open Settings | <kbd>F3</kbd> or <kbd>⌘</kbd> <kbd>,</kbd> |

Change the hotkey, the language (English, 한국어), the app grid and where the launcher opens in **Settings → General**. For <kbd>⌘</kbd> <kbd>Space</kbd>, turn off Spotlight's own shortcut first.

## Actions

An action is a small script with a name, an icon and a colour. Whatever it prints appears in the launcher, one click from the clipboard. `youtube` comes with Jumper.

- **Describe it**: `make` has Claude, ChatGPT or Gemini write the script and adds it for you (if the first run hits an error, it tries once to fix it). Pick one in **Settings → AI**; it uses the CLI you already have (Claude Code, Codex CLI or Antigravity CLI) and your own account.
- **Ask your AI**: one click in **Settings → AI** adds an action that sends it a question and shows the answer.
- **Bring your own**: add a Bash, Python or executable file in **Settings → Actions**. Turn actions on and off and give them aliases there too.

> **A new action or routine runs once, before you have read its code.** To read it first, turn off **Run right after make** in Settings → AI.

## Routines

A routine is a script with no text input that runs automatically in the background and keeps its last output so you can check it in the launcher.

- **How to make one**: include a schedule when using `make`, describe one in **Settings → Routines**, or add a script file there.
- **Two schedule modes**: run on a calendar **Schedule** (daily, every N days, weekly, monthly, yearly) or **After last run** (an interval after the previous run ends).
- **Alerts**: scheduled failures stay in a red banner at the top of the launcher until you dismiss them or open **Settings → Routines**; scheduled successes appear once in a blue banner.

Scripts that read other apps' data, such as KakaoTalk chats, need **Full Disk Access**. When one is blocked, click **Set up…** beside the result and drag the Jumper icon into the list. After updating Jumper, remove it from that list and drag it in again.

Routines only run while Jumper is open and never wake a sleeping Mac. Turn on **Launch at login** in **Settings → General**, and pick how missed runs are handled in **Settings → Routines**.

## More

[AGENT.md](AGENT.md) has the details: the action and routine file formats, every key, how the AI tools are called, and building from source.

GPL-3.0-or-later ([LICENSE](LICENSE)). Uses [HotKey](https://github.com/soffes/HotKey) by Sam Soffes (MIT).
