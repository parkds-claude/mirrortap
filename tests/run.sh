#!/bin/bash
# 폰 없이 도는 시험. 마우스를 움직이지 않고 아무것도 누르지 않는다.
# 거절해야 할 것을 거절하는지, 글자 읽기가 맞는지를 본다.
# 쓰는 법: tests/run.sh
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "통과  $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "실패  $1"; }
# expect <이름> <기대 종료값> <명령...>
expect() {
  local name="$1" want="$2"; shift 2
  "$@" >/dev/null 2>&1; local got=$?
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name (종료값 $got, 기대 $want)"; fi
}

bash -n mirrortap && ok "bash 문법" || bad "bash 문법"
./mirrortap front >/dev/null 2>&1 || { bad "빌드"; echo "빌드가 안 돼서 멈춘다."; exit 1; }
swiftc -typecheck act.swift >/dev/null 2>&1 && swiftc -typecheck win.swift >/dev/null 2>&1 && swiftc -typecheck ocr.swift >/dev/null 2>&1 && ok "Swift 형 검사" || bad "Swift 형 검사"
ok "빌드"

# 1. 쓰는 법과 숫자 검사
expect "명령 없음은 거절" 2 ./mirrortap
expect "모르는 명령은 거절" 2 ./mirrortap nothing
expect "tap 인자 모자람은 거절" 2 ./mirrortap tap 10
expect "tap 글자 좌표는 거절" 2 ./mirrortap tap abc 10
MARK="${TMPDIR:-/tmp}/mirrortap-test-mark.$$"
expect "tap 명령 끼워 넣기는 거절" 2 ./mirrortap tap "x[\$(touch $MARK)]" 1
[ ! -e "$MARK" ] && ok "끼워 넣은 명령이 실행되지 않음" || { bad "끼워 넣은 명령이 실행됨"; rm -f "$MARK"; }
expect "swipe 모르는 방향은 거절" 2 ./mirrortap swipe sideways
expect "swipe 글자 세기는 거절" 2 ./mirrortap swipe up 1 1 PATH
expect "key 인자 없음은 거절" 2 ./mirrortap key

# 2. 신호 프로그램의 안전 장치 (창이 없는 먼 자리를 쓴다. 검사가 먼저라 마우스는 움직이지 않는다)
expect "창이 없는 자리 누르기는 거절" 5 bin/act click -90000 -90000
expect "창이 없는 자리 올리기는 거절" 5 bin/act hover -90000 -90000
expect "창이 없는 자리 스크롤은 거절" 5 bin/act scroll -90000 -90000 0 100
expect "숫자가 아닌 좌표는 거절" 2 bin/act click nan 1
expect "너무 큰 좌표는 거절" 2 bin/act click 999999999 1
expect "모르는 신호 명령은 거절" 2 bin/act explode
if [ "$(bin/act front)" = "com.apple.ScreenContinuity" ]; then
  echo "건너뜀  맨 앞 앱 검사 (지금 맨 앞 앱이 iPhone 미러링이다)"
else
  expect "맨 앞 앱이 미러링이 아니면 글자를 치지 않음" 4 bin/act type x
  expect "맨 앞 앱이 미러링이 아니면 키를 누르지 않음" 4 bin/act key return
fi

# 3. 글자 읽기 (가짜 화면 그림, 자리 차이 15픽셀 안)
if true; then
  OUT="$(bin/ocr tests/fixtures/fake-screen.png)"
  while IFS=$'\t' read -r ex ey etext; do
    line="$(printf '%s\n' "$OUT" | awk -F'\t' -v t="$etext" '$5 == t {print $1 "\t" $2; exit}')"
    if [ -z "$line" ]; then bad "글자 읽기: '$etext' 를 못 찾음"; continue; fi
    gx="${line%%$'\t'*}"; gy="${line##*$'\t'}"
    dx=$((gx - ex)); dy=$((gy - ey)); [ $dx -lt 0 ] && dx=$((-dx)); [ $dy -lt 0 ] && dy=$((-dy))
    if [ $dx -le 15 ] && [ $dy -le 15 ]; then ok "글자 읽기: $etext ($gx,$gy)"; else bad "글자 읽기: $etext 자리가 다름 ($gx,$gy, 기대 $ex,$ey)"; fi
  done < tests/fixtures/fake-screen.tsv
  expect "없는 그림은 오류" 1 bin/ocr /nonexistent/none.png
  expect "글자 읽기 인자 없음은 거절" 2 bin/ocr
fi

# 4. 앞자리 0 (bash 가 8진수로 읽는 것을 막는다)
expect "앞자리 0 좌표는 거절" 2 ./mirrortap tap 009 100

# 5. 연습 방식: 신호를 보내지 않고 무엇을 할지만 찍는다. 가짜 창과 가짜 화면 그림을 쓴다.
FX="tests/fixtures"
dry() { MIRRORTAP_DRY=1 MIRRORTAP_WIN="${WINSPEC:-1 1000 100 316 695 2}" MIRRORTAP_IMAGE="${IMG:-$FX/fake-screen.png}" ./mirrortap "$@"; }
# same <이름> <기대 출력> <명령...>
same() {
  local name="$1" want="$2"; shift 2
  local got; got="$("$@" 2>&1)"
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name (나온 것: $got / 기대: $want)"; fi
}
has() {
  local name="$1" want="$2"; shift 2
  local got; got="$("$@" 2>&1)"
  case "$got" in *"$want"*) ok "$name";; *) bad "$name (나온 것: $got / 들어 있어야 할 것: $want)";; esac
}
same "누르기 좌표 바꾸기 (배율 2)" "연습: act click 1100 300" dry tap 200 400
WINSPEC="1 1000 100 632 1390 1" same "누르기 좌표 바꾸기 (배율 1)" "연습: act click 1200 500" dry tap 200 400
same "길게 누르기" "연습: act press 1100 300 800" dry press 200 400
same "쓸어 넘기기 기본 자리는 창 가운데" "연습: act scroll 1158 447 0 -400" dry swipe up
same "쓸어 넘기기 자리와 세기" "연습: act scroll 1050 150 250 0" dry swipe right 100 100 250
same "글자 치기" "연습: act type 가나 ab" dry type "가나 ab"
has  "글자로 누르기: 보내기" "연습: act click 1249 449" dry tap-text "보내기"
has  "글자로 누르기: 일부만 맞아도 하나면 누름" "카카오톡" dry tap-text "카카오"
expect "글자로 누르기: 없는 글은 거절" 6 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap-text "없는글자"
expect "글자로 누르기: 두 군데면 누르지 않음" 7 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-dup.png" ./mirrortap tap-text "확인"
IMG="$FX/fake-dup.png" has "글자로 누르기: 둘째를 고름" "연습: act click 1157 649" dry tap-text "확인" 2
expect "글자로 누르기: 범위 밖 순서는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-dup.png" ./mirrortap tap-text "확인" 5
has  "글 찾기" "카카오톡" dry find "카카오"
expect "글 찾기: 없으면 종료값 6" 6 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap find "없는글자"
has  "글자 읽기 JSON" '"items"' dry text --json
same "상태: 열림" "ok" dry state

# 6. 잠금 화면: 어떤 조작도 하지 않는다
LOCK=(env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-locked.png" ./mirrortap)
expect "잠금: state 는 종료값 8" 8 "${LOCK[@]}" state
expect "잠금: 누르기 거절" 8 "${LOCK[@]}" tap 100 100
expect "잠금: 글자 치기 거절" 8 "${LOCK[@]}" type "abc"
expect "잠금: 키 거절" 8 "${LOCK[@]}" key return
expect "잠금: 쓸어 넘기기 거절" 8 "${LOCK[@]}" swipe up
expect "잠금: 길게 누르기 거절" 8 "${LOCK[@]}" press 100 100
expect "잠금: 홈 거절" 8 "${LOCK[@]}" home
expect "잠금: 글자로 누르기 거절" 8 "${LOCK[@]}" tap-text "암호"

# 7. 자리 표시와 조작 뒤 찍기
T="$(mktemp -d "${TMPDIR:-/tmp}/mirrortap-test.XXXXXX")"
dry mark 498 699 "$T/mark.png" >/dev/null 2>&1; [ -s "$T/mark.png" ] && ok "자리 표시 그림이 생김" || bad "자리 표시 그림이 없음"
expect "자리 표시: 그림 밖 좌표는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap mark 5000 10 "$T/x.png"
dry tap 200 400 --shot "$T/after.png" >/dev/null 2>&1; [ -s "$T/after.png" ] && ok "조작 뒤 찍기 그림이 생김" || bad "조작 뒤 찍기 그림이 없음"
expect "--shot 뒤에 경로가 없으면 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap 1 1 --shot
rm -rf "${T:?}"

echo "----"
echo "통과 $PASS, 실패 $FAIL"
[ "$FAIL" -eq 0 ]
