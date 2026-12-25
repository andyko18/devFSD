#!/usr/bin/env bash
# worktree skill 2종 — v5.1.0 (PRI-974) 규약 구조 검증
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "$0")/../.." && pwd)
WT="$PLUGIN/skills/using-git-worktrees-ko/SKILL.md"
FIN="$PLUGIN/skills/finishing-a-development-branch-ko/SKILL.md"

# T1.a 중첩 감지 — git-dir vs git-common-dir 비교 + 재사용 안내 + submodule 가드 (AC-1)
if grep -q -- '--git-common-dir' "$WT" && grep -q '현 worktree 재사용' "$WT" \
   && grep -qi 'submodule' "$WT"; then
  PASS=$((PASS+1)); echo "PASS T1.a 중첩 감지"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.a"
fi

# 섹션 추출 헬퍼 — awk range(/^## X/,/^## /)는 시작 줄이 종료 패턴에 즉시 매치되는 버그 → flag 방식
section() { awk -v h="$1" '$0 ~ "^## " h {f=1; print; next} /^## /{f=0} f' "$2"; }

# T1.b 동의 게이트 모드 4분기 표 (AC-2) — 섹션 범위 내 4모드 전부
sec=$(section '생성 동의 게이트' "$WT")
if printf '%s' "$sec" | grep -q '단일' && printf '%s' "$sec" | grep -q '§auto' \
   && printf '%s' "$sec" | grep -q '§batch' && printf '%s' "$sec" | grep -q '병렬 wave' \
   && printf '%s' "$sec" | grep -q '가정 다이제스트'; then
  PASS=$((PASS+1)); echo "PASS T1.b 동의 4분기"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.b"
fi

# T1.c provenance 규약 (AC-3)
if grep -q '플러그인 생성분' "$WT" && grep -q '불가침' "$WT"; then
  PASS=$((PASS+1)); echo "PASS T1.c provenance 규약"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.c"
fi

# T1.d n 응답 fallback — 순차 전환 (AC-7)
if section '생성 동의 게이트' "$WT" | grep -q 'SEQUENTIAL'; then
  PASS=$((PASS+1)); echo "PASS T1.d n→순차 fallback"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.d"
fi

# T1.e 빠른 참조·적색 플래그 갱신 (AC-8)
if section '적색 플래그' "$WT" | grep -q '동의 없이' \
   && section '적색 플래그' "$WT" | grep -q '중첩'; then
  PASS=$((PASS+1)); echo "PASS T1.e 적색 플래그 갱신"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.e"
fi

# T1.f 생성 셸 조각 결함 3종 (20261213) — zsh path 변수 · 고른 디렉터리만 ignore 확인 · poetry 감지
_t1f=""
grep -qE '^[[:space:]]*path=' "$WT" && _t1f="$_t1f path=변수"
grep -qF 'git check-ignore -q "$LOCATION"' "$WT" || _t1f="$_t1f 고른디렉터리확인없음"
grep -qE 'check-ignore -q \.worktrees.*\|\|' "$WT" && _t1f="$_t1f ||묶음"
grep -qE '^if \[ -f pyproject\.toml \]; then poetry install' "$WT" && _t1f="$_t1f poetry무조건"
grep -qF 'poetry.lock' "$WT" || _t1f="$_t1f poetry감지없음"
if [ -z "$_t1f" ]; then
  PASS=$((PASS+1)); echo "PASS T1.f 생성 셸 조각 결함 3종 없음"
else
  FAIL=$((FAIL+1)); echo "FAIL T1.f ($_t1f)"
fi

# ── T2 finishing (AC-4·5) + 교차 (AC-R-2·3) ──

# T2.f 정리 — ignore 된 파일이 있으면 지우지 않고 묻는다 · 무응답은 보관 (20261213)
_t2f=$(section 'Worktree 정리' "$FIN" 2>/dev/null)
[ -n "$_t2f" ] || _t2f=$(awk '/^### Step 3: Worktree 정리/{f=1} /^### Step 4/{f=0} f' "$FIN")
if printf '%s' "$_t2f" | grep -qF 'status --short --ignored' \
   && printf '%s' "$_t2f" | grep -q 'continue' \
   && printf '%s' "$_t2f" | grep -q '답이 없으면 남긴다' \
   && ! printf '%s' "$_t2f" | grep -q 'worktree remove --force'; then
  PASS=$((PASS+1)); echo "PASS T2.f 정리 — ignore 파일 확인·무응답 보관"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.f"
fi

# T2.a provenance 정리 검사 (AC-4) — 기존 .worktrees/ 필터와 통합 (이중 루프 금지)
if grep -q 'provenance' "$FIN" && grep -q '사용자 소유' "$FIN"; then
  PASS=$((PASS+1)); echo "PASS T2.a provenance 정리"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.a"
fi

# T2.b detached HEAD 분기 (AC-5)
if grep -q 'symbolic-ref' "$FIN" && grep -qE '(detached|분리)' "$FIN" \
   && awk '/symbolic-ref/,0' "$FIN" | grep -q '폐기'; then
  PASS=$((PASS+1)); echo "PASS T2.b detached 분기"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.b"
fi

# T2.c 교차: implementing-ko 의 worktree 경로 규약 정합 (AC-R-2)
if grep -q '\.worktrees/<FID>-<task-id>' "$PLUGIN/skills/implementing-ko/procedure.md" \
   && grep -q '\.worktrees/' "$WT"; then
  PASS=$((PASS+1)); echo "PASS T2.c implementing 경로 정합"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.c"
fi

# T2.d 교차: e2e S7 기존 검증 키워드 무손상 (AC-R-3)
E2E="$PLUGIN/skills/e2e-test-ko/SKILL.md"
if grep -q 'V17' "$E2E" && grep -q 'branch -d' "$E2E" && grep -q 'worktree' "$E2E" \
   && grep -q 'git checkout "\$BASE_BR"' "$FIN"; then
  PASS=$((PASS+1)); echo "PASS T2.d e2e S7 비충돌"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.d"
fi

# T2.e finishing 이 기본 브랜치를 main 으로 가정하지 않는다 (20261115 — 하류 기본 브랜치가 develop 이면 checkout·pull·판정이 빗나갔다)
#   이름은 base-branch.sh 의 specops_default_branch 가 정하고, $BASE_BR 을 쓰는 코드블록마다 쓰기 전에 같은 줄로 구한다(블록마다 셸이 새로 뜬다).
#   판정기에는 기본 브랜치를 넘기고, 원격이 없으면 pull 을 건너뛴다.
_t2e_bad=$(awk '
  /^```bash/ { on=1; def=0; blk++; next }
  /^```/     { on=0; next }
  on && /BASE_BR=\$\(\. "\$\{CLAUDE_PLUGIN_ROOT\}"\/scripts\/_internal\/base-branch\.sh && specops_default_branch\)/ { def=1; next }
  on && /\$BASE_BR|"\$BASE_BR"/ && !def { print "블록" blk ":" NR }
  on && /checkout main|pull origin main|origin\/main\.\./ { print "하드코딩:" NR }
' "$FIN")
if [ -z "$_t2e_bad" ] \
   && grep -qF 'check-branch-deletable.sh "$FEAT_BRANCH" "$BASE_BR"' "$FIN" \
   && grep -qF 'git remote get-url origin' "$FIN"; then
  PASS=$((PASS+1)); echo "PASS T2.e finishing — 블록마다 정의 뒤 \$BASE_BR 사용 · main 하드코딩 없음 · 판정기에 기본 브랜치 · 원격 없으면 pull 건너뜀"
else
  FAIL=$((FAIL+1)); echo "FAIL T2.e ($_t2e_bad)"
fi

# T3 문서의 코드블록을 뽑아 실제로 돌린다 (20261224) — 다른 작업의 worktree 를 남기고, .gitignore 를 건드리지 않는다
_block() { awk -v s="$2" '/^```bash/ { on = 1; b = ""; next } /^```/ { if (on && index(b, s)) { printf "%s", b; exit } on = 0; next } on { b = b $0 "\n" }' "$1"; }
_ck() { if [ "$2" = 1 ]; then PASS=$((PASS+1)); echo "PASS $1"; else FAIL=$((FAIL+1)); echo "FAIL $1 — $3"; fi; }
_wd=$(mktemp -d); _r="$_wd/내 저장소"; mkdir -p "$_r"
( cd "$_r" && git init -q -b main && git config user.email t@e.com && git config user.name t && git commit -q --allow-empty -m i && printf 'node_modules\n' > .gitignore && git add .gitignore && git commit -qm g ) >/dev/null 2>&1
_block "$WT" 'info/exclude' > "$_wd/ex.sh"
_o=$(cd "$_r" && LOCATION=.worktrees bash "$_wd/ex.sh" 2>&1); _ig=0; git -C "$_r" check-ignore -q .worktrees && _ig=1
[ -s "$_wd/ex.sh" ] && [ "$_ig" = 1 ] && [ -z "$_o" ] && [ -z "$(git -C "$_r" status --short)" ] && [ "$(git -C "$_r" rev-list --count HEAD)" = 2 ] && _v=1 || _v=0
_ck "T3.a ignore 추가 — .gitignore·커밋 없이 적용" "$_v" "$_o"
_f=20261224-memo
( cd "$_r" && git switch -qc "feat/$_f" && for w in "$_f-T1 t1" "$_f-2 t2" "$_f-search other1" "20261224-memo2-T1 other2" "20261001-old other3"; do git worktree add -q ".worktrees/${w% *}" -b "${w#* }"; done
  git worktree add -q "$_wd/mine" -b mine; git worktree add -q ".worktrees/$_f" -b sub ) >/dev/null 2>&1
_block "$FIN" 'git worktree remove' > "$_wd/rm.sh"
_o=$(cd "$_r" && bash "$_wd/rm.sh" 2>&1); _l=$(cd "$_r/.worktrees" && printf '%s ' *)
[ "$_l" = "20261001-old 20261224-memo-search 20261224-memo2-T1 " ] && [ -d "$_wd/mine" ] && [ "$(printf '%s\n' "$_o" | grep -c '다른 작업의 worktree')" = 3 ] && _v=1 || _v=0
_ck "T3.b 정리 — 이번 작업의 것만 지우고 나머지는 알린다" "$_v" "남은 것=$_l / $_o"
( cd "$_r" && git switch -q --detach ) >/dev/null 2>&1; _o=$(cd "$_r" && bash "$_wd/rm.sh" 2>&1)
[ "$(cd "$_r/.worktrees" && printf '%s ' *)" = "$_l" ] && _v=1 || _v=0
_ck "T3.c 브랜치를 모르면 아무것도 지우지 않는다" "$_v" "$_o"
rm -rf "$_wd"

echo "--- SUMMARY ---"
echo "PASS=$PASS FAIL=$FAIL"
exit $FAIL
