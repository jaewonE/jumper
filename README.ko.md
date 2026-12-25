<p align="center">
  <img src="Jumper/Resources/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="Jumper 아이콘">
</p>

<h1 align="center">Jumper</h1>

<p align="center">
  <strong>앱 검색, 웹 검색, 그리고 Claude·ChatGPT·Gemini로 만드는 스크립트 액션을 위한 작은 macOS 런처.</strong>
</p>

<p align="center">
  <a href="README.md">English</a> &middot; 한국어
</p>

---

<p align="center">
  <img src="docs/demo.gif" width="680" alt="make에 설명을 적어 YouTube 액션을 만들고, 그 액션으로 Never Gonna Give You Up을 검색하는 모습">
</p>

맥의 Spotlight는 무거울 뿐만 아니라 캐싱이 제대로 되지 않아 설치된 앱조차 검색되지 않을 때가 있습니다. Jumper는 이를 해결하려고 Swift만으로 만든, 가볍고 빠르게 앱을 찾고 원하는 액션을 실행하는 런처입니다.

Jumper는 단축키로 열고, 세 가지 일을 합니다.

1. **앱 열기**: 영문 이름이나 한글 이름으로 찾습니다. 한글은 자모로 풀어 비교하므로 `계산기`를 치는 내내(`ㄱ`, `계`, `곗`, `계사`, …) 계산기가 목록에 남아 있습니다.
2. **웹 검색**: 일치하는 것이 없으면 기본 브라우저에서 검색합니다.
3. **액션 실행**: <kbd>Tab</kbd>으로 액션을 고정하고 입력값을 쓴 뒤 <kbd>Enter</kbd>를 누릅니다. 액션은 스크립트 파일로 추가하거나, `make` <kbd>Tab</kbd> 뒤에 설명을 적어 고른 AI 도구(Claude Code, Codex CLI, Antigravity CLI)가 만들게 합니다. `youtube` 액션이 기본으로 들어 있습니다.

클립보드 기록, 스니펫, AI 채팅, 자동 업데이트는 없습니다.

## 설치

릴리스 페이지에서 `Jumper-<버전>.dmg`를 받아 Jumper를 응용 프로그램 폴더로 끌어 놓습니다.

이 앱은 **공증을 받지 않았습니다**(임시 서명). 처음 열면 macOS가 막습니다. **시스템 설정 → 개인정보 보호 및 보안**을 열고 아래로 내려 Jumper에 관한 문구 옆의 **그래도 열기**를 누르세요.

손쉬운 사용이나 입력 모니터링 권한은 필요 없습니다. 다만 액션 스크립트가 보호된 폴더나 다른 앱에 접근하면 macOS가 Jumper 이름으로 권한을 물을 수 있습니다.

> 영상 검색용 Mac 앱 중에도 Jumper라는 이름이 있습니다. 둘 다 설치하면 `/Applications/Jumper.app` 자리가 겹칩니다.

## 사용법

| 키 | 검색 | 액션 고정 | 실행·생성 중 | 출력 |
|---|---|---|---|---|
| <kbd>Enter</kbd> | 첫 항목 열기 | 액션 실행 | – | 선택한 줄 복사. 복사할 줄이 없으면 다시 실행 |
| <kbd>⌘</kbd> <kbd>Enter</kbd> | 웹 검색 | – | – | – |
| <kbd>Tab</kbd> | 액션 완성·고정 | – | – | – |
| <kbd>↑</kbd> <kbd>↓</kbd> | 항목 이동 | – | – | 줄 이동 |
| <kbd>⌫</kbd> | 글자 삭제 | 입력이 비었으면 고정 해제 | – | 글자 삭제 |
| <kbd>Esc</kbd> | 입력 지우기 → 닫기 | 고정 해제 | 취소 | 출력 지우기 |

- 결과 순서: 이름이 같은 항목 → 앞부분·머리글자(`vsc`)·포함 → 흩어진 글자(`cat` → ChatGPT) → "웹에서 검색". 같은 묶음 안에서는 최근 90일 동안 쓴 날이 많은 앱이 먼저 옵니다(macOS의 실행 기록과 Jumper 기록을 합침).
- <kbd>Enter</kbd>는 일치하는 앱이나 액션이 하나도 없을 때만 웹 검색합니다. <kbd>⌘</kbd> <kbd>Enter</kbd>는 바로 웹 검색합니다.
- 출력란: 줄을 클릭하면 복사합니다. <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd>는 모두 복사하며, 긴 줄은 줄바꿈해 전체를 보여줍니다.

### 설정과 메뉴 막대

설정은 메뉴 막대 아이콘, 런처가 열린 상태의 <kbd>F3</kbd>(첫 화면 아래 Tab 오른쪽에 **F3 설정**이 보이며 클릭해도 됩니다), <kbd>⌘</kbd> <kbd>,</kbd>, 또는 Finder에서 Jumper를 다시 열어서 엽니다. 메뉴 막대 아이콘은 설정 → 일반에서 끌 수 있습니다.

Mac 키보드에서 F3는 <kbd>fn</kbd>을 누르지 않으면 Mission Control입니다. 런처가 열려 있는 동안 Jumper가 Mission Control 키도 받도록 macOS에 요청하고, 닫히면 돌려줍니다. macOS가 키를 넘겨주지 않으면 <kbd>fn</kbd> <kbd>F3</kbd>나 <kbd>⌘</kbd> <kbd>,</kbd>를 쓰세요.

### 단축키

기본값은 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Space</kbd>입니다. <kbd>⌘</kbd> <kbd>Space</kbd>를 쓰려면 시스템 설정 → 키보드 → 키보드 단축키 → Spotlight에서 **Spotlight 검색 보기**를 끄고, Jumper 설정이나 메뉴 막대 메뉴에서 고르세요.

## 액션

액션 하나가 `~/.config/jumper/actions/` 아래 폴더 하나입니다.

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
  "description": "YouTube 홈 열기 또는 검색",
  "icon": "play.rectangle.fill",
  "color": "#FF0000",
  "input": "optional",
  "runner": "python",
  "entry": "main.py",
  "timeout": 30
}
```

`youtube` 액션은 Jumper를 처음 실행할 때 한 번만 넣습니다. 그 뒤로는 일반 액션과 같아서 고치거나 지울 수 있고, 지우면 되살아나지 않습니다. 이미 `youtube`라는 액션이나 폴더가 있으면 건드리지 않습니다.

필수 항목은 `name`, `runner`, `entry` 셋뿐입니다. `{"name": "hi", "runner": "bash", "entry": "main.sh"}`만으로 완전한 액션입니다.

| 항목 | 필수 | 기본값 | 뜻 |
|---|---|---|---|
| `name` | 예 | – | 입력하고 Tab으로 고르는 이름. 대소문자 구분 없이 유일. `make`는 내장 액션 |
| `runner` | 예 | – | `bash`, `python`(PATH의 `python3` 또는 설정에서 지정한 경로), `executable`(파일의 shebang을 따름) |
| `entry` | 예 | – | 폴더 안 파일 또는 절대 경로(`~` 가능). 설정에서 추가한 파일은 복사하지 않고 원래 위치에서 실행 |
| `input` | 아니요 | `optional` | `none`(입력 없음), `optional`, `required`(꼭 필요) |
| `timeout` | 아니요 | `30` | 초 |
| `description` | 아니요 | – | 이름 아래 설명 |
| `icon` | 아니요 | – | SF Symbols 이름 |
| `color` | 아니요 | 강조 색 | 아이콘 색, `#RRGGBB`. 아주 밝거나 어두운 색은 아이콘이 보이도록 조금 어둡게 또는 밝게 그리고, 파일에는 고른 값 그대로 남김 |
| `enabled` | 아니요 | `true` | `false`로 두면 액션을 지우지 않고 런처에서 숨김 |
| `schema` | 아니요 | `1` | 형식 버전 |
| `origin`, `prompt` | 아니요 | – | Jumper가 기록: 액션의 출처와 `make` 프롬프트 |

선택 항목이 없거나 형식이 틀리면 기본값을 씁니다. Jumper가 모르는 키는 설정에서 저장할 때 그대로 남깁니다. 아이콘과 색은 설정 → 액션에서도 고릅니다. 아이콘을 누르면 색상환·밝기·추천 색·HEX 입력과, 검색할 수 있는 SF Symbols 격자(영어 이름·검색어, 그리고 영상·음악·폴더 같은 자주 쓰는 한국어 낱말)가 나옵니다. 설정 → 액션의 체크박스로 각 액션을 켜고 끌 수도 있습니다. 읽지 못한 폴더나 다른 폴더와 이름이 겹쳐 숨은 폴더는 설정 → 액션에 이유와 함께 표시합니다.

실행 규칙:

- 입력값 전체를 **인자 하나**(`$1`, `sys.argv[1]`)로 줄바꿈까지 그대로 넘깁니다(붙여넣은 줄바꿈은 입력란에 ⏎로 보임). 비었으면 인자가 없습니다. 셸 문자열로 조립하지 않으므로 따옴표나 `;`가 있어도 안전합니다.
- `PATH`에 `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`을 더합니다. 작업 폴더는 스크립트가 있는 폴더입니다.
- 출력이 있으면 창을 유지하고 줄마다 한 행으로 보여주며, 긴 줄은 줄바꿈해 전체를 보여줍니다. 출력 없이 정상 종료하면 창을 닫습니다. 실패하면 표준 오류를 보여줍니다.
- 제한은 30초(액션마다 설정 가능), 출력 1MB입니다. 넘거나 <kbd>Esc</kbd>를 누르면 스크립트와 그것이 띄운 하위 프로세스까지 끝냅니다.

### `make`

`make`를 치고 <kbd>Tab</kbd>, 만들 액션을 설명하고 <kbd>Enter</kbd>를 누릅니다. Jumper는 **설정 → AI**에서 고른 도구에 스크립트를 요청하고, 문법을 검사한 뒤(`bash -n` 또는 Python `ast.parse`, 실패하면 한 번 다시 만듦) 이름·아이콘·색과 함께 등록하고, **입력 없이 한 번 실행**한 다음 AI의 답변과 결과를 보여줍니다. 입력이 꼭 필요한 액션이거나 설정 → AI에서 자동 실행을 껐으면 실행하지 않습니다.

설정 → AI는 위에서 아래로 진행합니다.

1. **Python**: 자동으로 찾거나 직접 고릅니다. 실제로 실행해 버전이 나와야 다음 단계가 열립니다. (`/usr/bin/python3`는 명령줄 도구가 설치되어 있을 때만 실행하므로 macOS 설치 창이 뜨지 않습니다.)
2. **공급자**: Claude(`claude`), ChatGPT(`codex`), Gemini(`agy`) 중 하나. 설치되지 않은 도구는 고를 수 없고, 경로를 직접 지정할 수 있습니다.
3. **모델**: 버전 없는 계열 이름(Sonnet, Sol, Neon 등)과 추론 수준. **연결 확인**을 누르면 짧은 요청을 한 번 보내고, 성공해야만 저장합니다. 실패하면 이전 설정을 그대로 둡니다.

공급자가 저장되면 그 아래에 해당 공급자에게 바로 질문하고 답변을 보여주는 액션을 등록하는 제안 카드가 나타납니다.

`make`는 그 계열의 최신 모델을 부릅니다(Claude Code는 별칭을 스스로 최신 모델로 잇고, codex와 agy는 Jumper가 `codex debug models` / `agy models`로 목록을 읽습니다). 목록을 못 읽으면 마지막으로 성공한 모델을 씁니다. 다른 모델로 몰래 바꾸지 않습니다. 도구 없음, 로그인 필요, 사용 한도 초과, 모델 사용 불가, 시간 초과를 구분해 알리고 **AI 설정 열기** 버튼을 함께 보여줍니다. 검색만 할 때는 아무것도 부르지 않고, 목록도 설정 → AI에서 고를 때만 읽습니다. 각 도구는 본인 계정과 요금제를 씁니다. 그 밖의 기능은 이 도구들 없이도 동작합니다.

호출 형식(표준 입력을 닫고, 빈 임시 폴더에서 실행한 뒤 지움):

```
claude -p "<설명>" --model <별칭> --effort <수준> --safe-mode --tools "" --no-session-persistence \
  --output-format json --json-schema '<스키마>' --system-prompt '<규칙>'
codex exec --skip-git-repo-check --ephemeral --ignore-user-config --ignore-rules --no-subagents -s read-only \
  -m <id> -c model_reasoning_effort=<수준> --output-schema <파일> -o <파일> "<규칙 + 설명>"
agy -p "<규칙 + 설명>" --model <id> --output-format json --json-schema '<스키마>' --sandbox --disable-slash-commands
```

권한을 자동 승인하는 옵션은 쓰지 않습니다. 이 옵션들로 **막지 못하는 것**: codex와 agy는 샌드박스 안의 에이전트로 돌기 때문에 사용자가 읽을 수 있는 파일을 **읽을** 수 있습니다(codex는 읽기 전용 샌드박스, agy는 터미널 제한). agy는 끄는 옵션이 없어 자체 설정·플러그인·MCP 서버가 그대로 적용됩니다. codex는 전역 지침 파일을 읽을 수 있습니다. 세 도구 모두 로그인한 계정으로 입력한 설명을 해당 서비스에 보냅니다.

> **주의: 새 액션은 코드를 보기 전에 실행됩니다.** 사용자 권한으로 실행되므로 "다운로드 폴더를 비우는 액션"을 만들면 만들자마자 비워집니다. AI에 주는 규칙에서 요청하지 않은 삭제, 외부 전송, 관리자 권한 사용을 금지하지만 완전한 방어는 아닙니다. 코드를 먼저 보려면(설정 → 액션 → 코드 열기) 설정 → AI에서 **만든 뒤 자동 실행**을 끄세요.

## 소스에서 빌드

macOS 14 이상과 Xcode 15 이상이 필요합니다. 그 밖에는 필요 없습니다. `Jumper.xcodeproj`가 저장소에 들어 있고, 유일한 의존성인 [HotKey](https://github.com/soffes/HotKey)는 Xcode가 받습니다.

```bash
git clone https://github.com/jaewonE/jumper.git
cd jumper
xcodebuild -project Jumper.xcodeproj -scheme Jumper -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Jumper.app
```

또는 Xcode에서 `Jumper.xcodeproj`를 열어 실행합니다.

| 작업 | 명령 |
|---|---|
| 테스트 | `xcodebuild -project Jumper.xcodeproj -scheme Jumper -derivedDataPath build test` |
| universal DMG (임시 서명) | `scripts/make-dmg.sh` → `dist/Jumper-<버전>.dmg` |
| `project.yml`을 고친 뒤 프로젝트 다시 만들기 | `xcodegen generate` ([XcodeGen](https://github.com/yonaskolb/XcodeGen)) |
| 임시 아이콘 다시 그리기 | `swift scripts/make-icon.swift` |

`JUMPER_CONFIG_DIR=/다른/폴더`를 주면 `~/.config/jumper` 대신 그 폴더를 씁니다. 내 액션을 건드리지 않고 시험할 때 씁니다.

구성: `Jumper/Core`(앱 색인, 일치 판정, 한글, 사용량, 화면 상태, 색, 심볼), `Jumper/Actions`(저장, Tab 완성, 실행기, `make`), `Jumper/AI`(공급자, 모델 목록, Python 확인)는 화면과 무관하며 `JumperTests`로 검사합니다. `Jumper/Panel`은 런처 창, `Jumper/Settings`는 설정 창입니다.

## 라이선스

GPL-3.0-or-later. [LICENSE](LICENSE)를 보세요.

Jumper는 Sam Soffes의 [HotKey](https://github.com/soffes/HotKey)를 MIT 라이선스(Copyright (c) 2017–2019 Sam Soffes)로 사용합니다. 라이선스 전문은 앱 안에도 들어 있습니다(설정 → 정보 → 외부 라이선스 고지).
