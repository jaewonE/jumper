<p align="center">
  <img src="Jumper/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="Jumper 아이콘">
</p>

<h1 align="center">Jumper</h1>

<p align="center">
  <strong>앱 검색, 웹 검색, 그리고 Claude·ChatGPT·Gemini로 만드는 스크립트 액션을 위한 작은 macOS 런처.</strong>
</p>

<p align="center">
  <a href="README.md">English</a> &middot; 한국어 &middot; <a href="https://jaewone.github.io/jumper/">홈페이지</a>
</p>

---

<p align="center">
  <img src="docs/demo.gif" width="680" alt="make에 설명을 적어 YouTube 액션을 만들고, 그 액션으로 Never Gonna Give You Up을 검색하는 모습">
</p>

맥의 Spotlight는 무거울 뿐만 아니라 캐싱이 제대로 되지 않아 설치된 앱조차 검색되지 않을 때가 있습니다. Jumper는 이를 해결하려고 Swift만으로 만든, 가볍고 빠르게 앱을 찾고 원하는 액션을 실행하는 런처입니다.

## 설치

1. [최신 릴리스](https://github.com/jaewonE/jumper/releases/latest)에서 DMG를 받아 Jumper를 응용 프로그램 폴더로 끌어 놓습니다.
2. 앱을 엽니다. 공증받지 않은 앱이라 처음에는 macOS가 막습니다. **시스템 설정 → 개인정보 보호 및 보안**에서 **그래도 열기**를 누르세요.

macOS 14 이상, Apple silicon과 Intel을 지원합니다.

## 사용법

<kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Space</kbd>를 누르고 입력합니다.

| 하고 싶은 일 | 방법 |
|---|---|
| 앱 열기 | 격자에서 클릭하거나 영어나 한글 이름 입력: `calc`, `계산기`, `vsc` |
| 웹 검색 | <kbd>⌘</kbd> <kbd>Enter</kbd>. 일치하는 것이 없으면 <kbd>Enter</kbd>만 눌러도 됩니다 |
| 액션 실행 | 이름, <kbd>Tab</kbd>, 입력값, <kbd>Enter</kbd>: `youtube` <kbd>Tab</kbd> `로파이` |
| 액션 만들기 | `make` <kbd>Tab</kbd> 뒤에 원하는 동작을 설명 |
| 설정 열기 | <kbd>F3</kbd> 또는 <kbd>⌘</kbd> <kbd>,</kbd> |

단축키, 언어(English, 한국어), 앱 격자, 런처가 뜨는 위치는 **설정 → 일반**에서 바꿉니다. 처음에는 영어로 표시됩니다. <kbd>⌘</kbd> <kbd>Space</kbd>를 쓰려면 Spotlight의 단축키를 먼저 끄세요.

## 액션

액션은 이름, 아이콘, 색이 있는 작은 스크립트입니다. 출력한 내용은 런처에 나타나고, 클릭하면 복사됩니다. `youtube`가 기본으로 들어 있습니다.

- **설명해서 만들기**: `make`에 설명하면 Claude, ChatGPT, Gemini 중 고른 AI가 스크립트를 쓰고 바로 등록합니다. **설정 → AI**에서 고르며, 이미 설치한 CLI(Claude Code, Codex CLI, Antigravity CLI)와 내 계정을 씁니다.
- **AI에게 바로 묻기**: **설정 → AI**에서 클릭 한 번으로, 질문을 보내고 답변을 보여주는 액션을 등록합니다.
- **내 스크립트 쓰기**: **설정 → 액션**에서 Bash, Python, 실행 파일을 추가합니다. 액션을 켜고 끄는 것도 여기서 합니다.

> **새 액션은 코드를 보기 전에 한 번 실행됩니다.** 코드를 먼저 보려면 설정 → AI에서 **만든 뒤 자동 실행**을 끄세요.

## 더 알아보기

액션 파일 형식, 전체 키, AI 도구 호출 방식, 소스 빌드는 [AGENT.md](AGENT.md)(영어)에 있습니다.

GPL-3.0-or-later([LICENSE](LICENSE)). Sam Soffes의 [HotKey](https://github.com/soffes/HotKey)(MIT)를 사용합니다.
