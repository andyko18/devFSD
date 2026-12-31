#!/usr/bin/env bash
# collect-assumptions.sh — batch PR 게이트용 가정 다이제스트 결정론적 집계 (20260806)
# Usage: collect-assumptions.sh <batch-dir>
# Exit: 0 = 집계 완료(가정 0건 포함) · 1 = 사용 오류(queue 부재 등)
#
# 왜 스크립트인가: `/start-all-auto` 는 clarify BLOCKING 을 best-guess 로 자동 답하고
#   `status: ASSUMED` 로 기록한다. 사용자가 그 가정들을 보는 **유일한 지점이 batch PR
#   게이트의 다이제스트**다 — 나머지 확인은 전부 자동 통과한다. 그런데 집계가 **모델 재량**
#   이라 누락·과소보고를 잡는 층이 0곳이었다. 누락되면 사용자는 무엇이 자기 대신
#   결정됐는지 모른 채 batch PR 을 승인한다 — 무인 모드를 수용 가능하게 만드는 단 하나의
#   게이트가 내용을 잃는다(5원칙 4 주권).
#   집계를 스크립트로 옮겨 **과소보고를 구조적으로 불가능**하게 만든다.
#
# 집계 범위: queue.md 의 **IMPL_DONE FID** 만(batch 에 실제 포함된 것).
#   ① clarifications.md 의 `status: ASSUMED` Q-block
#   ② spec.md §1 의 `**자동 결정 화면**` · `**자동 결정 인터페이스**` · `**자동 결정 intent**` (사용자 미확인 결정)
#   ③ dev-decisions.md 의 기록 줄 — 개발 구간에서 묻지 않고 정한 것(20261008 · dev-decision.sh 가 쓴 형식만)
#   ④ queue.md 머리말의 `해석하지 못한 FR 행` 줄 — batch 대상에서 빠진 FR 행(20261009 · init-batch-queue.sh 가 쓴다)
# 승인 묶음(Phase 2.5-E)의 기록이 있는 batch 는 ①② 를 「사용자가 승인한 것」 으로 싣는다(20261224 — 판정은 assumptions-lib.sh).
# 가정 0건도 **명시 보고**한다 — "0건" 과 "집계 안 함" 은 다르다.
set -u

BATCH_DIR="${1:?usage: $0 <batch-dir>}"
QUEUE="$BATCH_DIR/queue.md"
[ -f "$QUEUE" ] || { echo "collect-assumptions: queue.md 부재 ($BATCH_DIR)" >&2; exit 1; }

SPECOPS=$(dirname "$BATCH_DIR")
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/queue-lib.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/assumptions-lib.sh"

# Status 정규화 (20260828-queue-label-drift) — 모델이 `**IMPL_DONE**` 로 손편집하면
#   종전 `|IMPL_DONE|` 리터럴 매칭이 전건 불일치해 **대상 0건**이 됐다.
fids=$(awk -F'|' "$QUEUE_AWK_QNORM"'
{
  st = ""
  for (i = NF; i >= 1; i--) { if (qnorm($i) != "") { st = qnorm($i); break } }
  if (st ~ /^IMPL_DONE$/) print qnorm($3)
}' "$QUEUE" | grep -E '^[0-9]{8}-[a-z0-9-]+$' || true)

echo "# 가정 다이제스트 — $(basename "$BATCH_DIR")"
echo ""
echo '> 묻지 않고 정한 것과 사용자가 승인한 것을 승인 기록([approval])으로 나눈다.'
echo "> 집계기: collect-assumptions.sh (수기 집계 금지 — 과소보고 차단)"
echo ""

total=0

# batch 대상에서 빠진 FR 행 (20261009) — init-batch-queue.sh 가 queue 머리말에 남긴 줄을 그대로 옮긴다.
#   requirements 에 FR 처럼 적혔지만 ID 형식이 다르거나 들여쓰여 읽지 못한 행이다. 무인 batch 에서 사용자가 보는 지점은 이 다이제스트뿐이라,
#   여기 없으면 "적었는데 구현되지 않은 기능" 이 아무에게도 보이지 않는다.
unp_line=$(grep -m1 -E '^> \*\*해석하지 못한 FR 행\*\*' "$QUEUE" 2>/dev/null | sed -E 's/^> //' || true)
if [ -n "$unp_line" ]; then
  echo "## batch 대상에서 빠진 FR 행"
  echo "- $unp_line"
  echo ""
  total=$((total + 1))
fi

batch_ok=0; assum_batch_approved "$BATCH_DIR" && batch_ok=1
open_sec=""; ok_sec=""; ok_total=0; unsure=0
_add() {  # <open|ok> <FID> <줄들> — 해당 절에 FID 묶음으로 붙이고 센다
  local n body
  [ -n "$3" ] || return 0
  n=$(printf '%s\n' "$3" | grep -c .)
  body="### $2"$'\n'"$(printf '%s\n' "$3" | sed 's/^/- /')"$'\n\n'
  if [ "$1" = ok ]; then ok_sec="$ok_sec$body"; ok_total=$((ok_total + n))
  else open_sec="$open_sec$body"; total=$((total + n)); fi
}
for fid in $fids; do
  docs=$(assum_doc_items "$SPECOPS" "$fid")
  inline=$(assum_inline_items "$SPECOPS" "$fid")
  mine=$(assum_decisions "$SPECOPS" "$fid" 'fixed|backlog|order|retry|skip|assumed|rejected' | sed 's/^/개발 중 결정 · /')
  yes=$(assum_decisions "$SPECOPS" "$fid" 'approval' | sed 's/^/승인 기록 · /')
  if [ "$batch_ok" = 1 ]; then
    _add open "$fid" "$mine"
    [ -z "$inline" ] || unsure=$((unsure + $(printf '%s\n' "$inline" | grep -c .)))
    _add ok "$fid" "$(printf '%s\n%s\n' "$docs" "$yes" | grep . || true)"
  else
    _add open "$fid" "$(printf '%s\n%s\n%s\n' "$docs" "$inline" "$mine" | grep . || true)"
    _add ok "$fid" "$yes"
  fi
done

if [ -n "$open_sec" ]; then
  printf '## 사용자 확인 기록 없이 정한 것\n\n%s' "$open_sec"
fi
if [ -n "$ok_sec" ]; then
  printf '## 사용자가 승인한 것\n\n'
  [ "$batch_ok" = 1 ] && printf '> 설계 승인 묶음의 승인 기록이 있어 그때 싣는 가정을 여기 적는다(승인 뒤 문서에 더 적은 가정은 가려내지 못한다).\n\n'
  printf '%s' "$ok_sec"
fi

echo "## 집계 결과"
echo ""
if [ "$total" -eq 0 ]; then
  echo "사용자 확인 기록 없이 정한 항목 **0건**."
  echo "(0건과 '집계 안 함' 은 다르다 — 본 줄이 있으면 집계가 수행된 것이다.)"
else
  echo "사용자 확인 기록 없이 정한 항목 **${total}건** — batch PR 을 받기 전에 확인하세요."
fi
[ "$ok_total" -eq 0 ] || echo "사용자가 승인한 항목 ${ok_total}건."
[ "$unsure" -eq 0 ] || echo "spec·intent 본문에 (ASSUMED) 로 적은 ${unsure}줄은 승인 전에 적었는지 가려내지 못했다."
exit 0
