#!/usr/bin/env bash
# e2e-run.sh — 이 FID 의 실제 브라우저 시나리오(*.e2e.mjs)를 돌리고 한 줄로 판정한다 (20261119 · 선택 기능)
#
# 사용: e2e-run.sh <FID>
# 출력(마지막 줄):
#   E2E-RUN: PASS (<N>개 · 통과 <p> · 판정 보류 <t>)
#   E2E-RUN: FAIL (<N>개 · 통과 <p> · 실패 <f> · 판정 보류 <t>)   — 그 위에 실패한 시나리오 이름
#   E2E-RUN: OBSERVE (막았을 것 — …)                               — 관찰 모드에서 FAIL 이었을 판정. 막지 않는다(rc 0)
#   E2E-RUN: SKIP (NO_TOOL|NO_SPEC|TIMEOUT — 사유)                  — 판정하지 못함. PASS 로 적지 않는다
#   전문은 .specops/<FID>/e2e/run.txt
# rc: 0 PASS · 1 FAIL · 3 SKIP · 2 사용법
#
# 무엇을 돌리나: 이름이 `*.e2e.mjs|js|cjs` 이고 본문에 `FID: <FID>` 줄이 있는 파일을 `node --test` 로 돌린다.
#   모바일 앱(`.maestro/` 아래 Maestro flow · 같은 FID 표지)은 mobile-e2e-run.sh 가 돌린다(20261206) —
#   flow 만 있으면 그쪽으로 넘기고, 웹·모바일이 둘 다 있으면 둘 다 돌려 한 줄로 합친다(하나라도 FAIL → FAIL · 하나라도 SKIP → SKIP).
#   서버를 띄우고 끄는 일은 시나리오 쪽 몫이다(templates/e2e-support.mjs 의 startServer). 이 스크립트는 서버를 모른다.
#   파일은 하나씩 차례로 돈다(--test-concurrency=1) — 파일마다 같은 포트로 서버를 띄우면 동시에 돌 때 부딪힌다.
#   Playwright 는 시나리오가 e2e-support.mjs 로 찾는다 — 하류 node_modules → ~/.cache/devfsd/ui-harness (ui-probe 와 같은 곳).
# 판정 보류(todo): 시나리오가 `{ todo: '<사유>' }` 로 표시한 것 — 실패로 세지 않지만 숫자로 드러낸다.
# 상한: DEVFSD_E2E_TIMEOUT_SEC (기본 600).
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SPECOPS="${SPECOPS_ROOT:-.specops}"
FID="${1:-}"
case "$FID" in ''|*/*|*..*|-*) sed -n '4,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2 ;; esac

skip() { echo "E2E-RUN: SKIP ($1)"; exit 3; }
CONFIG="${SPECOPS_CONFIG:-$SPECOPS/config.yaml}"
# shellcheck source=/dev/null
. "$HERE/e2e-mode.sh"

files=(); flows=()
while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(e2e_scenario_files "$FID" web)
[ "${DEVFSD_E2E_PART:-}" = web ] || while IFS= read -r f; do [ -n "$f" ] && flows+=("$f"); done < <(e2e_scenario_files "$FID" mobile)
[ "${#files[@]}" -gt 0 ] || [ "${#flows[@]}" -gt 0 ] || skip "NO_SPEC — \`FID: $FID\` 줄이 있는 *.e2e 파일·.maestro flow 가 없다"

# 모바일 앱(Maestro flow)만 있으면 모바일 실행기가 판정한다
[ "${#files[@]}" -gt 0 ] || exec bash "$HERE/mobile-e2e-run.sh" "$FID"

# 웹과 모바일이 둘 다 있으면(Capacitor 등) 둘 다 돌린다 — 하나라도 FAIL 이면 FAIL, 하나라도 판정 못 하면 PASS 가 아니다
if [ "${#flows[@]}" -gt 0 ]; then
  w_out=$(DEVFSD_E2E_PART=web bash "${BASH_SOURCE[0]}" "$FID" 2>&1); w_rc=$?
  m_out=$(bash "$HERE/mobile-e2e-run.sh" "$FID" 2>&1); m_rc=$?
  w_last=$(printf '%s\n' "$w_out" | tail -n 1 | sed 's/^E2E-RUN: //'); m_last=$(printf '%s\n' "$m_out" | tail -n 1 | sed 's/^E2E-RUN: //')
  printf '%s\n' "$w_out" | sed '$d'; printf '%s\n' "$m_out" | sed '$d'
  if [ "$w_rc" = 1 ] || [ "$m_rc" = 1 ]; then echo "E2E-RUN: FAIL (웹 $w_last · 모바일 $m_last)"; exit 1; fi
  if [ "$w_rc" != 0 ]; then echo "E2E-RUN: SKIP (웹 $w_last · 모바일 $m_last)"; exit 3; fi
  if [ "$m_rc" != 0 ]; then echo "E2E-RUN: SKIP (모바일 $m_last · 웹 $w_last)"; exit 3; fi
  case "$w_last $m_last" in *OBSERVE*) echo "E2E-RUN: OBSERVE (웹 $w_last · 모바일 $m_last)"; exit 0 ;; esac
  echo "E2E-RUN: PASS (웹 $w_last · 모바일 $m_last)"; exit 0
fi

command -v node >/dev/null 2>&1 || skip "NO_TOOL — node 없음"
OUT_DIR="$SPECOPS/$FID/e2e"; mkdir -p "$OUT_DIR"; OUT="$OUT_DIR/run.txt"
limit="${DEVFSD_E2E_TIMEOUT_SEC:-600}"; case "$limit" in ''|*[!0-9]*|0) limit=600 ;; esac

# shellcheck source=/dev/null
. "$HERE/run-bounded.sh"
e2e_resolve   # 관찰 모드면 실패해도 막지 않고 기록만 한다(판정 규칙은 e2e-mode.sh)
DEVFSD_UI_HARNESS_DIR="${DEVFSD_UI_HARNESS_DIR:-$HOME/.cache/devfsd/ui-harness}" \
  bounded_run "$limit" node --test --test-concurrency=1 --test-reporter=tap "${files[@]}" > "$OUT" 2>&1
rc=$?
if bounded_timed_out "$rc"; then skip "TIMEOUT — ${limit}초 초과($OUT)"; fi

num() { grep -E "^# $1 " "$OUT" | tail -n 1 | awk '{print $3}'; }
total=$(num tests); pass=$(num pass); fail=$(num fail); todo=$(num todo)
case "$total" in ''|*[!0-9]*) echo "  (요약을 읽지 못했다 — $OUT 확인)"; echo "E2E-RUN: FAIL (실행 실패 rc=$rc)"; exit 1 ;; esac
[ "$total" -gt 0 ] || skip "NO_SPEC — 시나리오가 0개 실행됐다($OUT)"

if [ "${fail:-0}" -gt 0 ] || [ "$rc" -ne 0 ]; then
  # 실패한 시나리오 이름(판정 보류는 `# TODO` 가 붙어 나온다 — 뺀다)
  grep -E '^[[:space:]]*not ok ' "$OUT" | grep -v '# TODO' | sed -E 's/^[[:space:]]*not ok [0-9]+ - /  - /' | head -n 20
  summary="${total}개 · 통과 ${pass:-0} · 실패 ${fail:-0} · 판정 보류 ${todo:-0}"
  if [ "$E2E_MODE" = observe ]; then
    e2e_observe_record "$FID" run true "$summary"
    echo "E2E-RUN: OBSERVE (막았을 것 — $summary)"; exit 0
  fi
  echo "E2E-RUN: FAIL ($summary)"; exit 1
fi
summary="${total}개 · 통과 ${pass:-0} · 판정 보류 ${todo:-0}"
[ "$E2E_MODE" = observe ] && { e2e_observe_record "$FID" run false "$summary"; summary="$summary · 관찰 모드"; }
echo "E2E-RUN: PASS ($summary)"
