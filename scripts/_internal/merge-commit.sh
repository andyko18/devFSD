#!/usr/bin/env bash
# 합치기(merge) 커밋 판정 단일 SoT (20261228).
#
# 왜: 태스크가 남은 FID 도중에 다른 브랜치를 합치면 그 커밋을 열 길이 없었다 — 영수증은 태스크 산출물만 받고, 검증은 아직 만들지
#   않은 태스크까지 요구한다. 하류에서 합치기 하나가 막혀 그 뒤 하루치 작업이 커밋되지 않은 채 쌓였다.
# 무엇을 여나 (합쳐지는 양쪽은 이미 커밋된 것이다 — 이 커밋이 새로 들이는 것만 본다):
#   ① 새로 쓴 코드가 없다 — git 이 스스로 합친 결과와 견줘 문서만 다르고, 충돌 파일도 문서뿐이다.
#      충돌 없는 `git merge` 는 git 이 직접 커밋해 원래 검사를 받지 않는다. 문서 커밋도 면제다. 둘을 합친 것뿐이다.
#   ② 충돌을 풀며 코드를 썼다 — **합친 상태에서** 프로젝트 전체 테스트가 통과한 기록이 있다(`verify`).
#      기록은 두 부모 커밋과 스테이징된 내용에 묶인다. 그 뒤 코드가 바뀌면 무효다.
#   PR 은 열지 않는다(R-2 는 그대로 FID 검증을 요구한다).
#
# Usage:
#   merge-commit.sh check      지금 커밋하면 되는 합치기인가
#                              rc 0 = 연다 · 1 = 합치는 중이나 검증 필요(stdout 에 파일 목록) · 2 = 합치는 중이 아님·판정 불가
#   merge-commit.sh committed  방금 커밋(HEAD)이 그런 합치기였나 — posttool 감사용 (rc 같음)
#   merge-commit.sh verify     합친 상태에서 전체 테스트를 돌리고 통과하면 기록한다 (rc 0 통과·1 실패·2 합치는 중이 아님)
# 한계: 기록은 git 폴더의 파일이라 손으로 만들 수 있다(태스크 영수증과 같은 정직 전제). 부모가 셋 이상인 합치기는 열지 않는다.
set -u

MC_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$MC_DIR/file-class.sh" 2>/dev/null || exit 2

mc::git() { git -c core.quotePath=false "$@"; }
mc::receipt_path() { local d; d=$(git rev-parse --absolute-git-dir 2>/dev/null) && printf '%s/devfsd-merge-receipt' "$d"; }

# 목록(stdin)에서 문서가 아닌 것만
mc::code_only() {
  local f rc=1
  fc::is_plugin_repo && rc=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    fc::is_doc "$f" "$rc" || printf '%s\n' "$f"
  done
}

# 합치는 중인 상대 커밋 1개. 없거나 둘 이상이면 rc 1
mc::merge_head() {
  local d m
  d=$(git rev-parse --absolute-git-dir 2>/dev/null) || return 1
  [ -f "$d/MERGE_HEAD" ] || return 1
  [ "$(grep -c . "$d/MERGE_HEAD")" = 1 ] || return 1
  m=$(head -1 "$d/MERGE_HEAD")
  git rev-parse --verify -q "$m^{commit}" 2>/dev/null
}

# 이 합치기가 새로 들인 코드 파일 — $1=부모1 $2=부모2 $3=결과 트리. rc 1 = 견줄 수 없음(git 2.38 미만 등)
mc::authored_code() {
  local out rc auto diff
  out=$(mc::git merge-tree --write-tree --name-only --no-messages "$1" "$2" 2>/dev/null); rc=$?
  [ "$rc" -le 1 ] || return 1
  auto=${out%%$'\n'*}
  git rev-parse --verify -q "$auto^{tree}" >/dev/null 2>&1 || return 1
  diff=$(mc::git diff-tree -r --name-only --no-renames "$auto" "$3" 2>/dev/null) || return 1
  # 충돌 파일은 내용이 같아도 센다 — 충돌 표시를 풀지 않은 채 스테이징하면 자동 결과와 같다
  { printf '%s\n' "$out" | tail -n +2; printf '%s\n' "$diff"; } | sort -u | mc::code_only
}

# 검증 기록이 이 합치기의 것인가 — 문서만 달라졌으면 유효
mc::receipt_ok() {
  local p r1 r2 rt extra diff
  p=$(mc::receipt_path) && [ -f "$p" ] && [ ! -L "$p" ] || return 1
  read -r r1 r2 rt extra < "$p" || return 1
  [ "$r1" = "$1" ] && [ "$r2" = "$2" ] && [ -n "$rt" ] && [ -z "$extra" ] || return 1
  diff=$(mc::git diff-tree -r --name-only --no-renames "$rt" "$3" 2>/dev/null) || return 1
  [ -z "$(printf '%s\n' "$diff" | mc::code_only)" ]
}

mc::judge() {  # $1=부모1 $2=부모2 $3=결과 트리
  local code
  mc::receipt_ok "$1" "$2" "$3" && return 0
  code=$(mc::authored_code "$1" "$2" "$3") || { echo "(git 이 스스로 합친 결과와 견주지 못했다)"; return 1; }
  [ -n "$code" ] || return 0
  printf '%s\n' "$code"
  return 1
}

mc::check() {
  local m h t
  m=$(mc::merge_head) || return 2
  h=$(git rev-parse --verify -q HEAD) || return 2
  t=$(git write-tree 2>/dev/null) || { mc::git diff --name-only --diff-filter=U 2>/dev/null; return 1; }   # 풀지 않은 충돌
  mc::judge "$h" "$m" "$t"
}

mc::committed() {
  local a b
  a=$(git rev-parse --verify -q 'HEAD^1') && b=$(git rev-parse --verify -q 'HEAD^2') || return 2
  ! git rev-parse --verify -q 'HEAD^3' >/dev/null || return 2
  mc::judge "$a" "$b" 'HEAD^{tree}'
}

# 스테이징되지 않은 코드 — 테스트는 작업 폴더에서 돌고 커밋은 스테이징된 것을 싣는다. 둘이 다르면 검증이 아니다
mc::unstaged_code() {
  { mc::git diff --name-only 2>/dev/null; [ "${1:-}" = tracked ] || mc::git ls-files --others --exclude-standard 2>/dev/null; } | mc::code_only
}

mc::verify() {
  local top m h t left p main rc
  top=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$top" || { echo "MERGE-VERIFY: 합치는 중이 아니다" >&2; return 2; }
  m=$(mc::merge_head) || { echo "MERGE-VERIFY: 합치는 중이 아니다(또는 부모가 셋 이상이다)" >&2; return 2; }
  h=$(git rev-parse --verify -q HEAD) || return 2
  t=$(git write-tree 2>/dev/null) || { echo "MERGE-VERIFY: FAIL — 풀지 않은 충돌이 있다" >&2; return 1; }
  left=$(mc::unstaged_code)
  if [ -n "$left" ]; then
    printf 'MERGE-VERIFY: FAIL — 스테이징하지 않은 코드가 있다. git add 하거나 치운 뒤 다시 돌린다\n%s\n' "$(printf '%s\n' "$left" | head -5)" >&2
    return 1
  fi
  # 테스트 설정이 메인 작업 폴더에만 있는 worktree — 그 설정을 읽는다(안 그러면 자동 감지로 조용히 바뀐다)
  if [ -z "${SPECOPS_CONFIG:-}" ] && [ ! -f .specops/config.yaml ]; then
    main=$(cd "$(git rev-parse --git-common-dir 2>/dev/null)/.." 2>/dev/null && pwd -P) || main=""
    [ -z "$main" ] || [ ! -f "$main/.specops/config.yaml" ] || export SPECOPS_CONFIG="$main/.specops/config.yaml"
  fi
  bash "$MC_DIR/../test-run.sh" all --no-fix </dev/null; rc=$?
  case "$rc" in
    0) ;;
    3) echo "MERGE-VERIFY: FAIL — 판정하지 못한 테스트가 있다(환경 문제·0건 실행·허용 밖 명령 — 위 목록). 환경을 고치거나, .specops/config.yaml 의 test.commands 에 이 프로젝트의 전체 테스트 명령을 적고 다시 돌린다" >&2; return 1 ;;
    4) echo "MERGE-VERIFY: FAIL — 처음에 실패했다가 다시 돌려 통과한 테스트가 있다(흔들림). 원인을 보고 다시 돌린다" >&2; return 1 ;;
    *) echo "MERGE-VERIFY: FAIL — 합친 상태의 전체 테스트가 실패했다" >&2; return 1 ;;
  esac
  # 테스트하는 동안 바뀌었으면 돌린 것과 커밋할 것이 다르다
  if [ "$(git write-tree 2>/dev/null)" != "$t" ] || [ "$(git rev-parse HEAD)" != "$h" ] || [ -n "$(mc::unstaged_code tracked)" ]; then
    echo "MERGE-VERIFY: FAIL — 테스트하는 동안 코드가 바뀌었다. 다시 돌린다" >&2; return 1
  fi
  p=$(mc::receipt_path) && printf '%s %s %s\n' "$h" "$m" "$t" > "$p.$$" && mv "$p.$$" "$p" || { echo "MERGE-VERIFY: FAIL — 기록하지 못했다" >&2; return 1; }
  echo "MERGE-VERIFY: PASS — 이 합치기 커밋이 열렸다. git commit -m \"…\"(또는 --no-edit) 만 따로 실행한다"
}

case "${1:-}" in
  check) mc::check ;;
  committed) mc::committed ;;
  verify) mc::verify ;;
  *) echo "usage: $0 check|committed|verify" >&2; exit 2 ;;
esac
