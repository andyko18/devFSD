#!/usr/bin/env bash
# 배치 막바지 재검증 — 끝난 기능(IMPL_DONE) 가운데 검증이 최신이 아닌 것을 한 번에 다시 검증한다 (20261226).
# Usage: run-verification.sh --batch <배치 폴더>      ← 이 형태로 부른다(커밋·PR 훅은 러너 이름으로 실행을 알아본다)
# Exit:  0 = 끝난 기능 모두 최신 PASS(이번에 돌렸으면 마지막 줄 `VERIFY: PASS`) · 1 = 그 밖(stdout 에 `VERIFY: FAIL …`)
#
# 왜: batch PR 은 끝난 기능 전부의 검증이 지금 코드의 것이길 요구한다. 뒤 기능의 커밋이 앞 기능의 검증을 낡게 만들어 막바지에 기능마다
#   다시 검증하는데, 코드가 그대로여도 같은 전체 테스트가 기능 수만큼 되풀이됐다(하류 실측: 8개 기능 50분 · 7~9분짜리 테스트 5번).
# 무엇을 나눠 쓰나: **이 실행 한 번 안에서만**, 코드 지문이 같고 명령이 글자 그대로 같은 **통과**. 실패·건너뜀은 나눠 쓰지 않는다.
#   지문은 문서까지 본 작업 트리 전체이고 명령을 돌리기 전과 후가 같을 때만 남긴다. 구할 수 없으면(git 없음 · 읽을 수 없는 파일) 매번 돌린다.
#   DB·무시(ignore)된 환경 파일처럼 지문에 안 보이는 것이 있어 통과를 저장해 두지 않는다 — 실행이 끝나면 기록을 지운다.
# 기능별 증거: 기능마다 run-verification.sh <FID> 를 그대로 부른다 — 기록 검사·구조 규칙·evidence.md·판정 기록은 기능마다 따로다.
#
# source 하면 vb_* 함수만 준다(run-verification.sh 가 쓴다). 부르는 쪽은 specops-root.sh 를 먼저 source 한다.

VB_SELF="${VB_SELF:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
VB_DIR=""

# 배치 실행이 연 공유 폴더인가 — 부모 프로세스가 적은 번호가 내 부모일 때만 쓴다. 변수는 늘 지운다(테스트 명령에 넘기지 않는다).
vb_adopt() {
  local d="${SPECOPS_VERIFY_SHARE:-}"
  unset SPECOPS_VERIFY_SHARE
  [ -n "$d" ] && [ -d "$d" ] && [ "$(cat "$d/owner" 2>/dev/null)" = "$PPID" ] || return 0
  VB_DIR="$d"
}

# 테스트가 도는 작업 트리의 지문 — 믿을 수 없으면 빈 값
vb_fp() {
  [ -n "$VB_DIR" ] || return 0
  ( _sr_leave && top=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$top" || exit 0
    # shellcheck source=/dev/null
    . "$VB_SELF/verification-state.sh" || exit 0
    a=$(vs::workspace_fingerprint); b=$(vs::nondoc_fingerprint)
    case "$a:$b" in :*|*:|*NO_GIT*|*UNHASHABLE*) exit 0 ;; esac
    printf '%s:%s' "$a" "$b" )
}

_vb_file() { # <명령> — 실행 자리와 명령이 같아야 같은 칸이다
  printf '%s/pass-%s' "$VB_DIR" "$( { ( _sr_leave && pwd ); printf '%s' "$1"; } | shasum -a 256 | cut -c1-64 )"
}

vb_lookup() { # <명령> <지금 지문> → 통과한 기능과 시각. rc 1 = 새로 돌려야 한다
  local f
  [ -n "$VB_DIR" ] && [ -n "$2" ] || return 1
  f=$(_vb_file "$1")
  [ -f "$f" ] && [ "$(sed -n 1p "$f")" = "$2" ] || return 1
  sed -n 2p "$f"
}

vb_store() { # <명령> <돌리기 전 지문> <FID>
  [ -n "$VB_DIR" ] && [ -n "$2" ] && [ "$(vb_fp)" = "$2" ] || return 0
  printf '%s\n%s (%s)\n' "$2" "$3" "$(date '+%H:%M:%S')" > "$(_vb_file "$1")"
}

vb_failed() { [ -z "$VB_DIR" ] || : > "$VB_DIR/test-failed"; }

[ "${BASH_SOURCE[0]}" = "$0" ] || return 0

# ── 여기부터 배치 실행 ──────────────────────────────────────────────────────
set -u
BATCH_DIR="${1:?usage: run-verification.sh --batch <배치 폴더>}"
# shellcheck source=/dev/null
. "$VB_SELF/specops-root.sh"
# shellcheck source=/dev/null
. "$VB_SELF/queue-lib.sh"

_fail() { echo "VERIFY: FAIL $1"; exit 1; }

# 이 프로세스는 폴더를 옮기지 않는다 — 옮기면 GIT_DIR 이 자식에게 넘어가 worktree 의 테스트가 메인 폴더에서 돈다. 읽기는 서브셸에서 한다.
QUEUE=$( [ -f "$BATCH_DIR/queue.md" ] || specops_root_enter >/dev/null 2>&1
         [ -f "$BATCH_DIR/queue.md" ] || cd "$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')" 2>/dev/null
         [ -f "$BATCH_DIR/queue.md" ] && cat "$BATCH_DIR/queue.md" ) || _fail "batch — queue.md 를 찾을 수 없다($BATCH_DIR)"
_current() { ( specops_root_enter "$1" >/dev/null 2>&1; bash "$VB_SELF/verification-state.sh" current "$1" 2>/dev/null ); }

cells=$(printf '%s\n' "$QUEUE" | awk -F'|' "$QUEUE_AWK_QNORM"'
{ st = ""; for (i = NF; i >= 1; i--) { if (qnorm($i) != "") { st = qnorm($i); break } }
  if (st == "IMPL_DONE") print (qnorm($3) == "" ? "-" : qnorm($3)) }')
[ -n "$cells" ] || _fail "batch — 끝난 기능(IMPL_DONE)이 없다($BATCH_DIR)"

all=""; todo=""; n=0; nofid=0
while IFS= read -r fid; do
  if ! printf '%s' "$fid" | grep -qE '^[0-9]{8}-[a-z0-9-]+$'; then nofid=$((nofid + 1)); continue; fi
  case " $all " in *" $fid "*) continue ;; esac
  cur=$(_current "$fid")
  if [ "$cur" = WAIVED ]; then echo "BATCH-VERIFY: $fid WAIVED — 사용자 면제라 다시 검증하지 않는다"; continue; fi
  all="$all $fid"; n=$((n + 1))
  [ "$cur" = PASS ] || todo="$todo $fid"
done <<< "$cells"

if [ -n "$todo" ]; then
  VB_SHARE=$(mktemp -d "${TMPDIR:-/tmp}/specops-vb.XXXXXX") || _fail "batch — 임시 폴더를 만들 수 없다"
  trap 'rm -rf "$VB_SHARE"' EXIT
  printf '%s\n' "$$" > "$VB_SHARE/owner"
fi

bad=""; left=""
for fid in $todo; do
  if [ -e "$VB_SHARE/test-failed" ]; then left="$left $fid"; continue; fi
  t0=$(date +%s)
  # 자식의 출력은 파일로 받는다 — 기능 하나의 `VERIFY: PASS` 가 배치 통과로 읽히지 않게. 서브셸로 감싸지 않는다(부모 번호 대조).
  if SPECOPS_VERIFY_SHARE="$VB_SHARE" bash "$VB_SELF/run-verification.sh" "$fid" > "$VB_SHARE/log" 2>&1; then
    echo "BATCH-VERIFY: $fid 통과 — $(( $(date +%s) - t0 ))초 · 같은 코드의 통과를 다시 쓴 명령 $(grep -c '^REUSE: ' "$VB_SHARE/log")개"
    grep '^WARN: ' "$VB_SHARE/log" | cut -c1-300
  else
    bad="$bad $fid"
    echo "BATCH-VERIFY: $fid 막힘 — $(( $(date +%s) - t0 ))초 · 출력 전문: .specops/$fid/evidence.md"
    grep -v '^\(REUSE\|TODO\): ' "$VB_SHARE/log" | sed 's/VERIFY: PASS/통과/g' | tail -20
  fi
done

[ -z "$left" ] || echo "BATCH-VERIFY: 테스트가 깨져 여기서 멈췄다(고치면 어차피 모두 다시 검증한다) — 돌리지 않은 기능:$left"
[ -z "$bad" ] || _fail "batch — 막힌 기능:$bad"
stale=""
for fid in $all; do [ "$(_current "$fid")" = PASS ] || stale="$stale $fid"; done
[ -z "$stale" ] || _fail "batch — 검증 도중 코드가 바뀌어 최신이 아닌 기능:$stale (테스트가 남긴 파일이면 .gitignore 를 보고 다시 실행한다)"
[ "$nofid" -eq 0 ] || _fail "batch — 끝났다는데 FID 가 없는 행 ${nofid}개(queue.md 의 FID 칸을 채운다)"
if [ -z "$todo" ]; then
  echo "BATCH-VERIFY: 끝난 기능 ${n}개 모두 이미 최신이다 — 돌린 검증 없음"
  exit 0
fi
echo "BATCH-VERIFY: 끝난 기능 ${n}개 모두 최신 PASS"
echo "VERIFY: PASS"
