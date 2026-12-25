#!/usr/bin/env bash
# test-plan-predispatch.sh — plan-reviewer 사전검사 회귀
#   FID 20260809-predispatch-fail-check
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PLUGIN=$(cd "$(dirname "$0")/../.." && pwd)
CHK="$PLUGIN/scripts/_internal/check-plan-predispatch.sh"
FX="$PLUGIN/scripts/tests/fixtures/predispatch"
PASS=0; FAIL=0
ok()   { echo "PASS $1"; PASS=$((PASS+1)); }
nope() { echo "FAIL $1 — $2"; FAIL=$((FAIL+1)); }
finish() { echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ] || exit 1; exit 0; }

# P0 가드 — 픽스처가 git 에 추적(또는 stage)되는가.
#   untracked 는 ls-files 에 안 잡힌다 — 생성 후 git add 하지 않으면 아래가 전부 공허해진다.
_t=$(cd "$PLUGIN" && git ls-files scripts/tests/fixtures/predispatch/ | wc -l | tr -d ' ')
[ "$_t" -ge 9 ] && ok "P0 픽스처 git 추적 ${_t}건" \
  || { nope "P0" "픽스처 미추적(${_t}건) — 다른 clone 에서 공허 통과"; finish; }

_run() { bash "$CHK" --plan "$FX/$1" 2>&1; }

# P1 — dangling-lock 양성 (AC-1)
#   ★ 토큰 자체를 어서션에 쓰지 않는다 — 그러면 **이 테스트 파일**이 그 토큰을 담게 되고,
#     검사기의 repo 탐색이 그것을 매치해 dangling 이 영원히 통과한다(구현 중 실증).
#     rc + 규칙명만 본다. 어느 토큰인지는 P2·P3 음성 대조가 보장한다.
o=$(_run 01-dangling-lock.md); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'dangling-lock' \
  && ok "P1 dangling-lock 검출 (AC-1)" || nope "P1" "rc=$rc out=[$o]"

# P2 — 그 plan 이 만드는 문자열은 통과 (AC-2 음성)
o=$(_run 02-lock-in-impl.md); rc=$?
#   ★ OK 를 명시 확인한다 — rc=0 만 보면 픽스처 경로 오타·소실 시 `PREDISPATCH: SKIP`(rc=0)
#     을 PASS 로 읽어 공허 통과한다(Phase C 프로브 I-3 실증).
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P2 구현부에 있는 신규 문자열 미보고 (AC-2)" || nope "P2" "rc=$rc out=[$o]"

# P3 — 정규식 메타문자 건너뛰기 (AC-3 음성)
o=$(_run 03-regex-meta.md); rc=$?
#   ★ OK 를 명시 확인한다 — rc=0 만 보면 픽스처 경로 오타·소실 시 `PREDISPATCH: SKIP`(rc=0)
#     을 PASS 로 읽어 공허 통과한다(Phase C 프로브 I-3 실증).
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P3 메타문자 인용 판정 제외 (AC-3)" || nope "P3" "rc=$rc out=[$o]"

# P4 — propagation 스키마 위반 검출 (AC-4 양성)
o=$(_run 04-prop-bad.md); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'propagation-schema' \
  && ok "P4 propagation 스키마 위반 검출 (AC-4)" || nope "P4" "rc=$rc out=[$o]"

# P5 — 정상 레코드 미보고 (AC-4 음성)
o=$(_run 05-prop-good.md); rc=$?
#   ★ OK 를 명시 확인한다 — rc=0 만 보면 픽스처 경로 오타·소실 시 `PREDISPATCH: SKIP`(rc=0)
#     을 PASS 로 읽어 공허 통과한다(Phase C 프로브 I-3 실증).
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P5 정상 propagation 레코드 미보고 (AC-4)" || nope "P5" "rc=$rc out=[$o]"

# P6 — red-evidence 양성 (AC-5)
o=$(_run 06-red-missing.md); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'red-evidence' \
  && ok "P6 RED 미실측 검출 (AC-5)" || nope "P6" "rc=$rc out=[$o]"

# P7 — 명시 유보는 통과 (AC-5 음성). 정직한 유보를 막으면 안 된다.
o=$(_run 07-red-deferred.md); rc=$?
#   ★ OK 를 명시 확인한다 — rc=0 만 보면 픽스처 경로 오타·소실 시 `PREDISPATCH: SKIP`(rc=0)
#     을 PASS 로 읽어 공허 통과한다(Phase C 프로브 I-3 실증).
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P7 명시 유보 통과 (AC-5)" || nope "P7" "rc=$rc out=[$o]"

# P8 — plan.md 부재는 SKIP + rc=0 (AC-6). §lite·trivial 은 plan 이 없다 — chain 차단 금지.
o=$(bash "$CHK" --plan "$FX/does-not-exist.md" 2>&1); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: SKIP' \
  && ok "P8 plan 부재 SKIP rc=0 (AC-6)" || nope "P8" "rc=$rc out=[$o]"

# P9 — read-only (AC-6): 실행 전후 워킹트리 델타 0
if command -v md5 >/dev/null 2>&1; then _H=md5; else _H=md5sum; fi
_b=$(cd "$PLUGIN" && git status --porcelain | sort | $_H)
for f in "$FX"/*.md; do bash "$CHK" --plan "$f" >/dev/null 2>&1; done
_a=$(cd "$PLUGIN" && git status --porcelain | sort | $_H)
[ "$_b" = "$_a" ] && ok "P9 read-only (AC-6)" || nope "P9" "파일 변경 발생"

# P10 — 실 코퍼스 회귀: 기존 plan.md 전체에서 **오탐 0** (NFR-3 핵심)
#   ★ 오탐 억제의 본체다. 합성 픽스처는 작성자가 상상한 입력만 담는다.
#   0건이면 graceful skip — .specops/* 는 gitignore 라 clone 에 따라 없을 수 있다.
_fp=0; _scan=0; _bad=""
for p in "$PLUGIN"/.specops/*/plan.md; do
  [ -f "$p" ] || continue
  _scan=$((_scan+1))
  _o=$(bash "$CHK" --plan "$p" 2>&1) && continue
  # 완료된 FID(evidence.md 있음)의 dangling-lock 은 시점 어긋남이다 — plan 이 "고칠 낡은 값"으로 인용한
  #   문자열을 그 FID 가 실제로 지웠으므로 지금 repo 와 대조하면 반드시 없다(실측 20261109: 20261105-demo-stage
  #   의 'commands=28'). 다른 판정 종류는 plan 텍스트만 보므로 완료 FID 에서도 그대로 센다.
  if [ -f "$(dirname "$p")/evidence.md" ] && ! printf '%s\n' "$_o" | grep -E '^ *\[' | grep -qv '\[dangling-lock\]'; then continue; fi
  _fp=$((_fp+1)); _bad="$_bad $(basename "$(dirname "$p")")"
done
if [ "$_scan" -eq 0 ]; then ok "P10 실 코퍼스 스캔 SKIP (plan.md 0건)"
elif [ "$_fp" -eq 0 ]; then ok "P10 실 코퍼스 오탐 0 (스캔 ${_scan}건)"
else nope "P10" "실 코퍼스 오탐 ${_fp}/${_scan}건 —$_bad"; fi

# P11 — 배선 (AC-7)
grep -q 'check-plan-predispatch.sh' "$PLUGIN/skills/planning-ko/procedure.md" \
  && ok "P11 planning-ko 배선 (AC-7)" || nope "P11" "planning-ko 에 호출 부재"

# P12 — 리뷰어 입력 계약 (AC-7)
grep -q 'NEEDS_CONTEXT' "$PLUGIN/skills/implementing-ko/procedure.md" \
  && grep -q '받는 컨텍스트' "$PLUGIN/skills/implementing-ko/procedure.md" \
  && ok "P12 리뷰어 입력 계약 명시 (AC-7)" || nope "P12" "입력 계약 문구 부재"

# P13 — 생성과 어서션이 **같은 줄**이어도 오탐하지 않는다 (Phase C I-1)
#   줄을 통째로 지우는 필터는 구현 증거까지 지워 dangling 오탐을 낸다.
o=$(_run 08-oneline-create-assert.md); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P13 한 줄 생성+어서션 오탐 없음 (NFR-3)" || nope "P13" "rc=$rc out=[$o]"

# P14 — "Step 25" 는 Step 2 가 아니다 (Phase C I-2, 숫자 경계)
o=$(_run 09-step2x-boundary.md); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P14 Step 2X 접두 오매치 없음 (NFR-3)" || nope "P14" "rc=$rc out=[$o]"

# P15·P16 — repo 실재 판정은 **이 저장소의 파일만** 본다 (20261022-predispatch-nested-repo)
#   작업 폴더 안에 다른 git 저장소(링크 worktree·복사본)가 있으면 grep -r 이 그 안의 같은 문자열을
#   "repo 에 있음" 으로 읽어 dangling 을 놓쳤다(실측: 메인 폴더 안의 worktree 가 픽스처를 담아 P1 FAIL).
#   격리 저장소에 검사기 사본을 두고 확인한다 — 검사기는 자기 위치에서 repo 루트를 정한다.
_tmp=$(mktemp -d)
mkdir -p "$_tmp/r/scripts/_internal" "$_tmp/r/nested" "$_tmp/r/notes"
cp "$CHK" "$_tmp/r/scripts/_internal/"
printf '%s\n' "- [ ] **Step 1: RED** — \`grep -q 'QQZ-NESTED-ONLY-TOKEN' out.txt\`" > "$_tmp/plan.md"
( cd "$_tmp/r" && git init -q && git -c user.email=t@t -c user.name=t add -A && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm base )
( cd "$_tmp/r/nested" && git init -q && echo 'QQZ-NESTED-ONLY-TOKEN' > f.txt )   # 중첩 저장소 안에만 있다
o=$(bash "$_tmp/r/scripts/_internal/check-plan-predispatch.sh" --plan "$_tmp/plan.md" 2>&1); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'dangling-lock' \
  && ok "P15 중첩 git 저장소 안의 문자열은 repo 실재로 치지 않는다" || nope "P15" "rc=$rc out=[$o]"
echo 'QQZ-NESTED-ONLY-TOKEN' > "$_tmp/r/notes/untracked.txt"          # 이 저장소의 미추적 파일 — 실재로 친다(종전 동작 유지)
o=$(bash "$_tmp/r/scripts/_internal/check-plan-predispatch.sh" --plan "$_tmp/plan.md" 2>&1); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P16 이 저장소의 미추적 파일에 있으면 실재로 친다" || nope "P16" "rc=$rc out=[$o]"
rm -rf "$_tmp"

# P17 — 플러그인 폴더가 **바깥 저장소의 gitignore 된 하위 폴더**여도 실재 문자열을 찾는다
#   (홈 폴더 dotfiles 저장소에 `*` 무시 패턴 + 그 아래 설치본). git grep 은 무시된 파일을 건너뛰므로
#   최상위가 아니면 종전 grep -r 로 본다 — 아니면 실재 문자열을 dangling 으로 오보고한다(Phase C 프로브).
_tmp=$(mktemp -d)
mkdir -p "$_tmp/home/plug/scripts/_internal" "$_tmp/home/plug/notes"
cp "$CHK" "$_tmp/home/plug/scripts/_internal/"
printf '%s\n' "- [ ] **Step 1: RED** — \`grep -q 'QQZ-IGNORED-PLUG-TOKEN' out.txt\`" > "$_tmp/plan.md"
( cd "$_tmp/home" && git init -q && printf '*\n' > .gitignore )
echo 'QQZ-IGNORED-PLUG-TOKEN' > "$_tmp/home/plug/notes/t.txt"
o=$(bash "$_tmp/home/plug/scripts/_internal/check-plan-predispatch.sh" --plan "$_tmp/plan.md" 2>&1); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P17 바깥 저장소가 무시하는 하위 폴더여도 실재 문자열을 찾는다" || nope "P17" "rc=$rc out=[$o]"
rm -rf "$_tmp"

# P18~P23 — 규칙 4 missing-symbol: 저장소에도 plan 에도 없는 함수 호출 (20261222)
#   2회차 재리뷰를 부른 Critical 의 절반이 이 클래스였다(하류 실측 — `<모듈>.<없는 함수>(`).
#   저장소 = plan 이 든 프로젝트다(플러그인 폴더가 아니다) — 프로젝트 픽스처를 따로 만든다.
_tmp=$(mktemp -d); _pj="$_tmp/proj"; _pl="$_pj/.specops/F/plan.md"
mkdir -p "$_pj/engine" "$_pj/web" "$_pj/.specops/F"
printf 'def default_slot(now):\n    return now\n' > "$_pj/engine/runner.py"
printf 'export const client = {}\n' > "$_pj/web/client.ts"
( cd "$_pj" && git init -q && printf '.specops/\n' > .gitignore && git add -A )
_plan() { printf '%s\n' '## 3. 구현' '' '```python' "$@" '```' > "$_pl"; }
_chk() { ( cd "$_pj" && bash "$CHK" --plan "$_pl" 2>&1 ); }
_plan 'slot = runner.kst_minute(now)'
o=$(_chk); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'missing-symbol.*runner\.kst_minute(' \
  && ok "P18 저장소에도 plan 에도 없는 함수 호출을 잡는다" || nope "P18" "rc=$rc out=[$o]"
_plan 'slot = runner.default_slot(now)'
o=$(_chk); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P19 저장소에 있는 함수는 통과" || nope "P19" "rc=$rc out=[$o]"
_plan 'def kst_minute(now):' '    return now' '' 'slot = runner.kst_minute(now)'
o=$(_chk); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P20 plan 이 정의하는 함수는 통과" || nope "P20" "rc=$rc out=[$o]"
_plan 'const n = client.getQueryCache()' 'x = requests.fetch_all(url)'
o=$(_chk); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P21 Python 모듈이 아닌 이름(다른 언어 파일·외부 라이브러리)은 판정하지 않는다" || nope "P21" "rc=$rc out=[$o]"
printf '%s\n' '만들 파일: `engine/provided_doc.py`' '' '```python' 'rows = provided_doc.match_api(ledger)' '```' > "$_pl"
o=$(_chk); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$o" | grep -q 'missing-symbol.*provided_doc\.match_api(' \
  && ok "P22 plan 이 새로 만드는 모듈의 정의 없는 함수도 잡는다" || nope "P22" "rc=$rc out=[$o]"
printf '%s\n' '산문의 runner.kst_minute(now) 는 코드블록이 아니다' > "$_pl"
o=$(_chk); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o" | grep -q 'PREDISPATCH: OK' \
  && ok "P23 코드블록 밖의 글은 보지 않는다" || nope "P23" "rc=$rc out=[$o]"
rm -rf "$_tmp"

finish
