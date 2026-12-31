#!/bin/bash
# SayMore Enhanced 공개판 제거. '문서/SayMore' 의 회의 기록은 남긴다.
set -euo pipefail

SYSTEM_APPS=/Applications
NAME="SayMore Enhanced"
BUNDLE_ID=com.saymore.enhanced
# 공개 전 비공개 빌드의 식별자 모양.
OLD_IDS="com.*.saymoreenhanced"
CERT="SayMore Enhanced Local Dev"

say() { printf '%s\n' "$*"; }
die() { printf '\n제거를 멈췄습니다. %s\n' "$*" >&2; exit 1; }
ask() { local answer; printf '%s ' "$1"; IFS= read -r answer || die "입력을 받지 못했습니다."; REPLY=$answer; }

main() {
  [ "$(id -u)" != 0 ] || die "sudo 없이 실행하세요."
  case "${HOME:-}" in /?*) ;; *) die "HOME 폴더를 알 수 없습니다." ;; esac
  local apps=${SAYMORE_APP_DIR:-} support=${SAYMORE_SUPPORT_DIR:-$HOME/Library/Application Support/$NAME}
  # 지우는 지원 폴더는 이름이 정확히 맞는 전체 경로만 허용한다.
  case "$support" in /?*/"$NAME") ;; *) die "지원 폴더 경로가 이상합니다: $support" ;; esac
  case "$apps" in "" | /?*) ;; *) die "앱 폴더는 전체 경로여야 합니다." ;; esac

  say "SayMore Enhanced 를 제거합니다. 앱, 모델과 설정, 저장한 API 키, 권한 설정을 지웁니다."
  say "'문서/SayMore' 의 회의 기록과 맥락 파일은 남깁니다."
  ask "계속하려면 '제거' 를 입력하세요:"
  [ "$REPLY" = 제거 ] || die "아무것도 지우지 않았습니다."

  while [ -n "$(lsappinfo find "bundleid=$BUNDLE_ID" 2>/dev/null)" ]; do
    ask "SayMore Enhanced 가 켜져 있습니다. 메뉴 막대에서 종료한 뒤 Enter 를 누르세요."
  done

  local dir id old=""
  for dir in ${apps:+"$apps"} "$SYSTEM_APPS" "$HOME/Applications"; do
    [ -d "$dir/$NAME.app" ] && [ ! -L "$dir/$NAME.app" ] || continue
    id=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$dir/$NAME.app/Contents/Info.plist" 2>/dev/null || :)
    if [ "$id" = "$BUNDLE_ID" ]; then
      rm -rf "${dir:?}/${NAME:?}.app"
      say "앱 삭제: $dir/$NAME.app"
    else
      case "$id" in $OLD_IDS) old=1 ;; esac
      say "다른 앱이라 남깁니다: $dir/$NAME.app"
    fi
  done

  if [ -n "$old" ]; then
    say "예전 비공개 앱이 같은 지원 폴더와 인증서를 쓰므로 둘 다 남깁니다."
  elif [ -d "$support" ]; then
    rm -rf "${support:?}"
    say "지원 폴더 삭제: $support"
  fi

  local account service
  for account in elevenlabs-api-key gemini-api-key; do
    if security delete-generic-password -s "$BUNDLE_ID" -a "$account" >/dev/null 2>&1; then say "저장한 키 삭제: $account"; fi
  done
  for service in Microphone ListenEvent Accessibility; do
    tccutil reset "$service" "$BUNDLE_ID" >/dev/null 2>&1 || say "권한 목록에서 직접 지워 주세요: $service"
  done

  local identity
  identity=$(security find-identity -p codesigning |
    awk -F '"' -v name="$CERT" '$2 == name && !found { split($1, a, " "); print a[2]; found = 1 }')
  if [ -z "$old" ] && [ -n "$identity" ]; then
    say "서명 인증서 '$CERT' 가 있습니다. 직접 빌드할 때도 쓰는 인증서입니다."
    ask "인증서도 지우려면 y 를 입력하세요. 그냥 Enter 를 누르면 남깁니다:"
    if [ "$REPLY" = y ]; then security delete-identity -Z "$identity" >/dev/null && say "인증서 삭제"; fi
  fi
  say "제거가 끝났습니다. 로그인 항목에 남아 있으면 시스템 설정 → 일반 → 로그인 항목에서 지우세요."
}

main "$@"
