#!/usr/bin/env bash
# test-run-report.sh — /test 실행 기록 문서를 만든다 (20261206 · scripts/test-run.sh 가 source)
#
# report — 실행기의 전역(CMDS·TIDS·V·TRIES·SECS·WHY·SCOPE·FID·SPECOPS·WORK·VERDICT·SUMMARY·NOTE·TRACES·E2E_LINE)을 읽어
#   마크다운을 stdout 으로 낸다. FID 범위면 수용 기준(AC) 대조표를 `$WORK/ac.txt` 에도 남긴다(화면 출력용).
# 기록에 넣는 것: 커밋 해시 + 작업 트리 깨끗함 여부(같은 결과를 어느 코드에서 얻었는지) · 명령별 판정·시도·시간·로그 ·
#   실패 발췌 · AC 대조 · trace 경로. 게이트 증거가 아님을 문서 머리에 적는다.

# AC 하나의 판정: 그 AC 를 덮는 태스크들의 명령 판정 가운데 가장 나쁜 것
_rp_ac_verdict() {
  local ac="$1" i worst="" t
  for i in "${!CMDS[@]}"; do
    [ "${TIDS[$i]}" = "-" ] && continue
    for t in ${TIDS[$i]//,/ }; do
      awk -F'\t' -v t="$t" -v a="$ac" '$1 == t { n = split($3, x, ","); for (k = 1; k <= n; k++) if (x[k] == a) f = 1 } END { exit !f }' "$WORK/tasks.tsv" || continue
      case "${V[$i]}" in
        FAIL) worst=FAIL ;;
        ENV|BLOCKED|NO_TESTS|SKIPPED) [ "$worst" = FAIL ] || worst=SKIP ;;
        FLAKY) case "$worst" in FAIL|SKIP) ;; *) worst=FLAKY ;; esac ;;
        PASS) [ -n "$worst" ] || worst=PASS ;;
      esac
    done
  done
  printf '%s' "${worst:-덮는 명령 없음}"
}

_rp_ac_table() {
  local acf="$SPECOPS/$FID/acceptance-criteria.md" ac tasks
  [ -f "$acf" ] && [ -s "$WORK/tasks.tsv" ] || return 0
  echo "## 수용 기준 대조"
  echo
  echo "| AC | 덮는 태스크 | 판정 |"
  echo "|---|---|---|"
  while IFS= read -r ac; do
    tasks=$(awk -F'\t' -v a="$ac" '{ n = split($3, x, ","); for (k = 1; k <= n; k++) if (x[k] == a) printf "%s%s", (c++ ? "," : ""), $1 }' "$WORK/tasks.tsv")
    printf '| %s | %s | %s |\n' "$ac" "${tasks:--}" "$(_rp_ac_verdict "$ac")"
  done < <(tr_ac_ids "$acf")
  echo
}

report() {
  local head dirty i
  head=$(git rev-parse --short=12 HEAD 2>/dev/null) || head="(커밋 없음)"
  dirty=$(git status --porcelain -- . ':(exclude).specops' 2>/dev/null | wc -l | tr -d ' ')
  echo "# /test 기록 — $TS"
  echo
  echo "> 커밋 게이트 증거가 아니다. 커밋 전 검증은 lifecycle verify(run-verification.sh)가 한다."
  echo
  echo "- 범위: $SCOPE_LABEL"
  echo "- 코드: \`$head\` · 작업 트리: $([ "${dirty:-0}" = 0 ] && echo 깨끗함 || echo "변경 ${dirty}개(커밋 안 된 코드로 돌렸다)")"
  echo "- 다시 돌리기: 실패 시 ${RERUN}번 · 명령 상한 ${LIMIT}초"
  [ -n "$NOTE" ] && echo "- 알림: $NOTE"
  echo
  echo "## 결과"
  echo
  echo "| # | 항목 | 태스크 | 판정 | 시도 | 초 | 사유 |"
  echo "|---|---|---|---|---|---|---|"
  for i in "${!CMDS[@]}"; do
    printf '| %s | `%s` | %s | %s | %s | %s | %s |\n' "$i" "${CMDS[$i]//|/\\|}" "${TIDS[$i]}" "${V[$i]}" "${TRIES[$i]}" "${SECS[$i]}" "${WHY[$i]//|/\\|}"
  done
  echo
  for i in "${!CMDS[@]}"; do
    case "${V[$i]}" in FAIL|ENV) ;; *) continue ;; esac
    [ -f "$WORK/cmd-$i.log" ] || continue
    echo "### 실패 발췌 — #$i"
    echo
    echo '```'
    tr_excerpt "$WORK/cmd-$i.log"
    echo '```'
    echo "전문: \`$WORK/cmd-$i.log\`"
    echo
  done
  if [ "$SCOPE" = fid ]; then _rp_ac_table | tee "$WORK/ac.txt"; fi
  [ -n "$TRACES" ] && { echo "## trace"; echo; printf '%s\n' "$TRACES" | sed 's/^/- /'; echo; }
  [ -n "${FIX_LINE:-}" ] && printf "%s\nTEST-FIX-NEXT: %s\n" "${FIX_LINE}" "${FIX_NEXT}"
  echo "TEST-RUN: $VERDICT ($SUMMARY)"
}
