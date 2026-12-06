#!/usr/bin/env bash
# test-run-fix.sh — /test 자동 수정 루프의 계속·정지·다음 경로를 정한다 (20261206 · scripts/test-run.sh 가 source)
#
# 모델이 회차를 세지 않는다. 루프 기록 `<git-dir>/devfsd-test-fix.tsv`(작업 트리 밖)를 여기서만 쓴다.
#   줄: 회차 \t 판정(PASS|FAIL|FLAKY|SKIP · GUARD=판정기 정지 · CLOSE=--fix-close) \t 범위키(all|changed|fid:<FID>) \t 실패 지문 \t 결정(CONTINUE|STOP) \t epoch
#   0 회차는 열린 루프(CONTINUE)·판정기가 멈춘 루프(GUARD)가 6시간 안이면 거부한다 — --fix-reset(사용자 확인 뒤)으로만 새로.
#   0 회차 판정 뒤 test-fix-guard settle — 첫 실행이 만든 산출물(커버리지·리포트)을 적고 기준점을 옮긴다
#
# fix_pre   — 테스트를 돌리기 전. 0 회차: 열린 루프(마지막 결정 CONTINUE · 6시간 안)가 있으면 거부(--fix-reset 으로만 새로) →
#             기록을 비우고 수정 범위 기준점(test-fix-guard snapshot)을 실행기가 직접 남긴다.
#             1 회차 이상: 직전 회차·범위가 맞는지 보고, 수정 범위 판정(test-fix-guard check)을 먼저 돌린다 — STOP 이면
#             테스트를 돌리지 않고 끝낸다(rc 3). 모델이 판정기를 건너뛰어도 다음 회차가 열리지 않는다.
# fix_decide — 테스트 판정 뒤. 출력 두 줄: `TEST-FIX: CONTINUE|STOP (…)` · `TEST-FIX-NEXT: <경로>`
#   경로: quick-fix(작은 수정을 quick-fix 절차로 — 리뷰·봉인·커밋) · direct(.specops 가 없어 커밋 없이 직접) ·
#         maintain(상한·같은 실패 반복·크거나 위험 — 유지보수 경로의 승인 게이트까지) · report(보고만 — 통과·흔들림·판정 못 함·고치면 안 되는 것)
FIX_MAX=3; FIX_OPEN_SEC=21600
FIX_LINE=""; FIX_NEXT=""

_fix_loopf() { local gd; gd=$(git rev-parse --absolute-git-dir 2>/dev/null) || return 1; printf '%s/devfsd-test-fix.tsv' "$gd"; }
_fix_row() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$FIXROUND" "$1" "$SCOPE_KEY" "$2" "$3" "$(date +%s)" >> "$LOOPF"; }

# 테스트를 돌리지 않고 끝낸다 — 마지막 줄 계약(TEST-RUN:) 은 지킨다
_fix_abort() {
  printf '%s\nTEST-FIX-NEXT: %s\nTEST-RUN: SKIP (자동 수정 루프 — %s)\n' "$1" "$2" "$3" | sed 's/VERIFY:/VERIFY(원문):/g'
  exit 3
}

fix_pre() {
  SCOPE_KEY="$SCOPE"; [ "$SCOPE" = fid ] && SCOPE_KEY="fid:$FID"
  LOOPF=$(_fix_loopf) || _fix_abort "TEST-FIX: STOP (git 저장소가 아니라 루프를 기록할 수 없다)" report "기록 불가"
  local last lr ldec lt now gout grc
  last=$(tail -n 1 "$LOOPF" 2>/dev/null); lr=$(printf '%s' "$last" | cut -f1); ldec=$(printf '%s' "$last" | cut -f5); lt=$(printf '%s' "$last" | cut -f6)
  now=$(date +%s); case "$lt" in ''|*[!0-9]*) lt=0 ;; esac
  local lv; lv=$(printf '%s' "$last" | cut -f2)
  if [ "$FIXROUND" = 0 ]; then
    if [ "$ldec" = CONTINUE ] && [ $((now - lt)) -lt "$FIX_OPEN_SEC" ] && [ -z "$FIXRESET" ]; then
      _fix_abort "TEST-FIX: STOP (열린 자동 수정 루프가 있다 — 회차 ${lr}. 이어서 --fix-round $((lr + 1)) · 끝냈으면 --fix-close · 새로 시작은 사용자 확인 뒤 --fix-reset)" report "루프 충돌"
    fi
    # 판정기가 멈춘 루프는 0 회차로 지울 수 없다 — 고치면 안 되는 것을 고친 상태가 새 기준점이 되기 때문이다
    if [ "$lv" = GUARD ] && [ $((now - lt)) -lt "$FIX_OPEN_SEC" ] && [ -z "$FIXRESET" ]; then
      _fix_abort "TEST-FIX: STOP (직전 루프를 수정 범위 판정기가 멈췄다 — 사용자에게 보고하고 확인을 받은 뒤 --fix-reset)" report "판정기 정지"
    fi
    : > "$LOOPF"
    bash "$INTERNAL/test-fix-guard.sh" snapshot >/dev/null 2>&1 \
      || _fix_abort "TEST-FIX: STOP (수정 범위 기준점을 남기지 못했다 — 작업 트리를 읽을 수 없다)" report "기준점 없음"
    return 0
  fi
  local pscope; pscope=$(printf '%s' "$last" | cut -f3)
  if [ "$lr" != "$((FIXROUND - 1))" ] || [ "$pscope" != "$SCOPE_KEY" ] || [ "$ldec" != CONTINUE ]; then
    _fix_abort "TEST-FIX: STOP (루프 기록이 맞지 않는다 — 직전 회차 ${lr:-없음}·범위 ${pscope:-없음}·결정 ${ldec:-없음}. --fix-round 0 부터)" report "기록 불일치"
  fi
  gout=$(bash "$INTERNAL/test-fix-guard.sh" check 2>&1); grc=$?
  printf '%s\n' "$gout" | sed 's/VERIFY:/VERIFY(원문):/g'
  if [ "$grc" != 0 ]; then
    local why next
    why=$(printf '%s\n' "$gout" | sed -n 's/^FIX-GUARD: STOP (\(.*\))$/\1/p' | tail -n 1)
    next=$(printf '%s\n' "$gout" | sed -n 's/^FIX-GUARD-NEXT: //p' | tail -n 1)
    _fix_row GUARD - STOP
    _fix_abort "TEST-FIX: STOP (수정 범위 — ${why:-판정기가 판정하지 못했다})" "${next:-report}" "수정 범위 판정기가 멈췄다 · 테스트를 돌리지 않았다"
  fi
}

fix_decide() {
  local fp pfp last
  fp=$(for i in "${!V[@]}"; do [ "${V[$i]}" = FAIL ] && printf '%s\t%s\t%s\n' "${CMDS[$i]}" "$WORK/cmd-$i.log" "${WHY[$i]}"; done | tr_fail_fp)
  last=$(tail -n 1 "$LOOPF" 2>/dev/null); pfp=$(printf '%s' "$last" | cut -f4)
  [ "$FIXROUND" = 0 ] && pfp=""
  case "$VERDICT" in
    PASS)  FIX_LINE="TEST-FIX: STOP (통과 — ${FIXROUND}회 고침)"; FIX_NEXT=report ;;
    FLAKY) FIX_LINE="TEST-FIX: STOP (흔들림 — 코드 결함으로 단정하지 않는다)"; FIX_NEXT=report ;;
    SKIP)  FIX_LINE="TEST-FIX: STOP (판정 못 한 항목 — 환경·0건·허용 밖은 코드로 고칠 대상이 아니다)"; FIX_NEXT=report ;;
    *)
      if [ -n "$pfp" ] && [ "$fp" != "-" ] && [ "$fp" = "$pfp" ]; then
        FIX_LINE="TEST-FIX: STOP (같은 실패가 되풀이된다 — 지문 $fp · 작은 수정으로 안 풀린다)"; FIX_NEXT=maintain
      elif [ "$FIXROUND" -ge "$FIX_MAX" ]; then
        FIX_LINE="TEST-FIX: STOP (상한 ${FIX_MAX}회 — 남은 실패는 유지보수 경로로)"; FIX_NEXT=maintain
      else
        FIX_LINE="TEST-FIX: CONTINUE (고칠 차례 $((FIXROUND + 1))/${FIX_MAX} · 지문 $fp)"
        # quick-fix.sh 와 같은 관할 조건 — symlink 인 .specops 는 거부되므로 커밋 없는 길로
        if [ "$RECORD" = 1 ] && [ ! -L "${SPECOPS:-.specops}" ]; then FIX_NEXT=quick-fix; else FIX_NEXT=direct; fi
      fi ;;
  esac
  # 0 회차: 아직 아무도 안 고쳤다 — 이 실행이 만든 산출물을 적고 기준점을 옮긴다(다음 회차 판정에서 산출물을 수정으로 치지 않게)
  if [ "$FIXROUND" = 0 ] && [ "$FIX_NEXT" != report ] && ! bash "$INTERNAL/test-fix-guard.sh" settle >/dev/null 2>&1; then
    FIX_LINE="TEST-FIX: STOP (수정 범위 기준점을 옮기지 못했다 — 작업 트리를 읽을 수 없다)"; FIX_NEXT=report
  fi
  _fix_row "$VERDICT" "$fp" "$(printf '%s' "$FIX_LINE" | cut -d' ' -f2)"
}

# 루프를 닫는다 — quick-fix 를 handoff 했거나 사용자가 범위 밖이라 했을 때(열린 루프가 6시간 동안 다음 /test 를 막지 않게)
fix_close() {
  LOOPF=$(_fix_loopf) || _fix_abort "TEST-FIX: STOP (git 저장소가 아니다)" report "기록 불가"
  local last lr ldec
  last=$(tail -n 1 "$LOOPF" 2>/dev/null); lr=$(printf '%s' "$last" | cut -f1); ldec=$(printf '%s' "$last" | cut -f5)
  if [ "$ldec" = CONTINUE ]; then
    FIXROUND="$lr"; SCOPE_KEY=$(printf '%s' "$last" | cut -f3); _fix_row CLOSE - STOP
    _fix_abort "TEST-FIX: STOP (루프를 닫았다 — 회차 ${lr})" report "루프 닫음 · 테스트를 돌리지 않았다"
  fi
  _fix_abort "TEST-FIX: STOP (열린 루프가 없다)" report "닫을 루프 없음"
}
