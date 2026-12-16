#!/usr/bin/env bash
# batch-clock.sh — 일괄 묶음의 시간 신호 1줄 (Phase 3 의 FR 경계마다 · 무인 실행이 몇 시간째 어디까지 왔는지)
# Usage: batch-clock.sh <batch-dir>
#   (예: batch-clock.sh .specops/batch-20261211-0930)
# 출력: BATCH-CLOCK: 경과 <h>h<mm>m · 구현 끝 <n>/<m> · 보류 <h> · 남음 <r> [· FR 평균 <a>분 · 남은 예상 ~<e>분]
#   경과 = 묶음 id 의 시각(batch-YYYYMMDD-HHMM)부터. 구 포맷 id 는 시각이 없어 경과를 생략한다.
#   FR 평균 = 이 스크립트를 부른 기록(<batch-dir>/clock.tsv)에서 구현 끝 수가 늘어난 구간의 평균. 첫 호출은 기준점만 남긴다.
#   남은 예상 = FR 평균 × 남음. 평균이 없으면 생략한다(추측하지 않는다).
# 부수효과: <batch-dir>/clock.tsv 에 `<epoch>\t<구현 끝 수>` 1줄 append.
# 테스트 손잡이: BATCH_CLOCK_NOW(지금 epoch 초).
# Exit: 0 = 출력 · 2 = 인자·queue 없음(무출력 — 시간 신호는 진행을 막지 않는다).
# 왜(20261211): Unhobbling(claude.dev) — 장시간 에이전트에는 실제 경과 시간을 보여 줘야 한다. 무인 /start-all-auto 는
#   몇 시간을 혼자 돌아도 경과·남은 양을 아무도(모델도 사용자도) 보지 못했다.
set -u
dir="${1:-}"
[ -n "$dir" ] && [ -f "$dir/queue.md" ] || exit 2
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/queue-lib.sh"
[ -f "$LIB" ] || exit 2
# shellcheck source=/dev/null
. "$LIB"
now="${BATCH_CLOCK_NOW:-$(date +%s)}"
case "$now" in ''|*[!0-9]*) exit 2 ;; esac

counts=$(awk -F'|' "$QUEUE_AWK_QNORM"'
  /^\|/ {
    id = qnorm($2)
    if (id == "FR-ID") { for (i = 2; i <= NF; i++) if (qnorm($i) == "Status") sc = i; next }
    if (id !~ /^FR-[0-9]/) next
    st = qnorm($(sc ? sc : NF - 1))
    if (st == "SKIP") next
    total++
    if (st == "IMPL_DONE" || st == "MERGED") done++
    else if (st == "HELD") held++
  }
  END { printf "%d %d %d\n", done, total, held }
' "$dir/queue.md" 2>/dev/null)
read -r done total held <<EOF
$counts
EOF
case "$total" in ''|0) exit 2 ;; esac
remain=$((total - done - held))

# 경과 — id 의 시각을 로컬 시각으로 읽는다(id 는 date 로컬 시각으로 만든다)
elapsed=""
id="${dir%/}"; id="${id##*/}"
if printf '%s' "$id" | grep -qE '^batch-[0-9]{8}-[0-9]{4}'; then
  stamp=$(printf '%s' "$id" | sed -E 's/^batch-([0-9]{8})-([0-9]{4}).*/\1\2/')
  # 초를 00 으로 못 박는다 — macOS 의 `date -j -f` 는 형식에 초가 없으면 지금의 초로 채워 경과가 1분 적게 나왔다(20261215 · board-mode.sh 와 같은 결함)
  start=$(date -j -f '%Y%m%d%H%M%S' "${stamp}00" +%s 2>/dev/null || date -d "${stamp:0:8} ${stamp:8:2}:${stamp:10:2}:00" +%s 2>/dev/null || true)
  case "$start" in
    ''|*[!0-9]*) ;;
    *) if [ "$now" -ge "$start" ]; then s=$((now - start)); elapsed=$(printf '%dh%02dm' $((s / 3600)) $((s % 3600 / 60))); fi ;;
  esac
fi

# FR 평균 — 이전 기록에서 구현 끝 수가 늘어난 구간들의 (시간 합 / 늘어난 FR 수)
log="$dir/clock.tsv"
avg=""
if [ -f "$log" ]; then
  avg=$(awk -F'\t' -v now="$now" -v cur="$done" '
    BEGIN { n = 0 }   # 초기화하지 않은 n 은 배열 첨자로 "" 가 된다 — 첫 기록이 t[0] 에 들어가지 않는다
    $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { t[n] = $1; d[n] = $2; n++ }
    END {
      t[n] = now; d[n] = cur; n++
      for (i = 1; i < n; i++) if (d[i] > d[i-1] && t[i] >= t[i-1]) { secs += t[i] - t[i-1]; frs += d[i] - d[i-1] }
      if (frs > 0) printf "%d", (secs / frs + 30) / 60
    }' "$log" 2>/dev/null)
fi
printf '%s\t%s\n' "$now" "$done" >> "$log" 2>/dev/null || true

line="BATCH-CLOCK:"
[ -n "$elapsed" ] && line="$line 경과 $elapsed ·"
line="$line 구현 끝 $done/$total · 보류 $held · 남음 $remain"
if [ -n "$avg" ]; then
  line="$line · FR 평균 ${avg}분"
  [ "$remain" -gt 0 ] && line="$line · 남은 예상 ~$((avg * remain))분"
fi
echo "$line"
exit 0
