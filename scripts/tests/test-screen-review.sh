#!/usr/bin/env bash
# screen-review.sh — 화면 목업 댓글 도구 (20261218)
# 잠그는 계약: ① 원본 html 은 그대로, 응답에만 댓글 도구가 붙는다 ② 127.0.0.1 에서만 듣는다
#   ③ 표식 헤더 없는 쓰기·경로 탈출·숨은 폴더·잘못된 입력은 거부된다 ④ 댓글·답글·해결·보내기가 파일에 남는다
#   ⑤ wait 는 보낸 댓글에서 끝나고 Claude 답글이 보냄을 끈다 ⑥ snapshot 이 이전 버전으로 보인다 ⑦ stop 이 서버를 끈다
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
SH="$PLUGIN/scripts/screen-review.sh"

if ! command -v python3 >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  ok "SR0 skipped — python3·curl 미설치"
  finish
  exit 0
fi

D=$(mktemp -d); mkdir -p "$D/screens"
trap 'SCREEN_REVIEW_ROOT="$D" bash "$SH" stop >/dev/null 2>&1; rm -rf "$D"' EXIT
ORIG='<!DOCTYPE html><html><body><main><h1 id="t">주문 목록</h1><button>조회</button></main></body></html>'
printf '%s' "$ORIG" > "$D/screens/order-list.html"
run() { SCREEN_REVIEW_ROOT="$D" bash "$SH" "$@"; }
post() {  # $1 action  $2 json  [$3 헤더 생략 여부]
  if [ "${3:-}" = "nohdr" ]; then
    curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d "$2" "$BASE/__review/$1"
  else
    curl -s -w '\n%{http_code}' -X POST -H 'Content-Type: application/json' -H 'X-Screen-Review: 1' -d "$2" "$BASE/__review/$1"
  fi
}

# ── 시작 ──
out=$(run start order-list); rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -qE '^REVIEW-URL: http://127\.0\.0\.1:[0-9]+/review/order-list$' \
  && ok "SR1 start 가 127.0.0.1 주소를 낸다" || ng "SR1 start: rc=$rc $out"
BASE=$(echo "$out" | sed -E 's#^REVIEW-URL: (http://127\.0\.0\.1:[0-9]+)/.*#\1#')
out2=$(run start order-list)
[ "$out2" = "$out" ] && ok "SR1.b 이미 떠 있으면 재사용" || ng "SR1.b $out2"
run start nope >/dev/null 2>&1; [ $? -eq 2 ] && ok "SR1.c 없는 화면은 rc 2" || ng "SR1.c"

# ── ① 원본 그대로 · 응답에만 도구 ──
page=$(curl -s "$BASE/screens/order-list.html")
echo "$page" | grep -q '/__review/overlay.js" data-screen="order-list"' && ok "SR2 응답에 댓글 도구가 붙는다" || ng "SR2 $page"
[ "$(cat "$D/screens/order-list.html")" = "$ORIG" ] && ok "SR2.b 원본 파일은 그대로" || ng "SR2.b"
curl -s "$BASE/__review/overlay.js" | grep -q 'attachShadow' && ok "SR2.c overlay.js 제공" || ng "SR2.c"
shell=$(curl -s "$BASE/review/order-list")
echo "$shell" | grep -q '<iframe title="order-list" src="/screens/order-list.html">' \
  && echo "$shell" | grep -q "'1280 × 800'" && echo "$shell" | grep -q '모바일' \
  && ok "SR2.d 위쪽 막대 화면이 화면을 iframe 으로 싣고 뷰포트 메뉴를 갖는다" || ng "SR2.d $shell"
code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/review/nope")
[ "$code" = 404 ] && ok "SR2.e 없는 화면의 막대 화면은 404" || ng "SR2.e $code"
curl -s "$BASE/__review/state?screen=order-list" | grep -q '"user": "' && ok "SR2.f state 가 아바타 이름을 준다" || ng "SR2.f"

# ── ③ 거부 ──
[ "$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"x"}' nohdr)" = 403 ] \
  && ok "SR3 표식 헤더 없는 쓰기는 403" || ng "SR3"
code=$(curl -s -o /dev/null -w '%{http_code}' --path-as-is "$BASE/screens/../../etc/passwd")
[ "$code" = 404 ] && ok "SR3.b 경로 탈출 404" || ng "SR3.b $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/screens/.review/order-list.json")
[ "$code" = 404 ] && ok "SR3.c 숨은 폴더(댓글 파일)는 화면으로 내주지 않는다" || ng "SR3.c $code"
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"   "}'); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR3.d 빈 댓글 400" || ng "SR3.d $r"
r=$(post thread '{"screen":"../x","anchor":{"selector":"#t"},"text":"a"}'); [ "${r##*$'\n'}" = 404 ] \
  && ok "SR3.e 잘못된 화면 이름 404" || ng "SR3.e $r"
r=$(post thread '{"screen":"order-list","text":"a"}'); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR3.f anchor 없는 댓글 400" || ng "SR3.f $r"

# ── ④ 댓글·답글·해결·보내기 ──
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t","text":"주문 목록","x":0.5,"y":0.5},"text":"제목을 빨간색으로","send":false}')
[ "${r##*$'\n'}" = 200 ] && echo "$r" | grep -q '"n": 1' && ok "SR4 새 댓글 #1" || ng "SR4 $r"
post thread '{"screen":"order-list","anchor":{"selector":"main > button:nth-of-type(1)"},"text":"버튼 크게","send":true}' >/dev/null
J="$D/screens/.review/order-list.json"
[ -f "$J" ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); t=d["threads"]; assert [x["n"] for x in t]==[1,2]; assert t[0]["pending"] is False and t[1]["pending"] is True; assert t[0]["anchor"]["text"]=="주문 목록"' "$J" \
  && ok "SR4.b 파일에 두 스레드·보냄 상태가 남는다" || ng "SR4.b $(cat "$J" 2>/dev/null)"
state=$(curl -s "$BASE/__review/state?screen=order-list")
echo "$state" | grep -q '"version"' && echo "$state" | grep -q '버튼 크게' && ok "SR4.c state 응답" || ng "SR4.c $state"
r=$(post thread '{"screen":"order-list","anchor":{"selector":"main","x":0.1,"y":0.2,"w":0.5,"h":0.25,"tag":"main"},"text":"이 영역 여백","send":false}')
python3 -c 'import json,sys; t=json.load(open(sys.argv[1]))["threads"][-1]; a=t["anchor"]; assert (a["w"],a["h"])==(0.5,0.25); assert "w" not in json.load(open(sys.argv[1]))["threads"][0]["anchor"]' "$J" \
  && run list order-list | grep -q '#3 \[열림\] main  (영역 x=0.1 y=0.2 w=0.5 h=0.25)' \
  && ok "SR4.e 드래그 영역 댓글은 크기가 남고 list 에 영역으로 보인다" || ng "SR4.e $r $(run list order-list)"
post delete '{"screen":"order-list","n":3}' >/dev/null
lst=$(run list order-list --pending)
echo "$lst" | grep -q '#2 \[열림·보냄\]' && ! echo "$lst" | grep -q '#1 ' && ok "SR4.d list --pending 은 보낸 것만" || ng "SR4.d $lst"

# ── ⑤ wait · reply ──
w=$(run wait order-list --timeout 2); rc=$?
[ $rc -eq 0 ] && echo "$w" | grep -q 'REVIEW-SENT: order-list — 댓글 #2' && ok "SR5 wait 이 보낸 댓글에서 끝난다" || ng "SR5 rc=$rc $w"
run reply order-list 2 "버튼 패딩을 12px 로 키웠어요" && run list order-list | grep -q 'Claude: 버튼 패딩을' \
  && ok "SR5.b Claude 답글" || ng "SR5.b"
w=$(run wait order-list --timeout 1); rc=$?
[ $rc -eq 3 ] && ok "SR5.c 답글이 보냄을 꺼 wait 이 시간 초과(rc 3)" || ng "SR5.c rc=$rc $w"
post comment '{"screen":"order-list","n":2,"text":"조금 더","send":true}' >/dev/null
run wait order-list --timeout 2 >/dev/null; [ $? -eq 0 ] && ok "SR5.d 사용자 답글+보내기가 다시 깨운다" || ng "SR5.d"
run resolve order-list 2 && run list order-list | grep -q '#2 \[해결\]' && ok "SR5.e resolve" || ng "SR5.e"
run reply order-list 9 "x" 2>/dev/null; [ $? -ne 0 ] && ok "SR5.f 없는 댓글 번호는 실패" || ng "SR5.f"
r=$(post status '{"screen":"order-list","n":2,"status":"open"}'); [ "${r##*$'\n'}" = 200 ] && ok "SR5.g 다시 열기" || ng "SR5.g $r"
r=$(post delete '{"screen":"order-list","n":1}'); [ "${r##*$'\n'}" = 200 ] && ! run list order-list | grep -q '#1 ' \
  && ok "SR5.h 삭제" || ng "SR5.h $r"

# ── ⑥ snapshot ──
snap=$(run snapshot order-list)
[ -f "$D/$snap" ] && curl -s "$BASE/__review/state?screen=order-list" | grep -q "$(basename "$snap")" \
  && ok "SR6 snapshot 이 이전 버전 목록에 보인다" || ng "SR6 $snap"
hist=$(curl -s "$BASE/__review/history/order-list/$(basename "$snap")")
[ "$hist" = "$ORIG" ] && ok "SR6.b 이전 버전은 댓글 도구 없이 원본 그대로" || ng "SR6.b"

# ── ② 듣는 주소 ──
port=$(cat "$D/screens/.review/server.port")
if command -v lsof >/dev/null 2>&1; then
  lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>/dev/null | grep -q '127.0.0.1:' && ok "SR7 127.0.0.1 에서만 듣는다" || ng "SR7 $(lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>&1)"
else
  ok "SR7 skipped — lsof 없음"
fi

# ── ⑦ stop ──
pid=$(cat "$D/screens/.review/server.pid")
run stop | grep -q REVIEW-STOPPED && ! kill -0 "$pid" 2>/dev/null && [ "$(run status)" = REVIEW-STOPPED ] \
  && ok "SR8 stop 이 서버를 끈다" || ng "SR8"

finish
