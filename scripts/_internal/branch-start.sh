#!/usr/bin/env bash
# branch-start.sh — 새 작업을 어디서 시작하는지 본다 (20261226)
# Usage:
#   branch-start.sh check   원격을 확인하고, 문제가 있을 때만 `BRANCH-START:` 줄을 낸다(고치지 않는다)
#   branch-start.sh sync    기본 브랜치 위이고 원격보다 뒤처지기만 했으면 앞으로 당긴다(fast-forward 만)
#   branch-start.sh fresh   기본 브랜치의 최신으로 옮긴다 — 커밋하지 않은 변경이 있으면 거부(rc 1)
# 낱말: behind = 만들 때 당긴다 · blocked = 당길 수 없다(묻는다) · other = 앞 작업의 브랜치 위(묻는다) · synced · fresh
# Exit: 0 · 1 = fresh 를 할 수 없다 · 2 = 사용법
#
# 왜: ① GitHub 에서만 머지하고 로컬 기본 브랜치를 당기지 않으면, 방금 만든 공통부가 없는 채로 다음 작업이 시작됐다
#   ② 앞 작업의 브랜치 위에서 부르면 풀 경로는 거기서 갈라지고 기본 경로는 그 브랜치를 그대로 써, 두 작업이 한 PR 에 섞였다.
# 이어 쌓기가 의도일 수 있어 다른 브랜치에서는 옮기지 않고 알리기만 한다 — 고르는 것은 사용자다.
# 끄기: SPECOPS_NO_FETCH=1 (원격 확인 없이 마지막으로 받은 상태로 본다).
set -u

SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MODE="${1:-check}"
case "$MODE" in check|sync|fresh) ;; *) echo "usage: $0 {check|sync|fresh}" >&2; exit 2 ;; esac
git rev-parse --verify -q HEAD >/dev/null 2>&1 || exit 0
# shellcheck source=/dev/null
. "$SELF/base-branch.sh" 2>/dev/null || exit 0
BASE=$(specops_default_branch) || exit 0
CUR=$(git symbolic-ref --short -q HEAD 2>/dev/null) || CUR=""

# 원격 확인 — 길어야 약 8초. 응답이 없거나 실패하면 마지막으로 받은 상태로 본다(막지 않는다).
_fetch() {
  local p i=0
  [ "${SPECOPS_NO_FETCH:-}" = 1 ] && return 0
  git remote get-url origin >/dev/null 2>&1 || return 0
  GIT_TERMINAL_PROMPT=0 git fetch -q origin "$BASE" >/dev/null 2>&1 </dev/null &
  p=$!
  while kill -0 "$p" 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -gt 80 ]; then kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; FETCH_NOTE=" (원격 응답이 없어 마지막으로 받은 상태로 봤다)"; return 0; fi
    sleep 0.1
  done
  wait "$p" 2>/dev/null || FETCH_NOTE=" (원격을 확인하지 못해 마지막으로 받은 상태로 봤다)"
  return 0
}
FETCH_NOTE=""
_fetch

UP=""; git rev-parse --verify -q "refs/remotes/origin/$BASE" >/dev/null && UP="origin/$BASE"
_count() { git rev-list --count "$1" 2>/dev/null || echo 0; }

_blocked() {  # <뒤처진 수> <로컬 커밋 수>
  echo "BRANCH-START: blocked — $BASE 가 원격보다 커밋 ${1}개 뒤처졌는데 자동으로 당길 수 없다(로컬에만 있는 커밋 ${2}개 또는 겹치는 변경)"
  echo "BRANCH-START: ASK — \"$BASE 를 먼저 정리하고 시작할까요(추천), 이대로 시작할까요?\" 를 묻고 답을 기다린다. 이대로 시작하면 머지된 코드가 없는 채로 만든다"
}
# 원격에서 올 파일과 커밋하지 않은 변경이 겹치는가 — 겹치면 당길 수 없다
_overlap() {
  { git diff --name-only HEAD 2>/dev/null; git ls-files -o --exclude-standard 2>/dev/null; } | sort -u \
    | comm -12 - <(git diff --name-only "HEAD...$UP" 2>/dev/null | sort -u) | grep -q .
}

_ff() {  # 지금 기본 브랜치 위 — 당길 수 있으면 당긴다. rc 1 = 뒤처졌는데 당길 수 없다
  local behind ahead
  [ -n "$UP" ] || return 0
  behind=$(_count "HEAD..$UP"); ahead=$(_count "$UP..HEAD")
  [ "$behind" -gt 0 ] || return 0
  if [ "$ahead" -eq 0 ] && git merge -q --ff-only "$UP" >/dev/null 2>&1; then
    echo "BRANCH-START: synced — $BASE 를 원격 최신으로 당겼다(커밋 ${behind}개)"
  else
    _blocked "$behind" "$ahead"; return 1
  fi
}

case "$MODE" in
  sync) [ "$CUR" = "$BASE" ] && _ff ;;

  check)
    [ -n "$CUR" ] || exit 0
    if [ "$CUR" = "$BASE" ]; then
      [ -n "$UP" ] || exit 0
      n=$(_count "HEAD..$UP")
      a=$(_count "$UP..HEAD")
      if [ "$n" -gt 0 ] && { [ "$a" -gt 0 ] || _overlap; }; then _blocked "$n" "$a"; exit 0; fi
      [ "$n" -eq 0 ] || echo "BRANCH-START: behind — $BASE 가 원격보다 커밋 ${n}개 뒤처졌다. 브랜치를 만들 때 당긴다$FETCH_NOTE"
      exit 0
    fi
    # 여러 작업을 모으는 통합 브랜치에서 갈라지는 것은 그 저장소의 방식이다 — 묻지 않는다.
    case "$CUR" in develop|dev|development|trunk|staging) exit 0 ;; esac
    REF="${UP:-$BASE}"
    ahead=$(_count "$REF..HEAD"); behind=$(_count "HEAD..$REF")
    [ "$ahead" -gt 0 ] || [ "$behind" -gt 0 ] || exit 0     # 방금 딴 빈 브랜치
    state=""
    if [ "$ahead" -eq 0 ]; then
      state="이미 $BASE 에 들어간 브랜치이고 $BASE 보다 ${behind}개 뒤처졌다"
    else
      if [ -n "${SPECOPS_BRANCH_GH_STATE+set}" ]; then pr="$SPECOPS_BRANCH_GH_STATE"
      elif [ -n "$UP" ] && [ -z "$FETCH_NOTE" ] && [ "${SPECOPS_NO_FETCH:-}" != 1 ] && command -v gh >/dev/null 2>&1; then
        pr=$(GH_PROMPT_DISABLED=1 gh pr list --head "$CUR" --state all --limit 1 --json state --jq '.[0].state // empty' 2>/dev/null </dev/null || true)
      else pr=""; fi
      if [ "$pr" = MERGED ]; then state="PR 이 이미 머지된 브랜치다"
      else state="$BASE 에 없는 커밋이 ${ahead}개 있다"; fi
    fi
    echo "BRANCH-START: other — 지금 브랜치는 $CUR 다: $state$FETCH_NOTE"
    echo "BRANCH-START: ASK — \"① $BASE 최신에서 새로 시작(추천) ② 지금 브랜치에 이어서\" 를 1회 묻는다. ① 이면 bash \"$SELF/branch-start.sh\" fresh 를 먼저 실행한다. ② 면 앞 작업의 커밋이 같은 PR 에 들어갈 수 있다. 이 작업이 바로 지금 브랜치의 작업이면 묻지 않고 ② 다"
    ;;

  fresh)
    if [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]; then
      echo "BRANCH-START: 옮기지 않았다 — 커밋하지 않은 변경이 있다. 커밋하거나 지금 브랜치에 이어서 시작한다" >&2; exit 1
    fi
    if [ "$CUR" != "$BASE" ]; then
      if git show-ref --verify --quiet "refs/heads/$BASE" && git switch -q "$BASE" 2>/dev/null; then CUR="$BASE"
      # 다른 worktree 가 기본 브랜치를 쓰고 있거나 로컬에 없다 — 원격 최신에서 분리 상태로 두면 다음 단계가 작업 브랜치를 딴다.
      elif git switch -q --detach "${UP:-$BASE}" 2>/dev/null; then echo "BRANCH-START: fresh — ${UP:-$BASE} 에서 시작한다"; exit 0
      else echo "BRANCH-START: 옮기지 못했다 — $BASE 로 바꿀 수 없다(git switch 실패)" >&2; exit 1; fi
    fi
    _ff || exit 1
    echo "BRANCH-START: fresh — $BASE 에서 시작한다"
    ;;
esac
exit 0
