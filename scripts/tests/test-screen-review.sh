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
# SR0 이름 조회(역방향 DNS)에 기대지 않고 뜬다 — 느린 네트워크에서 그 조회가 대기 상한을 넘겨 맥 CI 가 세 번 떨어졌다(20261226)
cat > "$D/nodns.py" <<'PY'
import os, socket, sys, threading, time
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import review
def boom(*a): raise RuntimeError("이름 조회를 했다")
socket.getfqdn = boom
port = os.path.join(sys.argv[2], "nodns.port")
t = threading.Thread(target=review.serve, args=(sys.argv[2], port, 1), daemon=True); t.start()
while t.is_alive() and not os.path.exists(port): time.sleep(0.02)
print("up" if os.path.exists(port) else "down")
PY
[ "$(python3 -I "$D/nodns.py" "$PLUGIN/scripts/_internal/screen-review" "$D" 2>/dev/null)" = up ] && ok "SR0.a ★ 이름 조회 없이 서버가 뜬다" || fail "SR0.a"
# SR0.b 제때 못 뜨면 사유를 말하고, 띄우던 것을 남기지 않는다
mkdir -p "$D/bin"; printf '#!/bin/bash\necho "느린 서버" >&2\necho $$ > "%s/slow.pid"\nexec /bin/sleep 60\n' "$D" > "$D/bin/python3"; chmod +x "$D/bin/python3"
out=$(PATH="$D/bin:$PATH" SCREEN_REVIEW_START_SEC=2 SCREEN_REVIEW_ROOT="$D" bash "$SH" start 2>&1); rc=$?
for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$(cat "$D/slow.pid" 2>/dev/null)" 2>/dev/null || break; sleep 0.2; done
[ "$rc" = 2 ] && [ -s "$D/slow.pid" ] && ! kill -0 "$(cat "$D/slow.pid")" 2>/dev/null && [ ! -e "$D/screens/.review/server.pid" ] && case "$out" in *"느린 서버"*) true ;; *) false ;; esac \
  && ok "SR0.b 제때 못 뜨면 사유를 말하고 띄우던 프로세스를 끈다" || fail "SR0.b rc=$rc $out"

out=$(run start order-list 2>"$D/start.err"); rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -qE '^REVIEW-URL: http://127\.0\.0\.1:[0-9]+/review/order-list$' \
  && ok "SR1 start 가 127.0.0.1 주소를 낸다" || fail "SR1 start: rc=$rc $out $(tr '\n' ' ' < "$D/start.err")"
BASE=$(echo "$out" | sed -E 's#^REVIEW-URL: (http://127\.0\.0\.1:[0-9]+)/.*#\1#')
out2=$(run start order-list)
[ "$out2" = "$out" ] && ok "SR1.b 이미 떠 있으면 재사용" || fail "SR1.b $out2"
run start nope >/dev/null 2>&1; [ $? -eq 2 ] && ok "SR1.c 없는 화면은 rc 2" || fail "SR1.c"

# ── ① 원본 그대로 · 응답에만 도구 ──
page=$(curl -s "$BASE/screens/order-list.html")
echo "$page" | grep -q '/__review/overlay.js" data-screen="order-list"' && ok "SR2 응답에 댓글 도구가 붙는다" || fail "SR2 $page"
[ "$(cat "$D/screens/order-list.html")" = "$ORIG" ] && ok "SR2.b 원본 파일은 그대로" || fail "SR2.b"
curl -s "$BASE/__review/overlay.js" | grep -q 'attachShadow' && ok "SR2.c overlay.js 제공" || fail "SR2.c"
shell=$(curl -s "$BASE/review/order-list")
echo "$shell" | grep -q '<iframe title="order-list" src="/screens/order-list.html">' \
  && echo "$shell" | grep -q "'1280 × 800'" && echo "$shell" | grep -q '모바일' \
  && ok "SR2.d 위쪽 막대 화면이 화면을 iframe 으로 싣고 뷰포트 메뉴를 갖는다" || fail "SR2.d $shell"
code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/review/nope")
[ "$code" = 404 ] && ok "SR2.e 없는 화면의 막대 화면은 404" || fail "SR2.e $code"
curl -s "$BASE/__review/state?screen=order-list" | grep -q '"user": "' && ok "SR2.f state 가 아바타 이름을 준다" || fail "SR2.f"

# ── ③ 거부 ──
[ "$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"x"}' nohdr)" = 403 ] \
  && ok "SR3 표식 헤더 없는 쓰기는 403" || fail "SR3"
code=$(curl -s -o /dev/null -w '%{http_code}' --path-as-is "$BASE/screens/../../etc/passwd")
[ "$code" = 404 ] && ok "SR3.b 경로 탈출 404" || fail "SR3.b $code"
code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/screens/.review/order-list.json")
[ "$code" = 404 ] && ok "SR3.c 숨은 폴더(댓글 파일)는 화면으로 내주지 않는다" || fail "SR3.c $code"
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"   "}'); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR3.d 빈 댓글 400" || fail "SR3.d $r"
r=$(post thread '{"screen":"../x","anchor":{"selector":"#t"},"text":"a"}'); [ "${r##*$'\n'}" = 404 ] \
  && ok "SR3.e 잘못된 화면 이름 404" || fail "SR3.e $r"
r=$(post thread '{"screen":"order-list","text":"a"}'); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR3.f anchor 없는 댓글 400" || fail "SR3.f $r"

# ── ④ 댓글·답글·해결·보내기 ──
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t","text":"주문 목록","x":0.5,"y":0.5},"text":"제목을 빨간색으로","send":false}')
[ "${r##*$'\n'}" = 200 ] && echo "$r" | grep -q '"n": 1' && ok "SR4 새 댓글 #1" || fail "SR4 $r"
post thread '{"screen":"order-list","anchor":{"selector":"main > button:nth-of-type(1)"},"text":"버튼 크게","send":true}' >/dev/null
J="$D/screens/.review/order-list.json"
[ -f "$J" ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); t=d["threads"]; assert [x["n"] for x in t]==[1,2]; assert t[0]["pending"] is False and t[1]["pending"] is True; assert t[0]["anchor"]["text"]=="주문 목록"' "$J" \
  && ok "SR4.b 파일에 두 스레드·보냄 상태가 남는다" || fail "SR4.b $(cat "$J" 2>/dev/null)"
state=$(curl -s "$BASE/__review/state?screen=order-list")
echo "$state" | grep -q '"version"' && echo "$state" | grep -q '버튼 크게' && ok "SR4.c state 응답" || fail "SR4.c $state"
r=$(post thread '{"screen":"order-list","anchor":{"selector":"main","x":0.1,"y":0.2,"w":0.5,"h":0.25,"tag":"main"},"text":"이 영역 여백","send":false}')
python3 -c 'import json,sys; t=json.load(open(sys.argv[1]))["threads"][-1]; a=t["anchor"]; assert (a["w"],a["h"])==(0.5,0.25); assert "w" not in json.load(open(sys.argv[1]))["threads"][0]["anchor"]' "$J" \
  && run list order-list | grep -q '#3 \[열림\] main  (영역 x=0.1 y=0.2 w=0.5 h=0.25)' \
  && ok "SR4.e 드래그 영역 댓글은 크기가 남고 list 에 영역으로 보인다" || fail "SR4.e $r $(run list order-list)"
post delete '{"screen":"order-list","n":3}' >/dev/null
lst=$(run list order-list --pending)
echo "$lst" | grep -q '#2 \[열림·보냄\]' && ! echo "$lst" | grep -q '#1 ' && ok "SR4.d list --pending 은 보낸 것만" || fail "SR4.d $lst"

# ── ⑤ wait · reply ──
w=$(run wait order-list --timeout 2); rc=$?
[ $rc -eq 0 ] && echo "$w" | grep -q 'REVIEW-SENT: order-list — 댓글 #2' && ok "SR5 wait 이 보낸 댓글에서 끝난다" || fail "SR5 rc=$rc $w"
run reply order-list 2 "버튼 패딩을 12px 로 키웠어요" && run list order-list | grep -q 'Claude: 버튼 패딩을' \
  && ok "SR5.b Claude 답글" || fail "SR5.b"
w=$(run wait order-list --timeout 1); rc=$?
[ $rc -eq 3 ] && ok "SR5.c 답글이 보냄을 꺼 wait 이 시간 초과(rc 3)" || fail "SR5.c rc=$rc $w"
post comment '{"screen":"order-list","n":2,"text":"조금 더","send":true}' >/dev/null
run wait order-list --timeout 2 >/dev/null; [ $? -eq 0 ] && ok "SR5.d 사용자 답글+보내기가 다시 깨운다" || fail "SR5.d"
run resolve order-list 2 && run list order-list | grep -q '#2 \[해결\]' && ok "SR5.e resolve" || fail "SR5.e"
run reply order-list 9 "x" 2>/dev/null; [ $? -ne 0 ] && ok "SR5.f 없는 댓글 번호는 실패" || fail "SR5.f"
r=$(post status '{"screen":"order-list","n":2,"status":"open"}'); [ "${r##*$'\n'}" = 200 ] && ok "SR5.g 다시 열기" || fail "SR5.g $r"
r=$(post delete '{"screen":"order-list","n":1}'); [ "${r##*$'\n'}" = 200 ] && ! run list order-list | grep -q '#1 ' \
  && ok "SR5.h 삭제" || fail "SR5.h $r"

# ── ④-b Artifact 동작: @Claude 표시 · 편집 · 답글 삭제 · 핀 이동 · 모두 해결 ──
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t","label":"주문 목록 › heading \"주문 목록\""},"text":"원문","send":true}')
n=$(echo "$r" | sed -nE 's/.*"n": ([0-9]+).*/\1/p' | head -1)
post comment "{\"screen\":\"order-list\",\"n\":$n,\"text\":\"덧붙임\",\"send\":false}" >/dev/null
python3 -c 'import json,sys; t=[x for x in json.load(open(sys.argv[1]))["threads"] if x["n"]==int(sys.argv[2])][0]; c=t["comments"]; assert c[0]["to_claude"] is True and c[1]["to_claude"] is False; assert t["anchor"]["label"].startswith("주문 목록 ›")' "$J" "$n" \
  && ok "SR5.i 보낸 댓글에 @Claude 표시(to_claude)·위치 이름(label)이 남는다" || fail "SR5.i $r"
r=$(post edit "{\"screen\":\"order-list\",\"n\":$n,\"i\":0,\"text\":\"고친 원문\"}"); [ "${r##*$'\n'}" = 200 ] \
  && run list order-list | grep -q '사용자: 고친 원문' && grep -q '"edited_at"' "$J" && ok "SR5.j 댓글 편집" || fail "SR5.j $r"
run reply order-list "$n" "Claude 답" >/dev/null
r=$(post edit "{\"screen\":\"order-list\",\"n\":$n,\"i\":2,\"text\":\"x\"}"); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR5.k Claude 답글은 편집 못 함(400)" || fail "SR5.k $r"
r=$(post remove "{\"screen\":\"order-list\",\"n\":$n,\"i\":1}"); [ "${r##*$'\n'}" = 200 ] \
  && ! run list order-list | grep -q '덧붙임' && ok "SR5.l 답글 삭제" || fail "SR5.l $r"
r=$(post remove "{\"screen\":\"order-list\",\"n\":$n,\"i\":0}"); [ "${r##*$'\n'}" = 400 ] \
  && ok "SR5.m 첫 댓글은 답글 삭제로 못 지움(400)" || fail "SR5.m $r"
r=$(post move "{\"screen\":\"order-list\",\"n\":$n,\"anchor\":{\"selector\":\"main > button:nth-of-type(1)\",\"x\":0.5,\"y\":0.5}}")
[ "${r##*$'\n'}" = 200 ] && run list order-list | grep -q "#$n \[.*\] main > button:nth-of-type(1)" && ok "SR5.n 핀 이동" || fail "SR5.n $r"
r=$(post resolve-all '{"screen":"order-list"}'); [ "${r##*$'\n'}" = 200 ] \
  && ! run list order-list | grep -q '\[열림' && ok "SR5.o 모든 댓글 해결" || fail "SR5.o $r $(run list order-list)"

# ── ④-c Claude 가 읽은 뒤 온 댓글은 reply·resolve 가 끄지 않는다 · 번호는 다시 쓰지 않는다 ──
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"A","send":true}')
n=$(echo "$r" | sed -nE 's/.*"n": ([0-9]+).*/\1/p' | head -1)
run list order-list --pending >/dev/null
post comment "{\"screen\":\"order-list\",\"n\":$n,\"text\":\"B\",\"send\":true}" >/dev/null
run reply order-list "$n" "A 반영" >/dev/null
run list order-list | grep -q "#$n \[열림·보냄\]" && run wait order-list --timeout 1 >/dev/null \
  && ok "SR5.p 읽은 뒤 온 댓글 B 는 reply 뒤에도 보냄으로 남는다" || fail "SR5.p $(run list order-list)"
run resolve order-list "$n" >/dev/null
run list order-list | grep -q "#$n \[열림·보냄\]" && ok "SR5.q 못 본 댓글이 있으면 resolve 가 닫지 않는다" || fail "SR5.q"
run list order-list --pending >/dev/null; run reply order-list "$n" "B 반영" >/dev/null
run list order-list | grep -q "#$n \[열림\]" && ok "SR5.r 다시 읽고 답하면 보냄이 꺼진다" || fail "SR5.r $(run list order-list)"
post delete "{\"screen\":\"order-list\",\"n\":$n}" >/dev/null
r=$(post thread '{"screen":"order-list","anchor":{"selector":"#t"},"text":"C"}')
m=$(echo "$r" | sed -nE 's/.*"n": ([0-9]+).*/\1/p' | head -1)
[ "${m:-0}" -gt "$n" ] && ok "SR5.s 지운 번호를 새 스레드가 다시 받지 않는다 (#$n → #$m)" || fail "SR5.s n=$n m=$m"
run reply order-list "$m" "" >/dev/null 2>&1; [ $? -eq 2 ] && ok "SR5.t 빈 답글은 rc 2 (traceback 아님)" || fail "SR5.t"
run reply order-list 999 "x" >/dev/null 2>&1; [ $? -eq 2 ] && ok "SR5.u 없는 번호는 rc 2" || fail "SR5.u"

# ── ③-b 다른 사이트 막기 (DNS rebinding · 끼워 넣기) ──
port=$(cat "$D/screens/.review/server.port")
code=$(curl -s -o /dev/null -w '%{http_code}' -H "Host: evil.example:$port" "$BASE/__review/state?screen=order-list")
[ "$code" = 403 ] && ok "SR3.h 다른 이름(Host)으로 온 읽기는 403" || fail "SR3.h $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Host: evil.example:$port" -H 'Content-Type: application/json' \
  -H 'X-Screen-Review: 1' -d '{"screen":"order-list","anchor":{"selector":"#t"},"text":"x","send":true}' "$BASE/__review/thread")
[ "$code" = 403 ] && ok "SR3.i 다른 이름(Host)으로 온 쓰기는 403" || fail "SR3.i $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Origin: http://evil.example' -H 'Content-Type: application/json' \
  -H 'X-Screen-Review: 1' -d '{"screen":"order-list","anchor":{"selector":"#t"},"text":"x"}' "$BASE/__review/thread")
[ "$code" = 403 ] && ok "SR3.j 다른 출처(Origin)의 쓰기는 403" || fail "SR3.j $code"
curl -s -D - -o /dev/null "$BASE/review/order-list" | grep -qi "frame-ancestors 'self'" \
  && ok "SR3.k 다른 사이트가 화면을 끼워 넣지 못한다(frame-ancestors)" || fail "SR3.k"

# ── ⑧ 깨진 댓글 파일은 덮어쓰지 않는다 · 실행 파일은 git 에서 빠진다 ──
printf '%s' "$ORIG" > "$D/screens/broken.html"
printf '{"threads": [ 깨짐' > "$D/screens/.review/broken.json"
r=$(post thread '{"screen":"broken","anchor":{"selector":"#t"},"text":"x"}')
[ "${r##*$'\n'}" = 400 ] && [ "$(cat "$D/screens/.review/broken.json")" = '{"threads": [ 깨짐' ] \
  && ok "SR9 깨진 댓글 파일 위에 쓰지 않는다(400 · 내용 그대로)" || fail "SR9 $r"
run list broken >/dev/null 2>&1; [ $? -eq 2 ] && ok "SR9.b list 도 rc 2 로 알린다" || fail "SR9.b"
ign="$D/screens/.review/.gitignore"
[ -f "$ign" ] && grep -qx 'server\.\*' "$ign" && grep -qx '\*\.lock' "$ign" && ! grep -qx '\*\.json' "$ign" \
  && ok "SR9.c .review/.gitignore 가 실행 파일만 뺀다(댓글 json 은 남긴다)" || fail "SR9.c"

# ── ⑥ snapshot ──
snap=$(run snapshot order-list)
[ -f "$D/$snap" ] && curl -s "$BASE/__review/state?screen=order-list" | grep -q "$(basename "$snap")" \
  && ok "SR6 snapshot 이 이전 버전 목록에 보인다" || fail "SR6 $snap"
hist=$(curl -s "$BASE/__review/history/order-list/$(basename "$snap")")
[ "$hist" = "$ORIG" ] && ok "SR6.b 이전 버전은 댓글 도구 없이 원본 그대로" || fail "SR6.b"
for _ in $(seq 1 22); do run snapshot order-list >/dev/null; done
cnt=$(ls "$D/screens/.review/history/order-list" | wc -l | tr -d ' ')
[ "$cnt" = 20 ] && ok "SR6.c 이전 버전은 최근 20개만 둔다" || fail "SR6.c $cnt"

# ── ② 듣는 주소 ──
port=$(cat "$D/screens/.review/server.port")
if command -v lsof >/dev/null 2>&1; then
  lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>/dev/null | grep -q '127.0.0.1:' && ok "SR7 127.0.0.1 에서만 듣는다" || fail "SR7 $(lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>&1)"
else
  ok "SR7 skipped — lsof 없음"
fi

# ── ⑦ stop ──
pid=$(cat "$D/screens/.review/server.pid")
run stop | grep -q REVIEW-STOPPED && ! ps -p "$pid" -o command= 2>/dev/null | grep -q 'review\.py serve' \
  && [ "$(run status)" = REVIEW-STOPPED ] \
  && ok "SR8 stop 이 서버를 끈다" || fail "SR8 pid=$pid alive=$(kill -0 "$pid" 2>/dev/null && echo y || echo n) cmd=$(ps -p "$pid" -o command= 2>&1) status=$(run status)"
[ ! -f "$D/screens/.review/server.pid" ] && ok "SR8.b 꺼지면 pid 파일이 남지 않는다" || fail "SR8.b"
sleep 30 & other=$!
echo "$other" > "$D/screens/.review/server.pid"; echo 1 > "$D/screens/.review/server.port"
[ "$(run status)" = REVIEW-STOPPED ] && run stop >/dev/null && kill -0 "$other" 2>/dev/null \
  && ok "SR8.c 남은 pid 가 다른 프로그램이면 status·stop 이 건드리지 않는다" || fail "SR8.c"
kill "$other" 2>/dev/null; wait "$other" 2>/dev/null

finish
