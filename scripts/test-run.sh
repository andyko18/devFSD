#!/usr/bin/env bash
# test-run.sh — /test 실행기: 프로젝트 테스트를 범위별로 돌려 판정·분류·기록한다 (20261206)
#
# 사용: test-run.sh [전체|all | 바뀐것|changed | <FID>] [--url <주소>]... [--rerun <0~5>]
#   전체    프로젝트 테스트 명령 전부 (`.specops/config.yaml` test.commands·test.command → 없으면 매니페스트에서 감지)
#   바뀐것  기준 브랜치 대비·작업 트리의 바뀐 파일에 닿는 테스트만. 하나라도 못 대면 전체로 대체하고 그렇게 적는다
#   <FID>   그 기능의 tasks.md 태스크별 test_command + 수용 기준(AC) 대조 + 그 기능의 실제 브라우저·모바일 시나리오
#   --url   떠 있는 화면 주소 — 실제 브라우저로 열어 접근성(axe)·넘침·콘솔 오류를 본다(ui-probe · config test.urls 도 읽는다)
#   --rerun 실패한 명령을 다시 돌리는 횟수(기본 2 · config test.rerun) — 다시 돌려 통과하면 "흔들림"이다
#   --fix-round <0~9>  자동 수정 루프의 회차(0 = 첫 실행). 마지막 줄 위에 `TEST-FIX: …` · `TEST-FIX-NEXT: quick-fix|direct|maintain|report`
#   --fix-reset  열린·멈춘 루프를 버리고 0 회차부터(사용자 확인 뒤) · --fix-close  루프를 닫는다(테스트 안 돌림) · --no-fix  루프를 안 쓴다
# 출력(마지막 줄):
#   TEST-RUN: PASS|FAIL|FLAKY|SKIP (범위 <범위> · 항목 N · 통과 p · 실패 f · 흔들림 k · 환경 e · 건너뜀 s)
# rc: 0 PASS · 1 FAIL · 3 SKIP(환경·0건 실행·허용 밖·판정 못 함) · 4 FLAKY · 2 사용법
#
# ★ 커밋 게이트 증거가 아니다. `VERIFY:` 줄을 내지 않고 판정 상태(verification-state)·evidence.md 를 건드리지 않는다.
#   커밋 전 검증은 lifecycle 의 verify(run-verification.sh)가 한다 — 증거 경로를 둘로 만들면 우회 구멍이 된다.
#   예외 하나: 합치기 커밋의 검증(merge-commit.sh verify)이 이 실행기를 **직접 불러** 통과(rc 0)일 때만 자기 기록을 남긴다.
# 기록: `.specops/test-runs/<시각>.md`(전체·바뀐것) · `.specops/<FID>/test-runs/<시각>.md`(FID) + 같은 이름 폴더에 명령별 로그.
#   `.specops/` 가 없는 저장소에서는 돌리기만 하고 아무것도 만들지 않는다(관할 밖).
# 상한: 명령마다 DEVFSD_TEST_TIMEOUT_SEC (기본 900초).
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TR_PLUGIN=$(cd "$HERE/.." && pwd)
INTERNAL="$TR_PLUGIN/scripts/_internal"
# shellcheck source=/dev/null
. "$INTERNAL/test-run-lib.sh"
# shellcheck source=/dev/null
. "$INTERNAL/run-bounded.sh"

usage() { sed -n '4,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2; }

SCOPE=all; FID=""; URLS=(); RERUN=""; FIXROUND=""; NOFIX=""; FIXRESET=""; FIXCLOSE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --url) [ $# -ge 2 ] || usage; URLS+=("$2"); shift 2 ;;
    --rerun) [ $# -ge 2 ] || usage; RERUN="$2"; shift 2 ;;
    --fix-round) [ $# -ge 2 ] || usage; FIXROUND="$2"; shift 2
      case "$FIXROUND" in [0-9]) ;; *) usage ;; esac ;;
    --no-fix) NOFIX=1; shift ;;
    --fix-reset) FIXRESET=1; shift ;;
    --fix-close) FIXCLOSE=1; shift ;;
    -h|--help) usage ;;
    전체|all) SCOPE=all; shift ;;
    바뀐것|바뀐|changed) SCOPE=changed; shift ;;
    -*|*/*|*..*) usage ;;
    *) SCOPE=fid; FID="$1"; shift ;;
  esac
done

if ROOT=$(git rev-parse --show-toplevel 2>/dev/null); then cd "$ROOT" || exit 2; fi
SPECOPS=".specops"; CONFIG="${SPECOPS_CONFIG:-$SPECOPS/config.yaml}"
RECORD=1; [ -d "$SPECOPS" ] || RECORD=0
if [ "$SCOPE" = fid ] && [ ! -f "$SPECOPS/$FID/tasks.md" ]; then
  echo "test-run: '$FID' 의 tasks.md 가 없다 — FID 이름을 확인하거나 범위 없이(전체) 돌린다" >&2; exit 2
fi
[ -n "$RERUN" ] || RERUN=$(tr_cfg "$CONFIG" rerun | head -n 1)
case "$RERUN" in ''|*[!0-9]*) RERUN=2 ;; esac; [ "$RERUN" -le 5 ] || RERUN=5
LIMIT="${DEVFSD_TEST_TIMEOUT_SEC:-900}"; case "$LIMIT" in ''|*[!0-9]*|0) LIMIT=900 ;; esac
while IFS= read -r u; do [ -n "$u" ] && URLS+=("$u"); done < <(tr_cfg "$CONFIG" urls; tr_cfg "$CONFIG" url)

# 검증과 같은 실행 환경(머신 전용 변수 파일) — 증거 러너와 결과가 갈리지 않게
if [ -f "$INTERNAL/verify-env.sh" ]; then
  # shellcheck source=/dev/null
  . "$INTERNAL/verify-env.sh"; ve_apply "$SPECOPS/local-env" 2>/dev/null || true
fi
# 자동 수정 루프 — 테스트 전 관문(0 회차: 열린 루프 거부·기준점 / 1 회차 이상: 수정 범위 판정)
# shellcheck source=/dev/null
. "$INTERNAL/test-run-fix.sh"
[ -z "$FIXCLOSE" ] || fix_close
[ -z "$NOFIX" ] || FIXROUND=""
[ -z "$FIXROUND" ] || fix_pre
# CI 변수는 넣지 않는다 — 검증 러너와 환경이 갈리면 결과가 갈린다(Playwright 는 CI 에서 스스로 재시도해 흔들림을 가리고,
#   jest 는 CI 에서 새 스냅숏을 쓰지 않는다). 감시(watch) 모드 대기는 명령마다 표준 입력을 /dev/null 로 막아 피한다(tr_exec).

TS="$(date -u +%Y%m%dT%H%M%SZ)-$$"   # 같은 초에 두 번 돌아도 폴더가 겹치지 않게
if [ "$SCOPE" = fid ]; then RUNS="$SPECOPS/$FID/test-runs"; else RUNS="$SPECOPS/test-runs"; fi
if [ "$RECORD" = 1 ]; then
  WORK="$RUNS/$TS"; mkdir -p "$WORK"
  [ -f "$RUNS/.gitignore" ] || printf '# /test 의 명령별 로그 폴더는 커밋하지 않는다\n*/\n' > "$RUNS/.gitignore"
else
  WORK=$(mktemp -d "${TMPDIR:-/tmp}/devfsd-test.XXXXXX")
fi
# 기록을 끝까지 남긴 실행만 폴더를 둔다 — 중단·조기 종료·관할 밖 실행은 작업 폴더를 지운다
KEEP=0; trap '[ "$KEEP" = 1 ] || rm -rf "$WORK"' EXIT
MARK="$WORK/.start"; : > "$MARK"

# ── 명령 목록 ────────────────────────────────────────────────
ALLF="$WORK/all-commands.txt"; tr_all_commands "$CONFIG" > "$ALLF"
CMDS=(); TIDS=(); SCOPE_LABEL="전체"; NOTE=""
case "$SCOPE" in
  all) while IFS= read -r c; do CMDS+=("$c"); TIDS+=("-"); done < "$ALLF" ;;
  changed)
    SCOPE_LABEL="바뀐것"
    CHANGED=(); mapped="FALLBACK git 저장소가 아니라 바뀐 파일을 셀 수 없다"
    if [ -n "$ROOT" ]; then
      while IFS= read -r f; do CHANGED+=("$f"); done < <(tr_changed_files)
      if [ "${#CHANGED[@]}" -eq 0 ]; then
        echo "  바뀐 파일 없음 (기준 브랜치 대비·작업 트리 · 문서 제외)"
        [ -z "$FIXROUND" ] || { _fix_row SKIP - STOP; printf 'TEST-FIX: STOP (바뀐 파일 없음)\nTEST-FIX-NEXT: report\n'; }
        echo "TEST-RUN: SKIP (범위 바뀐것 · 바뀐 파일 0개)"; exit 3
      fi
    fi
    if [ -n "$ROOT" ] && mapped=$(tr_changed_commands "$ALLF" "${CHANGED[@]}"); then
      while IFS= read -r c; do [ -n "$c" ] && { CMDS+=("$c"); TIDS+=("-"); }; done <<< "$mapped"
      NOTE="바뀐 파일 ${#CHANGED[@]}개에 닿는 테스트만 돌렸다"
      # 이름 대응(jest·vitest related 가 아닌 것)은 바뀐 파일을 import 하는 다른 테스트를 못 본다 — 숨기지 않는다
      if printf '%s\n' "$mapped" | grep -qvE '(^| )npx (vitest related|jest --findRelatedTests)'; then
        SCOPE_LABEL="바뀐것(이름 대응)"
        NOTE="$NOTE — 같은 이름 테스트·같은 패키지만 대응했다. 바뀐 파일을 쓰는 다른 테스트는 돌지 않았다(확실히 하려면 /test 전체)"
      fi
    else
      SCOPE_LABEL="바뀐것→전체"; NOTE="${mapped#FALLBACK } — 전체로 대체했다"
      while IFS= read -r c; do CMDS+=("$c"); TIDS+=("-"); done < "$ALLF"
    fi ;;
  fid)
    SCOPE_LABEL="$FID"
    TASKS_TSV="$WORK/tasks.tsv"; tr_fid_tasks "$SPECOPS/$FID/tasks.md" > "$TASKS_TSV"
    while IFS=$'\t' read -r tid c _ac; do
      [ -n "$c" ] || continue
      dup=""; for i in "${!CMDS[@]}"; do [ "${CMDS[$i]}" = "$c" ] && { TIDS[$i]="${TIDS[$i]},$tid"; dup=1; }; done
      [ -n "$dup" ] || { CMDS+=("$c"); TIDS+=("$tid"); }
    done < "$TASKS_TSV"
    if grep -q $'^-\t' "$TASKS_TSV"; then
      NOTE="수용 기준 대조를 못 했다 — tasks.md 의 YAML DAG 를 읽지 못해(python3·PyYAML 필요) 명령만 돌렸다"
    fi ;;
esac

PAT=$(tr_whitelist_pat)
V=(); TRIES=(); SECS=(); WHY=()
pass=0; fail=0; flaky=0; envn=0; skipn=0

note_item() { V+=("$1"); TRIES+=("$2"); SECS+=("$3"); WHY+=("$4")
  case "$1" in PASS) pass=$((pass+1)) ;; FAIL) fail=$((fail+1)) ;; FLAKY) flaky=$((flaky+1)) ;; ENV) envn=$((envn+1)) ;; *) skipn=$((skipn+1)) ;; esac; }

# ── 명령 실행·분류 (통과 / 실패 / 흔들림 / 환경 / 건너뜀) ─────────────
run_one() {
  local i="$1" cmd="$2" log="$WORK/cmd-$1.log" t0 rc r env
  if [ -z "$PAT" ] || [[ ! "$cmd" =~ $PAT ]] || [[ "$cmd" == *..* ]]; then
    note_item BLOCKED 0 0 "허용 밖 명령 — 실행하지 않았다(허용 형식은 run-verification.sh 와 같다 · 다른 형식은 저장소의 래퍼 셸 스크립트에 담는다)"; return
  fi
  t0=$(date +%s); tr_exec "$cmd" "$log" "$LIMIT"; rc=$?
  if bounded_timed_out "$rc"; then note_item ENV 1 $(( $(date +%s) - t0 )) "시간 초과 (${LIMIT}초)"; return; fi
  # 0건 표지는 실패가 없을 때만 본다(rc 0, 또는 pytest 의 "0건 수집" rc 5) — 실패와 함께 나온 `0 passing` 은 실패다
  if { [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ]; } && tr_no_tests "$log"; then note_item NO_TESTS 1 $(( $(date +%s) - t0 )) "테스트가 0건 실행됐다 — 통과가 아니다"; return; fi
  if [ "$rc" -eq 0 ]; then note_item PASS 1 $(( $(date +%s) - t0 )) ""; return; fi
  if env=$(tr_env_reason "$log" "$rc"); then note_item ENV 1 $(( $(date +%s) - t0 )) "$env"; return; fi
  for (( r = 1; r <= RERUN; r++ )); do   # seq 는 쓰지 않는다 — macOS 의 `seq 1 0` 은 1 0 을 낸다
    tr_exec "$cmd" "$log.retry$r" "$LIMIT" && { note_item FLAKY $((r+1)) $(( $(date +%s) - t0 )) "처음 실패(rc $rc) → 다시 ${r}번째에 통과"; return; }
  done
  note_item FAIL $((RERUN+1)) $(( $(date +%s) - t0 )) "rc $rc · ${RERUN}번 다시 돌려도 실패"
}

for i in "${!CMDS[@]}"; do run_one "$i" "${CMDS[$i]}"; done

# ── 그 기능의 실제 브라우저·모바일 시나리오 (있을 때만) ─────────────
E2E_LINE=""
if [ "$SCOPE" = fid ] && [ -f "$INTERNAL/e2e-run.sh" ]; then
  e2e_out=$(DEVFSD_E2E_NO_OBSERVE_LOG=1 bash "$INTERNAL/e2e-run.sh" "$FID" 2>&1); e2e_rc=$?
  E2E_LINE=$(printf '%s\n' "$e2e_out" | tail -n 1 | sed 's/VERIFY:/VERIFY(원문):/g')
  case "$E2E_LINE" in *NO_SPEC*) E2E_LINE="" ;; esac
  if [ -n "$E2E_LINE" ]; then
    CMDS+=("시나리오 e2e-run.sh $FID"); TIDS+=("-")
    # rc 가 아니라 판정 줄로 가른다 — 관찰 모드는 실패해도 rc 0(OBSERVE)이고, 전부 판정 보류면 "통과 0" 인 PASS 가 나온다
    case "$e2e_rc:$E2E_LINE" in
      *"E2E-RUN: OBSERVE"*|1:*) note_item FAIL 1 0 "$E2E_LINE" ;;
      *"통과 0"*)              note_item SKIPPED 1 0 "$E2E_LINE — 통과한 시나리오가 없다" ;;
      0:"E2E-RUN: PASS"*)       note_item PASS 1 0 "$E2E_LINE" ;;
      *)                        note_item SKIPPED 1 0 "$E2E_LINE" ;;
    esac
  fi
fi

# ── 떠 있는 화면 점검 (접근성 axe · 넘침 · 콘솔 오류) ───────────────
UI_OUT=""
if [ "${#URLS[@]}" -gt 0 ]; then
  CMDS+=("화면 점검 ui-probe ${URLS[*]}"); TIDS+=("-")
  if ! command -v node >/dev/null 2>&1; then note_item SKIPPED 0 0 "node 없음 — 화면 점검 못 함"
  else
    UI_OUT=$(node "$INTERNAL/ui-probe.cjs" --out "$WORK/ui" "${URLS[@]}" 2>&1 | sed 's/VERIFY:/VERIFY(원문):/g')
    ui_last=$(printf '%s\n' "$UI_OUT" | grep -m1 '^UI-PROBE:')
    case "$ui_last" in
      "UI-PROBE: PASS"*) note_item PASS 1 0 "$ui_last" ;;
      "UI-PROBE: FAIL"*) note_item FAIL 1 0 "$ui_last" ;;
      *) note_item SKIPPED 1 0 "${ui_last:-UI-PROBE 판정 줄 없음}" ;;
    esac
  fi
fi

# ── 종합 판정 ──────────────────────────────────────────────
total=${#V[@]}
if [ "$total" -eq 0 ]; then VERDICT=SKIP; RC=3; NOTE="${NOTE:+$NOTE · }테스트 명령을 찾지 못했다 — .specops/config.yaml 에 test.commands 를 적는다"
elif [ "$fail" -gt 0 ]; then VERDICT=FAIL; RC=1
elif [ "$envn" -gt 0 ] || [ "$skipn" -gt 0 ]; then VERDICT=SKIP; RC=3
elif [ "$flaky" -gt 0 ]; then VERDICT=FLAKY; RC=4
else VERDICT=PASS; RC=0; fi
SUMMARY="범위 $SCOPE_LABEL · 항목 $total · 통과 $pass · 실패 $fail · 흔들림 $flaky · 환경 $envn · 건너뜀 $skipn"

# ── 자동 수정 루프 판정 (--fix-round · scripts/_internal/test-run-fix.sh) ──
[ -z "$FIXROUND" ] || fix_decide

# 실패한 명령이 남긴 브라우저 trace(Playwright) — 이번 실행 뒤에 생긴 것만
TRACES=$(find . -path ./node_modules -prune -o -path ./.git -prune -o \( -name 'trace.zip' -o -name '*.trace.zip' \) -newer "$MARK" -print 2>/dev/null | head -n 10)

# ── 기록 문서 ──────────────────────────────────────────────
. "$INTERNAL/test-run-report.sh"
# 기록·화면 모두 VERIFY: 를 무력화한다 — 명령 문자열·사유·발췌 어디에서 와도 게이트 표지처럼 보이지 않게
unverify() { sed 's/VERIFY:/VERIFY(원문):/g'; }
report | unverify > "$WORK/report.md"
if [ "$RECORD" = 1 ]; then mv "$WORK/report.md" "$RUNS/$TS.md"; rm -f "$MARK"; KEEP=1; fi

# ── 화면 출력 ──────────────────────────────────────────────
screen() {
  local i
  for i in "${!CMDS[@]}"; do
    printf '  [%s] %s%s\n' "${V[$i]}" "${CMDS[$i]}" "${WHY[$i]:+ — ${WHY[$i]}}"
    case "${V[$i]}" in FAIL|ENV) [ -f "$WORK/cmd-$i.log" ] && tr_excerpt "$WORK/cmd-$i.log" | sed 's/^/      /' ;; esac
  done
  [ -n "$UI_OUT" ] && printf '%s\n' "$UI_OUT" | grep -E '^  - ' | head -n 20
  [ -n "$TRACES" ] && { echo "  trace (npx playwright show-trace <파일>):"; printf '%s\n' "$TRACES" | sed 's/^/    /'; }
  [ -s "$WORK/ac.txt" ] && cat "$WORK/ac.txt"
  [ -n "$NOTE" ] && echo "  알림: $NOTE"
  if [ "$RECORD" = 1 ]; then echo "  기록: $RUNS/$TS.md (로그 $WORK/)"
  else echo "  기록 안 함 — .specops/ 가 없는 저장소다(관할 밖)"; fi
  echo "  (커밋 게이트 증거 아님 — 커밋 전 검증은 lifecycle verify 가 한다)"
  [ -n "$FIX_LINE" ] && printf '%s\nTEST-FIX-NEXT: %s\n' "$FIX_LINE" "$FIX_NEXT"
  [ -z "$FIXROUND" ] && case "$VERDICT" in
    FAIL)  echo "  다음: \"고쳐줘\" 라고 하면 실패를 고치고 같은 범위로 다시 돌린다" ;;
    FLAKY) echo "  다음: 흔들린 명령은 코드 결함이 아닐 수 있다 — 고치기 전에 원인(순서·시간·외부 의존)을 먼저 본다" ;;
    SKIP)  [ "$envn" -gt 0 ] && echo "  다음: 환경 문제다 — 도구 설치·서비스 기동·.specops/local-env 를 확인하고 다시 돌린다" ;;
  esac
  echo "TEST-RUN: $VERDICT ($SUMMARY)"
}
screen | unverify
exit "$RC"
