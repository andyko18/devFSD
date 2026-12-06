#!/usr/bin/env bash
# test-evaluator-git-guard — 평가자 에이전트의 git 쓰기 차단 (hooks/evaluator-git-guard.sh · pretool-governance.sh 배선)
#   실주행(20261207): code-reviewer-ko 가 사용자 저장소에 `git stash push --keep-index` 를 실행했다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "FATAL: jq 필요" >&2; exit 1; }
HOOK="$PLUGIN/hooks/pretool-governance.sh"
TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
git -C "$TD" init -q && mkdir -p "$TD/.specops"
printf 'a\n' > "$TD/a.txt" && git -C "$TD" add a.txt && git -C "$TD" -c user.name=t -c user.email=t@t commit -qm init

# $1=agent_type(빈 값 = 주 세션) $2=명령 → OUT (훅 stdout)
_hook() {
  local json
  json=$(jq -n --arg cwd "$TD" --arg a "$1" --arg c "$2" \
    '{hook_event_name:"PreToolUse",tool_name:"Bash",cwd:$cwd,transcript_path:"",tool_input:{command:$c}} + (if $a == "" then {} else {agent_type:$a} end)')
  OUT=$(cd "$TD" && printf '%s' "$json" | env -u SPECOPS_GOVERNANCE_PROFILE CLAUDE_PROJECT_DIR="$TD" SPECOPS_CONFIG="$TD/none.yaml" bash "$HOOK" 2>/dev/null)
}
_denied() { jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$OUT" >/dev/null 2>&1; }

CR=devfsd:code-reviewer-ko

# ── 1. 실주행 명령 — 평가자는 막고 주 세션은 둔다 ──
_hook "$CR" 'git stash push --keep-index -q 2>/dev/null; git show HEAD:a.txt > /dev/null'
_denied && ok "E1.a 리뷰어 stash push → deny" || nope "E1.a" "$OUT"
grep -q 'git stash push' <<<"$OUT" && grep -q 'checkout-index -a --prefix' <<<"$OUT" \
  && ok "E1.b deny 사유에 막힌 꼴 + 대체 방법" || nope "E1.b" "$OUT"
_hook "" 'git stash push --keep-index -q'
_denied && nope "E1.c 주 세션 stash 는 판정 밖" "$OUT" || ok "E1.c 주 세션(agent_type 없음) → 통과"
_hook "devfsd:implementer-ko" 'git add src/a.js'
_denied && nope "E1.d implementer add" "$OUT" || ok "E1.d 평가자 아닌 에이전트(implementer) → 통과"
_hook "other:code-reviewer-ko" 'git stash'
_denied && nope "E1.e 다른 플러그인 같은 이름" "$OUT" || ok "E1.e 다른 플러그인의 같은 이름 에이전트 → 통과"
_hook "devfsd:spec-reviewer-ko" 'git reset --hard'
_denied && ok "E1.f 다른 평가자(spec-reviewer) reset → deny" || nope "E1.f" "$OUT"

# ── 2. 읽기는 통과 ──
for c in 'git stash list && git status --short && git diff --cached' \
         'D=$(mktemp -d) && git checkout-index -a --prefix="$D/" && cd "$D" && ls' \
         'git -c core.quotePath=false diff --name-only HEAD' \
         'GIT_PAGER=cat git log --oneline -3' 'git branch --contains HEAD' \
         'git apply --check p.patch' 'grep -rn git hooks' 'echo "git stash"'; do
  _hook "$CR" "$c"
  _denied && nope "E2 읽기 통과: $c" "$OUT" || ok "E2 읽기 통과: $c"
done

# ── 3. 쓰기는 차단 (명령 위치 · 경로 git · 치환 · 전역 옵션 뒤) ──
for c in 'git stash' 'cd sub && git checkout main' 'git -C "$D" reset --hard' '/usr/bin/git add .' \
         'x=$(git stash pop)' 'git restore --staged a.txt' 'git checkout-index -a -f' \
         'git branch tmp' 'git tag v1' 'git apply p.patch' 'git worktree add ../w' 'git commit -m x'; do
  _hook "$CR" "$c"
  _denied && ok "E3 쓰기 차단: $c" || nope "E3 쓰기 차단: $c" "$OUT"
done

# ── 4. 관할 밖(.specops 없음)은 판정하지 않는다 ──
mv "$TD/.specops" "$TD/.specops-off"
_hook "$CR" 'git stash'
_denied && nope "E4.a 관할 밖" "$OUT" || ok "E4.a .specops 없음 → 판정 안 함"
mv "$TD/.specops-off" "$TD/.specops"

# ── 5. 평가자 목록 단일 소스 — role: evaluator 전부가 걸린다 ──
for f in "$PLUGIN"/agents/*.md; do
  n=$(basename "$f" .md)
  _hook "devfsd:$n" 'git stash'
  if grep -q '^role: evaluator' "$f"; then
    _denied && ok "E5 evaluator $n → deny" || nope "E5 evaluator $n" "$OUT"
  else
    _denied && nope "E5 비평가자 $n 은 통과해야" "$OUT" || ok "E5 비평가자 $n → 통과"
  fi
done

# ── 6. 저장소가 실제로 그대로다 (훅은 판정만 한다) ──
[ -z "$(git -C "$TD" status --porcelain -- a.txt)" ] && [ -z "$(git -C "$TD" stash list)" ] \
  && ok "E6 픽스처 저장소 무변경" || nope "E6" "$(git -C "$TD" status --porcelain)"

finish
