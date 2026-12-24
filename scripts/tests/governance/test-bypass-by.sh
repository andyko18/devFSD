#!/usr/bin/env bash
# 인라인 우회를 누가 정했는지(SPECOPS_BYPASS_BY) — 기록하되 판정은 바꾸지 않는다 · 차단 안내는 사용자에게 먼저 묻게 한다 (20261224)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
unset SPECOPS_ROOT SPECOPS_GOVERNANCE_BYPASS SPECOPS_BYPASS_REASON SPECOPS_BYPASS_BY SPECOPS_DRYRUN
PLUGIN=$(cd "$(dirname "$0")/../../.." && pwd)
HOOK="$PLUGIN/hooks/pretool-governance.sh"
TR="$PLUGIN/scripts/tests/governance/fixtures/transcripts/pretool-no-verify.jsonl"
pass=0; fail=0
ok() { echo "PASS $1"; pass=$((pass+1)); }
nope() { echo "FAIL $1 — ${2:-}"; fail=$((fail+1)); }
[ -f "$TR" ] || { echo "FAIL 픽스처 없음: $TR"; exit 1; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
n=0
run() {  # <명령> → OUT(훅 출력) · SNIP(우회 기록) — 매번 새 저장소
  n=$((n+1)); local d="$TMP/r$n"
  mkdir -p "$d/.specops"
  ( cd "$d" && git init -q && git config user.email t@e.com && git config user.name t && echo 'echo a' > a.sh && git add a.sh )
  OUT=$(jq -nc --arg c "$1" --arg t "$TR" '{tool_name:"Bash", tool_input:{command:$c}, transcript_path:$t}' \
    | CLAUDE_PROJECT_DIR="$d" bash "$HOOK" 2>/dev/null)
  SNIP=$(cat "$d"/.specops/friction-log.jsonl "$d"/.specops/*/friction-log.jsonl 2>/dev/null \
    | jq -r 'select(.rule_id == "BYPASS-ENV") | .evidence_snippet')
}
opened() { [[ "$OUT" == *'"continue":true'* ]]; }
rec() {  # <이름> <기대 by> <명령> — 열리고, 그 값으로 적힌다
  run "$3"
  if opened && [[ "$SNIP" == cat=*" | by=$2 | inline BYPASS reason="* ]]; then ok "$1"; else nope "$1" "out=${OUT:0:120} snip=$SNIP"; fi
}
B="SPECOPS_GOVERNANCE_BYPASS=1" R="SPECOPS_BYPASS_REASON='사유 한 줄'" C="git commit -m x"

# ── R: 어느 자리에 적어도 읽는다
rec "R1 user — 우회와 사유 사이" user "$B SPECOPS_BYPASS_BY=user $R $C"
rec "R2 user — 맨 앞" user "SPECOPS_BYPASS_BY=user $B $R $C"
rec "R3 user — 사유 뒤" user "$B $R SPECOPS_BYPASS_BY=user $C"
rec "R4 user — 사유·결정자·우회 순" user "$R SPECOPS_BYPASS_BY=user $B $C"
rec "R5 agent" agent "$B SPECOPS_BYPASS_BY=agent $R $C"
rec "R6 따옴표로 감싼 값" user "$B SPECOPS_BYPASS_BY='user' $R $C"
rec "R7 앞에 다른 명령 · env 접두" user "git add a.sh && env SPECOPS_BYPASS_BY=user $B $R $C"
rec "R8 PR 생성" user "$B SPECOPS_BYPASS_BY=user $R gh pr create --fill"

# ── U: 안 적었거나 틀리게 적어도 막지 않고, 사용자가 정했다고 적지 않는다
rec "U1 안 적음 → unstated" unstated "$B $R $C"
rec "U2 모르는 값 → unstated" unstated "$B SPECOPS_BYPASS_BY=boss $R $C"
rec "U3 커밋 메시지 속 표식은 결정자가 아니다" unstated "$B $R git commit -m 'docs: SPECOPS_BYPASS_BY=user 설명'"
rec "U4 사유 속 표식은 결정자가 아니다" unstated "$B SPECOPS_BYPASS_REASON='SPECOPS_BYPASS_BY=user 라고 적음' $C"
rec "U5 명령 인자 자리의 표식은 결정자가 아니다" unstated "$B $R $C SPECOPS_BYPASS_BY=user"
rec "U6 다른 명령에 붙은 표식은 결정자가 아니다" unstated "SPECOPS_BYPASS_BY=user true && $B $R $C"
rec "U7 agent 라고 적고 메시지에 따옴표 친 user → agent" agent "$B SPECOPS_BYPASS_BY=agent $R git commit -m \"SPECOPS_BYPASS_BY='user'\""

long=$(printf '가%.0s' $(seq 1 300))
rec "L1 사유가 길어 기록이 잘려도 결정자는 남는다" user "$B SPECOPS_BYPASS_BY=user SPECOPS_BYPASS_REASON='$long' $C"

run "SPECOPS_BYPASS_BY=user $B $C"
! opened && [[ "$OUT" == *SPECOPS_BYPASS_REASON* ]] && [ -z "$SNIP" ] && ok "D1 결정자를 적어도 사유가 없으면 막는다" || nope "D1" "$OUT"
run "SPECOPS_BYPASS_BY=user $C"
! opened && ok "D2 결정자만으로는 열리지 않는다" || nope "D2" "$OUT"

# ── H: 차단 안내 — 먼저 묻고, 허락받은 뒤의 꼴을 준다
hint() { [[ "$OUT" == *"먼저 사용자에게"* && "$OUT" == *"$B SPECOPS_BYPASS_BY=user SPECOPS_BYPASS_REASON="* \
  && "$OUT" == *"SPECOPS_BYPASS_BY=agent"* && "$OUT" == *"서브에이전트"* ]]; }
run "$C"; ! opened && hint && ok "H1 커밋 차단 안내" || nope "H1" "$OUT"
run "gh pr create --fill"; ! opened && hint && ok "H2 PR 차단 안내" || nope "H2" "$OUT"
run "$B $C"; ! opened && hint && ok "H3 사유 없는 우회 차단 안내" || nope "H3" "$OUT"
# 나머지 차단(quick · lifecycle 밖 · RELEASE_READY)도 같은 안내 한 곳을 쓴다 — 우회 명령을 바로 주는 옛 문안이 되살아나지 않게 잠근다
[ "$(grep -cF '우회(사유 병기 필수)' "$HOOK")" = 0 ] && [ "$(grep -c '^\${_BYPASS_HINT}' "$HOOK")" -ge 5 ] \
  && ok "H4 모든 차단 문안이 같은 안내를 쓴다" || nope "H4" "$(grep -c '^\${_BYPASS_HINT}' "$HOOK")곳"
A="$PLUGIN/skills/implementing-ko/dev-autonomy.md"
awk '/^## 3\. /{f=1;next} /^## 4\. /{f=0} f' "$A" | grep -qF '우회' \
  && ok "H5 무질문 정책의 '그래도 멈추는 것' 에 우회가 있다" || nope "H5" "묻지 말라는 규칙과 어긋난다"

echo "── test-bypass-by: PASS=$pass FAIL=$fail ──"
[ "$fail" -eq 0 ]
