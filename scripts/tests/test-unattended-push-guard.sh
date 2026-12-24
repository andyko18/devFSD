#!/usr/bin/env bash
# test-unattended-push-guard — 무인 일괄 실행 중 기본 브랜치 push·강제 push·PR 병합 차단 (hooks/unattended-push-guard.sh · pretool 배선)
#   근거(20261213): 무인 실행은 지시문으로만 feat/<BATCH_ID> push 를 지켰고 훅 규칙은 없었다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "FATAL: jq 필요" >&2; exit 1; }
HOOK="$PLUGIN/hooks/pretool-governance.sh"
TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
git -C "$TD" init -q -b main && mkdir -p "$TD/.specops"
printf 'a\n' > "$TD/a.txt" && git -C "$TD" add a.txt && git -C "$TD" -c user.name=t -c user.email=t@t commit -qm init
BID=batch-20261213-0900
_auto_on() {   # 무인 batch 표시: ACTIVE + 신선한 queue.md + §auto 명세
  mkdir -p "$TD/.specops/$BID" "$TD/.specops/20261213-fr1"
  : > "$TD/.specops/$BID/ACTIVE"; printf '# queue\n' > "$TD/.specops/$BID/queue.md"
  printf '# spec\n**§batch**: %s\n**§auto**: true\n' "$BID" > "$TD/.specops/20261213-fr1/spec.md"
}
_auto_off() { rm -rf "$TD/.specops/$BID" "$TD/.specops/20261213-fr1"; }

# $1=명령 → OUT (훅 stdout)
_hook() {
  local json
  json=$(jq -n --arg cwd "$TD" --arg c "$1" '{hook_event_name:"PreToolUse",tool_name:"Bash",cwd:$cwd,transcript_path:"",tool_input:{command:$c}}')
  OUT=$(cd "$TD" && printf '%s' "$json" | env -u SPECOPS_GOVERNANCE_PROFILE CLAUDE_PROJECT_DIR="$TD" SPECOPS_CONFIG="$TD/none.yaml" bash "$HOOK" 2>/dev/null)
}
_denied() { jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$OUT" >/dev/null 2>&1; }
_deny_case() { _hook "$2"; _denied && grep -qF "batch $BID" <<<"$OUT" && ok "$1 → deny" || nope "$1" "$OUT"; }
_allow_case() { _hook "$2"; _denied && nope "$1" "$OUT" || ok "$1 → 통과"; }

# ── 1. 무인 실행 중 — 막는 꼴 ──
_auto_on
git -C "$TD" checkout -q -b "feat/$BID"
_deny_case "U1.a 기본 브랜치로 push(refspec)" 'git push origin main'
_deny_case "U1.b HEAD:main" 'git push origin HEAD:main'
_deny_case "U1.c refs/heads/main 대상" 'git push origin feat/x:refs/heads/main'
_deny_case "U1.d 강제 push(-f)" 'git push -f origin "feat/'"$BID"'"'
_deny_case "U1.e --force-with-lease" 'git push --force-with-lease origin feat/x'
_deny_case "U1.f +refspec 강제" 'git push origin +feat/x'
_deny_case "U1.g 원격 브랜치 삭제(:dst)" 'git push origin :feat/old'
_deny_case "U1.h gh pr merge" 'gh pr merge 12 --squash'
_deny_case "U1.i gh -R 저장소 pr merge" 'gh -R o/r pr merge 12'
_deny_case "U1.j 래퍼·체인 뒤 push" 'cd . && rtk git push origin main'
_deny_case "U1.n 묶은 짧은 플래그 강제(-fu)" 'git push -fu origin feat/x'
_deny_case "U1.o 묶은 짧은 플래그 강제(-uf)" 'git push -uf origin feat/x'
_deny_case "U1.p 묶은 짧은 플래그 삭제(-ud)" 'git push -ud origin feat/old'
_deny_case "U1.q 모든 브랜치 push(--branches)" 'git push --branches origin'
_deny_case "U1.r REST 로 PR 병합(-X PUT 앞)" 'gh api -X PUT repos/o/r/pulls/5/merge'
_deny_case "U1.s REST 로 PR 병합(-X 뒤)" 'gh api repos/o/r/pulls/5/merge --method PUT'
_deny_case "U1.t GraphQL 변경(병합 등)" 'gh api graphql -f query="mutation { mergePullRequest(input: {}) { clientMutationId } }"'
_deny_case "U1.u REST 로 브랜치 ref 변경" 'gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc'
_deny_case "U1.v 릴리즈 발행" 'gh release create v1.0.0 --notes x'
_hook 'git push origin main'
! grep -qF "rm .specops" <<<"$OUT" && grep -qF "스스로 지우지 마세요" <<<"$OUT" && grep -qF "사용자가 정합니다" <<<"$OUT" && grep -qF "feat/$BID" <<<"$OUT" && ok "U1.k deny 사유에 해야 할 것 · 차단을 푸는 명령은 주지 않는다" || nope "U1.k" "$OUT"
git -C "$TD" checkout -q main
_deny_case "U1.l 기본 브랜치에서 refspec 없는 push" 'git push'
_deny_case "U1.m 기본 브랜치에서 원격만 준 push" 'git push origin'

# ── 2. 무인 실행 중 — 두는 꼴 ──
git -C "$TD" checkout -q "feat/$BID"
_allow_case "U2.a 작업 브랜치 push" "git push -u origin feat/$BID"
_allow_case "U2.b 작업 브랜치에서 refspec 없는 push" 'git push'
_allow_case "U2.c HEAD push(작업 브랜치)" 'git push origin HEAD'
_allow_case "U2.d PR 생성·조회" 'gh pr view 12 --json state'
_allow_case "U2.e 문자열 안의 push" 'echo "git push origin main 은 사람이 한다"'
_allow_case "U2.f 다른 낱말(pushd)" 'pushd /tmp && popd'
_allow_case "U2.g 조회용 gh api(GET)" 'gh api repos/o/r/pulls/5'
_allow_case "U2.h 병합 여부 조회(GET …/merge)" 'gh api repos/o/r/pulls/5/merge'
_allow_case "U2.i 릴리즈 조회" 'gh release view v1.0.0'
_allow_case "U2.j 작업 브랜치 -u push(묶음 없음)" "git push -u origin feat/$BID"
_allow_case "U2.k 묶은 짧은 플래그 -uv(강제·삭제 없음)" "git push -uv origin feat/$BID"

# ── 3. 무인이 아니면 바꾸지 않는다 ──
_auto_off
_allow_case "U3.a ACTIVE 없음 — main push" 'git push origin main'
_allow_case "U3.b ACTIVE 없음 — gh pr merge" 'gh pr merge 12'
mkdir -p "$TD/.specops/$BID" "$TD/.specops/20261213-fr1"; : > "$TD/.specops/$BID/ACTIVE"; printf '# q\n' > "$TD/.specops/$BID/queue.md"
printf '# spec\n**§batch**: %s\n' "$BID" > "$TD/.specops/20261213-fr1/spec.md"
_allow_case "U3.c 대화형 batch(§auto 없음)" 'git push origin main'
_auto_on; touch -t 202001010000 "$TD/.specops/$BID/queue.md"
_allow_case "U3.d 오래된 표시(queue.md 24시간 넘게 그대로)" 'git push origin main'
# 사람이 보는 batch(§일괄·--step)는 FR 명세에 §auto 가 적혀도 무인이 아니다 — queue 머리의 mode 줄로 가른다 (20261222)
_auto_on; printf '# queue\n> mode: 일괄\n' > "$TD/.specops/$BID/queue.md"
_allow_case "U3.f ★ §일괄 batch(mode: 일괄 + §auto 명세) — gh pr merge" 'gh pr merge 12'
_allow_case "U3.g ★ §일괄 batch — main push" 'git push origin main'
_auto_on; printf '# queue\nmode: step\n' > "$TD/.specops/$BID/queue.md"
_allow_case "U3.h --step batch(mode: step)" 'git push origin main'
_auto_on; { printf '# queue\n'; i=0; while [ "$i" -lt 25 ]; do echo "| FR-$i | PENDING |"; i=$((i + 1)); done; echo '> mode: 일괄'; } > "$TD/.specops/$BID/queue.md"
_deny_case "U3.i 머리(20줄) 밖의 mode 낱말은 치지 않는다 — 무인 그대로" 'git push origin main'
_auto_on; mv "$TD/.specops" "$TD/.specops.off"
_allow_case "U3.e 관할 밖(.specops 없음)" 'git push origin main'
mv "$TD/.specops.off" "$TD/.specops"

# ── 4. 판정 함수 단위 — 기본 브랜치 이름이 main 이 아니어도 ──
. "$PLUGIN/hooks/unattended-push-guard.sh"
_unattended_push_call 'git push origin develop' develop feat/x >/dev/null && ok "U4.a 기본 브랜치 develop 대상 → 적중" || nope "U4.a" ""
_unattended_push_call 'git push origin main' develop feat/x >/dev/null && nope "U4.b develop 저장소의 main" "" || ok "U4.b 기본 브랜치가 develop 이면 main push 는 대상 아님"

finish
