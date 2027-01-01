<p align="center">
  <img src="Jumper/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="Jumper 아이콘">
</p>

<h1 align="center">Jumper</h1>

<p align="center">
  <strong>앱 검색, 웹 검색, 그리고 Claude·ChatGPT·Gemini로 만드는 스크립트 액션과 루틴을 위한 작은 macOS 런처.</strong>
</p>

<p align="center">
  <a href="README.md">English</a> &middot; 한국어 &middot; <a href="https://jaewone.github.io/jumper/">홈페이지</a>
</p>

---

<p align="center">
  <img src="docs/demo.gif" width="680" alt="make에 설명을 적어 YouTube 액션을 만들고, 그 액션으로 Never Gonna Give You Up을 검색하는 모습">
</p>

맥의 Spotlight는 무거울 뿐만 아니라 캐싱이 제대로 되지 않아 설치된 앱조차 검색되지 않을 때가 있습니다. Jumper는 이를 해결하려고 Swift만으로 만든, 가볍고 빠르게 앱을 찾고 원하는 액션과 루틴을 실행하는 런처입니다.

## 설치

1. [최신 릴리스](https://github.com/jaewonE/jumper/releases/latest)에서 DMG를 받아 Jumper를 응용 프로그램 폴더로 끌어 놓습니다.
2. 앱을 엽니다. 공증받지 않은 앱이라 처음에는 macOS가 막습니다. **시스템 설정 → 개인정보 보호 및 보안**에서 **그래도 열기**를 누르세요.

macOS 14 이상, Apple silicon과 Intel을 지원합니다.

## 사용법

<kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Space</kbd>를 누르고 입력합니다.

| 하고 싶은 일 | 방법 |
|---|---|
| 앱 열기 | 격자에서 클릭하거나 방향키로 고르기, 또는 영어나 한글 이름 입력: `calc`, `계산기`, `vsc` |
| 웹 검색 | <kbd>⌘</kbd> <kbd>Enter</kbd>. 일치하는 것이 없으면 <kbd>Enter</kbd>만 눌러도 됩니다 |
| 액션 실행 | 액션 줄에서 클릭·방향키로 실행하거나 이름, <kbd>Tab</kbd>, 입력값, <kbd>Enter</kbd>: `youtube` <kbd>Tab</kbd> `로파이` |
| 루틴 결과 보기·재실행 | 이름을 입력하고 <kbd>Enter</kbd>(또는 <kbd>Tab</kbd>)로 마지막 결과 확인, <kbd>⌘</kbd> <kbd>Enter</kbd>로 재실행 |
| 액션·루틴 만들기 | 첫 화면에서 <kbd>Tab</kbd>(또는 `make` <kbd>Tab</kbd>) 뒤에 원하는 동작을 설명 |
| 설정 열기 | <kbd>F3</kbd> 또는 <kbd>⌘</kbd> <kbd>,</kbd> |

단축키, 언어(English, 한국어), 앱 격자, 런처가 뜨는 위치는 **설정 → 일반**에서 바꿉니다. 처음에는 영어로 표시됩니다. <kbd>⌘</kbd> <kbd>Space</kbd>를 쓰려면 Spotlight의 단축키를 먼저 끄세요.

## 액션

액션은 이름, 아이콘, 색이 있는 작은 스크립트입니다. 출력한 내용은 런처에 나타나고, 클릭하면 복사됩니다. `youtube`가 기본으로 들어 있습니다.

- **설명해서 만들기**: `make`에 설명하면 Claude, ChatGPT, Gemini 중 고른 AI가 스크립트를 쓰고 바로 등록합니다(첫 실행에서 에러가 나면 한 번 고쳐 다시 실행합니다). **설정 → AI**에서 고르며, 이미 설치한 CLI(Claude Code, Codex CLI, Antigravity CLI)와 내 계정을 씁니다.
- **AI에게 바로 묻기**: **설정 → AI**에서 클릭 한 번으로, 질문을 보내고 답변을 보여주는 액션을 등록합니다.
- **내 스크립트 쓰기**: **설정 → 액션**에서 Bash, Python, 실행 파일을 추가합니다. 액션을 켜고 끄거나 별칭을 붙이는 것도 여기서 합니다.

> **새 액션이나 루틴은 코드를 보기 전에 한 번 실행됩니다.** 코드를 먼저 보려면 설정 → AI에서 **만든 뒤 자동 실행**을 끄세요.

## 루틴

루틴은 텍스트 입력 없이 정해진 주기로 백그라운드에서 실행되고, 마지막 결과를 저장해 런처에서 바로 확인할 수 있는 스크립트입니다.

- **만드는 법**: `make`에 주기를 함께 적어 설명하거나 **설정 → 루틴**에서 프롬프트·스크립트 파일로 추가합니다.
- **두 가지 실행 방식**: 달력 기준 **주기**(매일, N일마다, 매주, 매월, 매년)와 이전 실행 종료 기준 **마지막 실행 이후**(일정 간격)를 지원합니다.
- **실패·성공 알림**: 예약 실행이 실패하면 닫거나 **설정 → 루틴**을 열 때까지 런처 상단의 빨간 배너에 남고, 성공은 파란 배너로 한 번 알려줍니다.

카카오톡 대화처럼 다른 앱의 데이터를 읽는 스크립트에는 **전체 디스크 접근 권한**이 필요합니다. 막히면 결과 옆 **권한 설정…**을 누르고 Jumper 아이콘을 목록에 끌어다 놓으세요. Jumper를 업데이트한 뒤에는 목록에서 지우고 다시 끌어다 놓아야 합니다.

루틴은 Jumper가 켜져 있을 때만 실행되며 잠든 Mac을 깨우지 않습니다. **설정 → 일반**에서 **로그인 시 실행**을 켜 두고, 놓친 실행 처리 방식은 **설정 → 루틴**에서 고를 수 있습니다.

## 더 알아보기

액션과 루틴 파일 형식, 전체 키, AI 도구 호출 방식, 소스 빌드는 [AGENT.md](AGENT.md)(영어)에 있습니다.

GPL-3.0-or-later([LICENSE](LICENSE)). Sam Soffes의 [HotKey](https://github.com/soffes/HotKey)(MIT)를 사용합니다.
