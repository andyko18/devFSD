#!/usr/bin/env bash
# batch-close.sh — 일괄을 닫을 때 끝난 기능마다 끝맺음(`/lifecycle DONE`)을 진행 기록에 남긴다 (20261226)
# Usage: batch-close.sh <batch-dir>      (cwd = .specops 가 있는 폴더 · /start-all Phase 3 완료 Step D 가 PR 의 진행 기록 커밋 앞에서 부른다)
# Exit: 0 = 마침(건너뛴 것이 있으면 줄로 알린다) · 1 = 기록 실패 · 2 = 사용법·큐 없음
#
# 왜: 기능별 절차는 일괄에서 검증까지만 돌고(PR·종결은 일괄이 한 번에 한다) 끝맺음을 남기는 곳이 없었다. 일괄이 끝나 ACTIVE 가 지워지면
#   그 기능이 `보안 · 답변 대기` 로 되살아나 두 화면이 끝난 일을 사용자 차례로 말했다(하류 실측 20261226: 2시간 34분 · FR 9건 전부).
#
# 남기는 조건: 큐에서 IMPL_DONE · MERGED 이고 마지막 /verify 가 PASS 이며 그 뒤에 다시 열지 않았다(명세~구현 기록이 검증보다 새롭지 않다 —
#   화면의 `isVerifiedLast` 와 같은 조건). 그 밖은 끝났다고 적지 않고 줄로 알린다.
#   이미 끝맺은 기능은 건너뛴다(다시 불러도 줄이 늘지 않는다). 활성 작업은 바꾸지 않는다 — 활성인 기능을 맨 뒤에 적고, 큐 밖이면 되돌린다.
set -u
SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BATCH_DIR="${1:-}"; BATCH_DIR="${BATCH_DIR%/}"
[ -n "$BATCH_DIR" ] && [ -f "$BATCH_DIR/queue.md" ] || { echo "usage: $0 <batch-dir>  (queue.md 가 있는 폴더)" >&2; exit 2; }
LEDGER="$(dirname "$BATCH_DIR")/session-progress.md"
APPEND="$SELF/../session-progress-append.sh"
# shellcheck source=/dev/null
. "$SELF/queue-lib.sh"

fids=$(awk -F'|' "$QUEUE_AWK_QNORM"'
  /^\|/ {
    id = qnorm($2)
    if (id == "FR-ID") { for (i = 2; i <= NF; i++) if (qnorm($i) == "Status") sc = i; next }
    if (id !~ /^FR-[0-9]/) next
    st = qnorm($(sc ? sc : NF - 1)); fid = qnorm($3)
    if ((st == "IMPL_DONE" || st == "MERGED") && fid ~ /^[0-9]+-[a-z0-9-]+$/ && !seen[fid]++) print fid
  }' "$BATCH_DIR/queue.md")

# <FID> → `<마지막 검증 낱말|->` `<닫혔나 0|1>` — 기록은 최신이 위다. 끝맺음 위에 쌓인 검증·자유작업은 다시 연 것이 아니다.
_state() {
  [ -f "$LEDGER" ] || { echo "- 0"; return; }
  awk -v F="$1" '
    /^## / { on = ($2 == F); next }
    on && /^- [0-9-]+ [0-9:]+ \// {
      if ($4 == "/verify") { if (v == "") v = (reopen ? "REOPENED" : $5); next }
      if ($4 ~ /^\/(analyze|specify|clarify|plan|tasks|implement|basic|quick-fix)$/) reopen = 1
      if ($4 == "/freework") next
      if (top == "") top = $4 " " $5
    }
    END { print (v == "" ? "-" : v), (top == "/lifecycle DONE" ? 1 : 0) }' "$LEDGER"
}
active=$(sed -nE 's/^[[:space:]]*<!--[[:space:]]*active-fid:[[:space:]]*([0-9]{8}-[a-z0-9-]+)[[:space:]]*-->.*/\1/p' "$LEDGER" 2>/dev/null | head -1)

todo=""; last=""; n=0; kept=0; skipped=0
for f in $fids; do
  read -r v closed <<< "$(_state "$f")"
  if [ "$closed" = 1 ]; then kept=$((kept + 1)); continue; fi
  if [ "$v" != PASS ]; then
    echo "SKIP: $f — 마지막 검증이 PASS 가 아니거나 그 뒤에 다시 열렸다($v). 끝맺음을 적지 않았다"; skipped=$((skipped + 1)); continue
  fi
  if [ "$f" = "$active" ]; then last="$f"; else todo="$todo $f"; fi
done
for f in $todo $last; do
  bash "$APPEND" "$f" /lifecycle DONE "/start-all — ${BATCH_DIR##*/}" >/dev/null || { echo "ERROR: $f 끝맺음 기록 실패" >&2; exit 1; }
  n=$((n + 1))
done
# 활성 작업이 이번에 적은 것이 아니면 마커를 되돌린다 — 커밋 검사가 활성 작업의 검증을 본다.
if [ "$n" -gt 0 ] && [ -z "$last" ] && [ -n "$active" ]; then
  tmp=$(mktemp "${TMPDIR:-/tmp}/specops.XXXXXX") || exit 1
  if sed -E "s/^[[:space:]]*<!--[[:space:]]*active-fid:.*-->/<!-- active-fid: $active -->/" "$LEDGER" > "$tmp"; then cat "$tmp" > "$LEDGER"; fi
  rm -f "$tmp"
fi
echo "BATCH-CLOSE: 끝맺음 ${n}건 기록 · 이미 끝맺음 ${kept}건 · 건너뜀 ${skipped}건"
exit 0
