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
bundle_id() { /usr/bin/plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null || :; }

main() {
  [ "$(id -u)" != 0 ] || die "sudo 없이 실행하세요."
  case "${HOME:-}" in /?*) ;; *) die "HOME 폴더를 알 수 없습니다." ;; esac
  local apps=${SAYMORE_APP_DIR:-} support=${SAYMORE_SUPPORT_DIR:-$HOME/Library/Application Support/$NAME}
  # 지우는 지원 폴더는 이름이 정확히 맞는 전체 경로만 허용한다.
  case "$support" in /?*/"$NAME") ;; *) die "지원 폴더 경로가 이상합니다: $support" ;; esac
  case "$apps" in "" | /?*) ;; *) die "앱 폴더는 전체 경로여야 합니다." ;; esac

  # 이름이나 바로 가기와 관계없이 식별자로 알아본다.
  local dir app id old="" installed=""
  for dir in ${apps:+"$apps"} "$SYSTEM_APPS" "$HOME/Applications"; do
    for app in "$dir"/*.app; do
      id=$(bundle_id "$app")
      case "$id" in
        "$BUNDLE_ID") installed=1 ;;
        $OLD_IDS) old=$app ;;
      esac
    done
  done
  [ ! -f "$support/.installed-by-enhanced" ] || installed=1
  if [ -z "$installed" ]; then
    say "공개판 SayMore Enhanced 를 설치한 흔적이 없어 아무것도 지우지 않았습니다."
    say "(No public SayMore Enhanced install found. Nothing was removed.)"
    return 0
  fi

  say "SayMore Enhanced 를 제거합니다. 앱, 저장한 API 키, 권한 설정을 지웁니다."
  say "설정과 모델이 있는 지원 폴더는 따로 묻습니다. '문서/SayMore' 의 회의 기록은 남깁니다."
  say "(Removes the app, saved API keys and permissions. Asks separately about app data.)"
  ask "계속하려면 '제거'(remove) 를 입력하세요:"
  case "$REPLY" in 제거 | remove) ;; *) die "아무것도 지우지 않았습니다." ;; esac

  while [ -n "$(lsappinfo find "bundleid=$BUNDLE_ID" 2>/dev/null)" ]; do
    ask "SayMore Enhanced 가 켜져 있습니다. 메뉴 막대에서 종료한 뒤 Enter 를 누르세요."
  done

  for dir in ${apps:+"$apps"} "$SYSTEM_APPS" "$HOME/Applications"; do
    app="$dir/$NAME.app"
    [ -e "$app" ] || [ -L "$app" ] || continue
    if [ ! -L "$app" ] && [ "$(bundle_id "$app")" = "$BUNDLE_ID" ]; then
      rm -rf "${dir:?}/${NAME:?}.app"
      say "앱 삭제: $app"
    else
      say "다른 앱이거나 바로 가기라 남깁니다: $app"
    fi
  done

  local account service
  for account in elevenlabs-api-key gemini-api-key; do
    if security delete-generic-password -s "$BUNDLE_ID" -a "$account" >/dev/null 2>&1; then say "저장한 키 삭제: $account"; fi
  done
  for service in Microphone ListenEvent Accessibility; do
    tccutil reset "$service" "$BUNDLE_ID" >/dev/null 2>&1 || say "권한 목록에서 직접 지워 주세요: $service"
  done

  if [ -n "$old" ]; then
    say "예전 비공개 앱이 있어 함께 쓰는 지원 폴더와 인증서는 남깁니다: $old"
  else
    remove_support "$support"
    remove_certificate
  fi
  say "제거가 끝났습니다. 로그인 항목에 남아 있으면 시스템 설정 → 일반 → 로그인 항목에서 지우세요."
}

remove_support() {
  local support=$1
  [ -d "$support" ] || return 0
  say ""
  say "지원 폴더가 남아 있습니다($(du -shL "$support" 2>/dev/null | cut -f 1 | tr -d ' ')): $support"
  say "설정, 받은 모델과 Python 실행 환경, 진단용 최근 받아쓰기의 녹음과 글이 들어 있습니다."
  say "직접 빌드한 다른 SayMore Enhanced 가 있다면 이 폴더를 함께 씁니다."
  say "(App data: settings, models, and recent dictation audio and text.)"
  ask "지원 폴더도 지우려면 y 를 입력하세요. 그냥 Enter 를 누르면 남깁니다 (y to delete):"
  case "$REPLY" in y | Y | yes) ;; *) say "지원 폴더를 남겼습니다."; return 0 ;; esac
  if [ -L "$support" ]; then
    say "지원 폴더가 바로 가기(링크)라 지우지 않았습니다. 가리키는 폴더를 직접 지우세요: $(readlink "$support")"
  else
    rm -rf "${support:?}"
    say "지원 폴더 삭제: $support"
  fi
}

remove_certificate() {
  local identity
  identity=$(security find-identity -p codesigning |
    awk -F '"' -v name="$CERT" '$2 == name && !found { split($1, a, " "); print a[2]; found = 1 }')
  [ -n "$identity" ] || return 0
  say ""
  say "서명 인증서 '$CERT' 가 있습니다. 이 맥에서만 쓰는 인증서이고 직접 빌드할 때도 씁니다."
  say "다시 설치하거나 직접 빌드하지 않을 거라면 지우세요. 남겨 두면 이 계정의 다른 프로그램이"
  say "이 인증서로 서명해 SayMore 의 마이크·손쉬운 사용 권한을 이어받을 수 있습니다."
  ask "인증서도 지우려면 y 를 입력하세요. 그냥 Enter 를 누르면 남깁니다 (y to delete):"
  case "$REPLY" in y | Y | yes) security delete-identity -Z "$identity" >/dev/null && say "인증서 삭제" ;; esac
}

main "$@"
