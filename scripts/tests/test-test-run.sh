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

# T13 명령 문서 — 슬래시 전용 · 실행기 호출 · "고쳐줘" 에서 /quick-fix 를 추론하지 않는다
C="$PLUGIN/commands/test.md"
check "T13.a commands/test.md" 'grep -q "^disable-model-invocation: true" "$C" && grep -q "scripts/test-run.sh" "$C" && grep -q "커밋 게이트 증거가 아니다" "$C"'
check "T13.b quick-fix 추론 금지" 'grep -q "슬래시 전용이라 \"고쳐줘\" 에서 고르지 않는다" "$C" && ! grep -q "quick-fix.md\` 를 Read" "$C"'
check "T13.c CI 변수 강제 없음" '! grep -qE "^[^#]*export CI=" "$TR"'

# T16 기록 파일은 문서로 분류된다 — 비문서 지문(커밋 게이트 신선도)·quick-fix 상한에 들어가지 않는다
check "T16 test-runs 는 문서" '( . "$PLUGIN/scripts/_internal/file-class.sh"; fc::is_doc .specops/test-runs/.gitignore && fc::is_doc .specops/F/test-runs/x.md && fc::is_doc .specops/test-runs/20261206T000000Z-1/cmd-0.log )'

echo "---"; echo "test-test-run: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
