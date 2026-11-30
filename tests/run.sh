#!/bin/bash
# 폰 없이 도는 시험. 마우스를 움직이지 않고 아무것도 누르지 않는다.
# 거절해야 할 것을 거절하는지, 글자 읽기가 맞는지를 본다.
# 쓰는 법: tests/run.sh
set -u
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "통과  $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "실패  $1"; }
# 명령마다 60초 제한을 둔다. 글자 읽기 같은 프로그램이 멈추면 시험 묶음이 끝없이 기다리지 않고 실패한다(종료값 142).
TO=(perl -e 'alarm shift; exec @ARGV or exit 127' 60)
# expect <이름> <기대 종료값> <명령...>
expect() {
  local name="$1" want="$2"; shift 2
  "${TO[@]}" "$@" >/dev/null 2>&1; local got=$?
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name (종료값 $got, 기대 $want)"; fi
}
# 연습 방식으로 부른다: 신호를 보내지 않는다. 가짜 창과 가짜 화면 그림을 쓴다.
FX="tests/fixtures"
M=com.apple.ScreenContinuity   # iPhone 미러링 앱의 식별 이름
P_OK="accessibility=1 screen=1"   # 점검 명령에 주는 가짜 권한 값
dry() { MIRRORTAP_DRY=1 MIRRORTAP_WIN="${WINSPEC:-1 1000 100 316 695 2}" MIRRORTAP_IMAGE="${IMG:-$FX/fake-screen.png}" "${TO[@]}" ./mirrortap "$@"; }
# same <이름> <기대 출력> <명령...>   출력이 똑같고 종료값이 RC(기본 0)여야 한다.
same() {
  local name="$1" want="$2"; shift 2
  local got rc
  if [ "$1" = "dry" ]; then got="$("$@" 2>&1)"; rc=$?; else got="$("${TO[@]}" "$@" 2>&1)"; rc=$?; fi
  if [ "$got" = "$want" ] && [ "$rc" = "${RC:-0}" ]; then ok "$name"; else bad "$name (나온 것: $got, 종료값 $rc / 기대: $want, 종료값 ${RC:-0})"; fi
}
# has <이름> <들어 있어야 할 글> <명령...>   출력에 그 글이 있고 종료값이 RC(기본 0)여야 한다.
has() {
  local name="$1" want="$2"; shift 2
  local got rc
  if [ "$1" = "dry" ]; then got="$("$@" 2>&1)"; rc=$?; else got="$("${TO[@]}" "$@" 2>&1)"; rc=$?; fi
  case "$got" in *"$want"*) [ "$rc" = "${RC:-0}" ] && ok "$name" || bad "$name (종료값 $rc, 기대 ${RC:-0})";; *) bad "$name (나온 것: $got / 들어 있어야 할 것: $want)";; esac
}

bash -n mirrortap && ok "bash 문법" || bad "bash 문법"
"${TO[@]}" ./mirrortap front >/dev/null 2>&1 || { bad "빌드"; echo "빌드가 안 돼서 멈춘다."; exit 1; }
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
# 이 네 시험만 이 맥의 상태를 쓴다(손쉬운 사용 권한이 있고 맥 화면이 열려 있어야 한다). 아니면 건너뛰고, 그때의 거절을 본다.
LIVEPERM="$("${TO[@]}" bin/act perm)"; LIVELOCK="$("${TO[@]}" bin/act maclocked)"
if [ "$LIVELOCK" != "0" ]; then
  echo "건너뜀  창이 없는 자리 시험 4개 (이 맥의 화면이 잠겨 있다)"
  expect "맥 화면이 잠겨 있으면 누르기는 종료값 8" 8 bin/act click -90000 -90000
else
  case "$LIVEPERM" in
    *accessibility=1*)
      expect "창이 없는 자리 누르기는 거절" 5 bin/act click -90000 -90000
      expect "창이 없는 자리 올리기는 거절" 5 bin/act hover -90000 -90000
      expect "창이 없는 자리 길게 누르기는 거절" 5 bin/act press -90000 -90000 500
      expect "창이 없는 자리 스크롤은 거절" 5 bin/act scroll -90000 -90000 0 100;;
    *)
      echo "건너뜀  창이 없는 자리 시험 4개 (이 맥에 손쉬운 사용 권한이 없다)"
      expect "권한이 없으면 누르기는 종료값 9" 9 bin/act click -90000 -90000;;
  esac
fi
expect "길게 누르기 시간이 범위 밖이면 거절" 2 bin/act press 1 1 99

# 2-1. 가림 판정 (가짜 창 목록. 앞에서 뒤 순서. 신호를 보내지 않는다)
expect "가림: 미러링 창이 맨 위면 통과" 0 bin/act covertest 100 100 "$M:0:0:0:300:600"
expect "가림: 다른 앱 창이 덮으면 거절" 5 bin/act covertest 100 100 "com.x.app:0:0:0:500:500" "$M:0:0:0:300:600"
expect "가림: 알림 띠 같은 작은 떠 있는 창도 거절" 5 bin/act covertest 100 100 "com.x.banner:25:50:50:300:80" "$M:0:0:0:300:600"
expect "가림: 모르는 앱의 큰 막도 거절" 5 bin/act covertest 100 100 "com.x.big:25:0:0:2048:1152" "$M:0:0:0:300:600"
expect "가림: Dock 의 투명 막은 통과" 0 bin/act covertest 100 100 "com.apple.dock:20:0:0:2048:1152" "$M:0:0:0:300:600"
expect "가림: Dock 의 다른 층 창(Launchpad 같은 것)은 거절" 5 bin/act covertest 100 100 "com.apple.dock:27:0:0:2048:1152" "$M:0:0:0:300:600"
expect "가림: 창 관리자의 투명 막은 통과" 0 bin/act covertest 100 100 "com.apple.WindowManager:20:0:0:2048:1152" "$M:0:0:0:300:600"
expect "마우스: 맨 앞 앱이 미러링이면 통과" 0 bin/act fronttest "$M" mouse
expect "마우스: 맨 앞 앱이 Dock 이면 거절(Launchpad, Mission Control)" 5 bin/act fronttest com.apple.dock mouse
expect "가림: Dock 의 보통 창은 거절" 5 bin/act covertest 100 100 "com.apple.dock:0:0:0:2048:1152" "$M:0:0:0:300:600"
expect "가림: 미러링의 떠 있는 조각이 덮으면 거절" 5 bin/act covertest 100 20 "$M:3:0:0:300:40" "$M:0:0:0:300:600"
expect "가림: 미러링 창 밖은 거절" 5 bin/act covertest 900 900 "$M:0:0:0:300:600"
# 창 번호는 줄 선 차례(1부터)다. expect:<번호> 는 묶음 명령이 넘긴 창 번호다.
expect "가림: 기대한 창이 맨 위면 통과" 0 bin/act covertest 100 100 "$M:0:0:0:300:600" "expect:1"
expect "가림: 미러링의 다른 창이 덮으면 거절" 5 bin/act covertest 100 100 "$M:0:0:0:640:662" "$M:0:0:0:300:600" "expect:2"
expect "가림: 기대한 창이 그 자리에 없으면 거절" 5 bin/act covertest 100 100 "$M:0:0:0:300:600" "expect:7"
# 창 묶기와 가림 판정을 같은 창 목록으로 함께 본다 (bind:번호:x:y:너비:높이 는 묶음 명령이 읽어 둔 창)
expect "창과 가림: 창이 그대로고 덮이지 않았으면 통과" 0 bin/act covertest 100 100 "$M:0:0:0:300:600" "bind:1:0:0:300:600"
expect "창과 가림: 창이 움직였으면 누를 자리가 아직 창 안이어도 거절" 5 bin/act covertest 100 100 "$M:0:40:0:300:600" "bind:1:0:0:300:600"
expect "창과 가림: 창이 그대로여도 다른 창이 덮으면 거절" 5 bin/act covertest 100 100 "com.x.app:0:0:0:500:500" "$M:0:0:0:300:600" "bind:2:0:0:300:600"
expect "신호 명령: 남는 인자는 거절(누르지 않음)" 2 bin/act click 100 100 garbage
expect "신호 명령: 모자란 인자는 거절" 2 bin/act scroll 100 100 5
expect "신호 명령: 읽는 명령도 남는 인자는 거절" 2 bin/act front extra
expect "가림: 창이 화면 밖으로 일부 나가도 Dock 의 투명 막은 통과" 0 bin/act covertest 100 100 "com.apple.dock:20:0:0:2048:1152" "$M:0:-100:0:300:600" "screen:0:0:2048:1152"
expect "가림: 화면을 알려 주지 않으면 창 전체를 견줌" 5 bin/act covertest 100 100 "com.apple.dock:20:0:0:2048:1152" "$M:0:-100:0:300:600"
expect "가림: 화면 밖으로 나간 창도 작은 막대가 덮으면 거절" 5 bin/act covertest 100 590 "com.apple.dock:20:0:560:2048:80" "$M:0:-100:0:300:600" "screen:0:0:2048:1152"
expect "가림: Dock 의 작은 막대가 덮으면 거절" 5 bin/act covertest 100 590 "com.apple.dock:20:0:560:2048:80" "$M:0:0:0:300:600"
expect "가림: 미러링 창을 다 덮지 않는 막은 거절" 5 bin/act covertest 100 100 "com.apple.dock:20:0:0:200:1152" "$M:0:0:0:300:600"
expect "가림: 환경 변수로는 건너뛰는 목록을 늘릴 수 없음" 5 env MIRRORTAP_PASS_THROUGH=com.x.big bin/act covertest 100 100 "com.x.big:25:0:0:2048:1152" "$M:0:0:0:300:600"
expect "숫자가 아닌 좌표는 거절" 2 bin/act click nan 1
expect "너무 큰 좌표는 거절" 2 bin/act click 999999999 1
expect "모르는 신호 명령은 거절" 2 bin/act explode
# 암호 칸 찾기 (가짜 창 구조. 다 훑지 못하면 모름이고, 모르면 보내지 않는다)
same   "암호 칸: 없으면 clear" "clear" bin/act axtest "G(L,G(L,L))"
expect "암호 칸: 있으면 종료값 8" 8 bin/act axtest "G(L,G(L,S))"
RC=8 same   "암호 칸: 있으면 found" "found" bin/act axtest "G(G(G(S)),L)"
RC=8 same   "암호 칸: 종류를 읽지 못한 요소가 있으면 unknown" "unknown" bin/act axtest "G(L,R)"
RC=8 same   "암호 칸: 자식을 읽지 못한 요소가 있으면 unknown" "unknown" bin/act axtest "G(L,C)"
RC=8 same   "암호 칸: 너무 깊으면 unknown" "unknown" bin/act axtest "D14"
same   "암호 칸: 깊이 12 까지는 clear" "clear" bin/act axtest "D11"
RC=8 same   "암호 칸: 자식이 200 을 넘으면 unknown" "unknown" bin/act axtest "W201"
RC=8 same   "암호 칸: 모르는 것이 있어도 암호 칸이 보이면 found" "found" bin/act axtest "G(R,S)"
RC=8 same   "암호 칸: 시간이 다 되면 unknown" "unknown" bin/act axtest "G(L,G(L,L),L)" 2
same   "암호 칸: 시간 안에 다 훑으면 clear" "clear" bin/act axtest "G(L,G(L,L),L)" 99

# 끊김 처리 (신호를 보내지 않고 센다. 진짜 조작이 쓰는 함수를 그대로 부른다)
# sunk 는 나간 신호의 수다. 끊김 표시가 선 뒤에는 누르는 신호가 하나도 나가면 안 된다.
RC=130 has "끊김: 마우스를 누르기 전에 끊기면 신호 0개" "sunk=0 held=0 down=0" bin/act inttest mouse
RC=130 has "끊김: 키를 누르기 전에 끊기면 신호 0개" "sunk=0 held=0 down=0" bin/act inttest key
RC=130 has "끊김: 쓸어 넘기기 전에 끊기면 신호 0개" "sunk=0 held=0 down=0" bin/act inttest scroll
RC=130 has "끊김: 누르던 키 2개를 떼고 끝냄(누름 2 + 뗌 2)" "sunk=4 held=0 down=0" bin/act inttest held
RC=130 has "끊김: 누르던 마우스를 떼고 끝냄(누름 1 + 뗌 1)" "sunk=2 held=0 down=0" bin/act inttest mousedown
RC=11  has "쓸어 넘기다 다른 창이 덮으면 3걸음에서 멈춤" "sunk=3 held=0 down=0" bin/act inttest scrollcover
RC=13  has "신호를 만들지 못하면 누르지 않고 끝냄" "sunk=0 held=0 down=0" bin/act inttest nomake
RC=13  has "신호를 만들지 못하면 누르던 키를 떼고 끝냄(누름 1 + 뗌 1)" "sunk=2 held=0 down=0" bin/act inttest nomakeheld
RC=8  has "맥이 잠긴 채 키를 누르려 하면 신호 0개" "sunk=0 held=0 down=0" bin/act inttest maclockkey
RC=10 has "키 하나를 누른 뒤 맥이 잠기면 누르던 키를 떼고 멈춤" "sunk=2 held=0 down=0" bin/act inttest maclockmid
same "맥 잠금 값: 0 은 열림" "open" bin/act locktest 0
same "맥 잠금 값: 1 은 잠김" "locked" bin/act locktest 1
same "맥 잠금 값: 읽지 못하면 잠김으로 다룸" "locked" bin/act locktest unknown
has "맥 화면이 잠겨 있으면 맨 앞 앱은 로그인 창" "com.apple.loginwindow" bin/act inttest maclock
case "$("${TO[@]}" bin/act maclocked)" in 0|1|unknown) ok "맥 화면 잠금을 읽음(0, 1, unknown 가운데 하나)";; *) bad "맥 화면 잠금의 값이 이상함";; esac
OUT="$(for k in mouse key scroll held mousedown scrollcover nomake nomakeheld maclockkey maclockmid; do "${TO[@]}" bin/act inttest $k 2>&1; done)"
case "$OUT" in *"끊김을 놓쳤다"*) bad "끊김: 끊긴 뒤에도 계속 감";; *) ok "끊김: 끊긴 뒤에 계속 간 경우가 없음";; esac

# 창이 그대로인지의 판정 (묶음 명령이 읽은 창이 신호 직전에도 그 자리에 있어야 한다)
expect "창 묶기: 그대로면 통과" 0 bin/act movetest 172451 1000 100 316 695 "172451:1000:100:316:695"
expect "창 묶기: 움직였으면 거절" 5 bin/act movetest 172451 1000 100 316 695 "172451:1040:100:316:695"
expect "창 묶기: 크기가 바뀌었으면 거절" 5 bin/act movetest 172451 1000 100 316 695 "172451:1000:100:400:880"
expect "창 묶기: 사라졌으면 거절" 5 bin/act movetest 172451 1000 100 316 695 "999:1000:100:316:695"
expect "창 묶기: 인자 꼴이 틀리면 거절" 2 bin/act click 10 10 --win 1 2 3
expect "창 묶기: 위치에 소수가 있어도 1포인트 안이면 통과" 0 bin/act movetest 5 10 10 100 100 "5:10.5:10:100:100.4"
expect "창 묶기: 1포인트 넘게 다르면 거절" 5 bin/act movetest 5 10 10 100 100 "5:11.5:10:100:100"
# 묶음 명령이 창 값을 번호, x, y, 너비, 높이 순서로 넘기는지 본다
MIRRORTAP_SHOW_BIND=1 WINSPEC="172451 1000 100 316 695 2" same "창 묶기: 누르기에 창 값을 순서대로 넘김" "연습: act click 1100 300 --win 172451 1000 100 316 695" dry tap 200 400
MIRRORTAP_SHOW_BIND=1 WINSPEC="172451 1000 100 316 695 2" same "창 묶기: 쓸어 넘기기에도 넘김" "연습: act scroll 1158 447 0 -400 --win 172451 1000 100 316 695" dry swipe up
RC=4  has "키: 보내기 전에 맨 앞 앱이 다른 앱이면 신호 0개" "sunk=0 held=0" bin/act inttest keyfront0
RC=10 has "키: 하나 누른 뒤 맨 앞 앱이 바뀌면 누르던 키를 떼고 멈춤" "sunk=2 held=0" bin/act inttest keyfront1

# 맨 앞 앱을 정하는 규칙 (두 답이 다르면 미러링이 아닌 쪽을 믿는다)
same "맨 앞 앱: 두 답이 모두 미러링이면 미러링" "$M" bin/act fronttest decide "$M" "$M"
same "맨 앞 앱: 초점 앱이 다른 앱이면 그 앱" "com.x.other" bin/act fronttest decide "$M" com.x.other
same "맨 앞 앱: 초점 앱을 못 읽으면 모름(NSWorkspace 하나만 믿지 않음)" "?" bin/act fronttest decide "$M" none
same "맨 앞 앱: 초점 앱만 미러링이면 미러링이 아님" "com.x.other" bin/act fronttest decide com.x.other "$M"
same "맨 앞 앱: 미러링이 스스로 맨 앞이 아니라고 하면 미러링이 아님" "?not-mirroring" bin/act fronttest decide "$M" "?not-mirroring"
same "맨 앞 앱: 다른 앱이 맨 앞이고 미러링도 아니라고 하면 그 앱" "com.x.other" bin/act fronttest decide com.x.other "?not-mirroring"
expect "맨 앞 앱: 모르면 글자를 치지 않음" 4 bin/act fronttest "?" 0 5
expect "맨 앞 앱: 모르면 누르지 않음" 5 bin/act fronttest "?" mouse

# 쓸어 넘기기 신호 (만들기만 한다. 걸음마다 자리가 박혔는지, 양의 합이 맞는지 본다)
same "스크롤 신호: 자리가 박히고 양의 합이 맞음" "steps=10 pinned=1 dx=0 dy=-405" bin/act scrolltest 500 300 0 -405
same "스크롤 신호: 작은 양도 버리지 않음" "steps=10 pinned=1 dx=7 dy=0" bin/act scrolltest 500 300 7 0

# 맨 앞 앱 판정 (가짜 값. 신호를 보내지 않는다. 진짜 맨 앞 앱에 기대지 않는다)
expect "맨 앞 앱: 미러링이면 통과" 0 bin/act fronttest com.apple.ScreenContinuity 0 5
expect "맨 앞 앱: 다른 앱이면 아무것도 치지 않음" 4 bin/act fronttest com.x.other 0 5
expect "맨 앞 앱: 치다가 바뀌면 일부 보냄" 10 bin/act fronttest com.x.other 3 5

# 3. 글자 읽기 (가짜 화면 그림, 자리 차이 15픽셀 안)
if true; then
  OUT="$("${TO[@]}" bin/ocr tests/fixtures/fake-screen.png)"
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
same "누르기 좌표 바꾸기 (배율 2)" "연습: act click 1100 300" dry tap 200 400
WINSPEC="1 1000 100 632 1390 1" same "누르기 좌표 바꾸기 (배율 1)" "연습: act click 1200 500" dry tap 200 400
same "길게 누르기" "연습: act press 1100 300 800" dry press 200 400
same "쓸어 넘기기 기본 자리는 창 가운데" "연습: act scroll 1158 447 0 -400" dry swipe up
same "쓸어 넘기기 자리와 세기" "연습: act scroll 1050 150 250 0" dry swipe right 100 100 250
same "글자 치기" "연습: act type 가나 ab" dry type "가나 ab"
has  "글자로 누르기: 보내기" "연습: act click 1249 449" dry tap-text "보내기"
has  "글자로 누르기: --up 70 은 글자 위 70픽셀을 누름" "연습: act click 1249 414" dry tap-text "보내기" --up 70
expect "글자로 누르기: --up 이 숫자가 아니면 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap-text "보내기" --up abc
expect "글자로 누르기: --up 이 400 을 넘으면 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap-text "보내기" --up 401
expect "글자로 누르기: --up 으로 도구 막대 띠에 닿으면 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap-text "12:34" --up 100
expect "--up 은 tap-text 에만" 2 env MIRRORTAP_DRY=1 ./mirrortap tap 10 100 --up 70
expect "글자로 누르기: 일부만 맞는 글은 그냥은 누르지 않음" 6 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap-text "카카오"
RC=6 has  "글자로 누르기: 일부만 맞는 글을 알려 줌" "--contains" dry tap-text "카카오"
has  "글자로 누르기: --contains 는 그 글의 가운데를 누름" "연습: act click 1185 625" dry tap-text "카카오" --contains
RC=6 has  "글 찾기: 찾는 글에 역사선이 있어도 오류 없이 없다고 함" "화면에 그 글이 없다" dry find 'a\tb'
expect "글자로 누르기: 빈 글은 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap-text ""
expect "글자로 누르기: 없는 글은 거절" 6 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap-text "없는글자"
expect "글자로 누르기: 두 군데면 누르지 않음" 7 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-dup.png" ./mirrortap tap-text "확인"
IMG="$FX/fake-dup.png" has "글자로 누르기: 둘째를 고름" "연습: act click 1157 649" dry tap-text "확인" 2
expect "글자로 누르기: 범위 밖 순서는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-dup.png" ./mirrortap tap-text "확인" 5
has  "글 찾기" "카카오톡" dry find "카카오"
expect "글 찾기: 없으면 종료값 6" 6 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap find "없는글자"
has  "글자 읽기 JSON" '"items"' dry text --json
same "상태: 열림" "ok" dry state
has  "홈: 확인한 창 크기에서는 도구 막대의 단추를 누름" "연습: act click 1240 119" dry home
WINSPEC="1 1000 100 400 880 2" same "홈: 창 크기가 다르면 단축키" "연습: act key home" dry home
WINSPEC="1 1000 100 695 316 2" same "홈: 가로 화면이면 단축키" "연습: act key home" dry home
same "기다리기: 멈춘 화면" "ok" dry wait
for c in where front doctor state wait; do expect "보는 명령 $c: 남는 인자는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap $c extra; done
WINSPEC="172451 1000 100 316 695 2" same "창 번호가 6자리여도 됨" "연습: act click 1100 300" dry tap 200 400
WINSPEC="4000000000 1000 100 316 695 2" same "창 번호가 10자리여도 됨" "연습: act click 1100 300" dry tap 200 400
MARK2="${TMPDIR:-/tmp}/mirrortap-test-mark2.$$"
expect "창 번호가 숫자가 아니면 거절" 1 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="x[\$(touch $MARK2)] 1000 100 316 695 2" ./mirrortap tap 100 100
[ ! -e "$MARK2" ] && ok "창 값에 끼워 넣은 명령이 실행되지 않음" || { bad "창 값에 끼워 넣은 명령이 실행됨"; rm -f "$MARK2"; }
MIRRORTAP_PERM="$P_OK" has "점검: 잠기지 않음을 알려 줌" "잠기지 않음" dry doctor
# 점검 명령: 권한 값을 가짜로 준다. 이 맥의 권한에 기대지 않는다.
MIRRORTAP_PERM="$P_OK" has "점검: 모두 되면 종료값 0" "됨    손쉬운 사용 권한" dry doctor
RC=9 MIRRORTAP_PERM="accessibility=0 screen=1" has "점검: 손쉬운 사용 권한이 없으면 종료값 9" "안 됨 손쉬운 사용 권한" dry doctor
RC=9 MIRRORTAP_PERM="accessibility=1 screen=0" has "점검: 화면 기록 권한이 없으면 종료값 9" "안 됨 화면 기록 권한" dry doctor
RC=1 MIRRORTAP_PERM="$P_OK" WINSPEC="1 1000 100 316 695 9" has "점검: 창 값이 이상하면 종료값 1" "읽지 못했다" dry doctor
expect "연습 방식이 아니면 가짜 권한 값을 거절" 2 env MIRRORTAP_PERM="$P_OK" ./mirrortap doctor
expect "연습 방식이 아니면 창 값 찍기를 거절" 2 env MIRRORTAP_SHOW_BIND=1 ./mirrortap tap 100 100
expect "창 값이 이상하면 거절" 1 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 7" ./mirrortap tap 100 100
same "쓸어 넘기기: 숫자 하나는 세기" "연습: act scroll 1158 447 0 -500" dry swipe up 500
same "쓸어 넘기기: 숫자 둘은 자리" "연습: act scroll 1050 150 0 400" dry swipe down 100 100
expect "쓸어 넘기기: 음수 세기는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" ./mirrortap swipe up -400
expect "쓸어 넘기기: 너무 큰 세기는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" ./mirrortap swipe up 3001
expect "누르기: 그림 밖 좌표는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap 700 100
expect "누르기: 창의 도구 막대 자리는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap 480 38
expect "길게 누르기: 창의 도구 막대 자리는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap press 480 38
expect "쓸어 넘기기: 창의 도구 막대 자리는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap swipe up 300 20
same "누르기: 도구 막대 바로 아래는 누름" "연습: act click 1100 136" dry tap 200 72
expect "글자로 누르기: 도구 막대 띠 안의 글은 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-top.png" ./mirrortap tap-text "편집"
IMG="$FX/fake-top.png" has "글자로 누르기: 띠 아래의 글은 누름" "연습: act click" dry tap-text "완료"
expect "누르기: 음수 좌표는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap -5 100
expect "길게 누르기: 시간이 범위 밖이면 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" ./mirrortap press 10 10 5001
expect "키: 모르는 이름은 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" ./mirrortap key paste
same "키: 홈 단축키" "연습: act key home" dry key home
expect "글자 치기: 빈 글은 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap type ""
same "글자 치기: -- 뒤는 옵션으로 읽지 않음" "연습: act type --shot" dry type -- "--shot"
expect "--shot 은 보는 명령에 붙이면 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap state --shot /tmp/x.png
expect "--contains 는 다른 명령에 붙이면 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap 1 1 --contains

# 5-1. 시험용 변수는 연습 방식에서만 받는다 (가짜 그림으로 잠금 검사를 속이지 못하게)
expect "연습 방식이 아니면 가짜 그림을 거절" 2 env MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap type "abc"
expect "연습 방식이 아니면 가짜 창을 거절" 2 env MIRRORTAP_WIN="1 1000 100 316 695 2" ./mirrortap tap 100 100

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
expect "잠금: 단축키 거절" 8 "${LOCK[@]}" key home

# 6-0. 앱 안의 로그인 화면은 잠금이 아니다 ("login password", "Locked" 같은 글이 있어도)
IMG="$FX/fake-login.png" same "앱의 로그인 화면을 잠금으로 보지 않음" "ok" dry state
IMG="$FX/fake-login.png" has "앱의 로그인 화면에서는 누를 수 있음" "연습: act click" dry tap-text "계속"

# 6-0-1. 맥 화면이 잠겼거나 잠겼는지 모르면 아무것도 하지 않는다 (가짜 값)
ML=(env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png")
expect "맥 잠금: 잠겼으면 누르지 않음" 8 "${ML[@]}" MIRRORTAP_MACLOCKED=1 ./mirrortap tap 100 100
expect "맥 잠금: 잠겼으면 치지 않음" 8 "${ML[@]}" MIRRORTAP_MACLOCKED=1 ./mirrortap type "abc"
expect "맥 잠금: 모르면 치지 않음" 8 "${ML[@]}" MIRRORTAP_MACLOCKED=unknown ./mirrortap type "abc"
RC=8 has "맥 잠금: state 는 locked" "locked" "${ML[@]}" MIRRORTAP_MACLOCKED=1 ./mirrortap state
RC=8 has "맥 잠금: 읽지 못하면 state 는 unknown" "unknown" "${ML[@]}" MIRRORTAP_MACLOCKED=unknown ./mirrortap state
RC=8 has "맥 잠금: 점검 명령이 맥이 잠겼다고 함(미러링을 켜라고 하지 않음)" "맥 화면이 잠겨 있다" "${ML[@]}" MIRRORTAP_MACLOCKED=1 MIRRORTAP_PERM="$P_OK" ./mirrortap doctor
RC=8 has "맥 잠금: 창이 없어도 점검 명령은 맥 잠금을 먼저 알림" "맥 화면이 잠겨 있다" env MIRRORTAP_DRY=1 MIRRORTAP_WIN="x" MIRRORTAP_MACLOCKED=1 MIRRORTAP_PERM="$P_OK" ./mirrortap doctor
MIRRORTAP_PERM="$P_OK" has "맥 잠금: 열려 있으면 점검 명령이 그렇게 알림" "맥 화면이 잠기지 않음" dry doctor
RC=8 has "맥 잠금: 창이 없다고 하지 않고 잠겼다고 함" "맥 화면이 잠겨 있다" "${ML[@]}" MIRRORTAP_MACLOCKED=1 ./mirrortap shot
expect "맥 잠금: 열려 있으면 누름" 0 "${ML[@]}" MIRRORTAP_MACLOCKED=0 ./mirrortap tap 100 100
expect "연습 방식이 아니면 가짜 맥 잠금 값을 거절" 2 env MIRRORTAP_MACLOCKED=0 ./mirrortap tap 100 100

# 6-1. 글자를 읽지 못한 화면: 잠겼는지 모른다. 모르면 하지 않는다.
BLANK="$(mktemp -d "${TMPDIR:-/tmp}/mirrortap-test.XXXXXX")"
sips -z 40 40 "$FX/fake-screen.png" --out "$BLANK/blank.png" >/dev/null 2>&1   # 글자를 읽을 수 없게 줄인 그림
UNK=(env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$BLANK/blank.png" ./mirrortap)
expect "모름: state 는 종료값 8" 8 "${UNK[@]}" state
RC=8 has    "모름: state 는 unknown 이라고 함" "unknown" "${UNK[@]}" state
expect "모름: 누르기 거절" 8 "${UNK[@]}" tap 100 100
expect "모름: 글자 치기 거절" 8 "${UNK[@]}" type "abc"
RC=8 has    "모름: 점검 명령이 알 수 없다고 함" "알 수 없다" "${UNK[@]:0:4}" MIRRORTAP_PERM="$P_OK" ./mirrortap doctor
RC=8 has    "글자 없는 화면: 미러링 앱이 꺼져 있으면 모름" "켜져 있지 않아서" "${UNK[@]:0:4}" MIRRORTAP_LOCKCHECK=norun ./mirrortap state
# 글자가 없는 화면(사진, 영상)은 창 안의 암호 칸 검사로 가린다
expect "글자 없는 화면: 암호 칸이 없으면 열림" 0 "${UNK[@]:0:4}" MIRRORTAP_LOCKCHECK=clear ./mirrortap state
has    "글자 없는 화면: 암호 칸이 없으면 누름" "연습: act click" "${UNK[@]:0:4}" MIRRORTAP_LOCKCHECK=clear ./mirrortap tap 100 100
expect "글자 없는 화면: 암호 칸이 있으면 잠김" 8 "${UNK[@]:0:4}" MIRRORTAP_LOCKCHECK=found ./mirrortap tap 100 100
expect "글자 없는 화면: 창 구조를 못 읽으면 하지 않음" 8 "${UNK[@]:0:4}" MIRRORTAP_LOCKCHECK=unknown ./mirrortap type "abc"
# 손쉬운 사용 권한이 없어서 창 구조를 못 읽은 것은 잠금 문제가 아니라 권한 문제다(종료값 9)
expect "권한이 없어 창 구조를 못 읽으면 종료값 9" 9 "${ML[@]}" MIRRORTAP_LOCKCHECK=noaccess ./mirrortap tap 100 100
RC=9 has "권한이 없으면 state 가 권한을 알려 줌" "손쉬운 사용 권한이 없어서" "${ML[@]}" MIRRORTAP_LOCKCHECK=noaccess ./mirrortap state
RC=8 has    "잠금: 점검 명령이 잠겼다고 함" "잠겨 있다" "${LOCK[@]:0:4}" MIRRORTAP_PERM="$P_OK" ./mirrortap doctor
rm -rf "${BLANK:?}"

# 6-2. 창을 앞으로 부르는 사이 화면이 바뀐 경우 (부른 뒤의 화면을 다른 그림으로 준다)
AFTER=(env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png")
expect "그사이 잠기면 누르지 않음" 8 "${AFTER[@]}" MIRRORTAP_IMAGE_AFTER="$FX/fake-locked.png" ./mirrortap tap 100 100
expect "그사이 잠기면 치지 않음" 8 "${AFTER[@]}" MIRRORTAP_IMAGE_AFTER="$FX/fake-locked.png" ./mirrortap type "abc"
expect "그사이 글이 사라지면 누르지 않음" 6 "${AFTER[@]}" MIRRORTAP_IMAGE_AFTER="$FX/fake-dup.png" ./mirrortap tap-text "보내기"
expect "그사이 화면이 그대로면 누름" 0 "${AFTER[@]}" MIRRORTAP_IMAGE_AFTER="$FX/fake-screen.png" ./mirrortap tap-text "보내기"
expect "연습 방식이 아니면 부른 뒤 그림을 거절" 2 env MIRRORTAP_IMAGE_AFTER="$FX/fake-screen.png" ./mirrortap tap 100 100
expect "연습 방식이 아니면 가짜 잠금 답을 거절" 2 env MIRRORTAP_LOCKCHECK=clear ./mirrortap type "abc"
# 글자가 있는 화면에서도 창 안에 암호 칸이 있으면 잠김이다 (모르는 언어의 잠금 화면)
expect "글귀는 모르지만 암호 칸이 있으면 잠김" 8 "${AFTER[@]}" MIRRORTAP_LOCKCHECK=found ./mirrortap tap 100 100
RC=8 has    "글귀는 모르지만 암호 칸이 있으면 state 는 locked" "locked" "${AFTER[@]}" MIRRORTAP_LOCKCHECK=found ./mirrortap state

# 7. 자리 표시와 조작 뒤 찍기
T="$(mktemp -d "${TMPDIR:-/tmp}/mirrortap-test.XXXXXX")"
dry mark 498 699 "$T/mark.png" >/dev/null 2>&1; [ -s "$T/mark.png" ] && ok "자리 표시 그림이 생김" || bad "자리 표시 그림이 없음"
expect "자리 표시: 그림 밖 좌표는 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap mark 5000 10 "$T/x.png"
dry tap 200 400 --shot "$T/after.png" >/dev/null 2>&1; [ -s "$T/after.png" ] && ok "조작 뒤 찍기 그림이 생김" || bad "조작 뒤 찍기 그림이 없음"
expect "--shot 뒤에 경로가 없으면 거절" 2 env MIRRORTAP_DRY=1 ./mirrortap tap 1 1 --shot
[ "$(stat -f '%Lp' "$T/after.png")" = "600" ] && ok "찍은 그림은 만든 사람만 읽음" || bad "찍은 그림의 권한이 600 이 아님"
( umask 022; : > "$T/old.png" ); chmod 644 "$T/old.png"
dry shot "$T/old.png" >/dev/null 2>&1; [ "$(stat -f '%Lp' "$T/old.png")" = "600" ] && ok "이미 있던 누구나 읽는 파일에 찍어도 권한은 600" || bad "이미 있던 파일의 권한이 600 이 아님"
dry mark 498 699 "$T/old.png" >/dev/null 2>&1; [ "$(stat -f '%Lp' "$T/old.png")" = "600" ] && ok "자리 표시 그림의 권한도 600" || bad "자리 표시 그림의 권한이 600 이 아님"
RC=1 has "찍기: 없는 폴더에는 두지 못했다고 알림" "두지 못했다" dry shot "$T/no-such-dir/x.png"
expect "찍기: 없는 폴더는 종료값 1" 1 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap shot "$T/no-such-dir/x.png"
expect "조작 뒤 찍기: 없는 폴더는 종료값 12" 12 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap 100 100 --shot "$T/no-such-dir/x.png"
expect "찍기: 경로가 폴더면 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap shot "$T"
RC=1 has "자리 표시: 없는 폴더에는 두지 못했다고 알림" "두지 못했다" dry mark 498 699 "$T/no-such-dir/x.png"
expect "자리 표시: 경로가 폴더면 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap mark 10 10 "$T"
expect "조작 뒤 찍기: 경로가 폴더면 조작 전에 거절" 2 env MIRRORTAP_DRY=1 MIRRORTAP_WIN="1 1000 100 316 695 2" MIRRORTAP_IMAGE="$FX/fake-screen.png" ./mirrortap tap 100 100 --shot "$T"
P="$(dry shot 2>/dev/null)"; case "$P" in */mirrortap-shot.*/shot.png) ok "경로를 안 주면 새 임시 폴더에 찍음";; *) bad "기본 경로가 이상함: $P";; esac
[ -n "$P" ] && rm -rf "$(dirname "$P")"
rm -rf "${T:?}"

echo "----"
echo "통과 $PASS, 실패 $FAIL"
[ "$FAIL" -eq 0 ]
