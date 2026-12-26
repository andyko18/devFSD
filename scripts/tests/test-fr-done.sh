#!/usr/bin/env bash
# fr-done.sh — 끝난 FR 의 기록·판정과 /start-all 대상 제외 (20261226)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
unset SPECOPS_ROOT
FD="$PLUGIN/scripts/_internal/fr-done.sh"
CLS="$PLUGIN/scripts/_internal/check-fr-table.sh"
INIT="$PLUGIN/scripts/_internal/init-batch-queue.sh"
APPEND="$PLUGIN/scripts/session-progress-append.sh"
STAGE="$PLUGIN/scripts/_internal/progress-stage.sh"
BSTATE="$PLUGIN/scripts/batch-state.sh"
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT

_cell() { FR_SET_REQ=.specops/memory/requirements.md bash "$PLUGIN/scripts/_internal/fr-set-fid.sh" --rows | awk -F'\037' -v id="$1" '$1 == id { print $3 }'; }
_has() { printf '%s' "$1" | grep -qF -- "$2"; }

# 픽스처 — M1: FR-5(끝남) FR-6(검증 막힘) / M2: FR-7 FR-8 FR-9
_fx() {
  mkdir -p "$ROOT/$1/.specops/memory"; cd "$ROOT/$1" || exit 1
  cat > .specops/memory/requirements.md <<'EOF'
| ID | 요구사항 | 마일스톤 | 우선순위 | 관련 spec |
|---|---|---|---|---|
| FR-5 | 로그인 화면 | M1 | must | 20261201-login |
| FR-6 | 출근 기록 | M1 | must | 20261202-checkin |
| FR-7 | 월 집계 | M2 | must | (TBD) |
| FR-8 | 휴가 신청 — 승인 단계는 착수 때 정한다 | M2 | must | (TBD) |
| FR-9 | 알림 발송 | M2 | must | (TBD) |
EOF
  cat > .specops/session-progress.md <<'EOF'
# 진행 기록

## 20261202-checkin · 출근 기록

- 2026-12-02 11:00 /verify BLOCK (AC-2)
- 2026-12-02 10:00 /verify PASS (AC 3/3)

## 20261201-login · 로그인

- 2026-12-01 10:00 /verify PASS (AC 3/3)
- 2026-12-01 09:00 /verify BLOCK (AC-1)
EOF
  mkdir -p .specops/20261201-login .specops/20261202-checkin
  echo '# s' > .specops/20261201-login/spec.md; echo '# s' > .specops/20261202-checkin/spec.md
}

# L — 판정
_fx l
out=$(bash "$FD" list)
[ "$out" = "FR-5|20261201-login" ] && ok "L1 마지막 검증이 PASS 인 FR 만 끝난 것이다(뒤에 BLOCK 이 온 FR-6 은 아니다)" || nope "L1" "$out"
sed -i.bak 's/| 20261201-login |/| 20261201-login · 20261202-checkin |/' .specops/memory/requirements.md
[ -z "$(bash "$FD" list)" ] && ok "L2 칸의 FID 중 하나라도 안 끝났으면 끝난 것이 아니다" || nope "L2" "$(bash "$FD" list)"
sed -i.bak 's/| 20261201-login · 20261202-checkin |/| 20261201-login (일부) |/' .specops/memory/requirements.md
[ -z "$(bash "$FD" list)" ] && ok "L3 '일부' 라고 적힌 칸은 끝난 것이 아니다" || nope "L3"
sed -i.bak 's/| 20261201-login (일부) |/| 20250101-archived |/' .specops/memory/requirements.md
[ "$(bash "$FD" list)" = "FR-5|20250101-archived" ] && ok "L4 기록도 spec 도 없는 FID(정리된 옛 작업)는 끝난 것으로 본다" || nope "L4"
mkdir -p .specops/20250101-archived; echo '# s' > .specops/20250101-archived/spec.md
[ -z "$(bash "$FD" list)" ] && ok "L5 spec 은 있는데 검증 기록이 없으면 끝난 것이 아니다" || nope "L5"
sed -i.bak 's/| 20250101-archived |/| 20261201-login (보류) |/' .specops/memory/requirements.md
[ -z "$(bash "$FD" list)" ] && ok "L6 '보류' 라고 적힌 칸도 끝난 것이 아니다" || nope "L6" "$(bash "$FD" list)"
sed -i.bak 's/| 20261201-login (보류) |/| 20261130-old |/' .specops/memory/requirements.md
mkdir -p .specops/20261130-old; echo '# s' > .specops/20261130-old/spec.md
printf '\n## 20261130-old · 옛 작업\n\n- 2026-11-30 10:00 /lifecycle DONE (PR #1)\n' >> .specops/session-progress.md
[ "$(bash "$FD" list)" = "FR-5|20261130-old" ] && ok "L7 검증 기록이 없어도 /lifecycle DONE 이면 끝난 것이다" || nope "L7" "$(bash "$FD" list)"

# R — 검증 통과를 기록하면 표에 적힌다
_fx r
mkdir -p .specops/20261203-monthly
printf '# s\n**§FR**: FR-7, FR-8(일부)\n' > .specops/20261203-monthly/spec.md
bash "$APPEND" 20261203-monthly /verify BLOCK "AC-1" >/dev/null
[ "$(_cell FR-7)" = "(TBD)" ] && ok "R1 검증이 막히면 적지 않는다" || nope "R1" "$(_cell FR-7)"
out=$(bash "$APPEND" 20261203-monthly /verify PASS "evidence.md, AC 2/2")
[ "$(_cell FR-7)" = "20261203-monthly" ] && _has "$out" "FR-DONE: FR-7" && ok "R2 검증 통과 → 완성한 FR 에 FID 가 적힌다" || nope "R2" "$(_cell FR-7) / $out"
[ "$(_cell FR-8)" = "(TBD)" ] && ok "R3 '(일부)' 로 적은 FR 은 적지 않는다" || nope "R3" "$(_cell FR-8)"
before=$(cat .specops/memory/requirements.md)
bash "$APPEND" 20261203-monthly /verify PASS "evidence.md, AC 2/2" >/dev/null
[ "$before" = "$(cat .specops/memory/requirements.md)" ] && ok "R4 다시 기록해도 표가 그대로다" || nope "R4"
mkdir -p .specops/20261204-nofr .specops/batch-20261204-0900
printf '# s\n**§FR**: 없음\n' > .specops/20261204-nofr/spec.md
printf '| FR-ID | FID | FR 설명(1줄) | Status |\n|---|---|---|---|\n| FR-9 | 20261205-notify | 알림 | PLAN_DONE |\n' > .specops/batch-20261204-0900/queue.md
out=$(bash "$APPEND" 20261204-nofr /verify PASS "x")
_has "$out" "FR-DONE" && nope "R5" "$out" || ok "R5 '없음' 이면 아무 말도 하지 않는다"
mkdir -p .specops/20261205-notify; echo '# s' > .specops/20261205-notify/spec.md
bash "$APPEND" 20261205-notify /verify PASS "x" >/dev/null
[ "$(_cell FR-9)" = "20261205-notify" ] && ok "R6 §FR 줄이 없어도 batch queue 의 FID 칸으로 찾는다" || nope "R6" "$(_cell FR-9)"
#   record 를 직접 불러도 같은 조건을 지킨다(부르는 쪽의 판단에 기대지 않는다)
_fx r2
printf '# s\n**§FR**: FR-7\n' > .specops/20261202-checkin/spec.md; bash "$FD" record 20261202-checkin >/dev/null
[ "$(_cell FR-7)" = "(TBD)" ] && ok "R7 ★ 마지막 검증이 막힌 FID 는 record 를 직접 불러도 적지 않는다" || nope "R7" "$(_cell FR-7)"
printf '# s\n**§FR**: FR-7\n' > .specops/20261201-login/spec.md; : > .specops/20261201-login/.fixture; bash "$FD" record 20261201-login >/dev/null
[ "$(_cell FR-7)" = "(TBD)" ] && ok "R8 자동 시험용 FID(.fixture)는 적지 않는다" || nope "R8" "$(_cell FR-7)"
rm .specops/20261201-login/.fixture; bash "$FD" record 20261201-login >/dev/null
[ "$(_cell FR-7)" = "20261201-login" ] && ok "R9 표시를 떼면 적는다(R8 이 다른 이유로 통과한 것이 아니다)" || nope "R9" "$(_cell FR-7)"

# Q — queue 초기화
_fx q
out=$(bash "$INIT" .specops/batch-a); q=.specops/batch-a/queue.md
grep -qE '^\| FR-5 \|.*이미 완료 — 20261201-login.*\| SKIP \|' "$q" && grep -qE '^\| FR-6 \|.*\| PENDING \|' "$q" \
  && ok "Q1 끝난 FR 은 SKIP, 남은 FR 은 PENDING" || nope "Q1" "$(cat "$q")"
_has "$out" "QUEUE-INIT: DONE — 이미 끝난 FR 1건 제외(FR-5)" && ok "Q2 뺀 FR 을 알린다" || nope "Q2" "$out"
bash "$BSTATE" .specops/batch-a 2>&1 | grep -E 'FR-5' | grep -qF 'SKIP' && ok "Q3 batch-state 가 끝난 FR 의 SKIP 을 받아들인다" || nope "Q3" "$(bash "$BSTATE" .specops/batch-a 2>&1)"
bash "$APPEND" 20261202-checkin /verify PASS "다시 통과" >/dev/null
out=$(bash "$INIT" .specops/batch-b); q=.specops/batch-b/queue.md
grep -qE '^\| FR-7 \|.*\| PENDING \|' "$q" && ! grep -qE '^\| FR-[56] \|.*PENDING' "$q" \
  && ok "Q4 M1 이 다 끝나면 기본 범위가 M2 로 넘어간다" || nope "Q4" "$(cat "$q")"
_has "$out" "QUEUE-INIT: DEFERRED" && _has "$out" "FR-8" && ok "Q5 미룬 결정이 남은 FR 을 알린다" || nope "Q5" "$out"
[ "$(bash "$FD" deferred "$q" | cut -d'|' -f1)" = "FR-8" ] && ok "Q6 deferred 는 미룬 결정이 있는 FR 만 낸다" || nope "Q6" "$(bash "$FD" deferred "$q")"
sed 's/| PENDING |/| SKIP |/' "$q" > "$q.skip"
[ -z "$(bash "$FD" deferred "$q.skip")" ] && ok "Q9 이번에 하지 않는 행의 미룬 결정은 묻지 않는다" || nope "Q9" "$(bash "$FD" deferred "$q.skip")"
out=$(bash "$INIT" --milestone M1 .specops/batch-c); rc=$?
[ "$rc" -ne 0 ] && _has "$out" "모두 끝났다" && [ ! -d .specops/batch-c ] && ok "Q7 끝난 마일스톤을 이름으로 부르면 끝났다고 말하고 멈춘다" || nope "Q7" "rc=$rc $out"
bash "$CLS" --classify | grep '^ELIGIBLE|FR-5|' >/dev/null && ok "Q8 옵션 없는 분류는 종전 그대로다(진행 중 batch 가 도중에 바뀌지 않는다)" || nope "Q8"

# N — 다음 안내
out=$(bash "$FD" next)
_has "$out" "/start-all --milestone M2" && _has "$out" "FR-7, FR-8, FR-9" && ok "N1 다음 마일스톤 명령과 남은 기능" || nope "N1" "$out"
sed -i.bak -E '/FR-(7|8) /s/\(TBD\)/20261201-login/' .specops/memory/requirements.md
_has "$(bash "$FD" next)" "남은 기능 1건(FR-9)" && ok "N3 하나 남았으면 끝났다고 하지 않는다" || nope "N3" "$(bash "$FD" next)"
sed -i.bak 's/(TBD)/20261201-login/' .specops/memory/requirements.md
_has "$(bash "$FD" next)" "모두 끝났다" && ok "N2 다 끝나면 끝났다고 말한다" || nope "N2" "$(bash "$FD" next)"

# C — 표에는 비었으나 끝난 것으로 보이는 FR
_fx c
cat >> .specops/session-progress.md <<'EOF'

## 20261206-agg · FR-7·9 집계와 알림

- 2026-12-06 10:00 /verify PASS (AC 3/3)

## 20261207-vac · FR-8 일부 구현

- 2026-12-07 10:00 /verify PASS (AC 3/3)
EOF
out=$(bash "$FD" candidates)
[ "$out" = "FR-7|20261206-agg
FR-9|20261206-agg" ] && ok "C1 제목에 적힌 끝난 FR 만 후보로 낸다('일부' 제외 · FR-7·9 표기 포함)" || nope "C1" "$out"
sed -i.bak 's/| 20261202-checkin |/| 20261201-login |/' .specops/memory/requirements.md
_has "$(bash "$FD" next)" "이 중 2건은 이미 끝난 것으로 보인다" && ok "C4 다음 안내가 기록 빠진 완료 기능을 남은 일로만 세지 않는다" || nope "C4" "$(bash "$FD" next)"
bash "$FD" adopt FR-7 >/dev/null
[ "$(_cell FR-7)" = "20261206-agg" ] && [ "$(_cell FR-9)" = "(TBD)" ] && ok "C2 고른 것만 적는다" || nope "C2"
bash "$FD" adopt FR-8 >/dev/null 2>&1
[ "$(_cell FR-8)" = "(TBD)" ] && ok "C3 후보가 아닌 것은 적지 않는다" || nope "C3" "$(_cell FR-8)"
_fx c2
sed -i.bak 's/| M2 | must | (TBD) |/| M2 | must | 외부 업체 담당 |/' .specops/memory/requirements.md
printf '\n## 20261206-agg · FR-7 집계\n\n- 2026-12-06 10:00 /verify PASS (AC 3/3)\n' >> .specops/session-progress.md
[ -z "$(bash "$FD" candidates)" ] && ok "C5 칸에 사용자가 적은 말이 있으면 후보로 내지 않는다" || nope "C5" "$(bash "$FD" candidates)"
_fx c3
mkdir -p .specops/batch-20261205-0900
printf '| FR-ID | FID | FR 설명(1줄) | Status |\n|---|---|---|---|\n| FR-9 | 20261201-login | 알림 | MERGED |\n| FR-8 | 20261202-checkin | 휴가 | MERGED |\n' > .specops/batch-20261205-0900/queue.md
[ "$(bash "$FD" candidates)" = "FR-9|20261201-login" ] && ok "C6 지난 batch 의 MERGED 행도 후보다(검증이 막힌 것은 빼고)" || nope "C6" "$(bash "$FD" candidates)"

# S — PR 에 함께 실리는가
_fx s
git init -q -b main . && git config user.email t@t.com && git config user.name T && git add -A -f . && git commit -qm init
bash "$FD" record 20261201-login >/dev/null   # 이미 적힌 것 — 변화 없음
bash "$STAGE" | grep -q 'requirements.md' && nope "S0" || ok "S0 표가 그대로면 싣지 않는다"
sed -i.bak 's/| M2 | must | (TBD) |/| M2 | must | 20261201-login |/' .specops/memory/requirements.md; rm -f .specops/memory/requirements.md.bak
bash "$STAGE" | grep -q 'memory/requirements.md' && ok "S1 FR 행이 바뀌었으면 STAGE 에 나온다" || nope "S1" "$(bash "$STAGE")"
echo '사용자가 쓰던 메모' >> .specops/memory/requirements.md
out=$(bash "$STAGE")
! printf '%s\n' "$out" | grep '^STAGE' | grep -q 'memory/requirements.md' && _has "$out" "NOTE:" && ok "S2 다른 글도 고치던 중이면 싣지 않고 그 사실을 알린다" || nope "S2" "$out"

# W — worktree: 추적되는 표는 작업 중인 폴더의 것을 고친다(메인을 더럽히지 않는다)
_fx w
git init -q -b main . && git config user.email t@t.com && git config user.name T
printf '.specops/2*/\n' > .gitignore; git add -A && git commit -qm init
git worktree add -q ../w-wt -b feat/20261208-wt
mkdir -p .specops/20261208-wt; printf '# s\n**§FR**: FR-7\n' > .specops/20261208-wt/spec.md   # 기록은 메인에만
main_req=$(cat .specops/memory/requirements.md)
cd ../w-wt || exit 1
bash "$APPEND" 20261208-wt /verify PASS "x" >/dev/null
[ "$(_cell FR-7)" = "20261208-wt" ] && bash "$STAGE" | grep '^STAGE' | grep -q 'memory/requirements.md' && ok "W1 작업 폴더의 표에 적히고 그 PR 에 실린다" || nope "W1" "$(_cell FR-7) / $(bash "$STAGE")"
[ "$main_req" = "$(cat ../w/.specops/memory/requirements.md)" ] && ok "W2 메인 폴더의 표는 그대로다" || nope "W2"

# B — 기본 경로: 표가 있으면 어느 FR 을 완성하는지 정하게 한다
BP="$PLUGIN/scripts/basic-path.sh"
_bfx() { mkdir -p "$ROOT/$1"; cd "$ROOT/$1" || exit 1; git init -q -b main . && git config user.email t@t.com && git config user.name T && git commit -q --allow-empty -m init; mkdir -p .specops/memory; }
_fr() { sed -n 's/^\*\*§FR\*\*: //p' ".specops/$1/spec.md"; }
_bfx b1
printf '| ID | 요구사항 | 마일스톤 | 우선순위 | 관련 spec |\n|---|---|---|---|---|\n| FR-5 | 월 집계 | M1 | must | (TBD) |\n' > .specops/memory/requirements.md
bash "$BP" start 20261209-agg "월 집계 화면 추가" >/dev/null 2>&1
_has "$(_fr 20261209-agg)" "{{" && ok "B1 요청에 번호가 없어도 '없음' 으로 정해 두지 않는다" || nope "B1" "$(_fr 20261209-agg)"
sed -i.bak -E '/§FR/!s/\{\{[^}]*\}\}/채움/g' .specops/20261209-agg/spec.md
out=$(bash "$BP" approve 20261209-agg 2>&1); rc=$?
[ "$rc" -ne 0 ] && _has "$out" "자리표시" && ok "B2 정하지 않으면 승인이 거부한다" || nope "B2" "rc=$rc $out"
bash "$BP" start 20261209-ref "FR-5 처럼 목록 화면 추가" >/dev/null 2>&1
_has "$(_fr 20261209-ref)" "{{" && _has "$(_fr 20261209-ref)" "FR-5" && ok "B3 요청에 나온 번호는 참고로만 보인다" || nope "B3" "$(_fr 20261209-ref)"
bash "$BP" start 20261209-fix "FR-5 정렬 순서 고치기" maintain >/dev/null 2>&1
[ "$(_fr 20261209-fix)" = "없음" ] && ok "B4 유지보수는 '없음' 이다" || nope "B4" "$(_fr 20261209-fix)"
_bfx b2
bash "$BP" start 20261209-notable "월 집계 화면 추가" >/dev/null 2>&1
[ "$(_fr 20261209-notable)" = "없음" ] && ok "B5 요구사항 표가 없으면 '없음' 이다" || nope "B5" "$(_fr 20261209-notable)"

cd "$PLUGIN" || exit 1
finish
