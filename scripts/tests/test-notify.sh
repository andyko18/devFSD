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

# T1.b AC-2: permission_prompt → 승인 필요(권한) · FID (step 누설 없음 — end-anchor 단언)
out2=$(printf '{"notification_type":"permission_prompt","cwd":"%s"}' "$TD" | SPECOPS_CONFIG="$TD/none.yaml" SPECOPS_NOTIFY_DRYRUN=1 bash "$NOTIFY")
if echo "$out2" | grep -qE "승인 필요\(권한\) · 20260615-notify-hook$"; then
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

chk "T3.a 긴 응답이 질문으로 끝남 → 승인 필요" "^devFSD	승인 필요 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$TR" s-a '{hook_event_name:"Stop",stop_hook_active:false,last_assistant_message:"스펙을 썼습니다.\n승인할까요?"}')")"
chk "T3.b PR 링크로 끝남 → 주행 완료 · PR #12" "^devFSD	주행 완료 · PR #12 · 20260615-notify-hook$" \
  "$(fire "$(J "$TR" s-b '{hook_event_name:"Stop",last_assistant_message:"PR 을 올렸습니다: https://github.com/o/r/pull/12"}')")"
chk "T3.c 완료 증거가 없는 끝 → 응답 끝(완료라고 하지 않는다)" "^devFSD	응답 끝 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$TR" s-c '{hook_event_name:"Stop",last_assistant_message:"구현을 마쳤습니다."}')")"
chk "T3.d 오류로 멈춤 → 짧아도 울린다" "^devFSD	오류로 멈춤 · 20260615-notify-hook /implement$" \
  "$(fire "$(J "$SHORT" s-d '{hook_event_name:"StopFailure",error:"rate_limit"}')")"
chk "T3.e 질문 카드 직전 → 승인 필요" "^devFSD	승인 필요 · 20260615-notify-hook /implement$" \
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
chk "T3.k 마지막 응답이 입력에 없으면 대화 기록의 마지막 글을 읽는다" "^devFSD	승인 필요 · " \
  "$(fire "$(J "$TR" s-k '{hook_event_name:"Stop"}')")"
SUB="$TD/sub"; mkdir -p "$SUB"
chk "T3.l 셸이 하위 폴더에 있어도 프로젝트 폴더로 판정한다" "^devFSD	승인 필요 · 20260615-notify-hook /implement$" \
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

# ── 알림은 사용자 차례와 주행 완료 때만 (20261226) — 백그라운드 작업을 기다리며 끝난 턴은 울리지 않는다.
BG='[{"id":"b1","type":"subagent","status":"running","description":"구현"}]'
stop() { # $1 세션 $2 마지막 글 $3 background_tasks(JSON · 빈 값 = 키 없음) [$4 대화 기록]
  local base; base=$(jq -cn --arg t "$2" '{hook_event_name:"Stop",last_assistant_message:$t}')
  [ -n "$3" ] && base=$(jq -cn --argjson b "$base" --argjson bg "$3" '$b + {background_tasks:$bg}')
  fire "$(J "${4:-$TR}" "$1" "$base")"
}
shell_bg() { jq -cn --arg c "$1" --arg t "${2:-shell}" '[{id:"b2",type:$t,status:"running",command:$c}]'; }

chk "T5.a 에이전트가 도는 중에 끝난 턴은 울리지 않는다" "" "$(stop s5a '구현 결과를 기다립니다.' "$BG")"
chk "T5.b 전체 테스트가 도는 중에 끝난 턴은 울리지 않는다" "" "$(stop s5b '테스트를 기다립니다.' "$(shell_bg 'bash scripts/tests/run-all.sh')")"
chk "T5.c 감시(monitor)가 도는 중에 끝난 턴은 울리지 않는다" "" "$(stop s5c '결과를 지켜봅니다.' "$(shell_bg 'tail -f run.log | grep DONE' monitor)")"
chk "T5.d 작업이 돌아도 질문으로 끝나면 울린다" "승인 필요 · " "$(stop s5d '이대로 진행할까요?' "$BG")"
chk "T5.e 작업이 돌아도 PR 을 올렸으면 울린다" "주행 완료 · PR #7 · " "$(stop s5e 'https://github.com/o/r/pull/7' "$BG")"
chk "T5.f 목록이 비었으면 울린다" "응답 끝 · " "$(stop s5f '정리했습니다.' '[]')"
chk "T5.g 끝난 작업만 남아 있으면 울린다" "응답 끝 · " "$(stop s5g '정리했습니다.' '[{"id":"b","type":"shell","status":"completed","command":"make"}]')"
i=0
for c in 'npm run dev' 'npx vite --port 3000' 'python3 -m http.server 8000' 'tail -f app.log' 'uv run uvicorn app:app' './gradlew bootRun' \
         'bash "/p/scripts/screen-review.sh" wait login'; do
  i=$((i+1))
  chk "T5.h$i 늘 켜 두는 것은 작업으로 치지 않는다: $c" "응답 끝 · " "$(stop "s5h$i" '정리했습니다.' "$(shell_bg "$c")")"
done
stop s5i '기다립니다.' "$BG" >/dev/null
chk "T5.i 작업 중이라 울리지 않은 세션은 곧 오는 idle_prompt 도 울리지 않는다" "" \
  "$(fire "$(jq -cn --arg cwd "$TD" '{hook_event_name:"Notification",notification_type:"idle_prompt",cwd:$cwd,session_id:"s5i"}')")"
chk "T5.j 분리된 자식 세션은 울리지 않는다(부모가 이어 간다)" "" "$(SPECOPS_SPLIT_CHILD=1 stop s5j '끝냈습니다. 진행할까요?' '[]')"

chk "T5.k 할 말이 없던 턴은 울리지 않는다" "" "$(stop s5k 'No response requested.' '[]')"

# 질문 알아보기 — 물음표로 끝나지 않는 승인 요청
i=0
for t in '기기를 연결하셨나요? "연결함" 또는 "나중에"로 답해 주세요.' '이대로 구현할까요? `y` 로 답하시거나, 바꿀 것이 있으면 번호로 알려 주세요.' \
         '**진행할까요?**' '초기화하시겠어요 [y/N]' $'어느 쪽으로 할까요?\n- 1안\n- 2안' '둘 중 하나를 골라 주세요.' \
         'PR 을 올렸습니다: https://github.com/o/r/pull/9 병합할까요?' $'승인할까요?\n\nSESSION-NEXT: 다음 작업은 새 세션에서'; do
  i=$((i+1)); chk "T6.a$i 승인 요청으로 읽는다: ${t%%$'\n'*}" "승인 필요" "$(stop "s6a$i" "$t" "$BG")"
done
chk "T6.b 질문과 PR 이 함께면 둘 다 보인다" "승인 필요 · PR #9 · " "$(stop s6b 'https://github.com/o/r/pull/9 병합할까요?' '[]')"
chk "T6.c 주소 속 물음표는 질문이 아니다" "응답 끝 · " "$(stop s6c '화면은 http://localhost:3000/?tab=a 에서 봅니다.' '[]')"

# 걸린 시간 — 사람이 마지막으로 말한 때부터. 작업 완료 알림·요약은 사람의 말이 아니다.
U() { jq -cn --arg ts "$1" --arg c "$2" --argjson x "${3:-{\}}" '{type:"user",timestamp:$ts,message:{role:"user",content:$c}} + $x'; }
{ U 2026-06-15T10:00:00.000Z '만들어 줘' '{"origin":{"kind":"human"}}'
  U 2026-06-15T10:04:50.000Z '<task-notification>끝</task-notification>' '{"origin":{"kind":"task-notification"}}'; } > "$TD/t7a.jsonl"
chk "T7.a 작업 완료 알림 뒤의 짧은 응답도 사람이 말한 때부터 잰다" "승인 필요" "$(stop s7a '승인할까요?' '[]' "$TD/t7a.jsonl")"
{ U 2026-06-15T10:00:00.000Z '만들어 줘'; U 2026-06-15T10:04:50.000Z '<task-notification>끝</task-notification>'
  U 2026-06-15T10:04:55.000Z '이전 대화 요약' '{"isCompactSummary":true}'; } > "$TD/t7b.jsonl"
chk "T7.b origin 이 없는 기록에서도 완료 알림·요약을 뺀다" "승인 필요" "$(stop s7b '승인할까요?' '[]' "$TD/t7b.jsonl")"
{ U 2026-06-15T10:00:00.000Z '만들어 줘'; U 2026-06-15T10:04:50.000Z $'<system-reminder>\n안내</system-reminder>\n다음은?' '{"origin":{"kind":"human"}}'; } > "$TD/t7c.jsonl"
chk "T7.c origin 이 사람이면 앞머리가 무엇이든 사람의 말이다" "" "$(stop s7c '네?' '[]' "$TD/t7c.jsonl")"
{ U 2026-06-15T10:00:00.000Z '만들어 줘'
  jq -cn '{type:"user",timestamp:"2026-06-15T10:04:50.000Z",message:{role:"user",content:[{type:"tool_result",tool_use_id:"q",content:"The user answered"}]},toolUseResult:{questions:[],answers:{a:"b"}}}'; } > "$TD/t7d.jsonl"
chk "T7.d 방금 질문 카드에 답했으면 이어지는 카드는 울리지 않는다" "" \
  "$(fire "$(J "$TD/t7d.jsonl" s7d '{hook_event_name:"PreToolUse",tool_name:"AskUserQuestion"}')")"

# 같은 알림 반복 — 사람이 말하지 않은 사이에 늦은 완료 알림으로 다시 끝난 턴
stop s8a '정리했습니다.' '[]' >/dev/null
chk "T8.a 사람이 말하기 전 같은 문구는 다시 울리지 않는다" "" "$(stop s8a '남은 작업도 끝났습니다.' '[]')"
chk "T8.b 문구가 달라지면 울린다" "승인 필요" "$(stop s8a '진행할까요?' '[]')"

# 주행 완료의 증거 — 이번 응답 중에 적힌 끝맺음
LC="$TD/lc"; mkdir -p "$LC/.specops"
lc() { printf '## 20260615-notify-hook · x\n- %s /lifecycle DONE (x)\n' "$(jq -rn --arg t "$1" '$t | fromdateiso8601 | strflocaltime("%Y-%m-%d %H:%M")')" > "$LC/.specops/session-progress.md"
  fire "$(jq -cn --arg cwd "$LC" --arg tr "$TR" --arg sid "$2" '{hook_event_name:"Stop",cwd:$cwd,transcript_path:$tr,session_id:$sid,last_assistant_message:"마쳤습니다.",background_tasks:[]}')"; }
chk "T9.a 이번 응답에서 끝맺음이 적혔으면 주행 완료" "^devFSD	주행 완료 · 20260615-notify-hook$" "$(lc 2026-06-15T10:04:00Z s9a)"
chk "T9.b 예전에 끝난 작업의 끝맺음은 완료로 치지 않는다" "^devFSD	응답 끝 · " "$(lc 2026-06-15T08:00:00Z s9b)"

# T2.d 등록: Stop·StopFailure·PreToolUse(AskUserQuestion) 에 notify.sh 가 비동기로 걸려 있다
if jq -e '[.hooks.Stop[], .hooks.StopFailure[], (.hooks.PreToolUse[] | select(.matcher == "AskUserQuestion"))]
          | map(.hooks[] | select(.command | contains("notify.sh")) | select(.async == true)) | length == 3' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS T2.d Stop·StopFailure·AskUserQuestion 에 notify 비동기 등록"
else FAIL=$((FAIL+1)); echo "FAIL T2.d notify 등록"; fi

echo "--- SUMMARY ---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
