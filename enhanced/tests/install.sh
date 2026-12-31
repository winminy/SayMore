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
[ -z "${FAKE_XCRUN_ERROR:-}" ] || { echo "$FAKE_XCRUN_ERROR" >&2; exit 1; }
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
  "-d -r-"*)
    adhoc=${FAKE_ADHOC:-}
    case "$last" in *.app) adhoc=${FAKE_ADHOC_APP:-$adhoc} ;; esac
    if [ -n "$adhoc" ]; then echo 'designated => cdhash H"00"'; else echo 'designated => certificate leaf = H"ab"'; fi ;;
  --verify*)
    [ "$last" != "${FAKE_BAD_APP:-}" ] || exit 1
    # 시험이 직접 띄우고 PID를 적어 둔 설치 프로세스에만 신호를 보낸다.
    if [ -n "${FAKE_SIGNAL:-}" ] && [ "$last" = "${FAKE_SIGNAL_AT:-}" ]; then
      while [ ! -s "$STATE/pid" ]; do sleep 0.1; done
      kill -"$FAKE_SIGNAL" "$(cat "$STATE/pid")"
    fi ;;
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
assign() { # <파일> <변수> <값>: 따옴표나 sed 특수문자가 든 경로도 그대로 넣는다.
  KEY=$2 VALUE=$(/bin/bash -c 'printf %q "$1"' _ "$3") awk \
    'index($0, ENVIRON["KEY"] "=") == 1 { print ENVIRON["KEY"] "=" ENVIRON["VALUE"]; next } { print }' "$1" >"$1.new"
  mv "$1.new" "$1"
}
prepare() { # 새 시험 환경
  S="$T/$1"
  mkdir -p "$S/state" "$S/home" "$S/system" "$S/tmp"
  cp "$T/build.sh" "$T/uv.tar.gz" "$S/"
  sha=$(shasum -a 256 "$T/uv.tar.gz" | cut -d ' ' -f 1)
  cp "$src/scripts/install.sh" "$src/scripts/uninstall.sh" "$S/"
  assign "$S/install.sh" COMMIT "$HEAD"
  assign "$S/install.sh" UV_SHA256 "$sha"
  assign "$S/install.sh" SYSTEM_APPS "$S/system"
  assign "$S/uninstall.sh" SYSTEM_APPS "$S/system"
  APP="$S/system/$NAME.app" SUPPORT="$S/home/Library/Application Support/$NAME"
  : >"$S/state/log"
}
sandbox() { # <스크립트> <입력> [환경변수=값]...
  script=$1 input=$2
  shift 2
  printf "$input" | env -i PATH="$T/fake:/usr/bin:/bin" HOME="$S/home" TMPDIR="$S/tmp/" STATE="$S/state" LANG=en_US.UTF-8 "$@" /bin/bash "$S/$script" >"$S/out" 2>&1
}
install() { input=$1; shift; sandbox install.sh "$input" "$@"; }
signalled() { # <신호> <신호를 보낼 때 검사 중인 앱> <입력>: 종료 코드를 code에 남긴다.
  rm -f "$S/state/pid"
  printf "$3" >"$S/input"
  set -m # 배경 작업이 INT를 무시하지 않게 한다.
  env -i PATH="$T/fake:/usr/bin:/bin" HOME="$S/home" TMPDIR="$S/tmp/" STATE="$S/state" LANG=en_US.UTF-8 \
    FAKE_VERSION=9 FAKE_SIGNAL="$1" FAKE_SIGNAL_AT="$2" /bin/bash "$S/install.sh" <"$S/input" >"$S/out" 2>&1 &
  echo $! >"$S/state/pid"
  code=0
  wait $! || code=$?
  set +m
}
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
has "-x -T /usr/bin/codesign" "$S/state/log" || fail "codesign 허용, 내보내기 금지"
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

for failure in FAIL_FETCH=1 FAKE_HEAD=ffff FAIL_BUILD=1 FAIL_MODEL=1 FAKE_ADHOC=1 FAKE_OS=15.5 FAKE_FREE_GB=2 FAKE_SDK=15.4 FAKE_ADHOC_APP=1 "FAKE_BAD_APP=$APP"; do
  case_name="실패 복구 ${failure%%=*}"
  if install '\n\n' FAKE_VERSION=3 "$failure"; then fail "성공으로 끝남"; fi
  [ "$(version)" = 2 ] || fail "기존 앱이 바뀜"
  [ "$(ls -A "$S/system")" = "$NAME.app" ] || fail "앱 폴더에 흔적"
  clean
  ok
done

case_name="신호 중단은 옛 앱을 되돌림"
for pair in HUP:129 INT:130 TERM:143; do
  signalled "${pair%:*}" "$APP" '\n\n'
  [ "$code" = "${pair#*:}" ] || fail "${pair%:*} 종료 코드 $code"
  [ "$(version)" = 2 ] || fail "${pair%:*} 뒤 앱이 바뀜"
  [ "$(ls -A "$S/system")" = "$NAME.app" ] || fail "${pair%:*} 뒤 흔적"
  clean
done
ok

case_name="다른 설치가 진행 중이면 중단"
exec 8<"$S/home" # 다른 설치가 잡은 잠금을 흉내 낸다.
/usr/bin/perl -MFcntl=:flock -e 'open(my $h, "<&=", 8) or exit 1; flock($h, LOCK_EX | LOCK_NB) or exit 1'
if install '\n\n' FAKE_VERSION=3; then fail "성공으로 끝남"; fi
exec 8<&-
has "진행 중" "$S/out" && [ "$(version)" = 2 ] || fail "잠금을 무시함"
ok

case_name="강제 종료가 남긴 것만 치움"
mkdir -p "$S/tmp/saymore-install.AbC123" "$S/tmp/saymore-install.NoMark" "$S/system/.$NAME.new.4242" "$S/system/.$NAME.new.mine"
: >"$S/tmp/saymore-install.AbC123/.saymore-install"
existing "$S/system/$NAME (이전 20260101-000000).app" com.saymore.enhanced
existing "$S/system/$NAME (이전 20260101-000001).app" com.example.saymoreenhanced
install '\n\n' FAKE_VERSION=4 || fail "종료 코드"
[ "$(version)" = 4 ] || fail "설치 안 됨"
[ ! -e "$S/tmp/saymore-install.AbC123" ] && [ ! -e "$S/system/.$NAME.new.4242" ] &&
  [ ! -e "$S/system/$NAME (이전 20260101-000000).app" ] || fail "찌꺼기가 남음"
[ -d "$S/tmp/saymore-install.NoMark" ] && [ -d "$S/system/.$NAME.new.mine" ] &&
  [ -d "$S/system/$NAME (이전 20260101-000001).app" ] || fail "남의 것을 지움"
ok

case_name="개발 도구가 다른 이유로 실패하면 멈춤"
prepare xcrun
if install '\n\n\n\n\n' FAKE_XCRUN_ERROR="You have not agreed to the Xcode license"; then fail "성공으로 끝남"; fi
has "xcodebuild -license" "$S/out" || fail "라이선스 안내 없음"
if install '\n\n\n\n\n\n' FAKE_XCRUN_ERROR="broken toolchain"; then fail "성공으로 끝남"; fi
has "broken toolchain" "$S/out" && [ "$(grep -c '^xcode-select ' "$S/state/log")" = 3 ] || fail "끝없이 반복하거나 이유를 숨김"
ok

case_name="지원 폴더가 링크면 권한을 바꾸지 않음"
prepare supportlink
mkdir -p "$S/elsewhere" "$S/home/Library/Application Support"
chmod 755 "$S/elsewhere"
ln -s "$S/elsewhere" "$SUPPORT"
install '\n' || fail "종료 코드"
[ "$(stat -f %Lp "$S/elsewhere")" = 755 ] || fail "권한이 바뀜"
sandbox uninstall.sh '제거\ny\n\n' || fail "제거 종료 코드"
[ -L "$SUPPORT" ] && [ -f "$S/elsewhere/.installed-by-enhanced" ] && has "직접 지우세요" "$S/out" && ! has "지원 폴더 삭제" "$S/out" || fail "링크 처리"
ok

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

case_name="A 교체한 뒤 제거해도 지원 폴더와 인증서를 남김"
: >"$S/state/log"
sandbox uninstall.sh '제거\ny\ny\n' || fail "종료 코드"
[ ! -e "$APP" ] && [ -d "$SUPPORT" ] && [ -d "$S/system/$NAME (이전 "*").app" ] && ! grep -q '^security delete-identity' "$S/state/log" || fail "지운 대상이 다름"
ok

case_name="영어 확인어"
prepare english
existing "$APP" com.example.saymoreenhanced
install 'replace\n\n' || fail "교체"
sandbox uninstall.sh 'remove\n' || fail "제거"
[ ! -e "$APP" ] || fail "안 지움"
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

# ---- 터미널 입력 없이 (--no-input, --replace) ----
auto() { # <옵션>... : 입력 없이 실행하고 종료 코드를 code에 남긴다. 입력을 읽으면 '교체'가 들어가므로 드러난다.
  code=0
  printf '교체\n\n\n' | env -i PATH="$T/fake:/usr/bin:/bin" HOME="$S/home" TMPDIR="$S/tmp/" STATE="$S/state" LANG=en_US.UTF-8 \
    ${AUTO_ENV:-} /bin/bash "$S/install.sh" "$@" >"$S/out" 2>&1 || code=$?
  AUTO_ENV= # sh에서는 함수 앞의 대입이 남는다
}
quiet() { ! grep -q 'Enter\|입력하세요' "$S/out" || fail "입력을 요청함"; }

case_name="입력 없이 새 설치"
prepare auto
auto --no-input
[ "$code" = 0 ] && [ "$(version)" = 1 ] || fail "종료 코드 $code"
quiet
clean
ok

case_name="입력 없이: 기존 앱은 --replace 없이는 그대로"
: >"$S/state/log"
AUTO_ENV=FAKE_VERSION=2 auto --no-input
[ "$code" = 10 ] && [ "$(version)" = 1 ] || fail "종료 코드 $code"
! grep -q '^git\|^curl\|^security' "$S/state/log" || fail "바꾸기 전에 무언가 함"
AUTO_ENV=FAKE_VERSION=2 auto --no-input --replace
[ "$code" = 0 ] && [ "$(version)" = 2 ] || fail "교체 종료 코드 $code"
quiet
ok

case_name="입력 없이: 예전 비공개 앱"
prepare autoold
existing "$APP" com.example.saymoreenhanced
auto --no-input
[ "$code" = 10 ] && [ "$(version)" = old ] && [ ! -e "$SUPPORT" ] || fail "종료 코드 $code"
auto --no-input --replace
[ "$code" = 0 ] && [ "$(version)" = 1 ] || fail "교체 종료 코드 $code"
[ "$(cat "$S/system/$NAME (이전 "*").app/Contents/version")" = old ] || fail "예전 앱을 남기지 않음"
quiet
ok

case_name="입력 없이: 켜진 앱은 기다리지 않음"
prepare autorun
existing "$APP" com.saymore.enhanced
: >"$S/state/running"
auto --no-input --replace
[ "$code" = 11 ] && [ "$(version)" = old ] || fail "종료 코드 $code"
! grep -q '^git\|^curl' "$S/state/log" || fail "빌드부터 함"
ok

case_name="입력 없이: 개발 도구"
prepare autotools
AUTO_ENV=FAKE_XCRUN_ERROR=missing auto --no-input
[ "$code" = 12 ] && [ "$(grep -c '^xcode-select ' "$S/state/log")" = 1 ] && has "다시 실행" "$S/out" || fail "없음: 종료 코드 $code"
AUTO_ENV=FAKE_SDK=15.4 auto --no-input
[ "$code" = 12 ] && has "갱신" "$S/out" || fail "오래됨: 종료 코드 $code"
AUTO_ENV=FAKE_XCRUN_ERROR=license auto --no-input
[ "$code" = 12 ] && has "xcodebuild -license" "$S/out" || fail "사용권: 종료 코드 $code"
[ ! -e "$APP" ] || fail "설치됨"
quiet
ok

case_name="모르는 옵션"
prepare autobad
auto --yes
[ "$code" = 1 ] && [ ! -s "$S/state/log" ] || fail "종료 코드 $code"
ok

case_name="에이전트 문서의 긴 설치 명령"
prepare doc
# 문서의 명령을 그대로 꺼내 돌린다. 내려받는 설치기만 가짜다.
block() { awk -v key="$1" '/^```/ { on = !on; next } on && index($0, key) == 1' "$src/AGENT_SETUP.md"; }
start_line=$(block 'd=$(mktemp') check_line=$(block 'd="<')
[ -n "$start_line" ] && [ -n "$check_line" ] || fail "문서에서 명령을 찾지 못함"
mkdir "$S/bin"
cat >"$S/bin/curl" <<'F'
#!/bin/sh
while [ "$1" != -o ]; do shift; done
cat >"$2" <<'I'
printf '[4/6]\r가짜 설치 중 %s\r진행' "$*"
while [ ! -e "$STATE/go" ]; do sleep 0.1; done
exit 10
I
F
chmod +x "$S/bin/curl"
for shell in /bin/sh /bin/zsh /bin/bash; do
  rm -f "$S/state/go"
  run_doc() { env -i PATH="$S/bin:/usr/bin:/bin" TMPDIR="$S/tmp/" STATE="$S/state" "$shell" -c "$1"; }
  d=$(run_doc "$start_line") || fail "$shell: 시작 실패"
  [ -d "$d" ] || fail "$shell: 폴더를 출력하지 않음"
  line=${check_line/<폴더>/$d}
  n=0; while ! grep -q '진행' "$d/log" 2>/dev/null && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
  run_doc "$line" >"$S/out" 2>&1 || fail "$shell: 진행 확인 실패"
  has "가짜 설치 중 --no-input" "$S/out" && has "마지막 출력" "$S/out" || fail "$shell: 진행이 안 보임"
  : >"$S/state/go"
  n=0; while [ ! -s "$d/rc" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
  [ "$(run_doc "$line")" = 10 ] || fail "$shell: 종료 코드가 안 남음"
  rm -rf "${d:?}"
done
ok

case_name="문서의 태그와 앱 버전이 같음"
version_built=$(sed -n 's|.*CFBundleShortVersionString</key><string>\([^<]*\)<.*|\1|p' "$src/scripts/build.sh")
tags=$(grep -ho 'enhanced-v[0-9][0-9.]*[0-9]' "$src/README.md" "$src/AGENT_SETUP.md" | sort -u)
S="$T/version"; mkdir -p "$S/state"; : >"$S/out"; : >"$S/state/log"
[ "$tags" = "enhanced-v$version_built" ] || fail "앱 $version_built, 문서 $tags"
! grep -q 'raw.githubusercontent.com/winminy/SayMore/enhanced-install' "$src/README.md" "$src/AGENT_SETUP.md" || fail "가지 주소가 남음"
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
    sandbox "$target.sh" '제거\ny\ny\n' || :
    [ ! -s "$S/state/log" ] && [ "$(version)" = old ] && [ -d "$SUPPORT" ] && [ -z "$(ls -A "$S/tmp")" ] || fail "$n 바이트에서 실행됨"
    n=$((n + 137))
  done
  head -c "$end" "$S/full" >"$S/$target.sh"
  sandbox "$target.sh" '제거\ny\ny\n' || :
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

case_name="제거는 기본으로 앱과 키만"
sandbox uninstall.sh '제거\n\n\n' || fail "종료 코드"
[ ! -e "$APP" ] && [ -d "$SUPPORT/models" ] && [ -d "$S/home/Documents/SayMore" ] || fail "남기거나 지운 대상이 다름"
[ "$(grep -c '^security delete-generic-password -s com.saymore.enhanced -a ' "$S/state/log")" = 2 ] || fail "키"
[ "$(grep -c '^tccutil reset .* com.saymore.enhanced$' "$S/state/log")" = 3 ] || fail "권한"
has "최근 받아쓰기의 녹음과 글" "$S/out" || fail "지원 폴더 내용을 알리지 않음"
! grep -q '^security delete-identity' "$S/state/log" || fail "묻지 않고 인증서 삭제"
ok

case_name="제거에서 고르면 지원 폴더와 인증서도"
existing "$APP" com.saymore.enhanced
sandbox uninstall.sh '제거\ny\ny\n' || fail "종료 코드"
[ ! -e "$APP" ] && [ ! -e "$SUPPORT" ] && [ -d "$S/home/Documents/SayMore" ] || fail "남음"
has "security delete-identity -Z ABCDEF" "$S/state/log" || fail "인증서"
ok

case_name="앱을 먼저 지웠어도 설치 표시가 있으면 제거"
prepare marker
install '\n' || fail "설치"
rm -rf "${APP:?}"
sandbox uninstall.sh '제거\ny\n\n' || fail "종료 코드"
[ ! -e "$SUPPORT" ] || fail "남음"
ok

case_name="제거는 켜진 앱이 닫히길 기다림"
prepare rmrunning
existing "$APP" com.saymore.enhanced
: >"$S/state/running"
sandbox uninstall.sh '제거\n\n' || fail "종료 코드"
has "켜져 있습니다" "$S/out" && [ ! -e "$APP" ] || fail "기다리지 않음"
if grep -Eq '^(kill|pkill|killall|osascript) ' "$S/state/log"; then fail "프로세스를 건드림"; fi
ok

# B~D: 비공개 앱이 링크이거나 이름이 다른 경우, 공개판을 설치한 적 없는 경우
keeps() { # 공개판 제거 뒤에도 지원 폴더와 인증서가 남는지
  existing "$APP" com.saymore.enhanced
  mkdir -p "$SUPPORT"
  : >"$S/state/identity"
  sandbox uninstall.sh '제거\ny\ny\n' || fail "종료 코드"
  [ ! -e "$APP" ] && [ -d "$SUPPORT" ] && ! grep -q '^security delete-identity' "$S/state/log" || fail "지운 대상이 다름"
  ok
}
case_name="B 비공개 앱이 바로 가기"
prepare oldlink
existing "$S/real.app" com.example.saymoreenhanced
ln -s "$S/real.app" "$S/system/Private.app"
keeps
case_name="C 비공개 앱의 이름이 다름"
prepare oldname
existing "$S/home/Applications/My Dictation.app" com.example.saymoreenhanced
keeps

case_name="D 공개판을 설치한 적 없으면 아무것도 지우지 않음"
prepare never
existing "$APP" com.example.other
mkdir -p "$SUPPORT"
: >"$S/state/identity"
sandbox uninstall.sh '제거\ny\ny\n' || fail "종료 코드"
[ -d "$APP" ] && [ -d "$SUPPORT" ] && ! grep -Eq '^(security|tccutil) ' "$S/state/log" || fail "지움"
ok

case_name="예전 비공개 앱만 있으면 아무것도 지우지 않음"
prepare keepold
existing "$APP" com.example.saymoreenhanced
mkdir -p "$SUPPORT"
: >"$S/state/identity"
sandbox uninstall.sh '제거\ny\n' || fail "종료 코드"
[ -d "$APP" ] && [ -d "$SUPPORT" ] && ! grep -Eq '^(security|tccutil) ' "$S/state/log" || fail "지움"
ok

case_name="제거 경로가 이상하면 중단"
prepare badpath
existing "$APP" com.saymore.enhanced
for bad in / "$S/home" relative; do
  if sandbox uninstall.sh '제거\n' "SAYMORE_SUPPORT_DIR=$bad"; then fail "$bad"; fi
done
if sandbox uninstall.sh '제거\n' HOME=; then fail "빈 HOME"; fi
[ -d "$S/home" ] || fail "지움"
ok

case_name="로캘이 달라도 같은 소스를 빌드"
# 두 스크립트의 app/ 글롭을 그대로 꺼내 로캘마다 펼친다. [A-Z] 는 UTF-8 로캘에서 icon.swift 까지 잡는다.
S="$T/locale"
mkdir -p "$S"
for script in build test; do
  glob=$(grep -o 'app/[^ ]*\*\.swift' "$src/scripts/$script.sh")
  for locale in C en_US.UTF-8 ko_KR.UTF-8; do
    env -i LANG=$locale /bin/sh -c "printf '%s\n' $glob" | LC_ALL=C sort >"$S/$locale"
  done
  cmp -s "$S/C" "$S/en_US.UTF-8" && cmp -s "$S/C" "$S/ko_KR.UTF-8" &&
    grep -qx app/Recorder.swift "$S/C" && ! grep -qx app/icon.swift "$S/C" || fail "$script.sh"
done
ok

case_name="소수점이 쉼표인 로캘에서도 진행률 표시"
prepare comma
install '\n' LANG=de_DE.UTF-8 || fail "종료 코드"
has "███████░░░ 68%" "$S/out" || fail "진행 막대"
ok
