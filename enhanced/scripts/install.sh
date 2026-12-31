#!/bin/bash
# SayMore Enhanced 설치. 이 맥에서 소스를 빌드하고 이 맥에서 만든 인증서로 서명한다. sudo는 쓰지 않는다.
# 전체를 main에 담아, 내려받다가 잘린 파일은 아무것도 실행하지 않는다.
set -euo pipefail

REPO=https://github.com/winminy/SayMore.git
# 릴리스에 올리는 사본에만 40자 커밋 해시를 적는다. 방법은 README의 "릴리스 만들기"에 있다.
COMMIT=RELEASE_COMMIT
UV_VERSION=0.11.16
UV_SHA256=2b25be1af546be330b340b0a76b99f989daa6d92678fdffb87438e661e9d88fb
SYSTEM_APPS=/Applications
NAME="SayMore Enhanced"
BUNDLE_ID=com.saymore.enhanced
# 공개 전 비공개 빌드의 식별자. 가운데 이름은 빌드마다 달라 모양으로만 찾는다.
OLD_IDS="com.*.saymoreenhanced"
CERT="SayMore Enhanced Local Dev"

WORK="" STAGE="" TARGET="" BACKUP="" DONE="" OLD_FOUND=""
# --no-input: 터미널에서 아무것도 묻지 않는다. --replace: 이미 있는 앱을 바꿔도 된다.
NO_INPUT="" REPLACE=""
# --no-input 일 때 사람에게 넘길 일이 있으면 이 종료 코드로 끝낸다. 그 밖의 실패는 1.
EXIT_EXISTS=10 EXIT_RUNNING=11 EXIT_TOOLS=12

say() { printf '%s\n' "$*"; }
die() { printf '\n설치를 멈췄습니다. %s\n' "$*" >&2; exit 1; }
stop() { local code=$1; shift; printf '\n설치를 멈췄습니다. %s\n' "$*" >&2; exit "$code"; }
ask() { local answer; printf '%s ' "$1"; IFS= read -r answer || die "입력을 받지 못했습니다."; REPLY=$answer; }
bundle_id() { /usr/bin/plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null || :; }

# 여기서 지우는 것은 이번 실행이 만든 것뿐이다. ${변수:?}는 값이 비면 지우기 전에 멈춘다.
cleanup() {
  # 교체하다 멈추면 옮겨 둔 앱을 제자리에 돌려놓는다.
  if [ -z "$DONE" ] && [ -n "$BACKUP" ] && [ -d "$BACKUP" ]; then
    if [ -e "${TARGET:?}" ]; then rm -rf "${TARGET:?}"; fi
    mv "$BACKUP" "$TARGET" && say "이전 앱을 되돌려 놓았습니다."
  fi
  if [ -n "$STAGE" ] && [ -d "$STAGE" ]; then rm -rf "${STAGE:?}"; fi
  if [ -n "$WORK" ] && [ -d "$WORK" ]; then rm -rf "${WORK:?}"; fi
}

# 강제 종료된 지난 실행이 남긴 것 가운데 이 설치기가 만든 것이 분명한 것만 지운다. 잠금을 잡은 뒤에만 부른다.
remove_leftovers() {
  local path
  for path in "${TMPDIR:-/tmp}"/saymore-install.??????; do
    [ -d "$path" ] && [ ! -L "$path" ] && [ -O "$path" ] && [ -f "$path/.saymore-install" ] || continue
    rm -rf "${path:?}"
  done
  for path in "$1/.$NAME.new."*; do
    [ -d "$path" ] && [ ! -L "$path" ] && [[ ${path##*.} =~ ^[0-9]+$ ]] || continue
    rm -rf "${path:?}"
  done
}

app_running() {
  [ -n "$(lsappinfo find "bundleid=$BUNDLE_ID" 2>/dev/null)" ] ||
    { [ -n "$OLD_FOUND" ] && [ -n "$(lsappinfo find "bundleid=$OLD_FOUND" 2>/dev/null)" ]; }
}

wait_until_closed() {
  while app_running; do
    [ -z "$NO_INPUT" ] ||
      stop "$EXIT_RUNNING" "SayMore Enhanced 가 켜져 있습니다. 메뉴 막대에서 종료한 뒤 다시 실행하세요. (Quit the app, then run again.)"
    ask "SayMore Enhanced 가 켜져 있습니다. 메뉴 막대에서 종료한 뒤 Enter 를 누르세요."
  done
}

main() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --no-input) NO_INPUT=1 ;;
      --replace) REPLACE=1 ;;
      *) die "모르는 옵션입니다: $arg (--no-input, --replace)" ;;
    esac
  done
  # 하위 명령이 터미널 입력을 기다리지 못하게 한다.
  if [ -n "$NO_INPUT" ]; then exec </dev/null; export GIT_TERMINAL_PROMPT=0; fi
  [ "$(id -u)" != 0 ] || die "sudo 없이 실행하세요."
  case "${HOME:-}" in /?*) ;; *) die "HOME 폴더를 알 수 없습니다." ;; esac
  local apps=${SAYMORE_APP_DIR:-} support=${SAYMORE_SUPPORT_DIR:-$HOME/Library/Application Support/$NAME}
  case "$support" in /?*) ;; *) die "지원 폴더는 전체 경로여야 합니다." ;; esac
  case "$apps" in "" | /?*) ;; *) die "앱 폴더는 전체 경로여야 합니다." ;; esac
  [[ $COMMIT =~ ^[0-9a-f]{40}$ ]] || die "릴리스에 올린 install.sh 로 실행하세요. (커밋 해시가 없습니다)"

  # 이미 설치한 앱을 찾는다. 모르는 앱은 건드리지 않는다.
  local dir id found="" old=""
  for dir in ${apps:+"$apps"} "$SYSTEM_APPS" "$HOME/Applications"; do
    [ -e "$dir/$NAME.app" ] || [ -L "$dir/$NAME.app" ] || continue
    [ ! -L "$dir/$NAME.app" ] || die "$dir/$NAME.app 이 바로 가기(링크)입니다. 직접 정리한 뒤 다시 실행하세요."
    id=$(bundle_id "$dir/$NAME.app")
    case "$id" in
      "$BUNDLE_ID") ;;
      $OLD_IDS) old="$dir/$NAME.app" OLD_FOUND=$id ;;
      *) die "$dir/$NAME.app 은 이 설치기가 만든 앱이 아닙니다. 이름을 바꾸거나 옮긴 뒤 다시 실행하세요." ;;
    esac
    # 앱 폴더를 지정했으면 그곳만 바꾼다.
    if [ -z "$found" ] && { [ -z "$apps" ] || [ "$dir" = "$apps" ]; }; then found=$dir; fi
  done
  if [ -z "$apps" ]; then
    if [ -n "$found" ]; then apps=$found
    elif [ -w "$SYSTEM_APPS" ]; then apps=$SYSTEM_APPS
    else apps=$HOME/Applications
    fi
  fi

  say "SayMore Enhanced 를 설치합니다. 1.2GB 안팎을 내려받고, 개발 도구가 없으면 더 받습니다."
  say "설치 위치: $apps/$NAME.app"
  if [ -n "$NO_INPUT" ]; then
    if [ -z "$REPLACE" ] && { [ -n "$found" ] || [ -n "$old" ]; }; then
      stop "$EXIT_EXISTS" "이미 설치한 앱이 있어 바꾸지 않았습니다: ${old:-$found/$NAME.app}
바꾸려면 사용자에게 확인한 뒤 --replace 를 붙이세요. (An app already exists. Ask the user, then add --replace.)"
    fi
    # 빌드하기 전에 알려 준다. 끝에서도 다시 확인한다.
    wait_until_closed
  fi
  if [ -n "$old" ]; then
    say ""
    say "예전 비공개 SayMore Enhanced 가 있습니다: $old"
    say "교체하면 그 앱 대신 공개판을 씁니다. 모델과 설정은 그대로 두고, 권한과 API 키는 다시 넣어야 합니다."
    if [ -z "$REPLACE" ]; then
      ask "교체하려면 '교체'(replace) 를 입력하세요. 그냥 Enter 를 누르면 그만둡니다:"
      case "$REPLY" in 교체 | replace) ;; *) die "아무것도 바꾸지 않았습니다." ;; esac
    fi
  fi
  if [ -e "$SYSTEM_APPS/SayMore.app" ]; then
    say "원래 SayMore 는 그대로 둡니다. 기본 단축키가 겹치고 '문서/SayMore' 폴더를 함께 씁니다."
  fi
  [ -n "$NO_INPUT" ] || ask "계속하려면 Enter, 그만두려면 Ctrl+C 를 누르세요. (Enter to continue, Ctrl+C to quit)"

  say "[1/6] 맥 확인"
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || die "Apple Silicon(M1 이상) 맥이 필요합니다."
  local os major minor need=10 free
  os=$(sw_vers -productVersion)
  IFS=. read -r major minor _ <<<"$os"
  [ "$major" -gt 15 ] || { [ "$major" -eq 15 ] && [ "${minor:-0}" -ge 6 ]; } ||
    die "macOS 15.6 이상이 필요합니다. 지금은 $os 입니다."
  [ ! -f "$support/models/Qwen3-ASR-0.6B-8bit/model.safetensors" ] || need=3
  free=$(df -Pk "$HOME" | awk 'NR == 2 { print int($4 / 1048576) }')
  [ "$free" -ge "$need" ] || die "여유 공간이 ${need}GB 이상 필요합니다. 지금은 ${free}GB 입니다."
  mkdir -p "$apps"
  [ -w "$apps" ] || die "$apps 에 쓸 수 없습니다. 관리자 계정에서 실행하세요."

  say "[2/6] 개발 도구 확인"
  local sdk problem tries=0
  while ! sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || ! xcrun --find swiftc >/dev/null 2>&1; do
    # 설치로 풀리지 않는 실패는 되풀이하지 않고 이유를 보여준다.
    problem=$(xcrun --sdk macosx --find swiftc 2>&1 >/dev/null || :)
    case "$problem" in *license*) stop "$([ -n "$NO_INPUT" ] && echo "$EXIT_TOOLS" || echo 1)" "Xcode 사용권에 동의해야 합니다. 터미널에서 'sudo xcodebuild -license' 를 실행한 뒤 다시 실행하세요." ;; esac
    [ "$tries" -lt 3 ] || die "개발 도구를 쓸 수 없습니다. $problem"
    tries=$((tries + 1))
    say "      창이 뜨면 '설치' 를 누르세요."
    xcode-select --install >/dev/null 2>&1 || :
    [ -z "$NO_INPUT" ] ||
      stop "$EXIT_TOOLS" "개발 도구(Command Line Tools)가 필요합니다. 화면의 설치 창에서 '설치' 를 누르고, 끝나면 다시 실행하세요. (Finish the Command Line Tools install, then run again.)"
    ask "      설치가 끝나면 Enter 를 누르세요."
  done
  [ "${sdk%%.*}" -ge 26 ] ||
    stop "$([ -n "$NO_INPUT" ] && echo "$EXIT_TOOLS" || echo 1)" "개발 도구가 오래됐습니다(SDK $sdk). 시스템 설정 → 일반 → 소프트웨어 업데이트에서 'Command Line Tools' 를 갱신한 뒤 다시 실행하세요."

  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # 동시에 두 번 실행하면 서로의 앱을 지울 수 있다. 홈 폴더에 거는 잠금은 파일을 만들지 않고,
  # 설치가 어떻게 끝나든 커널이 풀어 준다.
  exec 9<"$HOME"
  # 잠금은 셸이 연 9번에 걸리므로 perl 이 끝나도 남는다. 예전 macOS 의 lockf 는 번호를 못 받을 수 있다.
  lock_fd 9 || die "다른 SayMore 설치가 진행 중입니다. 끝난 뒤 다시 실행하세요."
  remove_leftovers "$apps"
  WORK=$(mktemp -d "${TMPDIR:-/tmp}/saymore-install.XXXXXX")
  : >"$WORK/.saymore-install"

  say "[3/6] 서명 인증서 준비"
  say "      'codesign 이 키를 사용하려고 합니다' 창이 뜨면"
  say "      맥 로그인 암호를 넣고 '항상 허용' 을 누르세요."
  say "      (If macOS asks about codesign, enter your login password and click Always Allow.)"
  say "      이 인증서는 이 맥에서만 씁니다. SayMore 를 쓰지 않게 되면 제거할 때 함께 지우세요."
  say "      남겨 두면 이 계정의 다른 프로그램이 이 인증서로 서명해 SayMore 의 권한을 이어받을 수 있습니다."
  local identity
  identity=$(find_identity)
  [ -n "$identity" ] || { make_certificate; identity=$(find_identity); }
  [ -n "$identity" ] || die "서명 인증서를 만들지 못했습니다."
  cp /usr/bin/true "$WORK/probe"
  codesign --force --identifier "$BUNDLE_ID" --sign "$identity" "$WORK/probe" 2>"$WORK/sign.log" || {
    cat "$WORK/sign.log" >&2
    die "서명하지 못했습니다."
  }
  require_certificate "$WORK/probe"

  say "[4/6] 소스 받기와 앱 빌드 (몇 분 걸립니다)"
  unset GIT_DIR GIT_WORK_TREE
  git init -q "$WORK/src"
  git -C "$WORK/src" fetch -q --depth 1 "$REPO" "$COMMIT" || die "소스를 받지 못했습니다."
  git -C "$WORK/src" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$WORK/src" rev-parse HEAD)" = "$COMMIT" ] || die "받은 소스의 커밋이 다릅니다."
  local built="$WORK/src/enhanced/build/$NAME.app"
  env -u SAYMORE_MODULE_CACHE SAYMORE_SIGN_IDENTITY="$identity" sh "$WORK/src/enhanced/scripts/build.sh" >"$WORK/build.log" 2>&1 || {
    tail -n 30 "$WORK/build.log" >&2
    die "앱을 빌드하지 못했습니다."
  }
  [ "$(bundle_id "$built")" = "$BUNDLE_ID" ] || die "빌드한 앱의 식별자가 다릅니다."
  require_certificate "$built"

  say "[5/6] 로컬 인식 모델 준비 (약 1GB)"
  mkdir -p "$support"
  # 바로 가기면 가리키는 폴더의 권한이 바뀌므로 그대로 둔다.
  if [ -L "$support" ]; then say "      지원 폴더가 바로 가기(링크)라 권한은 바꾸지 않습니다."; else chmod 700 "$support"; fi
  # 제거 스크립트는 이 표시나 공개판 앱이 있을 때만 지운다.
  : >"$support/.installed-by-enhanced"
  install_uv "$support"
  prepare_model "$built" "$support" || die "모델을 준비하지 못했습니다. 다시 실행하면 다 받은 파일은 다시 받지 않고, 받다 만 파일은 처음부터 받습니다."

  say "[6/6] 앱 설치와 실행"
  wait_until_closed
  TARGET="$apps/$NAME.app"
  STAGE="$apps/.$NAME.new.$$"
  [ ! -e "$STAGE" ] || { STAGE=""; die "$apps/.$NAME.new.$$ 가 이미 있습니다."; }
  ditto "$built" "$STAGE"
  codesign --verify --deep --strict "$STAGE" || die "복사한 앱의 서명이 맞지 않습니다."
  if [ -e "$TARGET" ]; then
    local previous="$apps/$NAME (이전 $(date +%Y%m%d-%H%M%S)).app"
    [ ! -e "$previous" ] || die "$previous 가 이미 있습니다."
    BACKUP=$previous
    mv "$TARGET" "$BACKUP"
  fi
  mv "$STAGE" "$TARGET"
  codesign --verify --deep --strict "$TARGET" || die "설치한 앱의 서명이 맞지 않습니다."
  DONE=1
  if [ -n "$BACKUP" ]; then
    # 직접 만들지 않은 비공개 앱은 남긴다. 같은 공개판의 옛 빌드만 지운다.
    if [ "$(bundle_id "$BACKUP")" = "$BUNDLE_ID" ]; then rm -rf "${BACKUP:?}"; else say "예전 앱은 남겨 두었습니다: $BACKUP"; fi
  fi
  # 이전 실행이 교체 도중 강제 종료돼 남긴 공개판 사본. 새 앱을 확인한 뒤에만 지운다.
  local leftover
  for leftover in "$apps/$NAME (이전 "????????-??????").app"; do
    [ -d "$leftover" ] && [ ! -L "$leftover" ] && [ "$(bundle_id "$leftover")" = "$BUNDLE_ID" ] || continue
    rm -rf "${leftover:?}"
  done
  open "$TARGET" --args --setup 9<&- || say "앱을 직접 열어 주세요: $TARGET"
  finish
}

lock_fd() { /usr/bin/perl -MFcntl=:flock -e 'open(my $h, "<&=", $ARGV[0]) or exit 1; flock($h, LOCK_EX | LOCK_NB) or exit 1' "$1"; }

find_identity() {
  security find-identity -p codesigning |
    awk -F '"' -v name="$CERT" '$2 == name && !found { split($1, a, " "); print a[2]; found = 1 }'
}

make_certificate() {
  local keychain
  keychain=$(security login-keychain | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')
  [ -f "$keychain" ] || die "로그인 키체인을 찾지 못했습니다."
  cat >"$WORK/cert.cnf" <<CNF
[req]
distinguished_name = name
x509_extensions = ext
prompt = no
[name]
CN = $CERT
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
  # 개인 키 파일은 이 계정만 읽을 수 있는 임시 폴더에 두고 넣자마자 지운다.
  (umask 077 && /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null) || die "인증서를 만들지 못했습니다."
  security import "$WORK/key.pem" -k "$keychain" -x -T /usr/bin/codesign >/dev/null || die "키체인에 키를 넣지 못했습니다."
  rm -f "${WORK:?}/key.pem"
  security import "$WORK/cert.pem" -k "$keychain" >/dev/null || die "키체인에 인증서를 넣지 못했습니다."
}

# 인증서 조건이 없으면 업데이트 때마다 권한이 풀리므로 설치하지 않는다.
require_certificate() {
  local requirement
  requirement=$(codesign -d -r- "$1" 2>/dev/null) || die "서명을 확인하지 못했습니다."
  case "$requirement" in *certificate*) ;; *) die "인증서로 서명되지 않았습니다." ;; esac
}

install_uv() {
  local bin="$1/bin"
  case "$("$bin/uv" --version 2>/dev/null || :)" in "uv $UV_VERSION" | "uv $UV_VERSION "*) return 0 ;; esac
  curl -fsSL --proto '=https' -o "$WORK/uv.tar.gz" \
    "https://github.com/astral-sh/uv/releases/download/$UV_VERSION/uv-aarch64-apple-darwin.tar.gz" ||
    die "uv 를 받지 못했습니다."
  [ "$(shasum -a 256 "$WORK/uv.tar.gz" | cut -d ' ' -f 1)" = "$UV_SHA256" ] || die "받은 uv 파일이 다릅니다."
  mkdir -p "$WORK/uv" "$bin"
  tar -xzf "$WORK/uv.tar.gz" -C "$WORK/uv"
  mv -f "$WORK/uv/uv-aarch64-apple-darwin/uv" "$bin/uv"
}

# 입력이 없으면 엔진은 환경과 모델만 준비하고 끝난다.
prepare_model() {
  # 소수점이 쉼표인 로캘의 awk 는 0.68 을 0 으로 읽는다.
  printf '' | /bin/sh "$1/Contents/Resources/engine/bootstrap.sh" "$2" | LC_ALL=C awk '
    function text() { sub(/^[^:]*: "/, ""); sub(/"}$/, ""); return $0 }
    /^[{]"progress": / {
      split($0, a, ": "); p = int(a[2] * 100)
      if (shown && p == last) next
      last = p; shown = 1; bar = ""
      for (i = 0; i < 10; i++) bar = bar (i * 10 < p ? "█" : "░")
      printf "\r      %s %d%%", bar, p; fflush(); next
    }
    /^[{]"status": / { print "      " text(); fflush(); next }
    /^[{]"error": / { print "\n      " text(); next }
    /^[{]"installed": true/ { ok = 1 }
    END { if (shown) print ""; exit !ok }'
}

finish() {
  cat <<'TEXT'

설치가 끝났습니다. 앱 설정 화면이 열립니다. (Done. Settings will open.)

1. 권한: "권한" 항목에서 마이크, 입력 모니터링, 손쉬운 사용의
   "설정 열기"를 누르고 스위치를 켜세요. 끝나면 앱을 종료하고 다시 여세요.
   '문서' 폴더 접근을 묻는 창이 뜨면 허용하세요.
   (Turn on Microphone, Input Monitoring and Accessibility, allow Documents access, then reopen.)
2. 받아쓰기 키(선택): https://elevenlabs.io/app/settings/api-keys
   가입 → 키 만들기(음성 인식 권한만, 크레딧 상한 설정) → 앱에 붙여넣고 저장
   만 18세 이상. 무료 요금제는 비상업 용도만 되고 월 1만 크레딧입니다.
   (Optional. 18+. The free plan is non-commercial only, 10k credits a month.)
3. 문장 정돈 키(선택): https://aistudio.google.com/apikey
   로그인 → Create API key → 앱에 붙여넣고 저장
   만 18세 이상, 업무·개발 용도. 사용할 수 있는 지역이 정해져 있습니다.
   유료로 쓰려면 본인 결제 계정에 연결하고 https://aistudio.google.com/spend 에서
   프로젝트 월 상한을 10달러로 거세요. 자세한 내용은 README 에 있습니다.
   (Optional. 18+, professional use, region limits. If you pay, use your own billing
   account and set a $10 monthly project cap at the spend page above.)
키를 넣지 않아도 로컬 인식으로 바로 쓸 수 있습니다. (Works locally without keys.)
업데이트 뒤 키체인 창이 뜨면 "항상 허용"을 누르세요.
사용: 오른쪽 ⌘ + 오른쪽 ⌥ 를 누른 채 말하고 떼세요. (Hold right ⌘ + right ⌥ and speak.)
TEXT
}

main "$@"
