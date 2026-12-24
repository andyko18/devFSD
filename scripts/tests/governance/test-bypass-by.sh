#!/usr/bin/env bash
# 인라인 우회를 누가 정했는지(SPECOPS_BYPASS_BY) — 기록하되 판정은 바꾸지 않는다 · 차단 안내는 사용자에게 먼저 묻게 한다 (20261224)
#   + 차단 안내가 코드로 본 파일 이름을 댄다(F) · 우회하지 않아도 통과할 커밋이면 필요 없던 우회로 적는다(N)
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

# ── F·N 공통: <준비 명령> <커밋 명령> [transcript] — 준비는 첫 커밋이 있는 새 저장소에서 돈다
prep() {
  n=$((n+1)); local d="$TMP/r$n"
  mkdir -p "$d/.specops" "$d/docs"
  ( cd "$d" && git init -q && git config user.email t@e.com && git config user.name t && echo .specops/ > .gitignore \
    && echo a > a.sh && echo a > docs/a.md && git add -A && git commit -qm init && eval "$1" ) >/dev/null 2>&1
  OUT=$(jq -nc --arg c "$2" --arg t "${3:-$TR}" '{tool_name:"Bash", tool_input:{command:$c}, transcript_path:$t}' \
    | CLAUDE_PROJECT_DIR="$d" bash "$HOOK" 2>/dev/null)
  WHY=$(jq -r '.reason // empty' <<< "$OUT"); CTX=$(jq -r '.hookSpecificOutput.additionalContext // empty' <<< "$OUT")
  SNIP=$(cat "$d"/.specops/friction-log.jsonl "$d"/.specops/*/friction-log.jsonl 2>/dev/null \
    | jq -r 'select(.rule_id == "BYPASS-ENV") | .evidence_snippet')
}
why() { [[ "$WHY" == *"$1"* ]]; }

# ── F: 차단 안내가 어느 파일 때문인지 말한다 (하류 실측: 22개 중 잠금 파일 1개 때문에 막혔는데 안내에 이름이 없었다)
prep 'echo "{}" > lock.json; for i in 1 2 3; do echo b > docs/$i.md; done; git add -A' "$C"
why "코드로 본 파일 1개" && why "변경 4개 중" && why "· lock.json" && ! why "docs/1.md" && why "문서만 스테이징" \
  && ok "F1 섞인 커밋 — 코드 파일 이름만 대고 문서를 나누는 법을 준다" || nope "F1" "$WHY"
prep 'for i in 1 2 3 4 5 6 7; do echo b > s$i.sh; done; git add -A' "$C"
why "코드로 본 파일 7개" && why "· s5.sh" && ! why "· s6.sh" && why "그 밖에 2개" && ! why "문서만 스테이징" \
  && ok "F2 많으면 5개까지 — 문서가 없으면 나누라고 하지 않는다" || nope "F2" "$WHY"
prep 'echo b > docs/a.md; git add docs/a.md; echo b > a.sh' "$C && git log --oneline -1"
why "· a.sh" && why "스테이징한 파일은 모두 문서" \
  && ok "F3 문서만 스테이징했는데 다른 명령과 묶어 막힘 — 커밋만 따로 내라고 안내" || nope "F3" "$WHY"
prep 'echo b > a.sh; git add a.sh' "make x; $C"
why "· a.sh" && ok "F4 커밋 앞에 다른 명령이 있어도 보이는 코드 파일을 댄다" || nope "F4" "$WHY"
prep 'echo "{}" > lock.json; echo b > docs/b.md' "git add lock.json && $C -F - <<'EOF'
글
EOF
git add docs && git commit -q -m y"
why "· lock.json" && ok "F5 한 호출에 커밋 둘(하류에서 막힌 꼴) — 아직 싣지 않은 새 파일도 댄다" || nope "F5" "$WHY"
prep 'git branch -M main; git checkout -qb f; echo b > a.sh; echo b > docs/a.md; git commit -qam x' "gh pr create --fill"
why "· a.sh" && ! why "문서만 스테이징" && ok "F6 PR — 이름은 대고 커밋 나누기 안내는 하지 않는다" || nope "F6" "$WHY"
prep 'echo b > "한글 이름.sh"; git add -A' "$C"
why "· 한글 이름.sh" && ok "F7 한글·공백 이름" || nope "F7" "$WHY"

# ── N: 필요 없던 우회 — 막지 않고, 기록하고, 모델에게 알린다
unneeded() { opened && [[ "$SNIP" == *" | unneeded | inline BYPASS reason="* && "$CTX" == *"우회하지 않아도"* ]]; }
needed() { opened && [[ -n "$SNIP" && "$SNIP" != *"| unneeded |"* && -z "$CTX" ]]; }
DOC='echo b > docs/a.md; git add docs/a.md'
prep "$DOC" "$B $R $C"; unneeded && ok "N1 문서만 커밋" || nope "N1" "$SNIP / $CTX"
prep "$DOC" "$B SPECOPS_BYPASS_BY=user $R $C && git log --oneline -1"
unneeded && [[ "$SNIP" == *"| by=user | unneeded |"* ]] && ok "N2 뒤에 git log 를 묶은 문서 커밋 · 결정자와 함께" || nope "N2" "$SNIP / $CTX"
prep "$DOC; echo b > a.sh" "$B $R $C"; unneeded && ok "N3 싣지 않은 코드 수정이 남아 있어도 문서만 커밋" || nope "N3" "$SNIP / $CTX"
prep 'echo b > a.sh; git add a.sh' "$B $R $C"; needed && ok "N4 코드 커밋은 표시하지 않는다" || nope "N4" "$SNIP / $CTX"
prep "$DOC; echo b > a.sh" "$B $R git commit -am x"; needed && ok "N5 -a 로 코드까지 싣는 커밋은 표시하지 않는다" || nope "N5" "$SNIP / $CTX"
prep "$DOC" "echo b > a.sh; git add a.sh; $B $R $C"; needed && ok "N6 커밋 앞에서 파일을 바꾸면 표시하지 않는다" || nope "N6" "$SNIP / $CTX"
prep 'git branch -M main; git checkout -qb f; echo b > docs/a.md; git commit -qam x' "$B $R gh pr create --fill"
unneeded && ok "N7 문서만 바꾼 PR" || nope "N7" "$SNIP / $CTX"
VT="$TMP/verified.jsonl"
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"bash scripts/tests/run-all.sh"}}]}}' \
  '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"VERIFY: PASS"}]}}' > "$VT"
PASSED='mkdir -p .specops/20261224-x; printf "## 20261224-x\n\n- 2026-12-24 10:00 /verify PASS (x)\n" > .specops/session-progress.md; echo b > a.sh; git add a.sh'
prep "$PASSED" "$C" "$VT"; opened && ok "N8a 전제 — 검증을 마친 코드 커밋은 우회 없이 열린다" || nope "N8a" "$OUT"
prep "$PASSED" "$B $R $C" "$VT"; unneeded && ok "N8b 검증을 마친 코드 커밋의 우회" || nope "N8b" "$SNIP / $CTX"
prep "$PASSED" "$B $R $C" "$TMP/none.jsonl"; needed && ok "N9 판정할 수 없으면(대화 기록 없음) 표시하지 않는다" || nope "N9" "$SNIP / $CTX"

echo "── test-bypass-by: PASS=$pass FAIL=$fail ──"
[ "$fail" -eq 0 ]
