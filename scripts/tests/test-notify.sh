#!/usr/bin/env bash
# test-notify — AC-1~5 검증 (메시지 구성·matcher·graceful·토글·hooks.json 정합)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
NOTIFY="$PLUGIN/hooks/notify.sh"
TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT

mkdir -p "$TD/.specops"
cat > "$TD/.specops/session-progress.md" <<'EOF'
## 20260615-notify-hook · 알림 연동
- 2026-06-15 10:00 /implement DONE (T1~T3)
- 2026-06-15 09:00 /specify 완료
EOF

# T1.a AC-1/2: idle_prompt + cwd → 입력 대기 · FID /step (end-anchor 단언)
out=$(printf '{"matcher":"idle_prompt","cwd":"%s"}' "$TD" | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY")
if echo "$out" | grep -qE "입력 대기 · 20260615-notify-hook /implement$"; then
  PASS=$((PASS+1)); echo "PASS T1.a AC-1/2 idle 메시지"
else FAIL=$((FAIL+1)); echo "FAIL T1.a ($out)"; fi

# T1.b AC-2: permission_prompt → 권한 대기 · FID (step 누설 없음 — end-anchor 단언)
out2=$(printf '{"notification_type":"permission_prompt","cwd":"%s"}' "$TD" | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY")
if echo "$out2" | grep -qE "권한 대기 · 20260615-notify-hook$"; then
  PASS=$((PASS+1)); echo "PASS T1.b AC-2 permission 메시지(step 제외)"
else FAIL=$((FAIL+1)); echo "FAIL T1.b ($out2)"; fi

# T1.c AC-2: cwd 없음 → suffix 생략 (입력 대기만)
out3=$(printf '{"matcher":"idle_prompt"}' | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY"); rc=$?
if [ $rc -eq 0 ] && echo "$out3" | grep -qE "입력 대기$"; then
  PASS=$((PASS+1)); echo "PASS T1.c AC-2 cwd 없음 suffix 생략"
else FAIL=$((FAIL+1)); echo "FAIL T1.c (rc=$rc out=$out3)"; fi

# T1.d AC-2: 제목 devFSD
if echo "$out" | grep -q "^devFSD"; then
  PASS=$((PASS+1)); echo "PASS T1.d AC-2 제목"
else FAIL=$((FAIL+1)); echo "FAIL T1.d 제목"; fi

# T1.e 계약: 빈 stdin graceful exit 0
out4=$(printf '' | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY"); rc=$?
if [ $rc -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS T1.e 빈 stdin graceful exit 0"
else FAIL=$((FAIL+1)); echo "FAIL T1.e (rc=$rc)"; fi

# T1.f AC-3: jq만 부재(coreutils 유지) → line 13 jq 가드 graceful exit 0
mkdir -p "$TD/jqless-bin"
for t in dirname bash cat awk grep sed cut env printf; do
  src=$(command -v "$t" 2>/dev/null) && ln -sf "$src" "$TD/jqless-bin/$t"
done
out5=$(printf '{"matcher":"idle_prompt","cwd":"%s"}' "$TD" | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 PATH="$TD/jqless-bin" bash "$NOTIFY" 2>/dev/null); rc=$?
if [ $rc -eq 0 ] && [ -z "$out5" ]; then
  PASS=$((PASS+1)); echo "PASS T1.f AC-3 jq만 부재 line13 가드 graceful exit 0"
else FAIL=$((FAIL+1)); echo "FAIL T1.f (rc=$rc out=$out5)"; fi

# T1.g AC-3: notify.sh에 osascript/notify-send 분기 존재 (정적)
if grep -q 'osascript' "$NOTIFY" && grep -q 'notify-send' "$NOTIFY"; then
  PASS=$((PASS+1)); echo "PASS T1.g AC-3 osascript/notify-send 분기 존재"
else FAIL=$((FAIL+1)); echo "FAIL T1.g AC-3 분기"; fi

# T1.h AC-4: is-hook-enabled notify OFF → 무출력 + exit 0 (pyyaml 조건부)
if python3 -c "import yaml" 2>/dev/null; then
  printf 'hooks:\n  notify:\n    enabled: false\n' > "$TD/off.yaml"
  out6=$(printf '{"matcher":"idle_prompt","cwd":"%s"}' "$TD" | SPECOPS_CONFIG="$TD/off.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY"); rc=$?
  if [ $rc -eq 0 ] && [ -z "$out6" ]; then
    PASS=$((PASS+1)); echo "PASS T1.h AC-4 토글 OFF 무출력 exit 0"
  else FAIL=$((FAIL+1)); echo "FAIL T1.h AC-4 (rc=$rc out=$out6)"; fi
else
  echo "SKIP T1.h AC-4 (pyyaml 부재 — is-hook-enabled 토글 검증 불가)"
fi

# T2.a AC-5: hooks.json Notification 정합
if jq -e '.hooks.Notification | length == 2' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T2.a AC-5 Notification 2 matcher"
else FAIL=$((FAIL+1)); echo "FAIL T2.a Notification"; fi

# T2.b AC-5/AC-R-1: Stop 3종(+notify · freecomment-capture 는 20261217 걷어냄) — 기존 2종(stop-governance·ensure-session-progress) 무손상
if jq -e '.hooks.Stop | length == 3' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1 \
   && jq -e '[.hooks.Stop[].hooks[0].command] | map(select(test("stop-governance|ensure-session-progress"))) | length == 2' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T2.b AC-R-1 Stop 3종 — 기존 2종 무손상"
else FAIL=$((FAIL+1)); echo "FAIL T2.b Stop 무손상"; fi

# T2.c AC-5: async true
if jq -e '.hooks.Notification[0].hooks[0].async == true' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T2.c AC-5 async true"
else FAIL=$((FAIL+1)); echo "FAIL T2.c async"; fi

# ── 멈춤 알림 (20261210) — 데스크톱 앱은 idle_prompt 를 거의 보내지 않아 /start·/start-all 이 멈춰도 알림이 없었다.
#    응답이 끝날 때(Stop)·오류로 멈출 때(StopFailure)·질문 카드 직전(PreToolUse AskUserQuestion)에 울린다.
TR="$TD/transcript.jsonl"
cat > "$TR" <<'EOF'
{"type":"user","timestamp":"2026-06-15T10:00:00.000Z","message":{"role":"user","content":"/devfsd:start 알림"}}
{"type":"assistant","timestamp":"2026-06-15T10:00:05.000Z","message":{"role":"assistant","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{}}]}}
{"type":"user","timestamp":"2026-06-15T10:04:00.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}
{"type":"assistant","timestamp":"2026-06-15T10:04:30.000Z","message":{"role":"assistant","content":[{"type":"text","text":"스펙을 썼습니다.\n승인할까요?"}]}}
EOF
SHORT="$TD/short.jsonl"
printf '%s\n' '{"type":"user","timestamp":"2026-06-15T10:04:50.000Z","message":{"role":"user","content":"안녕"}}' > "$SHORT"
NOW=$(jq -n '"2026-06-15T10:05:00Z" | fromdateiso8601')
ST="$TD/state"; mkdir -p "$ST"
fire() { # $1 = 훅 입력 JSON
  printf '%s' "$1" | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 SPECOPS_NOTIFY_NOW="$NOW" SPECOPS_NOTIFY_STATE_DIR="$ST" CLAUDE_PROJECT_DIR= bash "$NOTIFY"
}
chk() { # $1 이름 $2 기대 정규식(빈 값 = 무출력) $3 실제
  if [ -z "$2" ]; then
    if [ -z "$3" ]; then PASS=$((PASS+1)); echo "PASS $1"; else FAIL=$((FAIL+1)); echo "FAIL $1 (무출력이어야 함: $3)"; fi
  elif printf '%s' "$3" | grep -qE "$2"; then PASS=$((PASS+1)); echo "PASS $1"
  else FAIL=$((FAIL+1)); echo "FAIL $1 ($3)"; fi
}
J() { jq -cn --arg cwd "$TD" --arg tr "$1" --arg sid "$2" "$3"' + {cwd:$cwd, transcript_path:$tr, session_id:$sid}'; }

chk "T3.a 긴 응답이 질문으로 끝남 → 답변 대기" "^devFSD	답변 대기 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$TR" s-a '{hook_event_name:"Stop",stop_hook_active:false,last_assistant_message:"스펙을 썼습니다.\n승인할까요?"}')")"
chk "T3.b PR 링크로 끝남 → 완료 · PR #12" "^devFSD	완료 · PR #12 · 20260615-notify-hook$" \
  "$(fire "$(J "$TR" s-b '{hook_event_name:"Stop",last_assistant_message:"PR 을 올렸습니다: https://github.com/o/r/pull/12"}')")"
chk "T3.c 그 밖의 끝 → 작업 멈춤" "^devFSD	작업 멈춤 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$TR" s-c '{hook_event_name:"Stop",last_assistant_message:"구현을 마쳤습니다."}')")"
chk "T3.d 오류로 멈춤 → 짧아도 울린다" "^devFSD	멈춤\(오류\) · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$SHORT" s-d '{hook_event_name:"StopFailure",error:"rate_limit"}')")"
chk "T3.e 질문 카드 직전 → 질문 대기" "^devFSD	질문 대기 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$TR" s-e '{hook_event_name:"PreToolUse",tool_name:"AskUserQuestion"}')")"
chk "T3.f 1분 안에 끝난 응답은 울리지 않는다" "" \
  "$(fire "$(J "$SHORT" s-f '{hook_event_name:"Stop",last_assistant_message:"네?"}')")"
NOGOV=$(mktemp -d)
chk "T3.g .specops 없는 저장소는 울리지 않는다" "" \
  "$(fire "$(jq -cn --arg cwd "$NOGOV" --arg tr "$TR" '{hook_event_name:"Stop",cwd:$cwd,transcript_path:$tr,session_id:"s-g",last_assistant_message:"끝?"}')")"
rm -rf "$NOGOV"
chk "T3.h Stop 훅이 이어 가게 한 응답(stop_hook_active)은 울리지 않는다" "" \
  "$(fire "$(J "$TR" s-h '{hook_event_name:"Stop",stop_hook_active:true,last_assistant_message:"끝?"}')")"
chk "T3.i 직전에 멈춤 알림을 보낸 세션의 idle_prompt 는 겹쳐 울리지 않는다" "" \
  "$(fire "$(jq -cn --arg cwd "$TD" '{hook_event_name:"Notification",notification_type:"idle_prompt",cwd:$cwd,session_id:"s-a"}')")"
chk "T3.j 다른 세션의 idle_prompt 는 그대로 울린다" "^devFSD	입력 대기 · 20260615-notify-hook /implement$" \
  "$(fire "$(jq -cn --arg cwd "$TD" '{hook_event_name:"Notification",notification_type:"idle_prompt",cwd:$cwd,session_id:"s-z"}')")"
chk "T3.k 마지막 응답이 입력에 없으면 대화 기록의 마지막 글을 읽는다" "^devFSD	답변 대기 · " \
  "$(fire "$(J "$TR" s-k '{hook_event_name:"Stop"}')")"
SUB="$TD/sub"; mkdir -p "$SUB"
chk "T3.l 셸이 하위 폴더에 있어도 프로젝트 폴더로 판정한다" "^devFSD	답변 대기 · 20260615-notify-hook /implement$" \
  "$(printf '%s' "$(jq -cn --arg cwd "$SUB" --arg tr "$TR" '{hook_event_name:"Stop",cwd:$cwd,transcript_path:$tr,session_id:"s-l",last_assistant_message:"승인할까요?"}')" \
     | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 SPECOPS_NOTIFY_NOW="$NOW" SPECOPS_NOTIFY_STATE_DIR="$ST" CLAUDE_PROJECT_DIR="$TD" bash "$NOTIFY")"

# ── 끊김 알림 (20261211) — Interrupt(Claude Code 2.1.335+). Stop 은 끊김에 발화하지 않는다.
#    사람이 아닌 쪽(다른 세션·시스템)이 끊었을 때만, 길이와 무관하게 울린다.
chk "T4.a 시스템이 끊음 → 멈춤(시스템) · 짧아도 울린다" "^devFSD	멈춤\(시스템\) · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$SHORT" s-ia '{hook_event_name:"Interrupt",source:"system",reason:"other"}')")"
chk "T4.b 시스템의 권한 거부로 끊김 → 멈춤(권한 거부)" "^devFSD	멈춤\(권한 거부\) · " \
  "$(fire "$(J "$SHORT" s-ib '{hook_event_name:"Interrupt",source:"system",reason:"permission_denied"}')")"
chk "T4.c 다른 세션이 끊음 → 멈춤(다른 세션)" "^devFSD	멈춤\(다른 세션\) · " \
  "$(fire "$(J "$SHORT" s-ic '{hook_event_name:"Interrupt",source:"session",reason:"stop",via:"client"}')")"
chk "T4.d 사람이 끊음(source user) → 울리지 않는다(matcher 가 빠져도)" "" \
  "$(fire "$(J "$TR" s-id '{hook_event_name:"Interrupt",source:"user",reason:"stop",via:"terminal"}')")"
chk "T4.e source 가 없으면 울리지 않는다" "" \
  "$(fire "$(J "$TR" s-ie '{hook_event_name:"Interrupt",reason:"stop"}')")"
NOGOV=$(mktemp -d)
chk "T4.f .specops 없는 저장소는 울리지 않는다" "" \
  "$(fire "$(jq -cn --arg cwd "$NOGOV" '{hook_event_name:"Interrupt",cwd:$cwd,session_id:"s-if",source:"system",reason:"other"}')")"
rm -rf "$NOGOV"
chk "T4.g 끊김 알림을 보낸 세션의 idle_prompt 는 겹쳐 울리지 않는다" "" \
  "$(fire "$(jq -cn --arg cwd "$TD" '{hook_event_name:"Notification",notification_type:"idle_prompt",cwd:$cwd,session_id:"s-ia"}')")"
if jq -e '.hooks.Interrupt | length == 1 and .[0].matcher == "session|system"
          and (.[0].hooks[0].command | contains("notify.sh")) and (.[0].hooks[0].timeout == 10)' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T4.h 등록: Interrupt matcher session|system → notify.sh (timeout 10 · async 는 이 이벤트에서 무시돼 적지 않는다)"
else FAIL=$((FAIL+1)); echo "FAIL T4.h Interrupt 등록"; fi

# T2.d 등록: Stop·StopFailure·PreToolUse(AskUserQuestion) 에 notify.sh 가 비동기로 걸려 있다
if jq -e '[.hooks.Stop[], .hooks.StopFailure[], (.hooks.PreToolUse[] | select(.matcher == "AskUserQuestion"))]
          | map(.hooks[] | select(.command | contains("notify.sh")) | select(.async == true)) | length == 3' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T2.d Stop·StopFailure·AskUserQuestion 에 notify 비동기 등록"
else FAIL=$((FAIL+1)); echo "FAIL T2.d notify 등록"; fi

echo "--- SUMMARY ---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
