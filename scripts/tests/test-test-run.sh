#!/usr/bin/env bash
# test-test-run.sh — /test 실행기(scripts/test-run.sh) 판정·분류·기록·경계 (20261206)
#   판정 5종(통과·실패·흔들림·환경·건너뜀) · 0건 실행은 통과 아님 · 허용 밖 명령 미실행 · VERIFY: 줄 미출력(게이트 분리) ·
#   .specops 없으면 기록 안 함 · FID 범위 AC 대조 · lifecycle 판정 파일 불변 · 바뀐 파일 대응과 전체 대체
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TR="$PLUGIN/scripts/test-run.sh"
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
ng() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
check() { if eval "$2"; then ok "$1"; else ng "$1"; fi; }
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null DEVFSD_TEST_TIMEOUT_SEC=60

# 픽스처: 통과·실패·흔들림·환경·0건 스크립트가 있는 저장소 (config 의 test.commands 로 고른다)
mkrepo() {
  local d="$WORK/$1"; mkdir -p "$d/scripts"; cd "$d" || exit 1
  git init -q; git config user.email t@e.com; git config user.name t
  printf '#!/bin/bash\necho ok\n' > scripts/pass.sh
  printf '#!/bin/bash\necho "AssertionError: 기대 1 실제 2"\necho "VERIFY: PASS"\nexit 1\n' > scripts/fail.sh
  printf '#!/bin/bash\nn=$(cat .count 2>/dev/null || echo 0); echo $((n+1)) > .count\n[ "$n" -ge 1 ]\n' > scripts/flaky.sh
  printf '#!/bin/bash\necho "nosuchtool: command not found"\nexit 127\n' > scripts/env.sh
  printf '#!/bin/bash\necho "# tests 0"\n' > scripts/none.sh
  printf '.count\nmark\n' > .gitignore
  git add -A; git commit -qm init
  mkdir -p .specops
}
cfg() { { echo "test:"; echo "  commands:"; for c in "$@"; do echo "    - $c"; done; } > .specops/config.yaml; }
run() { OUT=$(bash "$TR" "$@" 2>&1); RC=$?; }

# T1 통과 · 기록(커밋 해시·깨끗함·로그 무시 목록)
mkrepo r1; cfg "bash scripts/pass.sh"; run
rec=$(ls .specops/test-runs/*.md 2>/dev/null | head -n 1)
check "T1.a 통과 rc 0" '[ "$RC" = 0 ] && printf "%s" "$OUT" | tail -n 1 | grep -q "^TEST-RUN: PASS (범위 전체 · 항목 1 · 통과 1"'
check "T1.b 기록에 커밋 해시·깨끗함" '[ -n "$rec" ] && grep -q "$(git rev-parse --short=12 HEAD)" "$rec" && grep -q "작업 트리: 깨끗함" "$rec"'
check "T1.c 로그 폴더 무시 목록" 'grep -qx "\*/" .specops/test-runs/.gitignore'

# T2 실패 — 다시 돌려도 실패 · 발췌 · VERIFY: 줄을 내지 않는다(게이트 분리)
mkrepo r2; cfg "bash scripts/fail.sh"; run
check "T2.a 실패 rc 1" '[ "$RC" = 1 ] && printf "%s" "$OUT" | grep -q "^TEST-RUN: FAIL" && printf "%s" "$OUT" | grep -q "2번 다시 돌려도 실패"'
check "T2.b 실패 발췌" 'printf "%s" "$OUT" | grep -q "AssertionError"'
check "T2.c 출력에 VERIFY: 줄 없음" '! printf "%s" "$OUT" | grep -q "VERIFY: " && ! grep -rq "VERIFY: " .specops/test-runs/*.md'

# T3 흔들림 — 처음 실패, 다시 돌려 통과
mkrepo r3; cfg "bash scripts/flaky.sh"; run
check "T3 흔들림 rc 4" '[ "$RC" = 4 ] && printf "%s" "$OUT" | grep -q "^TEST-RUN: FLAKY" && printf "%s" "$OUT" | grep -q "다시 1번째에 통과"'
rm -f .count; run --rerun 0
check "T3.b --rerun 0 이면 실패" '[ "$RC" = 1 ]'

# T4 환경 · T5 0건 실행 — 통과가 아니다
mkrepo r4; cfg "bash scripts/env.sh"; run
check "T4 환경 원인 → SKIP" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "환경 1" && printf "%s" "$OUT" | grep -q "^  다음: 환경 문제"'
cfg "bash scripts/none.sh"; run
check "T5 0건 실행 → SKIP" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "0건 실행됐다"'

# T6 허용 밖 명령은 실행하지 않는다
cfg "touch mark"; run
check "T6 허용 밖 미실행" '[ "$RC" = 3 ] && [ ! -e mark ] && printf "%s" "$OUT" | grep -q "허용 밖 명령"'

# T7 명령을 못 찾으면 SKIP
rm -f .specops/config.yaml; run
check "T7 명령 없음 → SKIP" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "test.commands 를 적는다"'

# T8 .specops 없으면 돌리기만
mkrepo r8; rm -rf .specops; run
check "T8 관할 밖은 기록 안 함" '[ ! -e .specops ] && printf "%s" "$OUT" | grep -q "기록 안 함"'

# T9 FID 범위 — AC 대조 · lifecycle 판정 파일 불변
if python3 -c 'import yaml' 2>/dev/null; then
  mkrepo r9; F=20261206-demo; mkdir -p ".specops/$F"
  printf '# AC\n- AC-1 통과\n- AC-2 실패\n- AC-3 아무도 안 덮음\n' > ".specops/$F/acceptance-criteria.md"
  printf '## 의존 그래프\n```yaml\ntasks:\n  - id: T1\n    test_command: "bash scripts/pass.sh"\n    ac: [AC-1]\n  - id: T2\n    test_command: "bash scripts/fail.sh"\n    ac: [AC-2]\n```\n' > ".specops/$F/tasks.md"
  printf 'keep\n' > ".specops/$F/evidence.md"; before=$(cat ".specops/$F/evidence.md")
  run "$F"
  check "T9.a FID 실패 rc 1" '[ "$RC" = 1 ]'
  check "T9.b AC 대조" 'printf "%s" "$OUT" | grep -q "| AC-1 | T1 | PASS |" && printf "%s" "$OUT" | grep -q "| AC-2 | T2 | FAIL |" && printf "%s" "$OUT" | grep -q "| AC-3 | - | 덮는 명령 없음 |"'
  check "T9.c 기록은 FID 아래" 'ls .specops/$F/test-runs/*.md >/dev/null 2>&1'
  check "T9.d evidence·판정 상태 불변" '[ "$(cat .specops/$F/evidence.md)" = "$before" ] && [ ! -e .specops/$F/verification-state.json ]'
else
  echo "SKIP T9 (python3 yaml 없음)"
fi
run ../x
check "T9.e 잘못된 범위 rc 2" '[ "$RC" = 2 ]'

# T10 바뀐 파일 — node:test 대응 · 못 대면 전체로 대체 · 바뀐 것 없음
mkrepo r10
printf '{"name":"x","private":true,"scripts":{"test":"node --test"}}\n' > package.json
printf 'module.exports = 1;\n' > a.js
printf 'const t=require("node:test");t("a",()=>{});\n' > a.test.js
git add -A; git commit -qm js; cfg "bash scripts/pass.sh"
run changed
check "T10.a 바뀐 것 없음 → SKIP" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "바뀐 파일 0개"'
printf 'module.exports = 2;\n' > a.js
if command -v npm >/dev/null 2>&1; then
  run 바뀐것
  check "T10.b a.js → npm test a.test.js" 'printf "%s" "$OUT" | grep -q "\[PASS\] npm test a.test.js" && [ "$RC" = 0 ]'
else
  echo "SKIP T10.b (npm 없음)"
fi
printf 'x\n' > b.rb; run changed
check "T10.c 못 대면 전체로 대체" 'printf "%s" "$OUT" | grep -q "범위 바뀐것→전체" && printf "%s" "$OUT" | grep -q "b.rb 에 닿는 테스트를 정할 수 없다"'

check "T10.d 이름 대응은 알린다" 'git checkout -q -- . 2>/dev/null; rm -f b.rb; printf "module.exports = 3;\n" > a.js; OUT=$(bash "$TR" changed 2>&1); printf "%s" "$OUT" | grep -q "바뀐것(이름 대응)" && printf "%s" "$OUT" | grep -q "다른 테스트는 돌지 않았다"'
check "T10.e 바뀐 것 없음 실행은 폴더를 안 남긴다" 'git checkout -q -- .; n0=$(ls -d .specops/test-runs/*/ 2>/dev/null | wc -l); bash "$TR" changed >/dev/null 2>&1; [ "$(ls -d .specops/test-runs/*/ 2>/dev/null | wc -l)" = "$n0" ]'
mkdir -p pk/@a; printf 'x\n' > pk/@a/x.test.js; run changed
check "T10.f 허용 밖 글자(@) 경로는 전체로 대체" 'printf "%s" "$OUT" | grep -q "범위 바뀐것→전체" && ! printf "%s" "$OUT" | grep -q "BLOCKED"'
rm -rf pk

# T14 리뷰 회귀 — 실패와 함께 나온 0건·환경 표지는 실패다 · 없는 하위 폴더는 환경 · 같은 초 두 번
mkrepo r14
printf '#!/bin/bash\necho "  0 passing"\necho "  1 failing"\nexit 1\n' > scripts/mocha.sh
printf '#!/bin/bash\necho "mock: ECONNREFUSED"\necho "AssertionError: x"\nexit 1\n' > scripts/mixed.sh
cfg "bash scripts/mocha.sh"; run --rerun 0
check "T14.a 0 passing + 1 failing → FAIL" '[ "$RC" = 1 ]'
cfg "bash scripts/mixed.sh"; run --rerun 0
check "T14.b 실패 흔적 + ECONNREFUSED → FAIL" '[ "$RC" = 1 ] && printf "%s" "$OUT" | grep -q "환경 0"'
cfg "cd nodir && npm test"; run
check "T14.c 없는 하위 폴더 → 환경" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "환경 1"'
cfg "bash scripts/pass.sh"; n0=$(ls .specops/test-runs/*.md | wc -l | tr -d " ")
bash "$TR" >/dev/null 2>&1 & bash "$TR" >/dev/null 2>&1; wait
check "T14.d 동시 두 번 → 기록 2개 더" '[ "$(ls .specops/test-runs/*.md | wc -l | tr -d " ")" = $((n0 + 2)) ]'

# T15 관찰 모드 e2e 실패는 /test 에서 실패다 (rc 0 OBSERVE 를 PASS 로 적지 않는다)
if command -v node >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  mkrepo r15; F=20261206-e2e; mkdir -p ".specops/$F"
  printf '## 의존 그래프\n```yaml\ntasks:\n  - id: T1\n    test_command: "bash scripts/pass.sh"\n    ac: [AC-1]\n```\n' > ".specops/$F/tasks.md"
  printf 'browser_e2e:\n  mode: observe\n' > .specops/config.yaml
  printf '// FID: %s\nimport test from "node:test";\nimport assert from "node:assert";\ntest("x", () => assert.equal(1, 2));\n' "$F" > x.e2e.mjs
  run "$F"
  check "T15 관찰 모드 e2e 실패 → FAIL" '[ "$RC" = 1 ] && printf "%s" "$OUT" | grep -q "\[FAIL\] 시나리오"'
else
  echo "SKIP T15 (node 또는 python3 yaml 없음)"
fi

# T11 lib 부품 — config 스칼라·목록 · 허용 패턴은 run-verification 단일 원천
cd "$WORK" || exit 1
printf 'test:\n  command: npm test\n  rerun: 3\nother:\n  command: no\n' > c1.yaml
check "T11.a 스칼라" '[ "$(TR_PLUGIN=$PLUGIN bash -c ". $PLUGIN/scripts/_internal/test-run-lib.sh; tr_cfg c1.yaml command")" = "npm test" ]'
check "T11.b 사본 패턴 없음" '! grep -q "^_WHITELIST_PAT=" "$PLUGIN/scripts/_internal/test-run-lib.sh" "$PLUGIN/scripts/test-run.sh"'

# T12 /test 실행은 e2e 관찰 통계에 안 들어간다
check "T12 관찰 기록 생략" '( SPECOPS="$WORK/sp" DEVFSD_E2E_NO_OBSERVE_LOG=1; . "$PLUGIN/scripts/_internal/e2e-mode.sh"; e2e_observe_record F run true x ); [ ! -e "$WORK/sp/e2e-observe.jsonl" ]'

# T12z 되돌리기 안내 — 고치기 직전 상태로 돌아가고 사용자의 커밋 안 한 변경은 남는다 (20261224)
Z=$(mktemp -d)
( cd "$Z" && git init -q && git config user.email t@e.com && git config user.name t && printf 'a\n' > f && git add f && git commit -qm i \
  && printf 'mine\n' >> f && bash "$PLUGIN/scripts/_internal/test-fix-guard.sh" snapshot && printf 'fix\n' >> f ) >/dev/null 2>&1
UNDO=$(grep -F 'git restore --source=' "$PLUGIN/commands/test.md" | sed 's/^ *//; s/<파일>/f/')
printf '%s\n' "$UNDO" > "$Z.undo.sh"; ( cd "$Z" && bash "$Z.undo.sh" ) >/dev/null 2>&1
check "T12z 문서의 되돌리기 명령이 사용자의 변경을 남긴다" '[ -n "$UNDO" ] && [ "$(tr "\n" " " < "$Z/f")" = "a mine " ]'
rm -rf "$Z" "$Z.undo.sh"

# T13 명령 문서 — 슬래시 전용 · 실행기 호출 · "고쳐줘" 에서 /quick-fix 를 추론하지 않는다
C="$PLUGIN/commands/test.md"
check "T13.a commands/test.md" 'grep -q "^disable-model-invocation: true" "$C" && grep -q "scripts/test-run.sh" "$C" && grep -q "커밋 게이트 증거가 아니다" "$C"'
check "T13.b quick-fix 추론 금지 — 고르는 것은 실행기 판정뿐" 'grep -q "슬래시 전용이라 \"고쳐줘\" 에서 고르지 않는다" "$C" && grep -q "실행기 판정(\`TEST-FIX-NEXT: quick-fix\`)으로 이 절차를 탄다" "$C"'
check "T13.c CI 변수 강제 없음" '! grep -qE "^[^#]*export CI=" "$TR"'

# T16 기록 파일은 문서로 분류된다 — 비문서 지문(커밋 게이트 신선도)·quick-fix 상한에 들어가지 않는다
check "T16 test-runs 는 문서" '( . "$PLUGIN/scripts/_internal/file-class.sh"; fc::is_doc .specops/test-runs/.gitignore && fc::is_doc .specops/F/test-runs/x.md && fc::is_doc .specops/test-runs/20261206T000000Z-1/cmd-0.log )'

# T17 자동 수정 루프 판정 — 실행기가 계속/정지와 다음 경로를 정한다 (모델이 회차를 세지 않는다)
#   테스트 래퍼(scripts/check.sh)는 고치면 안 되는 파일 — 고칠 곳은 구현(src/calc.sh)
mkrepo r17; mkdir -p src
printf '#!/bin/bash\necho 1\n' > src/calc.sh
printf '#!/bin/bash\n[ "$(bash src/calc.sh)" = 2 ] || { echo "AssertionError: calc 기대 2"; exit 1; }\necho ok\n' > scripts/check.sh
printf '#!/bin/bash\nw=(alpha beta gamma delta epsilon); n=$(cat .vary 2>/dev/null || echo 0); echo $((n+1)) > .vary\necho "AssertionError: ${w[$n]}"; exit 1\n' > scripts/vary.sh
printf '.vary\n' >> .gitignore; git add -A; git commit -qm calc
cfg "bash scripts/check.sh"; run --rerun 0 --fix-round 0
check "T17.a 첫 실패 → CONTINUE 1/3 · 다음 quick-fix" 'printf "%s" "$OUT" | grep -q "^TEST-FIX: CONTINUE (고칠 차례 1/3" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: quick-fix" && [ "$(printf "%s" "$OUT" | tail -n 1 | cut -c1-14)" = "TEST-RUN: FAIL" ]'
run --rerun 0 --fix-round 0
check "T17.b 열린 루프에서 0 회차 → 거부 rc 3" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "열린 자동 수정 루프가 있다" && printf "%s" "$OUT" | tail -n 1 | grep -q "^TEST-RUN: SKIP"'
run --rerun 0 --fix-round 1
check "T17.c 같은 실패 반복 → STOP · 다음 maintain" 'printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (같은 실패가 되풀이된다" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: maintain"'
run --rerun 0 --fix-round 0; printf '#!/bin/bash\necho 2\n' > src/calc.sh; run --rerun 0 --fix-round 1
check "T17.d 구현을 고쳐 통과 → STOP 통과 · 다음 report" 'printf "%s" "$OUT" | grep -q "^FIX-GUARD: OK (구현 1개" && printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (통과 — 1회 고침)" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: report" && [ "$RC" = 0 ]'
run --rerun 0 --fix-round 3
check "T17.e 회차 건너뜀 → STOP 기록 불일치" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "루프 기록이 맞지 않는다"'
git checkout -q -- src/calc.sh
run --rerun 0 --fix-round 0; printf '#!/bin/bash\necho ok\n' > scripts/check.sh; run --rerun 0 --fix-round 1
check "T17.f 테스트 래퍼를 고치면 테스트 전에 STOP · 다음 report" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (수정 범위 — 테스트 파일" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: report" && ! printf "%s" "$OUT" | grep -q "^TEST-RUN: PASS"'
git checkout -q -- scripts/check.sh
run --rerun 0 --fix-round 0; run --rerun 0 --fix-round 0 --fix-reset; printf '#!/bin/bash\ntoken=$(check_jwt x)\necho 1\n' > src/calc.sh; run --rerun 0 --fix-round 1
check "T17.g --fix-reset 로 새 루프 · 고위험 수정 → 다음 maintain" 'printf "%s" "$OUT" | grep -q "고위험 신호: auth" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: maintain" && [ "$RC" = 3 ]'
git checkout -q -- src/calc.sh
run --rerun 0 --fix-round 0 --fix-reset; printf 'test:\n  commands:\n    - bash scripts/pass.sh\n' > .specops/config.yaml; run --rerun 0 --fix-round 1
check "T17.h config.yaml 을 고치면 STOP" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "테스트 실행 설정을 고쳤다(.specops/config.yaml)"'
run --rerun 0 --fix-round 0
check "T17.h2 판정기가 멈춘 루프는 0 회차로 못 지운다" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "직전 루프를 수정 범위 판정기가 멈췄다"'
cfg "bash scripts/check.sh"; run --rerun 0 --fix-round 0 --fix-reset; run --fix-close
check "T17.h3 --fix-close 는 열린 루프를 닫는다" '[ "$RC" = 3 ] && printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (루프를 닫았다"'
run --rerun 0 --fix-round 0
check "T17.h3b 닫은 뒤 0 회차는 거부되지 않는다" 'printf "%s" "$OUT" | grep -q "^TEST-FIX: CONTINUE"'
printf 'cov\n' > coverage.out; printf '#!/bin/bash\necho run >> coverage.out\n[ "$(bash src/calc.sh)" = 2 ] || { echo "AssertionError: calc 기대 2"; exit 1; }\necho ok\n' > scripts/check.sh
git add -A; git commit -qm cov; run --rerun 0 --fix-round 0 --fix-reset; printf '#!/bin/bash\necho 2\n' > src/calc.sh; run --rerun 0 --fix-round 1
check "T17.h4 첫 실행이 바꾼 산출물은 수정으로 안 친다" '[ "$RC" = 0 ] && printf "%s" "$OUT" | grep -q "^FIX-GUARD: OK (구현 1개" && ! printf "%s" "$OUT" | grep -q "coverage.out"'
git checkout -q -- src/calc.sh coverage.out
cfg "bash scripts/vary.sh"; rm -f .vary
for k in 0 1 2 3; do run --rerun 0 --fix-round "$k"; done
check "T17.i 실패가 매번 달라도 상한 3회에서 STOP · 다음 maintain" 'printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (상한 3회" && printf "%s" "$OUT" | grep -qx "TEST-FIX-NEXT: maintain"'
cfg "bash scripts/flaky.sh"; rm -f .count; run --fix-round 0
check "T17.j 흔들림은 고치지 않는다" 'printf "%s" "$OUT" | grep -q "^TEST-FIX: STOP (흔들림"'
check "T17.k 루프 기록·기준점은 작업 트리 밖" 'gd=$(git rev-parse --absolute-git-dir); [ -f "$gd/devfsd-test-fix.tsv" ] && [ -f "$gd/devfsd-test-fix-base" ] && [ -z "$(git status --porcelain -- . ":(exclude).specops")" ]'
run --no-fix
check "T17.l --no-fix 는 TEST-FIX 줄 없음" '! printf "%s" "$OUT" | grep -q "^TEST-FIX"'
run --no-fix --fix-round 0
check "T17.m --no-fix 는 --fix-round 보다 우선" '! printf "%s" "$OUT" | grep -q "^TEST-FIX"'
check "T17.n .specops 없으면 다음 direct" '( cd "$WORK" && : > dl.tsv; FIXROUND=1 VERDICT=FAIL RECORD=0 LOOPF="$WORK/dl.tsv" SCOPE_KEY=all; V=(); CMDS=(); WHY=(); tr_fail_fp() { cat >/dev/null; printf 7; }; . "$PLUGIN/scripts/_internal/test-run-fix.sh"; fix_decide; [ "$FIX_NEXT" = direct ] )'

# T17 지문 — 이름 속 숫자는 남기고, 주소·임시 폴더·번호는 지운다
fp_of() { printf '%s\n' "$1" > "$WORK/fp.log"; printf 'cmd\t%s\tx\n' "$WORK/fp.log" | ( TR_PLUGIN=$PLUGIN; . "$PLUGIN/scripts/_internal/test-run-lib.sh"; tr_fail_fp ); }
check "T17.o 이름 속 숫자가 다르면 지문이 다르다" '[ "$(fp_of "AssertionError in test_a1")" != "$(fp_of "AssertionError in test_a2")" ]'
check "T17.p 주소·임시 폴더·줄 번호만 다르면 같은 지문" '[ "$(fp_of "TypeError at 0x7ffe12 /tmp/a1/x.js:12")" = "$(fp_of "TypeError at 0x8ab /tmp/zz/y.js:40")" ]'

# T18 수정 범위 판정기 — 구현 코드의 작은 수정만 OK
G="$PLUGIN/scripts/_internal/test-fix-guard.sh"
mkrepo r18; mkdir -p src; for k in 1 2 3 4 5 6; do printf 'x = %s\n' "$k" > "src/m$k.py"; done
printf '{"name":"x"}\n' > package.json; printf 'def test_a():\n    pass\n' > test_a.py; git add -A; git commit -qm base
gcheck() { GOUT=$(bash "$G" check 2>&1); GRC=$?; }
check "T18.a 기준점 없이 check → rc 2" '( bash "$G" check >/dev/null 2>&1; [ $? = 2 ] )'
echo "staged" > src/m1.py; git add src/m1.py; cached=$(git diff --cached --name-only)
bash "$G" snapshot >/dev/null
check "T18.b snapshot 은 실 인덱스를 안 바꾼다" '[ "$(git diff --cached --name-only)" = "$cached" ] && [ -z "$(git status --porcelain --untracked-files=all -- . ":(exclude).specops" | grep -v "^M  src/m1.py")" ]'
printf 'x = 99\n' > src/m2.py; gcheck
check "T18.c 구현 작은 수정 → OK" '[ "$GRC" = 0 ] && printf "%s" "$GOUT" | grep -q "^FIX-GUARD: OK (구현 1개" && ! printf "%s" "$GOUT" | grep -q "m1.py"'
printf 'def test_a():\n    assert True\n' > test_a.py; gcheck
check "T18.d 테스트 수정 → STOP report" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "테스트 파일·테스트 설정을 고쳤다(test_a.py)" && printf "%s" "$GOUT" | grep -qx "FIX-GUARD-NEXT: report"'
git checkout -q -- test_a.py; printf '{"name":"y"}\n' > package.json; gcheck
check "T18.e 의존성 설정 → STOP" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "의존성·빌드 설정"'
git checkout -q -- package.json; rm src/m3.py; gcheck
check "T18.f 파일 삭제 → STOP" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "파일을 지웠다"'
git checkout -q -- src/m3.py; chmod +x src/m3.py; gcheck
check "T18.g 실행 권한 변경 → STOP" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "실행 권한(모드)을 바꿨다"'
chmod -x src/m3.py; printf 'token = check_jwt(x)\n' >> src/m2.py; gcheck
check "T18.h 고위험 신호 → STOP maintain" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "고위험 신호: auth" && printf "%s" "$GOUT" | grep -qx "FIX-GUARD-NEXT: maintain"'
printf 'x = 99\n' > src/m2.py; for k in 3 4 5 6; do printf 'y = 1\n' >> "src/m$k.py"; done; printf 'z = 1\n' > src/m7.py; gcheck
check "T18.i 구현 6개 → STOP 상한" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "구현 파일 6개 (자동 수정 상한 5개)"'
GOUT=$(TEST_FIX_MAX_FILES=9 bash "$G" check 2>&1); GRC=$?
check "T18.j 상한은 환경 변수로" '[ "$GRC" = 0 ]'
git checkout -q -- src; rm -f src/m7.py
printf 'test:\n  commands:\n    - bash tools/run.sh\n' > .specops/config.yaml; bash "$G" snapshot >/dev/null; mkdir -p tools; printf 'echo\n' > tools/run.sh; gcheck
check "T18.k config 가 부르는 래퍼 스크립트는 테스트다" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "테스트 파일·테스트 설정을 고쳤다(tools/run.sh)"'

# T18.l 인덱스를 쓴 바로 그 초에 크기가 같은 수정 (20261224 CI 에서 T18.e 가 가끔 실패) — git 은 "파일 시각 >= 인덱스 시각"이면 내용을
#   다시 읽는데, 판정기가 인덱스를 새 시각으로 복사해 그 보호가 꺼졌다. 시각을 고정해 늘 재현한다(ctime 은 못 고정하므로 비교에서 뺀다).
mkrepo r18l; git config core.trustctime false
printf '{"name":"x"}\n' > package.json; touch -t 202601010000.00 package.json
git add -A; git commit -qm base; touch -t 202601010000.00 "$(git rev-parse --git-path index)"
bash "$G" snapshot >/dev/null
printf '{"name":"y"}\n' > package.json; touch -t 202601010000.00 package.json; gcheck
check "T18.l 같은 초·같은 크기의 수정도 본다" '[ "$GRC" = 1 ] && printf "%s" "$GOUT" | grep -q "의존성·빌드 설정"'

# T19 quick-fix handoff — FID 를 커밋 없이 닫는다 · 봉인된 FID 도 닫되 영수증을 치운다(20261222 — 커밋 훅이 거부한 회차)
QF="$PLUGIN/scripts/quick-fix.sh"
mkrepo r19; git checkout -qb work; Q=20261206-test-fix-x; mkdir -p ".specops/$Q"
check "T19.a handoff → 종결 기록" 'bash "$QF" handoff "$Q" "범위 초과" 2>&1 | grep -q "^QUICK-FIX: HANDOFF" && grep -q "quick-fix 이관" .specops/session-progress.md'
mkdir -p ".specops/$Q/receipts"; printf '{}\n' > ".specops/$Q/receipts/T1.json"
check "T19.b ★ 봉인된 FID 도 handoff 로 닫힌다 · 영수증은 치워 그 위에 커밋이 못 탄다" 'bash "$QF" handoff "$Q" "커밋 훅 거부" 2>&1 | grep -q "^QUICK-FIX: HANDOFF" && [ ! -e ".specops/$Q/receipts/T1.json" ] && [ -f ".specops/$Q/receipts/T1.handoff.json" ]'
Q2=20261206-test-fix-y; mkdir -p ".specops/$Q2"; printf 'module.exports = 1;\n' > calc.js; git add calc.js
check "T19.c precheck — 범위 안이면 리뷰 전이라도 0" 'bash "$QF" precheck "$Q2" 2>&1 | grep -q "^QUICK-FIX: IN-SCOPE"'
printf 'const t = check_jwt(token);\nmodule.exports = t;\n' > auth.js; git add auth.js
check "T19.d precheck — 고위험 신호면 3 (리뷰하지 않는다)" '( bash "$QF" precheck "$Q2" >/dev/null 2>&1; [ $? = 3 ] )'
check "T19.e 문서 — precheck 를 리뷰 전에" 'grep -q "quick-fix.sh precheck" "$PLUGIN/commands/test.md" && grep -q "quick-fix.sh precheck" "$PLUGIN/commands/quick-fix.md"'

# T13 명령 문서 — quick-fix·유지보수 경로
check "T13.d test.md 다음 경로 표" '( for k in "TEST-FIX-NEXT" "quick-fix 로 고치기" "유지보수로 넘기기" "quick-fix.sh handoff" "--fix-reset" "--fix-close" "쪼개서 여러 번 커밋하지 않는다" "한 회차 안의 재시도 상한"; do grep -qF -- "$k" "$C" || exit 1; done )'
check "T13.e quick-fix.md 에 /test 예외" 'grep -q "TEST-FIX-NEXT: quick-fix" "$PLUGIN/commands/quick-fix.md"'
echo "---"; echo "test-test-run: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
