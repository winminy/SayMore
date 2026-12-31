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

say() { printf '%s\n' "$*"; }
die() { printf '\n설치를 멈췄습니다. %s\n' "$*" >&2; exit 1; }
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

wait_until_closed() {
  while [ -n "$(lsappinfo find "bundleid=$BUNDLE_ID" 2>/dev/null)" ] ||
    { [ -n "$OLD_FOUND" ] && [ -n "$(lsappinfo find "bundleid=$OLD_FOUND" 2>/dev/null)" ]; }; do
    ask "SayMore Enhanced 가 켜져 있습니다. 메뉴 막대에서 종료한 뒤 Enter 를 누르세요."
  done
}

main() {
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
  if [ -n "$old" ]; then
    say ""
    say "예전 비공개 SayMore Enhanced 가 있습니다: $old"
    say "교체하면 그 앱 대신 공개판을 씁니다. 모델과 설정은 그대로 두고, 권한과 API 키는 다시 넣어야 합니다."
    ask "교체하려면 '교체' 를 입력하세요. 그냥 Enter 를 누르면 그만둡니다:"
    [ "$REPLY" = 교체 ] || die "아무것도 바꾸지 않았습니다."
  fi
  if [ -e "$SYSTEM_APPS/SayMore.app" ]; then
    say "원래 SayMore 는 그대로 둡니다. 기본 단축키가 겹치고 '문서/SayMore' 폴더를 함께 씁니다."
  fi
  ask "계속하려면 Enter, 그만두려면 Ctrl+C 를 누르세요."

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
  local sdk
  while ! sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || ! xcrun --find swiftc >/dev/null 2>&1; do
    say "      창이 뜨면 '설치' 를 누르세요."
    xcode-select --install >/dev/null 2>&1 || :
    ask "      설치가 끝나면 Enter 를 누르세요."
  done
  [ "${sdk%%.*}" -ge 26 ] ||
    die "개발 도구가 오래됐습니다(SDK $sdk). 시스템 설정 → 일반 → 소프트웨어 업데이트에서 'Command Line Tools' 를 갱신한 뒤 다시 실행하세요."

  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  WORK=$(mktemp -d "${TMPDIR:-/tmp}/saymore-install.XXXXXX")

  say "[3/6] 서명 인증서 준비"
  say "      'codesign 이 키를 사용하려고 합니다' 창이 뜨면"
  say "      맥 로그인 암호를 넣고 '항상 허용' 을 누르세요."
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
  chmod 700 "$support"
  install_uv "$support"
  prepare_model "$built" "$support" || die "모델을 준비하지 못했습니다. 다시 실행하면 받은 곳부터 이어집니다."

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
  open "$TARGET" --args --setup || say "앱을 직접 열어 주세요: $TARGET"
  finish
}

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
  security import "$WORK/key.pem" -k "$keychain" -T /usr/bin/codesign >/dev/null || die "키체인에 키를 넣지 못했습니다."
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
  printf '' | /bin/sh "$1/Contents/Resources/engine/bootstrap.sh" "$2" | awk '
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

설치가 끝났습니다. 앱 설정 화면이 열립니다.

1. 권한: "권한" 항목에서 마이크, 입력 모니터링, 손쉬운 사용의
   "설정 열기"를 누르고 스위치를 켜세요. 끝나면 앱을 종료하고 다시 여세요.
2. 받아쓰기 키(선택): https://elevenlabs.io/app/settings/api-keys
   가입 → 키 만들기(음성 인식 권한만, 크레딧 상한 설정) → 앱에 붙여넣고 저장
3. 문장 정돈 키(선택): https://aistudio.google.com/apikey
   로그인 → Create API key → 앱에 붙여넣고 저장
키를 넣지 않아도 로컬 인식으로 바로 쓸 수 있습니다.
업데이트 뒤 키체인 창이 뜨면 "항상 허용"을 누르세요.
사용: 오른쪽 ⌘ + 오른쪽 ⌥ 를 누른 채 말하고 떼세요.
TEXT
}

main "$@"
