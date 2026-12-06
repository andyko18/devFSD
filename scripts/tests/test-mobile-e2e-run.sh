#!/usr/bin/env bash
# 모바일 앱 시나리오 — Maestro 실행 판정(mobile-e2e-run.sh) · e2e-run.sh 분기 · 커버리지 태그 (20261206 · 선택 기능)
#
# 왜 필요한가: 이 판정이 틀리면 ① 못 돌린 것(도구·기기·앱 없음 · 결과 XML 없음)이 PASS 로 적히거나 ② AI 판정 명령으로
#   실패가 통과로 숨거나 ③ 웹만 있는 프로젝트의 기존 동작이 바뀐다. 실제 maestro·시뮬레이터는 부르지 않는다(stub) —
#   XML 모양은 Maestro 소스(JUnitTestSuiteReporter.kt · pretty-print · <testcase> 안 <failure>)를 본떴다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
PASS=0; FAIL=0

MRUN="$PLUGIN/scripts/_internal/mobile-e2e-run.sh"
RUN="$PLUGIN/scripts/_internal/e2e-run.sh"
COV="$PLUGIN/scripts/_internal/e2e-coverage.sh"
F=20261206-mobile-x
TMP=$(mktemp -d); TMP=$(cd "$TMP" && pwd -P); trap 'rm -rf "$TMP"' EXIT
unset DEVFSD_BROWSER_E2E DEVFSD_BROWSER_E2E_MODE DEVFSD_E2E_MIN_COVERAGE DEVFSD_E2E_TIMEOUT_SEC SPECOPS_ROOT SPECOPS_CONFIG SPECOPS CONFIG DEVFSD_UI_HARNESS_DIR DEVFSD_E2E_PART MAESTRO_CLI_NO_ANALYTICS

# ── stub: maestro · xcrun · adb · node ──────────────────────────────────
BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/maestro" <<'EOF'
#!/usr/bin/env bash
printf 'args=%s\n' "$*" >> "$STUB_ARGS"
printf 'analytics=%s\n' "${MAESTRO_CLI_NO_ANALYTICS-unset}" >> "$STUB_ARGS"
if read -r -t 1 _x; then echo 'stdin=open' >> "$STUB_ARGS"; else echo 'stdin=closed' >> "$STUB_ARGS"; fi
out=report.xml; prev=""
for a in "$@"; do [ "$prev" = --output ] && out="$a"; prev="$a"; done
ok_case() { printf '    <testcase id="%s" name="%s" classname="%s" file=".maestro/x.yaml" time="5" status="SUCCESS"/>\n' "$1" "$1" "$1"; }
case "${STUB_M:-pass}" in
  pass|rcmismatch)
    { echo "<?xml version='1.0' encoding='UTF-8'?>"; echo '<testsuites>'; echo '  <testsuite name="Test Suite" device="iPhone 16" tests="2" failures="0" time="12">'
      ok_case '@AC-1 로그인 화면'; ok_case '@AC-2 메뉴 이동'; echo '  </testsuite>'; echo '</testsuites>'; } > "$out"
    [ "${STUB_M:-pass}" = rcmismatch ] && exit 1; exit 0 ;;
  fail)
    { echo "<?xml version='1.0' encoding='UTF-8'?>"; echo '<testsuites>'; echo '  <testsuite name="Test Suite" device="iPhone 16" tests="2" failures="1" time="12">'
      ok_case '@AC-1 로그인 화면'
      echo '    <testcase id="@AC-2 메뉴 이동" name="@AC-2 메뉴 이동" classname="@AC-2 메뉴 이동" file=".maestro/menu.yaml" time="7" status="ERROR">'
      echo '      <failure>Assertion is false: &quot;설정&quot; is visible</failure>'
      echo '    </testcase>'; echo '  </testsuite>'; echo '</testsuites>'; } > "$out"
    exit 1 ;;
  zero) printf '<testsuites>\n  <testsuite name="Test Suite" tests="0" failures="0"/>\n</testsuites>\n' > "$out" ;;
  noxml) echo 'Error: no devices'; exit 1 ;;
  hang) sleep 30 ;;
esac
EOF
cat > "$BIN/xcrun" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'simctl list devices booted') [ "${STUB_IOS:-1}" = 1 ] && printf -- '== Devices ==\n-- iOS 18.0 --\n    iPhone 16 (ABCD) (Booted)\n'; exit 0 ;;
  'simctl get_app_container booted '*) case " ${STUB_IOS_APPS-${STUB_APPS-com.example.app}} " in *" $4 "*) echo /x; exit 0 ;; esac; exit 1 ;;
esac
exit 1
EOF
cat > "$BIN/adb" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  devices) printf 'List of devices attached\n'; [ -n "${STUB_ADB:-}" ] && printf 'emulator-5554\t%s\n' "$STUB_ADB"; exit 0 ;;
  'shell pm path '*) case " ${STUB_ANDROID_APPS-${STUB_APPS-com.example.app}} " in *" $4 "*) echo "package:/data/app/$4"; exit 0 ;; esac; exit 1 ;;
esac
exit 1
EOF
cat > "$BIN/node" <<'EOF'
#!/usr/bin/env bash
printf 'node %s\n' "$*" >> "$STUB_ARGS"
case "${STUB_NODE:-pass}" in
  pass) printf 'ok 1 - @AC-1 a\n# tests 1\n# pass 1\n# fail 0\n# todo 0\n' ;;
  fail) printf 'not ok 1 - @AC-1 웹 실패\n# tests 1\n# pass 0\n# fail 1\n# todo 0\n'; exit 1 ;;
esac
EOF
chmod +x "$BIN"/*
export STUB_ARGS="$TMP/args.log"

# 하류 구조 픽스처: AC 2개(둘 다 화면) + Maestro flow 2개 + 표지 없는 조각 flow + config.yaml
_mk() {
  local sb; sb=$(mktemp -d "$TMP/sb.XXXXXX") || return 1
  mkdir -p "$sb/.specops/$F" "$sb/app/.maestro/sub" "$sb/node_modules/pkg/.maestro"
  printf '# AC\n\n### AC-1: 로그인 화면\n\n### AC-2: 메뉴 이동\n' > "$sb/.specops/$F/acceptance-criteria.md"
  printf 'AC-1 browser\nAC-2 browser\n' > "$sb/.specops/$F/e2e-scope.txt"
  printf '# FID: %s\nappId: com.example.app\nname: "@AC-1 로그인 화면"\n---\n- launchApp\n- assertVisible: "로그인"\n' "$F" > "$sb/app/.maestro/login.yaml"
  printf '# FID: %s\nappId: com.example.app\nname: "@AC-2 메뉴 이동"\n---\n- launchApp\n- runFlow: sub/open-menu.yaml\n- assertVisible: "설정"\n' "$F" > "$sb/app/.maestro/menu.yaml"
  printf 'appId: com.example.app\n---\n- tapOn: "메뉴"\n' > "$sb/app/.maestro/sub/open-menu.yaml"
  printf 'flows:\n  - "*"\n' > "$sb/app/.maestro/config.yaml"
  printf '# FID: %s\nappId: com.other\n---\n- launchApp\n' "$F" > "$sb/node_modules/pkg/.maestro/dep.yaml"
  printf '%s' "$sb"
}
_m() { ( cd "$1" && shift && PATH="$BIN:$PATH" "$@" bash "$MRUN" "$F" 2>&1 ); }
_r() { ( cd "$1" && shift && PATH="$BIN:$PATH" "$@" bash "$RUN" "$F" 2>&1 ); }

# ── MB: 모바일 실행 판정 ────────────────────────────────────────────────
sb=$(_mk); : > "$STUB_ARGS"
out=$(_m "$sb" env); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: PASS (모바일 2개 · 통과 2)$' && ok "MB1 flow 전부 통과 → PASS (모바일 2개)" || nope "MB1" "rc=$rc out=$out"
a=$(grep '^args=' "$STUB_ARGS")
printf '%s' "$a" | grep -q -- 'test -p ios --format junit --output .specops/'"$F"'/e2e/maestro-report.xml --test-output-dir .specops/'"$F"'/e2e/maestro' \
  && printf '%s' "$a" | grep -q 'app/.maestro/login.yaml' && printf '%s' "$a" | grep -q 'app/.maestro/menu.yaml' \
  && ! printf '%s' "$a" | grep -q 'open-menu.yaml\|config.yaml\|node_modules' \
  && ok "MB2 ★ FID 표지가 있는 flow 만 한 번에 junit 으로 돌린다(조각 flow · config.yaml · node_modules 제외)" || nope "MB2" "$a"
grep -q '^analytics=1$' "$STUB_ARGS" && grep -q '^stdin=closed$' "$STUB_ARGS" && [ -e "$sb/.specops/$F/e2e/maestro-run.txt" ] \
  && ok "MB3 분석 안내를 끄고(MAESTRO_CLI_NO_ANALYTICS) stdin 을 닫는다(멈춤 방지) · 전문을 남긴다" || nope "MB3" "$(cat "$STUB_ARGS")"

out=$(_m "$(_mk)" env STUB_M=fail); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: FAIL (모바일 2개 · 통과 1 · 실패 1)$' \
  && printf '%s' "$out" | grep -q '  - @AC-2 메뉴 이동 — Assertion is false' && printf '%s' "$out" | grep -q '스크린샷·로그: .specops/'"$F"'/e2e/maestro' \
  && ok "MB4 ★ 실패 → FAIL · 실패한 flow 이름 · 사유 첫 줄 · 스크린샷 위치" || nope "MB4" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_M=noxml); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: FAIL (모바일 실행 실패 rc=1 — 결과 XML 없음' && ok "MB5 ★ 결과 XML 이 없으면 FAIL(PASS 로 읽지 않는다)" || nope "MB5" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_M=zero); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_SPEC — 결과 XML 에 testcase 가 0개' && ok "MB6 ★ testcase 0개는 PASS 가 아니라 SKIP" || nope "MB6" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_M=rcmismatch); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'XML 은 전부 통과인데 maestro rc=1' && ok "MB7 ★ XML 이 통과여도 maestro rc 가 0 이 아니면 FAIL" || nope "MB7" "rc=$rc out=$out"
sb=$(_mk); mkdir -p "$sb/.specops/$F/e2e"
printf '<testsuites><testsuite><testcase name="old"/></testsuite></testsuites>' > "$sb/.specops/$F/e2e/maestro-report.xml"
out=$(_m "$sb" env STUB_M=noxml); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '결과 XML 없음' && ok "MB8 ★ 지난 실행의 XML 로 판정하지 않는다(돌리기 전에 지운다)" || nope "MB8" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_M=hang DEVFSD_E2E_TIMEOUT_SEC=2); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (TIMEOUT' && ok "MB9 상한을 넘기면 SKIP(TIMEOUT)" || nope "MB9" "rc=$rc out=$out"

# 준비 상태 — 도구 · 기기 · 앱
out=$(_m "$(_mk)" env STUB_IOS=0); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_DEVICE' && ok "MB10 ★ 켜진 시뮬레이터·에뮬레이터가 없으면 SKIP(NO_DEVICE)" || nope "MB10" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_IOS=0 STUB_ADB=unauthorized); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_DEVICE' && ok "MB11 adb 의 unauthorized 기기는 기기로 세지 않는다" || nope "MB11" "rc=$rc out=$out"
: > "$STUB_ARGS"; out=$(_m "$(_mk)" env STUB_IOS=0 STUB_ADB=device); rc=$?
[ "$rc" = 0 ] && grep -q '^args=' "$STUB_ARGS" && ok "MB12 Android 에뮬레이터만 켜져 있어도 돈다" || nope "MB12" "rc=$rc out=$out"
out=$(_m "$(_mk)" env STUB_APPS=com.nothing); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_APP — 켜진 기기에 앱이 설치돼 있지 않다: com.example.app' && ok "MB13 ★ 기기에 앱이 없으면 SKIP(NO_APP) · appId 를 댄다" || nope "MB13" "rc=$rc out=$out"
# 기기가 둘 다 켜져 있을 때 앱이 있는 플랫폼을 -p 로 지정한다(실주행 20261206: 지정이 없으면 Maestro 가 앱 없는 Android 를 골랐다)
: > "$STUB_ARGS"; out=$(_m "$(_mk)" env STUB_ADB=device STUB_ANDROID_APPS=com.nothing); rc=$?
[ "$rc" = 0 ] && grep -q '^args=test -p ios --format junit' "$STUB_ARGS" && ok "MB13b ★ iOS·Android 가 둘 다 켜져 있고 앱이 iOS 에만 있으면 -p ios 로 돌린다" || nope "MB13b" "rc=$rc out=$out $(cat "$STUB_ARGS")"
: > "$STUB_ARGS"; out=$(_m "$(_mk)" env STUB_ADB=device STUB_IOS_APPS=com.nothing); rc=$?
[ "$rc" = 0 ] && grep -q '^args=test -p android --format junit' "$STUB_ARGS" && ok "MB13c 앱이 Android 에만 있으면 -p android" || nope "MB13c" "rc=$rc out=$out $(cat "$STUB_ARGS")"
: > "$STUB_ARGS"; out=$(_m "$(_mk)" env STUB_ADB=device); rc=$?
[ "$rc" = 0 ] && grep -q '^args=test --format junit' "$STUB_ARGS" && ok "MB13d 양쪽에 다 있으면 지정하지 않는다(Maestro 가 고른다)" || nope "MB13d" "rc=$rc out=$out $(cat "$STUB_ARGS")"
sb=$(_mk); printf '# FID: %s\nappId: com.second.app\n---\n- launchApp\n' "$F" > "$sb/app/.maestro/second.yaml"
out=$(_m "$sb" env STUB_ADB=device STUB_IOS_APPS=com.example.app STUB_ANDROID_APPS=com.second.app); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_APP — appId 가 한 플랫폼에 다 설치돼 있지 않다' && ok "MB13e ★ appId 가 iOS·Android 에 나뉘어 있으면 SKIP(NO_APP)" || nope "MB13e" "rc=$rc out=$out"
sb=$(_mk); sed -i.bak 's/^appId: com.example.app$/appId: ${APP_ID}/' "$sb/app/.maestro/login.yaml" "$sb/app/.maestro/menu.yaml"; rm -f "$sb"/app/.maestro/*.bak
out=$(_m "$sb" env STUB_APPS=com.nothing); rc=$?
[ "$rc" = 0 ] && ok "MB14 변수로 넘기는 appId(\${APP_ID})는 설치 검사를 건너뛴다(오탐 방지)" || nope "MB14" "rc=$rc out=$out"
sb=$(_mk); printf '# FID: %s\nurl: http://localhost:3000\nname: "@AC-1 웹"\n---\n- assertVisible: "로그인"\n' "$F" > "$sb/app/.maestro/login.yaml"; rm "$sb/app/.maestro/menu.yaml"
out=$(_m "$sb" env STUB_IOS=0); rc=$?
[ "$rc" = 0 ] && ok "MB15 웹 flow(url:)만이면 기기를 요구하지 않는다" || nope "MB15" "rc=$rc out=$out"
out=$(cd "$(_mk)" && PATH="/usr/bin:/bin" bash "$MRUN" "$F" 2>&1); rc=$?
if PATH="/usr/bin:/bin" command -v maestro >/dev/null 2>&1; then
  skip "MB16 이 환경은 /usr/bin 에 maestro 가 있어 '없음' 경로를 재현하지 못한다"
else
  [ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_TOOL — maestro 없음. 설치: brew' && ok "MB16 ★ maestro 가 없으면 SKIP(NO_TOOL) · 설치 명령 안내" || nope "MB16" "rc=$rc out=$out"
fi

# 시나리오 규칙 · 찾는 범위
sb=$(_mk); printf -- '- assertWithAI:\n    assertion: "로그인 화면이다"\n' >> "$sb/app/.maestro/login.yaml"; : > "$STUB_ARGS"
out=$(_m "$sb" env); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'AI 판정 명령은 쓰지 않는다' && printf '%s' "$out" | grep -q 'login.yaml:.*assertWithAI' && ! grep -q '^args=' "$STUB_ARGS" \
  && ok "MB17 ★ AI 판정 명령(assertWithAI)이 든 flow 는 돌리지 않고 FAIL" || nope "MB17" "rc=$rc out=$out"
sb=$(_mk); printf -- '- assertNoDefectsWithAI\n' >> "$sb/app/.maestro/sub/open-menu.yaml"; : > "$STUB_ARGS"
out=$(_m "$sb" env); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'sub/open-menu.yaml:.*assertNoDefectsWithAI' && ! grep -q '^args=' "$STUB_ARGS" \
  && ok "MB17b ★ runFlow 로 부르는 조각 flow 에 숨긴 AI 판정 명령도 막는다" || nope "MB17b" "rc=$rc out=$out"
sb=$(_mk); mkdir -p "$sb/.maestro"; mv "$sb"/app/.maestro/login.yaml "$sb/.maestro/"; rm -rf "$sb/app/.maestro"; : > "$STUB_ARGS"
out=$(_m "$sb" env); rc=$?
[ "$rc" = 0 ] && grep -q '^args=.* \./\.maestro/login\.yaml$' "$STUB_ARGS" && ok "MB17c 저장소 루트의 .maestro/ (Maestro 기본 위치)도 찾는다" || nope "MB17c" "rc=$rc out=$out $(cat "$STUB_ARGS")"
sb=$(_mk); rm "$sb"/app/.maestro/login.yaml "$sb"/app/.maestro/menu.yaml
printf '# FID: %s-extra\nappId: com.example.app\n---\n- launchApp\n' "$F" > "$sb/app/.maestro/prefix.yaml"
out=$(_m "$sb" env); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_SPEC' && ok "MB18 ★ 이 FID 의 flow 가 없으면 SKIP(NO_SPEC) — 조각 flow · 이름 앞부분만 같은 FID · node_modules 는 세지 않는다" || nope "MB18" "rc=$rc out=$out"
out=$(cd "$(_mk)" && bash "$MRUN" "../x" 2>&1); rc=$?
[ "$rc" = 2 ] && ok "MB19 FID 에 경로 문자 → 사용법 오류(rc 2)" || nope "MB19" "rc=$rc out=$out"

# 관찰 모드
sb=$(_mk); printf 'browser_e2e:\n  mode: observe\n' > "$sb/.specops/config.yaml"
out=$(_m "$sb" env STUB_M=fail); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: OBSERVE (막았을 것 — 모바일 2개 · 통과 1 · 실패 1)$' \
  && [ "$(jq -r 'select(.kind=="run-mobile") | .would_block' "$sb/.specops/e2e-observe.jsonl" 2>/dev/null)" = true ] \
  && ok "MB20 ★ 관찰 모드 — 실패해도 막지 않고(rc 0) run-mobile 로 기록한다" || nope "MB20" "rc=$rc out=$out"
out=$(_m "$sb" env STUB_M=noxml); rc=$?
[ "$rc" = 1 ] && ok "MB21 관찰 모드여도 결과 XML 이 없으면 FAIL(판정할 결과가 없다)" || nope "MB21" "rc=$rc out=$out"

# ── RB: e2e-run.sh 분기 ─────────────────────────────────────────────────
sb=$(_mk); : > "$STUB_ARGS"
out=$(_r "$sb" env); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: PASS (모바일 2개 · 통과 2)$' && ! grep -q '^node ' "$STUB_ARGS" \
  && ok "RB1 ★ flow 만 있으면 e2e-run.sh 가 모바일 실행기로 넘긴다(node 를 부르지 않는다)" || nope "RB1" "rc=$rc out=$out"
_web() { mkdir -p "$1/web/e2e"; printf '// FID: %s\ntest("@AC-1 웹", () => {})\n' "$F" > "$1/web/e2e/login.e2e.mjs"; }
sb=$(_mk); _web "$sb"
out=$(_r "$sb" env); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: PASS (웹 PASS (1개 · 통과 1 · 판정 보류 0) · 모바일 PASS (모바일 2개 · 통과 2))$' \
  && ok "RB2 웹·모바일 둘 다 통과 → PASS (두 결과를 한 줄에)" || nope "RB2" "rc=$rc out=$out"
out=$(_r "$sb" env STUB_M=fail); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: FAIL (웹 PASS .* · 모바일 FAIL (모바일 2개 · 통과 1 · 실패 1))$' && printf '%s' "$out" | grep -q '  - @AC-2 메뉴 이동' \
  && ok "RB3 ★ 모바일만 실패해도 FAIL · 실패 목록을 보인다" || nope "RB3" "rc=$rc out=$out"
out=$(_r "$sb" env STUB_NODE=fail); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: FAIL (웹 FAIL' && ok "RB4 ★ 웹만 실패해도 FAIL" || nope "RB4" "rc=$rc out=$out"
out=$(_r "$sb" env STUB_IOS=0); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | tail -n 1 | grep -q '^E2E-RUN: SKIP (모바일 SKIP (NO_DEVICE' && ok "RB5 ★ 웹 통과 · 모바일 판정 못 함 → SKIP(PASS 가 아니다)" || nope "RB5" "rc=$rc out=$out"
sb=$(_mk); rm "$sb"/app/.maestro/login.yaml "$sb"/app/.maestro/menu.yaml
out=$(_r "$sb" env); rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'SKIP (NO_SPEC — `FID: '"$F"'` 줄이 있는 \*.e2e 파일·.maestro flow 가 없다' && ok "RB6 웹·모바일 둘 다 없으면 SKIP(NO_SPEC)" || nope "RB6" "rc=$rc out=$out"

# ── CB: 커버리지 — Maestro flow 의 @AC 태그 ─────────────────────────────
_on() { printf 'browser_e2e:\n  mode: enforce\n' > "$1/.specops/config.yaml"; }
sb=$(_mk); _on "$sb"
out=$( ( cd "$sb" && bash "$COV" "$F" 2>&1 ) ); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '^E2E-COVERAGE: PASS (화면 AC 2/2 = 100%' && ok "CB1 ★ flow 의 name: 에 단 @AC 태그를 커버리지로 센다" || nope "CB1" "rc=$rc out=$out"
printf '# FID: %s\nappId: com.example.app\nname: "메뉴 이동"\ntags: [AC-2]\n---\n- launchApp\n' "$F" > "$sb/app/.maestro/menu.yaml"
out=$( ( cd "$sb" && bash "$COV" "$F" 2>&1 ) ); rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '화면 AC 1/2' && ok "CB2 ★ @ 없는 tags: [AC-2] 는 세지 않는다(태그 꼴은 @AC- 하나)" || nope "CB2" "rc=$rc out=$out"

# ── KB: 배선 ────────────────────────────────────────────────────────────
D="$PLUGIN/skills/integration-test-ko/browser-e2e.md"; T="$PLUGIN/templates/maestro-flow.yaml"
grep -q 'mobile-e2e-run.sh' "$D" && grep -q 'templates/maestro-flow.yaml' "$D" && grep -q 'assertWithAI' "$D" && grep -q 'NO_DEVICE' "$D" && grep -q 'NO_APP' "$D" \
  && ! grep -q '모바일 앱(Maestro 등)은 아직 다루지 않는다' "$D" && ok "KB1 절차 문서 — 모바일 실행기 · 템플릿 · AI 명령 금지 · 기기/앱 SKIP" || nope "KB1" "문구 누락"
[ "$(head -n 1 "$T")" = '# FID: {{FID}}' ] && grep -q '^name: "@AC-' "$T" && ! grep -qE '^[[:space:]]*-?[[:space:]]*(assertWithAI|assertNoDefectsWithAI|extractTextWithAI)' "$T" \
  && ok "KB2 템플릿 — 첫 줄 FID · name 에 @AC · AI 판정 명령 없음" || nope "KB2" "$(head -n 12 "$T")"
grep -q 'mobile-e2e-run.sh' "$RUN" && ok "KB3 e2e-run.sh 가 모바일 실행기를 부른다" || nope "KB3" "배선 없음"

echo ""
finish
