# SayMore Enhanced: 에이전트용 설치 안내 / Setup guide for coding agents

사용자의 맥에서 터미널 에이전트(Claude Code, Codex 등)가 따라 하는 문서입니다. 순서대로 실행하고, 각 단계의 판정을 통과해야 다음으로 넘어가세요. 사람에게 말할 때는 사람의 언어를 씁니다.

For a terminal agent running on the user's own Mac. Follow the steps in order and pass each check before moving on. Speak to the user in their language.

## 지킬 것 / Rules

- `sudo` 를 쓰지 마세요. 이 문서에 적힌 명령만 실행하면 됩니다. 샌드박스나 승인 절차는 끄지 말고, 명령마다 사람의 승인을 받으세요. (No `sudo`. Don't disable your sandbox or approvals; ask approval per command.)
- **설치 명령, `"$BIN"` 명령, `open` 명령은 샌드박스 밖에서** 실행하도록 승인을 받으세요. 화면, 클립보드, 키체인, 네트워크를 씁니다. 샌드박스 안에서 나온 `unknown`, `null`, 종료 코드는 실제 상태가 아닐 수 있습니다. (Run the installer, `"$BIN"` and `open` outside your sandbox, with approval.)
- **API 키를 보지도 옮기지도 마세요.** 키를 대화에 붙여 달라고 하지 않고, 파일·환경변수·명령 인자에 적지 않으며, `pbpaste` 같은 명령으로 클립보드를 읽지 않습니다. (Never ask for, read, print or store a key.)
- **결제, 유료 전환, 요금제 변경, 가입, 약관 동의, 로그인은 사람이 합니다.** (Payments, plans, sign-up, terms and login belong to the human.)
- **이미 있는 앱이나 저장한 키를 바꾸거나 지우기 전에는 먼저 묻습니다.** (Ask before replacing or deleting anything that exists.)
- 권한을 우회하지 마세요. TCC 데이터베이스, `tccutil`, 화면을 대신 클릭하는 자동화로 권한을 켜지 않습니다. (Never work around macOS permissions.)
- 실행 중인 앱이나 프로세스를 `kill` 하지 마세요. 종료는 사람에게 부탁합니다. (Don't kill processes; ask the user to quit.)

## 0. 맥 확인 / Check the Mac

```sh
uname -m; sw_vers -productVersion; df -g "$HOME" | tail -1
launchctl managername
ls -d "/Applications/SayMore Enhanced.app" "$HOME/Applications/SayMore Enhanced.app" 2>/dev/null
```

- 통과: `arm64`, macOS 15.6 이상, 여유 10GB 이상. 아니면 이유를 알리고 멈춥니다.
- 앱 경로가 나오면 이미 설치돼 있습니다. 새로 설치할지 묻기 전에 2단계의 `SayMoreSetupCLI` 확인과 상태 확인을 먼저 하세요. 이미 잘 설치돼 있으면 1단계를 건너뜁니다.
- `launchctl managername` 이 `Aqua` 여야 합니다. SSH 같은 원격 접속이 아니라 **사용자가 로그인한 화면의 터미널**이라는 뜻입니다. 아니면 키체인과 권한 단계가 실패하니 멈추고 알립니다.

## 1. 설치 / Install

설치는 몇 분에서 수십 분이 걸립니다(약 1.2GB 내려받기와 빌드). 도구의 제한 시간에 끊기지 않게 **아래 명령 그대로** 뒤에서 실행합니다. 실행하기 전에 사람에게 말합니다.

> 설치 중에 "codesign 이 키를 사용하려고 합니다" 창이 뜨면 맥 로그인 암호를 직접 입력하고 **항상 허용**을 눌러 주세요. 암호는 저에게 알려 주지 마세요.

```sh
d=$(mktemp -d) && curl -fsSL -o "$d/install.sh" https://github.com/winminy/SayMore/releases/download/enhanced-v0.2.0/install.sh && { nohup /bin/bash -c '/bin/bash "$0/install.sh" --no-input >"$0/log" 2>&1; echo $? >"$0/rc"' "$d" >/dev/null 2>&1 & echo "$d"; }
```

출력된 폴더 경로를 적어 두고, **1분쯤마다** 아래를 실행합니다. `<폴더>` 만 바꿉니다.

```sh
d="<폴더>"; cat "$d/rc" 2>/dev/null || { LC_ALL=C tail -c 600 "$d/log" | LC_ALL=C tr '\r' '\n' | tail -n 3; stat -f '마지막 출력 %Sm' "$d/log"; date; }
```

- 숫자 하나만 나오면 끝난 것이고 그 숫자가 종료 코드입니다. 메시지는 `cat "<폴더>/log"` 로 읽습니다.
- 숫자가 없으면 아직 진행 중입니다. 설치를 새로 띄우지 마세요.
- 숫자 없이 마지막 출력이 10분 넘게 그대로면 멈췄을 수 있습니다. 사람에게 codesign 창이 떠 있는지 물어보고, 없으면 상황을 알리세요.

| 종료 코드 | 뜻 | 할 일 |
|---|---|---|
| 0 | 설치 완료 | 2단계 |
| 10 | 앱이 이미 있음. 아무것도 바꾸지 않음 | 사람에게 묻습니다: "이미 설치된 SayMore Enhanced 가 있습니다. 새 버전으로 바꿀까요?" 예전 비공개 앱이면 "바꾸면 권한과 API 키를 다시 넣어야 합니다"를 덧붙입니다. **동의할 때만** 같은 명령의 `--no-input` 뒤에 `--replace` 를 붙입니다 |
| 11 | 앱이 켜져 있음 | "메뉴 막대의 SayMore Enhanced 를 종료해 주세요" 부탁 뒤 다시 실행 |
| 12 | 개발 도구가 없거나 오래됨 | 메시지를 그대로 전합니다. "화면의 설치 창에서 **설치**를 눌러 주세요. 끝나면 알려 주세요." 갱신은 시스템 설정 → 일반 → 소프트웨어 업데이트. 사용권 동의(`sudo xcodebuild -license`)는 사람이 직접 |
| 1 | 그 밖의 실패 | 마지막 메시지를 읽고 원인(네트워크, 여유 공간, 링크나 모르는 앱)을 전합니다. 네트워크 문제면 한 번만 다시 실행합니다. 모르는 앱이나 링크는 지우지 마세요 |
| 그 밖의 숫자 | 중간에 끊김 | 1 처럼 처리 |

`curl` 이 404 로 실패하면 그 버전이 아직 공개되지 않은 것입니다. 다른 주소를 지어내지 말고 사람에게 알리고 멈추세요.

## 2. 상태 확인 / Status

이후 명령에는 앱 경로가 필요합니다. 셸 변수가 유지되지 않는 도구라면 매번 앞의 두 줄을 함께 실행하세요.

```sh
APP="/Applications/SayMore Enhanced.app"; [ -d "$APP" ] || APP="$HOME/Applications/SayMore Enhanced.app"
BIN="$APP/Contents/MacOS/SayMore Enhanced"
plutil -extract SayMoreSetupCLI raw -o - "$APP/Contents/Info.plist"
```

**`true` 가 나올 때만** 아래 명령을 쓰세요. 아니면 옛 버전이라 옵션을 알아듣지 못하고 앱이 그대로 켜집니다. 1단계를 `--replace` 로 다시 할지 사람에게 묻습니다.

```sh
"$BIN" --status
```

```json
{
  "app": { "path": "…", "signatureValid": true, "certificateSigned": true, "running": true },
  "model": "ready",
  "keys": { "elevenlabs": false, "gemini": false },
  "permissions": { "microphone": "needed", "accessibility": "needed", "inputMonitoring": "needed" },
  "engine": "elevenlabs",
  "polish": false
}
```

- 설치 판정: `signatureValid`, `certificateSigned` 가 `true` 이고 `model` 이 `ready`. 서명이 `false` 면 1단계를 다시(`--replace`, 먼저 묻기), 모델이 `missing` 이면 앱을 열고(`open "$APP"`) 메뉴 막대의 진행률이 끝날 때까지 기다리거나 1단계를 다시 실행합니다.
- `permissions` 값은 `allowed`, `needed`, `denied`, `unknown`. **`unknown` 은 판단하지 못한 것**입니다. 허용됐다고 간주하지 말고, 사람에게 앱의 설정 → 권한 화면을 확인해 달라고 하세요.
- `keys` 는 저장 여부만 알려 줍니다(`null` 은 확인 실패). `engine` 이 `elevenlabs` 여도 키가 없으면 로컬로 인식합니다.

## 3. 권한 / Permissions

앱이 꺼져 있으면 `open "$APP" --args --setup` 으로 켜고 5초쯤 기다립니다. `needed` 나 `denied` 인 것만 **하나씩** 요청하고, 사람이 끝냈다고 하면 `--status` 로 확인합니다. 해당하는 줄만 실행하세요.

```sh
"$BIN" --request-permission microphone
```

```sh
"$BIN" --request-permission input-monitoring
```

```sh
"$BIN" --request-permission accessibility
```

종료 코드 6 은 앱이 꺼져 있다는 뜻입니다. 앱을 연 직후에는 요청이 전달되지 않을 수 있으니, 몇 초 뒤에도 창이나 설정 화면이 안 뜨면 한 번 더 요청합니다. 사람에게 부탁하는 문장:

- 마이크: "방금 뜬 창에서 **허용**을 눌러 주세요. 창이 없으면 열린 설정의 마이크 목록에서 SayMore Enhanced 를 켜 주세요."
- 입력 모니터링, 손쉬운 사용: "열린 시스템 설정에서 **SayMore Enhanced** 스위치를 켜 주세요. 암호나 Touch ID 를 물으면 직접 입력해 주세요."
- 문서 폴더: "'문서' 폴더 접근을 묻는 창이 뜨면 **허용**을 눌러 주세요."

**권한 단계가 끝나면 `--status` 값이 모두 `allowed` 여도 앱을 한 번 다시 켭니다.** 켜져 있던 앱에는 새 권한이 적용되지 않았을 수 있습니다. "메뉴 막대에서 SayMore Enhanced 를 종료해 주세요"라고 부탁하고, 종료하면 `open "$APP"` 을 실행한 뒤 `--status` 를 확인합니다. (Always quit and reopen the app once after granting permissions.)

## 4. API 키 (선택) / API keys (optional)

키가 없어도 로컬 인식으로 쓸 수 있습니다. 먼저 아래를 알리고 **원하는지 묻습니다.** 원하지 않으면 건너뜁니다.

- ElevenLabs(받아쓰기): 음성과 키워드가 미국 서버로 전송·보관됩니다. 만 18세 이상, 무료 요금제는 비상업 용도만.
- Gemini(문장 정돈): 받아쓴 글과 키워드가 Google 로 전송됩니다. 무료 등급은 제품 개선에 쓰이거나 사람이 볼 수 있습니다. 만 18세 이상, 업무·개발 용도, 지역 제한. **키를 저장하면 정돈이 켜집니다.**
- 요금과 약관은 [README](https://github.com/winminy/SayMore/blob/enhanced-v0.2.0/enhanced/README.md#api-키-넣기)에 있습니다. 결제 설정은 사람만 합니다.
- 복사한 키는 클립보드 기록 앱에 남거나, 유니버설 클립보드를 켠 경우 다른 Apple 기기에서도 붙여넣을 수 있습니다.

키마다 순서대로 합니다. `--status` 에서 `keys` 가 이미 `true` 인 서비스는 건너뜁니다(저장한 키는 이 명령으로 바꿀 수 없고 앱의 설정 화면에서만 바꿉니다). 먼저 원하는 서비스의 발급 화면을 엽니다.

```sh
open https://elevenlabs.io/app/settings/api-keys
```

```sh
open https://aistudio.google.com/apikey
```

> 열린 화면에서 로그인하고 키를 만든 뒤(ElevenLabs 는 음성 인식 권한만, 크레딧 상한 설정) **복사**만 해 주세요. 저에게 붙여넣지 말고 "복사했어"라고만 알려 주세요. 그동안 다른 것은 복사하지 마세요.

앱이 켜진 상태에서 **방금 복사한 서비스의 한 줄만** 실행합니다.

ElevenLabs:

```sh
"$BIN" --save-key elevenlabs
```

Gemini:

```sh
"$BIN" --save-key gemini
```

저장되면 앱 화면에 "터미널에서 API 키 저장됨" 알림이 뜹니다.

| 종료 코드 | 뜻 | 할 일 |
|---|---|---|
| 0 | 키체인에 저장하고 클립보드를 비움 | `--status` 에서 `keys` 가 `true` 인지 확인 |
| 2 | 명령 인자가 틀림 | 위 명령 그대로 다시 |
| 3 | 클립보드가 그 서비스의 키 모양(ElevenLabs `sk_…`, Gemini `AIza…`·`AQ.…`)이 아님 | 서비스를 확인하고 다시 복사 부탁. 두 회사가 형식을 보장하지는 않으니, 맞는 키인데 거절되면 "앱의 설정 화면 입력칸에 직접 붙여넣고 저장해 주세요" |
| 4 | 이미 저장한 키가 있음. 바꾸지 않음 | 바꾸고 싶다면 사람이 앱의 설정 화면에서 바꿉니다 |
| 5 | 키체인 실패 | 로그인 키체인이 잠겼는지 확인을 부탁하거나 앱의 설정 화면에서 저장하게 합니다 |
| 6 | 앱이 꺼져 있음. 저장하지 않음 | `open "$APP"` 뒤 5초쯤 기다려 다시 |

**0 이 아니면 키가 클립보드에 남아 있습니다.** 사람에게 "다른 글을 아무거나 복사해 덮어 주세요"라고 부탁하세요(설정 화면에 붙여넣을 때는 저장한 뒤에).

저장한 뒤 `--status` 를 확인합니다.

- Gemini 를 저장했는데 `polish` 가 `false` 면 설정 → 문장 정돈을 켜 달라고 합니다.
- ElevenLabs 를 저장했는데 `engine` 이 `local` 이면 이전에 로컬을 고른 것입니다. ElevenLabs 를 원하는지 묻고, 원하면 설정 → 받아쓰기 엔진에서 바꿔 달라고 합니다.

키를 처음 쓸 때 키체인 승인 창이 뜨면 "**항상 허용**을 눌러 주세요"라고 부탁합니다.

## 5. 마지막 확인 / Verify

`--status` 를 다시 실행해 서명·모델·권한 세 가지를 확인하고 사람에게 부탁합니다.

> 메모 앱처럼 글을 쓸 곳을 클릭하고, **오른쪽 ⌘ + 오른쪽 ⌥** 를 누른 채 한 문장 말한 뒤 떼어 주세요. 글이 들어왔나요?

상태 값만으로 성공이라고 하지 말고 사람의 답을 확인하세요. 끝으로 알립니다: 진단용 최근 녹음·글 10건이 기본으로 맥에 저장되며 설정 → 고급 설정에서 끌 수 있습니다. 원래 SayMore 와는 기본 단축키가 겹칩니다. 남은 일(건너뛴 키, `unknown` 권한)이 있으면 그대로 적어 주세요.
