#!/usr/bin/env bash
# merge-check.sh — GitHub 가 "검사를 통과한 PR 만 머지" 하게 돼 있는지 본다 (20261224)
#
# 사용:
#   merge-check.sh status                 읽기 전용 — 지금 상태와 다음에 할 일
#   merge-check.sh apply <검사 이름…>     보호가 **없는** 기본 브랜치에 머지 필수 검사를 건다. 사용자가 이 검사들로 켜라고 한 뒤에만 실행한다
# 출력(첫 줄):
#   MERGE-CHECK: OK (<브랜치> — <검사…>)            이미 필수 검사가 걸려 있다
#   MERGE-CHECK: OPEN (<브랜치> — 걸 수 있는 검사: …)  검사가 떨어져도 머지된다. `APPLY:` 줄에 명령 · 표본이 적으면 `NOTE:` 줄
#   MERGE-CHECK: MANUAL (<사유>)                      스크립트가 고치지 않는다 — GitHub 설정 화면에서 사람이 한다
#   MERGE-CHECK: LATER (<사유>)                       아직 걸 것이 없다(원격·머지된 PR·CI 없음)
#   MERGE-CHECK: SKIP (<사유>)                        확인하지 못했다 — "걸려 있다" 로도 "안 걸려 있다" 로도 읽지 않는다
#   MERGE-CHECK: APPLIED (<브랜치> — <검사…>)         apply 뒤 다시 읽어 확인했다
# rc: 0 판정함(apply 는 요청한 검사가 전부 걸려 있음) · 1 apply 가 걸지 못했거나 확인하지 못함 · 2 사용법
#
# 왜: 로컬 훅은 Claude Code 안에서만 돌고 `--no-verify` 로 지나갈 수 있다. 다른 도구·다른 사람의 머지까지 막는 층은 GitHub 설정뿐인데,
#   설정이 없다는 것을 알려 주는 곳이 없었다.
# 지키는 것:
#   이미 있는 규칙은 고치지 않는다 — 브랜치 보호 API(PUT)는 통째로 덮어써서 리뷰 필수 같은 기존 규칙을 지운다. 그래서 규칙 모음(ruleset)을
#     새로 **더하기만** 한다(POST). 확인과 추가 사이에 누가 규칙을 만들어도 그 규칙은 남는다.
#   걸 검사는 머지된 최근 PR 에 **빠짐없이 돈 것**만 고른다 — 일부 PR 에서만 도는 검사를 필수로 걸면 나머지 PR 이 영원히 기다린다.
#   관리자는 지나갈 수 있게 둔다(bypass) — 릴리즈·부트스트랩 커밋이 기본 브랜치에 바로 올라가는 흐름을 깨지 않게.
# 상한: 조회 하나에 DEVFSD_GH_TIMEOUT_SEC 초(기본 15)
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$HERE/_internal/run-bounded.sh" || exit 2
T="${DEVFSD_GH_TIMEOUT_SEC:-15}"; case "$T" in ''|*[!0-9]*|0*) T=15 ;; esac
RULESET_NAME="devFSD required checks"
ADMIN_ROLE=5   # GitHub 기본 역할 번호 — admin
SAMPLE=5

usage() { echo "usage: $0 {status | apply <검사 이름…>}" >&2; exit 2; }
ACTION="${1:-}"
case "$ACTION" in
  status) [ $# -eq 1 ] || usage ;;
  apply) shift; [ $# -ge 1 ] || usage ;;
  *) usage ;;
esac

TMPD=$(mktemp -d "${TMPDIR:-/tmp}/specops.XXXXXX") || exit 2
trap 'rm -rf "$TMPD"' EXIT
ERR="$TMPD/err"; : > "$ERR"
say() { echo "MERGE-CHECK: $1"; }
stop() { say "$1"; [ "$ACTION" = apply ] && exit 1; exit 0; }   # 걸지 못한 채 끝나는 길 — apply 면 rc 1
_gh() { bounded_run "$T" gh "$@" 2>"$ERR"; }
_join() { awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }'; }
_missing() {   # 요청한 검사 가운데 CUR_CHECKS 에 없는 것
  local c; for c in "$@"; do printf '%s\n' "$CUR_CHECKS" | grep -qxF -- "$c" || printf '%s\n' "$c"; done
}
_plan_limited() { grep -qi 'upgrade to github' "$ERR"; }
PLAN_MSG="MANUAL (이 요금제의 비공개 저장소에서는 머지 필수 검사를 켤 수 없다)"

command -v gh >/dev/null 2>&1 || stop "SKIP (gh 가 없다)"
command -v jq >/dev/null 2>&1 || stop "SKIP (jq 가 없다)"
url=$(git remote get-url origin 2>/dev/null) && [ -n "$url" ] || stop "LATER (원격 저장소가 없다 — GitHub 에 올리고 첫 PR 의 CI 가 돈 뒤 다시 본다)"
info=$(_gh repo view "$url" --json nameWithOwner,defaultBranchRef,viewerPermission,url) || stop "SKIP (GitHub 저장소를 읽지 못했다 — 로그인·권한·네트워크 확인)"
repo=$(printf '%s' "$info" | jq -r '.nameWithOwner // empty'); br=$(printf '%s' "$info" | jq -r '.defaultBranchRef.name // empty')
perm=$(printf '%s' "$info" | jq -r '.viewerPermission // empty'); web=$(printf '%s' "$info" | jq -r '.url // empty')
host=${web#https://}; host=${host%%/*}
[ -n "$repo" ] && [ -n "$host" ] || stop "SKIP (GitHub 저장소를 읽지 못했다)"
export GH_HOST="$host"   # gh api 의 기본은 github.com 이다 — 사내 GitHub 이면 같은 이름의 남의 저장소를 읽거나 바꾸게 된다
[ -n "$br" ] || stop "LATER (GitHub 저장소가 비어 있다 — 기본 브랜치를 올린 뒤 다시 본다)"
ref="${br//\//%2F}"

# 지금 걸린 것 — 브랜치 보호와 규칙 모음 둘 다 본다. 하나라도 못 읽거나 상세가 안 보이면 판정하지 않는다
CUR_PROT=""; CUR_CHECKS=""
read_current() {
  local b r
  b=$(_gh api "repos/$repo/branches/$ref") || return 1
  r=$(_gh api "repos/$repo/rules/branches/$ref?per_page=100") || return 1
  # 규칙 모음에 필수 검사가 보이면 그것으로 충분하다. 아니면 브랜치 보호의 상세가 보여야 "없다" 고 말할 수 있다
  printf '%s' "$r" | jq -e 'type == "array" and any(.[]; .type == "required_status_checks")' >/dev/null 2>&1 ||
    printf '%s' "$b" | jq -e '.protected == false or (.protected == true and (.protection.required_status_checks | type) == "object")' >/dev/null 2>&1 || return 1
  printf '%s' "$r" | jq -e 'type == "array"' >/dev/null 2>&1 || return 1
  CUR_PROT=$(printf '%s' "$b" | jq -r 'if .protected then "yes" else "no" end')
  [ "$(printf '%s' "$r" | jq -r 'length')" = 0 ] || CUR_PROT=yes
  CUR_CHECKS=$( { printf '%s' "$b" | jq -r '.protection.required_status_checks.contexts[]?'
                  printf '%s' "$r" | jq -r '.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]?.context'; } | sort -u)
}

if ! read_current; then
  _plan_limited && stop "$PLAN_MSG"
  stop "SKIP (보호 규칙을 읽지 못했다)"
fi
if [ -n "$CUR_CHECKS" ]; then
  if [ "$ACTION" = apply ]; then
    miss=$(_missing "$@")
    [ -z "$miss" ] || stop "MANUAL ($br 에 이미 다른 필수 검사가 있어 더하지 않았다 — 빠진 것: $(printf '%s\n' "$miss" | _join). $web/settings/rules 에서 직접 더한다)"
  fi
  say "OK ($br — $(printf '%s\n' "$CUR_CHECKS" | _join))"; exit 0
fi
[ "$CUR_PROT" = no ] || stop "MANUAL ($br 에 보호 규칙은 있는데 필수 검사가 없다 — 이미 정해 둔 규칙이라 스크립트는 손대지 않는다. $web/settings/branches 나 $web/settings/rules 에서 필수 검사를 켠다)"

# 후보 — 머지된 최근 PR 전부에서 돌았고(성공·실패) 가장 최근 PR 에서 통과한 검사. CI 를 넣기 전의 옛 PR(뒤쪽의 검사 0건)은 표본에서 뺀다
prs=$(_gh pr list --repo "$host/$repo" --base "$br" --state merged --limit "$SAMPLE" --json mergedAt,statusCheckRollup) || stop "SKIP (PR 목록을 읽지 못했다)"
pick=$(printf '%s' "$prs" | jq -c '
  length as $all | [reverse | sort_by(.mergedAt // "") | reverse | .[] | [.statusCheckRollup[]? | {n: (.name // .context), c: (.conclusion // .state)} | select(.c == "SUCCESS" or .c == "FAILURE")]]
  | (map(length > 0) | rindex(true)) as $last | (if $last == null then [] else .[0:$last + 1] end) as $s
  | {n: ($s | length), drop: ($all - ($s | length)), c: (if ($s | length) == 0 then [] else
      ([$s[0][] | select(.c == "SUCCESS") | .n] | unique) as $ok | [$ok[] | . as $x | select(all($s[]; any(.[]; .n == $x)))] end)}') || stop "SKIP (PR 의 검사 결과를 읽지 못했다)"
n=$(printf '%s' "$pick" | jq -r '.n'); drop=$(printf '%s' "$pick" | jq -r '.drop'); cand=$(printf '%s' "$pick" | jq -r '.c[]')
[ -n "$cand" ] || stop "LATER ($br 로 머지된 최근 PR 에 빠짐없이 돌고 통과한 CI 검사가 없다 — CI 가 도는 PR 을 머지한 뒤 다시 본다)"
[ "$perm" = ADMIN ] || stop "MANUAL ($br 에 필수 검사가 없다 — 저장소 관리자만 켤 수 있다. 걸 만한 검사: $(printf '%s\n' "$cand" | _join))"

if [ "$ACTION" = status ]; then
  _q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
  say "OPEN ($br — 걸 수 있는 검사: $(printf '%s\n' "$cand" | _join))"
  [ "$n" -ge 2 ] || echo "NOTE: 머지된 PR 1건만 보고 골랐다 — 모든 PR 에서 도는 검사인지 확인한다(일부 PR 에서만 돌면 나머지 PR 이 머지되지 않는다)"
  [ "$drop" -eq 0 ] || echo "NOTE: 검사가 하나도 돌지 않은 채 머지된 옛 PR ${drop}건은 빼고 골랐다 — CI 를 넣기 전인지, 문서만 고친 PR 처럼 CI 가 돌지 않는 경우인지 확인한다(뒤쪽이면 그런 PR 은 관리자만 머지할 수 있게 된다)"
  printf 'APPLY: bash %s apply' "$(_q "$HERE/merge-check.sh")"
  printf '%s\n' "$cand" | while IFS= read -r c; do printf ' %s' "$(_q "$c")"; done
  echo; exit 0
fi

for c in "$@"; do
  printf '%s\n' "$cand" | grep -qxF -- "$c" || stop "MANUAL ('$c' 는 최근 PR 마다 돈 검사가 아니다 — 걸면 PR 이 끝없이 기다릴 수 있어 걸지 않았다. 걸 수 있는 검사: $(printf '%s\n' "$cand" | _join))"
done
printf '%s\n' "$@" | jq -R . | jq -s --arg name "$RULESET_NAME" --argjson admin "$ADMIN_ROLE" '{name: $name, target: "branch", enforcement: "active",
  bypass_actors: [{actor_id: $admin, actor_type: "RepositoryRole", bypass_mode: "always"}],
  conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
  rules: [{type: "required_status_checks", parameters: {strict_required_status_checks_policy: false, required_status_checks: [unique[] | {context: .}]}}]}' > "$TMPD/body" || stop "SKIP (요청을 만들지 못했다)"
why=""
if ! _gh api -X POST "repos/$repo/rulesets" --input "$TMPD/body" >/dev/null; then
  _plan_limited && stop "$PLAN_MSG"
  why=$(head -1 "$ERR" | cut -c1-160)
fi
# 응답이 끊겨도 GitHub 에는 걸렸을 수 있다 — 늘 다시 읽고 말한다
read_current || stop "SKIP (걸라고 요청했지만 적용됐는지 확인하지 못했다 — status 로 다시 본다)"
miss=$(_missing "$@")
[ -z "$miss" ] || stop "SKIP (요청했지만 걸린 것이 보이지 않는다 — $(printf '%s\n' "$miss" | _join)${why:+ · $why})"
say "APPLIED ($br — $(printf '%s\n' "$CUR_CHECKS" | _join))"
