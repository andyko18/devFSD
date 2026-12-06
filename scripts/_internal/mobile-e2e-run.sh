#!/usr/bin/env bash
# mobile-e2e-run.sh — 이 FID 의 모바일 앱 시나리오(Maestro flow)를 돌리고 한 줄로 판정한다 (20261206 · 선택 기능)
#
# 사용: mobile-e2e-run.sh <FID>        (보통은 e2e-run.sh 가 부른다)
# 출력(마지막 줄 — 웹과 같은 꼴):
#   E2E-RUN: PASS (모바일 <N>개 · 통과 <p>)
#   E2E-RUN: FAIL (모바일 <N>개 · 통과 <p> · 실패 <f>)               — 그 위에 실패한 flow 이름과 첫 줄 사유
#   E2E-RUN: OBSERVE (막았을 것 — …)                                  — 관찰 모드에서 FAIL 이었을 판정. 막지 않는다(rc 0)
#   E2E-RUN: SKIP (NO_TOOL|NO_DEVICE|NO_APP|NO_SPEC|TIMEOUT — 사유)   — 판정하지 못함. PASS 로 적지 않는다
#   전문은 .specops/<FID>/e2e/maestro-run.txt · 결과 XML 은 maestro-report.xml · 스크린샷·로그는 maestro/
# rc: 0 PASS · 1 FAIL · 3 SKIP · 2 사용법
#
# 무엇을 돌리나: `.maestro/` 아래 `*.yaml|yml` 가운데 본문에 `FID: <FID>` 줄이 있는 flow 를
#   `maestro test --format junit` 한 번으로 돌린다(여러 파일 인자 · 실패가 있으면 Maestro 가 rc 1).
#   판정은 결과 XML(`<testcase>` 수 · `<failure>` 가 달린 testcase)과 rc 둘 다로 한다 — XML 이 없거나 testcase 가 0개면 PASS 가 아니다.
# 하지 않는 것: Maestro 설치 · 시뮬레이터 기동 · 앱 빌드·설치(전부 프로젝트 몫 — 없으면 SKIP 과 안내).
# AI 판정 명령(assertWithAI · assertNoDefectsWithAI · extractTextWithAI)이 그 `.maestro/` 폴더의 flow(조각 flow 포함)에 있으면 돌리지 않고 FAIL 이다 —
#   기본값이 optional 이라 실패해도 flow 가 계속되고(통과로 보인다), 스크린샷을 외부로 올린다.
# 상한: DEVFSD_E2E_TIMEOUT_SEC (기본 600) · 분석 안내는 MAESTRO_CLI_NO_ANALYTICS=1 로 끈다 · stdin 은 닫는다(멈춤 방지).
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SPECOPS="${SPECOPS_ROOT:-.specops}"
FID="${1:-}"
case "$FID" in ''|*/*|*..*|-*) sed -n '4,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2 ;; esac

skip() { echo "E2E-RUN: SKIP ($1)"; exit 3; }
CONFIG="${SPECOPS_CONFIG:-$SPECOPS/config.yaml}"
# shellcheck source=/dev/null
. "$HERE/e2e-mode.sh"
# shellcheck source=/dev/null
. "$HERE/run-bounded.sh"

flows=(); platform_args=()
while IFS= read -r f; do [ -n "$f" ] && flows+=("$f"); done < <(e2e_scenario_files "$FID" mobile)
[ "${#flows[@]}" -gt 0 ] || skip "NO_SPEC — \`FID: $FID\` 줄이 있는 .maestro/*.yaml 이 없다"

# 시나리오 규칙 — AI 판정 명령 금지(돌리기 전에 막는다). runFlow 로 부르는 조각 flow 에도 숨길 수 없게
#   고른 flow 가 속한 `.maestro/` 폴더의 yaml 전부를 본다
scan=()
while IFS= read -r f; do [ -n "$f" ] && scan+=("$f"); done < <(
  for f in "${flows[@]}"; do printf '%s/.maestro\n' "${f%%/.maestro/*}"; done | sort -u \
    | while IFS= read -r d; do find "$d" -type f \( -name '*.yaml' -o -name '*.yml' \) 2>/dev/null; done | sort -u)
ai=$(grep -nE '^[[:space:]]*-?[[:space:]]*(assertWithAI|assertNoDefectsWithAI|extractTextWithAI)([[:space:]:]|$)' "${scan[@]}" 2>/dev/null)
if [ -n "$ai" ]; then
  printf '%s\n' "$ai" | sed 's/^/  - /' | head -n 20
  echo "E2E-RUN: FAIL (모바일 시나리오 규칙 — AI 판정 명령은 쓰지 않는다. 보이는 글자·요소로 단언한다)"; exit 1
fi

command -v maestro >/dev/null 2>&1 \
  || skip "NO_TOOL — maestro 없음. 설치: brew tap mobile-dev-inc/tap && brew install mobile-dev-inc/tap/maestro (또는 curl -fsSL https://get.maestro.mobile.dev | bash · Java 17+ 필요)"

# 앱 flow(appId) 가 있으면 기기와 앱을 본다. 웹 flow(url:)만이면 기기가 필요 없다
app_ids=$(awk '/^---[[:space:]]*$/ { nextfile } /^appId:[[:space:]]*/ { v = $0; sub(/^appId:[[:space:]]*/, "", v); sub(/[[:space:]]+#.*$/, "", v); gsub(/^["\047]|["\047]$/, "", v); print v; nextfile }' "${flows[@]}" | sort -u)
if [ -n "$app_ids" ]; then
  ios=0; android=0
  command -v xcrun >/dev/null 2>&1 && xcrun simctl list devices booted 2>/dev/null | grep -q '(Booted)' && ios=1
  command -v adb >/dev/null 2>&1 && adb devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { found = 1 } END { exit !found }' && android=1
  [ "$ios" = 1 ] || [ "$android" = 1 ] \
    || skip "NO_DEVICE — 켜진 iOS 시뮬레이터·Android 에뮬레이터(기기)가 없다. 켜기: maestro start-device --platform ios|android (iOS 는 시뮬레이터만 된다)"
  # 플랫폼마다 모든 appId 가 있는지 본다 — 둘 다 켜져 있을 때 Maestro 는 임의로 한쪽(실주행에서 Android)을 골라
  #   앱이 있는 쪽이 아닌 기기에서 돌았다(20261206). 앱이 한쪽에만 있으면 그 플랫폼을 `-p` 로 지정한다
  missing=""; ios_ok=$ios; android_ok=$android
  while IFS= read -r id; do
    case "$id" in ''|*'$'*) continue ;; esac   # 변수로 넘기는 appId 는 여기서 알 수 없다 — Maestro 가 판정한다
    have_ios=0; have_android=0
    [ "$ios" = 1 ] && xcrun simctl get_app_container booted "$id" >/dev/null 2>&1 && have_ios=1
    [ "$android" = 1 ] && adb shell pm path "$id" 2>/dev/null | grep -q '^package:' && have_android=1
    [ "$have_ios" = 1 ] || ios_ok=0
    [ "$have_android" = 1 ] || android_ok=0
    [ "$have_ios" = 1 ] || [ "$have_android" = 1 ] || missing="$missing $id"
  done <<EOF
$app_ids
EOF
  [ -z "$missing" ] || skip "NO_APP — 켜진 기기에 앱이 설치돼 있지 않다:$missing (빌드해 설치한 뒤 다시 돌린다)"
  [ "$ios_ok" = 1 ] || [ "$android_ok" = 1 ] \
    || skip "NO_APP — appId 가 한 플랫폼에 다 설치돼 있지 않다(iOS 와 Android 에 나뉘어 있다)"
  if [ "$ios_ok" = 1 ] && [ "$android_ok" = 0 ]; then platform_args=(-p ios)
  elif [ "$android_ok" = 1 ] && [ "$ios_ok" = 0 ]; then platform_args=(-p android); fi
fi

OUT_DIR="$SPECOPS/$FID/e2e"; mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/maestro-run.txt"; XML="$OUT_DIR/maestro-report.xml"; ART="$OUT_DIR/maestro"
rm -f "$XML"   # 지난 결과로 판정하지 않는다
limit="${DEVFSD_E2E_TIMEOUT_SEC:-600}"; case "$limit" in ''|*[!0-9]*|0) limit=600 ;; esac

e2e_resolve   # 관찰 모드면 실패해도 막지 않고 기록만 한다
MAESTRO_CLI_NO_ANALYTICS=1 bounded_run "$limit" maestro test ${platform_args[@]+"${platform_args[@]}"} --format junit --output "$XML" --test-output-dir "$ART" "${flows[@]}" \
  < /dev/null > "$OUT" 2>&1
rc=$?
if bounded_timed_out "$rc"; then skip "TIMEOUT — ${limit}초 초과($OUT)"; fi

if [ ! -s "$XML" ]; then
  tail -n 5 "$OUT" 2>/dev/null | sed 's/^/  | /'
  echo "E2E-RUN: FAIL (모바일 실행 실패 rc=$rc — 결과 XML 없음 · $OUT 확인)"; exit 1
fi

# testcase 수 · 실패한 testcase 이름과 사유 첫 줄 (XML 을 `<` 단위로 읽어 줄바꿈 모양에 기대지 않는다)
parsed=$(awk 'BEGIN { RS = "<"; n = 0 }
  /^testcase[[:space:]>\/]/ {
    n++; name = ""
    if (match($0, /[[:space:]]name="[^"]*"/)) name = substr($0, RSTART + 7, RLENGTH - 8)
    next
  }
  /^failure[[:space:]>\/]/ {
    msg = $0; sub(/^failure[^>]*>?/, "", msg); gsub(/[\r\n]+/, " ", msg); msg = substr(msg, 1, 160)
    printf "F\t%s\t%s\n", name, msg
  }
  END { printf "N\t%d\n", n }' "$XML")
total=$(printf '%s\n' "$parsed" | awk -F'\t' '$1 == "N" { print $2 }')
fail=$(printf '%s\n' "$parsed" | awk -F'\t' '$1 == "F" { c++ } END { print c + 0 }')
case "$total" in ''|*[!0-9]*) total=0 ;; esac
[ "$total" -gt 0 ] || skip "NO_SPEC — 결과 XML 에 testcase 가 0개다($XML)"
pass=$((total - fail))

if [ "$fail" -gt 0 ] || [ "$rc" -ne 0 ]; then
  printf '%s\n' "$parsed" | awk -F'\t' '$1 == "F" { printf "  - %s — %s\n", $2, $3 }' | head -n 20
  [ "$fail" -gt 0 ] || echo "  (XML 은 전부 통과인데 maestro rc=$rc — $OUT 확인)"
  echo "  (스크린샷·로그: $ART)"
  summary="모바일 ${total}개 · 통과 ${pass} · 실패 ${fail}"
  if [ "$E2E_MODE" = observe ]; then
    e2e_observe_record "$FID" run-mobile true "$summary"
    echo "E2E-RUN: OBSERVE (막았을 것 — $summary)"; exit 0
  fi
  echo "E2E-RUN: FAIL ($summary)"; exit 1
fi
summary="모바일 ${total}개 · 통과 ${pass}"
[ "$E2E_MODE" = observe ] && { e2e_observe_record "$FID" run-mobile false "$summary"; summary="$summary · 관찰 모드"; }
echo "E2E-RUN: PASS ($summary)"
