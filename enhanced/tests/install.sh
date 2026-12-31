#!/bin/sh
# 설치와 제거 스크립트를 가짜 명령과 임시 폴더로 검사한다. 실제 키체인, /Applications, 네트워크에 닿지 않는다.
set -eu
cd "$(dirname "$0")/.."
src=$PWD
T=$(mktemp -d "${TMPDIR:-/tmp}/install-check.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
NAME="SayMore Enhanced"
HEAD=0123456789012345678901234567890123456789

# ---- 가짜 명령 ----
mkdir -p "$T/fake" "$T/uvpkg/uv-aarch64-apple-darwin"
fake() { printf '#!/bin/sh\necho "%s $*" >>"$STATE/log"\n' "$1" >"$T/fake/$1"; cat >>"$T/fake/$1"; chmod +x "$T/fake/$1"; }
fake sysctl <<'F'
echo 1
F
fake sw_vers <<'F'
echo "${FAKE_OS:-15.6}"
F
fake df <<'F'
printf 'h\nd 1 1 %s 1%% /\n' $((${FAKE_FREE_GB:-50} * 1048576))
F
fake xcrun <<'F'
case "$*" in *--show-sdk-version) echo "${FAKE_SDK:-26.0}" ;; *) echo /fake/swiftc ;; esac
F
fake xcode-select <<'F'
F
fake open <<'F'
F
fake tccutil <<'F'
F
fake lsappinfo <<'F'
case "$*" in *com.saymore.enhanced) if [ -f "$STATE/running" ]; then mv "$STATE/running" "$STATE/was-running"; echo ASN:1; fi ;; esac
F
fake security <<'F'
case "$1" in
  find-identity) if [ -f "$STATE/identity" ]; then echo '  1) ABCDEF "SayMore Enhanced Local Dev" (CSSMERR_TP_NOT_TRUSTED)'; fi ;;
  login-keychain) : >"$STATE/login.keychain-db"; echo "    \"$STATE/login.keychain-db\"" ;;
  import) case "$2" in *cert.pem) : >"$STATE/identity" ;; esac ;;
esac
F
fake codesign <<'F'
for last; do :; done
case "$*" in
  "-d -r-"*) if [ -n "${FAKE_ADHOC:-}" ]; then echo 'designated => cdhash H"00"'; else echo 'designated => certificate leaf = H"ab"'; fi ;;
  --verify*) [ "$last" != "${FAKE_BAD_APP:-}" ] || exit 1 ;;
esac
F
fake git <<'F'
case "$1" in
  init) mkdir -p "$3" ;;
  -C) case "$3" in
      fetch) [ -z "${FAIL_FETCH:-}" ] || exit 1 ;;
      checkout) mkdir -p "$2/enhanced/scripts"; cp "$STATE/../build.sh" "$2/enhanced/scripts/build.sh" ;;
      rev-parse) echo "${FAKE_HEAD:-0123456789012345678901234567890123456789}" ;;
    esac ;;
esac
F
printf '#!/bin/sh\necho "uv 0.11.16 (fake)"\n' >"$T/uvpkg/uv-aarch64-apple-darwin/uv"
chmod +x "$T/uvpkg/uv-aarch64-apple-darwin/uv"
tar -czf "$T/uv.tar.gz" -C "$T/uvpkg" uv-aarch64-apple-darwin
fake curl <<'F'
while [ "$1" != -o ]; do shift; done
cp "$STATE/../uv.tar.gz" "$2"
F

# 소스 대신 받는 가짜 빌드. 앱 묶음과 가짜 엔진만 만든다.
cat >"$T/build.sh" <<'F'
[ -z "${FAIL_BUILD:-}" ] || { echo "fake build error"; exit 1; }
app="$(cd "$(dirname "$0")/.." && pwd)/build/SayMore Enhanced.app"
mkdir -p "$app/Contents/Resources/engine"
echo "<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>com.saymore.enhanced</string></dict></plist>" >"$app/Contents/Info.plist"
echo "${FAKE_VERSION:-1}" >"$app/Contents/version"
cat >"$app/Contents/Resources/engine/bootstrap.sh" <<'E'
echo '{"status": "Python 설치 중"}'
echo '{"progress": 0.68}'
[ -z "${FAIL_MODEL:-}" ] || { echo '{"error": "fake model error"}'; exit 1; }
echo '{"progress": 1.0}'
echo '{"installed": true}'
E
F

# ---- 시험 도구 ----
prepare() { # 새 시험 환경
  S="$T/$1"
  mkdir -p "$S/state" "$S/home" "$S/system" "$S/tmp"
  cp "$T/build.sh" "$T/uv.tar.gz" "$S/"
  sha=$(shasum -a 256 "$T/uv.tar.gz" | cut -d ' ' -f 1)
  sed -e "s/^COMMIT=.*/COMMIT=$HEAD/" -e "s/^UV_SHA256=.*/UV_SHA256=$sha/" -e "s|^SYSTEM_APPS=.*|SYSTEM_APPS=$S/system|" \
    "$src/scripts/install.sh" >"$S/install.sh"
  sed "s|^SYSTEM_APPS=.*|SYSTEM_APPS=$S/system|" "$src/scripts/uninstall.sh" >"$S/uninstall.sh"
  APP="$S/system/$NAME.app" SUPPORT="$S/home/Library/Application Support/$NAME"
  : >"$S/state/log"
}
sandbox() { # <스크립트> <입력> [환경변수=값]...
  script=$1 input=$2
  shift 2
  printf "$input" | env -i PATH="$T/fake:/usr/bin:/bin" HOME="$S/home" TMPDIR="$S/tmp/" STATE="$S/state" LANG=en_US.UTF-8 "$@" /bin/bash "$S/$script" >"$S/out" 2>&1
}
install() { input=$1; shift; sandbox install.sh "$input" "$@"; }
existing() { # <앱 경로> <식별자>
  mkdir -p "$1/Contents"
  echo "<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>$2</string></dict></plist>" >"$1/Contents/Info.plist"
  echo old >"$1/Contents/version"
}
fail() { echo "실패: $case_name: $*"; cat "$S/out" "$S/state/log" 2>/dev/null; exit 1; }
ok() { echo "통과 $case_name"; }
has() { grep -qF -- "$1" "$2"; }
clean() { [ -z "$(ls -A "$S/tmp")" ] || fail "임시 파일이 남음"; [ "$(ls -A "$S/system" | grep -c '\.new\.' || :)" = 0 ] || fail "복사 중인 앱이 남음"; }
version() { cat "$APP/Contents/version"; }

case_name="새 설치"
prepare fresh
install '\n' || fail "종료 코드"
[ "$(version)" = 1 ] || fail "앱 없음"
[ "$(grep -o '\[[1-6]/6\]' "$S/out" | tr -d '[]\n')" = 1/62/63/64/65/66/6 ] || fail "단계 순서"
[ "$(stat -f %Lp "$SUPPORT")" = 700 ] || fail "지원 폴더 권한"
[ -x "$SUPPORT/bin/uv" ] || fail "uv 없음"
has "open $APP --args --setup" "$S/state/log" || fail "설정 화면"
has "███████░░░ 68%" "$S/out" || fail "진행 막대"
has "-T /usr/bin/codesign" "$S/state/log" || fail "codesign 허용"
! grep -Eq 'PRIVATE KEY|generic-password' "$S/state/log" || fail "키가 인자에 있음"
clean
ok

case_name="다시 실행"
: >"$S/state/log"
install '\n' FAKE_VERSION=2 || fail "종료 코드"
[ "$(version)" = 2 ] || fail "갱신 안 됨"
! grep -q '^security import\|^curl ' "$S/state/log" || fail "인증서나 uv를 다시 만듦"
[ "$(ls -A "$S/system")" = "$NAME.app" ] || fail "옛 빌드가 남음"
clean
ok

for failure in FAIL_FETCH=1 FAKE_HEAD=ffff FAIL_BUILD=1 FAIL_MODEL=1 FAKE_ADHOC=1 FAKE_OS=15.5 FAKE_FREE_GB=2 FAKE_SDK=15.4 "FAKE_BAD_APP=$APP"; do
  case_name="실패 복구 ${failure%%=*}"
  if install '\n\n' FAKE_VERSION=3 "$failure"; then fail "성공으로 끝남"; fi
  [ "$(version)" = 2 ] || fail "기존 앱이 바뀜"
  [ "$(ls -A "$S/system")" = "$NAME.app" ] || fail "앱 폴더에 흔적"
  clean
  ok
done

case_name="잘못된 내려받기"
prepare badsum
sed 's/^UV_SHA256=.*/UV_SHA256=0000/' "$S/install.sh" >"$S/bad" && mv "$S/bad" "$S/install.sh"
if install '\n'; then fail "성공으로 끝남"; fi
[ ! -e "$APP" ] && [ ! -e "$SUPPORT/bin/uv" ] || fail "설치됨"
ok

case_name="예전 비공개 앱은 기본 중단"
prepare oldstop
existing "$APP" com.example.saymoreenhanced
if install '\n\n'; then fail "성공으로 끝남"; fi
[ "$(version)" = old ] && [ ! -e "$SUPPORT" ] && ! grep -q '^git\|^curl\|^security' "$S/state/log" || fail "무언가 바뀜"
ok

case_name="예전 비공개 앱 교체 실패 복구"
if install '교체\n\n' "FAKE_BAD_APP=$APP"; then fail "성공으로 끝남"; fi
[ "$(version)" = old ] && has com.example "$APP/Contents/Info.plist" || fail "복구 안 됨"
ok

case_name="예전 비공개 앱 교체"
install '교체\n\n' || fail "종료 코드"
[ "$(version)" = 1 ] || fail "교체 안 됨"
[ "$(cat "$S/system/$NAME (이전 "*").app/Contents/version")" = old ] || fail "예전 앱을 남기지 않음"
ok

case_name="다른 위치의 예전 비공개 앱"
prepare oldhome
existing "$S/home/Applications/$NAME.app" com.example.saymoreenhanced
if install '\n\n' "SAYMORE_APP_DIR=$S/custom"; then fail "성공으로 끝남"; fi
[ ! -e "$S/custom" ] || fail "설치됨"
ok

case_name="모르는 앱과 링크"
prepare unknown
existing "$APP" com.example.other
if install '\n'; then fail "모르는 앱을 덮음"; fi
[ "$(version)" = old ] || fail "바뀜"
prepare link
existing "$S/real.app" com.saymore.enhanced
ln -s "$S/real.app" "$APP"
if install '\n'; then fail "링크를 덮음"; fi
[ -L "$APP" ] && [ "$(cat "$S/real.app/Contents/version")" = old ] || fail "바뀜"
ok

case_name="켜진 앱 대기"
prepare running
: >"$S/state/running"
install '\n\n' || fail "종료 코드"
has "켜져 있습니다" "$S/out" || fail "안내 없음"
if grep -Eq '^(kill|pkill|killall|osascript) ' "$S/state/log"; then fail "프로세스를 건드림"; fi
ok

case_name="커밋 해시가 없는 사본"
prepare nocommit
cp "$src/scripts/install.sh" "$S/install.sh"
if install '\n'; then fail "성공으로 끝남"; fi
[ ! -s "$S/state/log" ] || [ "$(grep -vc '^$' "$S/state/log")" = 0 ] || fail "명령을 실행함"
ok

case_name="잘린 스크립트"
for target in install uninstall; do
  prepare "cut-$target"
  existing "$APP" com.saymore.enhanced
  mkdir -p "$SUPPORT"
  cp "$S/$target.sh" "$S/full"
  end=$(($(wc -c <"$S/full") - $(printf 'main "$@"\n' | wc -c)))
  n=1
  while [ "$n" -le "$end" ]; do
    head -c "$n" "$S/full" >"$S/$target.sh"
    sandbox "$target.sh" '제거\n\ny\n' || :
    [ ! -s "$S/state/log" ] && [ "$(version)" = old ] && [ -d "$SUPPORT" ] && [ -z "$(ls -A "$S/tmp")" ] || fail "$n 바이트에서 실행됨"
    n=$((n + 137))
  done
  head -c "$end" "$S/full" >"$S/$target.sh"
  sandbox "$target.sh" '제거\n\ny\n' || :
  [ ! -s "$S/state/log" ] && [ "$(version)" = old ] || fail "마지막 줄 앞에서 실행됨"
done
ok

case_name="제거는 확인 뒤에만"
prepare remove
existing "$APP" com.saymore.enhanced
mkdir -p "$SUPPORT/models" "$S/home/Documents/SayMore"
: >"$S/state/identity"
if sandbox uninstall.sh '\n'; then fail "성공으로 끝남"; fi
[ -d "$APP" ] && [ -d "$SUPPORT" ] || fail "지움"
ok

case_name="제거"
sandbox uninstall.sh '제거\n\n' || fail "종료 코드"
[ ! -e "$APP" ] && [ ! -e "$SUPPORT" ] && [ -d "$S/home/Documents/SayMore" ] || fail "남기거나 지운 대상이 다름"
[ "$(grep -c '^security delete-generic-password -s com.saymore.enhanced -a ' "$S/state/log")" = 2 ] || fail "키"
[ "$(grep -c '^tccutil reset .* com.saymore.enhanced$' "$S/state/log")" = 3 ] || fail "권한"
! grep -q '^security delete-identity' "$S/state/log" || fail "묻지 않고 인증서 삭제"
sandbox uninstall.sh '제거\ny\n' || fail "두 번째 실행"
has "security delete-identity -Z ABCDEF" "$S/state/log" || fail "인증서"
ok

case_name="제거는 예전 비공개 앱과 그 자료를 남김"
prepare keepold
existing "$APP" com.example.saymoreenhanced
mkdir -p "$SUPPORT"
: >"$S/state/identity"
sandbox uninstall.sh '제거\ny\n' || fail "종료 코드"
[ -d "$APP" ] && [ -d "$SUPPORT" ] && ! grep -q '^security delete-identity' "$S/state/log" || fail "지움"
ok

case_name="제거 경로가 이상하면 중단"
prepare badpath
for bad in / "$S/home" relative; do
  if sandbox uninstall.sh '제거\n' "SAYMORE_SUPPORT_DIR=$bad"; then fail "$bad"; fi
done
if sandbox uninstall.sh '제거\n' HOME=; then fail "빈 HOME"; fi
[ -d "$S/home" ] || fail "지움"
ok
