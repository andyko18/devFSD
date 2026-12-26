#!/usr/bin/env bash
# batch-close.sh — 일괄을 닫을 때 기능별 끝맺음 기록 · 새 작업의 첫 기록을 읽는 쪽 (20261226)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
unset SPECOPS_ROOT
BC="$PLUGIN/scripts/_internal/batch-close.sh"
APPEND="$PLUGIN/scripts/session-progress-append.sh"
REC="$PLUGIN/scripts/_internal/reconcile-check.sh"
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
B=.specops/batch-20261220-0900; P=.specops/session-progress.md

# 픽스처 <이름> <활성 FID> — a·b 끝남 · c 검증 막힘 · d 미완 · e 이미 끝맺음(그 위에 재검증)
_fx() {
  mkdir -p "$ROOT/$1/$B"; cd "$ROOT/$1" || exit 1
  git init -q . >/dev/null 2>&1
  cat > "$B/queue.md" <<'EOF'
| FR-ID | FID | FR 설명(1줄) | Status |
|---|---|---|---|
| FR-1 | — | 공통 | SKIP |
| FR-2 | 20261220-a | 가 | IMPL_DONE |
| FR-3 | 20261220-b | 나 | **MERGED** |
| FR-4 | 20261220-c | 다 | IMPL_DONE |
| FR-5 | 20261220-d | 라 | PLAN_DONE |
| FR-6 | 20261220-e | 마 | IMPL_DONE |
EOF
  cat > "$P" <<EOF
<!-- active-fid: $2 -->

# 진행 기록

## 20261220-a · 가

- 2026-12-20 12:00 /verify PASS (AC 3/3)
- 2026-12-20 11:00 /implement 완료 (x)

## 20261220-b · 나

- 2026-12-20 12:10 /verify PASS (AC 3/3)

## 20261220-c · 다

- 2026-12-20 12:20 /verify BLOCK (AC-1)
- 2026-12-20 12:10 /verify PASS (AC 3/3)

## 20261220-d · 라

- 2026-12-20 12:20 /verify PASS (x)

## 20261220-e · 마

- 2026-12-20 13:00 /verify PASS (다시)
- 2026-12-20 12:50 /lifecycle DONE (x)
- 2026-12-20 12:40 /verify PASS (x)
EOF
}
_n() { awk -v F="$1" '/^## / { on = ($2 == F); next } on && /\/lifecycle DONE/ { n++ } END { print n + 0 }' "$P"; }
_active() { sed -nE 's/^<!-- active-fid: (.*) -->$/\1/p' "$P"; }

_fx one 20261220-a
out=$(bash "$BC" "$B" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(_n 20261220-a) $(_n 20261220-b)" = "1 1" ] && ok "C1 ★ 검증을 통과한 끝난 기능마다 끝맺음 1줄(굵게 쓴 Status 도)" || nope "C1 rc=$rc [$out]"
[ "$(_n 20261220-c)" = 0 ] && grep -q 'SKIP: 20261220-c' <<< "$out" && ok "C2 ★ 마지막 검증이 PASS 가 아니면 적지 않고 알린다" || nope "C2 [$out]"
[ "$(_n 20261220-d)" = 0 ] && ok "C3 구현이 끝나지 않은 기능은 건드리지 않는다" || nope "C3"
[ "$(_n 20261220-e)" = 1 ] && ok "C4 이미 끝맺은 기능(위에 재검증이 쌓여도)에 또 적지 않는다" || nope "C4"
[ "$(_active)" = 20261220-a ] && ok "C5 ★ 활성 작업이 바뀌지 않는다" || nope "C5 [$(_active)]"
grep -q '끝맺음 2건 기록 · 이미 끝맺음 1건 · 건너뜀 1건' <<< "$out" && ok "C6 요약 줄" || nope "C6 [$out]"
before=$(cat "$P"); bash "$BC" "$B" >/dev/null 2>&1
[ "$before" = "$(cat "$P")" ] && ok "C7 ★ 다시 불러도 기록이 늘지 않는다" || nope "C7"
# 끝맺음 뒤 다시 구현했으면(게이트 FAIL 복귀) 다시 적는다 — 기록 도구는 같은 분의 같은 줄을 겹쳐 적지 않으므로 앞 끝맺음을 옛 시각으로 돌려 둔다
sed -E 's#^- [0-9-]+ [0-9:]+ /lifecycle DONE#- 2026-12-20 12:30 /lifecycle DONE#' "$P" > "$P.tmp" && mv "$P.tmp" "$P"
bash "$APPEND" 20261220-b /implement 완료 "x" >/dev/null; bash "$APPEND" 20261220-b /verify PASS "x" >/dev/null
bash "$BC" "$B" >/dev/null 2>&1
[ "$(_n 20261220-b)" = 2 ] && ok "C8 끝맺음 뒤 다시 구현한 기능은 새로 끝맺는다" || nope "C8 [$(_n 20261220-b)]"

_fx re 20261220-a
bash "$APPEND" 20261220-a /security-review 완료 "x" >/dev/null; bash "$APPEND" 20261220-b /implement 진행 "x" >/dev/null
out=$(bash "$BC" "$B" 2>&1)
[ "$(_n 20261220-a) $(_n 20261220-b)" = "1 0" ] && grep -q 'SKIP: 20261220-b.*REOPENED' <<< "$out" && ok "C8b ★ 검증 뒤 다시 구현하고 재검증이 없으면 적지 않는다(게이트 기록은 다시 연 것이 아니다)" || nope "C8b [$out]"

_fx two 20261219-other
printf '\n## 20261219-other · 밖\n\n- 2026-12-19 10:00 /verify PASS (x)\n' >> "$P"
bash "$BC" "$B" >/dev/null 2>&1
[ "$(_active)" = 20261219-other ] && [ "$(_n 20261220-a)" = 1 ] && ok "C9 활성이 큐 밖의 작업이면 되돌린다" || nope "C9 [$(_active)]"
bash "$BC" .specops/none >/dev/null 2>&1; [ $? = 2 ] && ok "C10 큐가 없으면 rc 2" || nope "C10"

# 끝맺음은 PR 보다 먼저 적힌다 — PR 을 막는 판정(batch-state 전체·--gate)이 전후로 같아야 한다
mkdir -p "$ROOT/gate/$B" && cd "$ROOT/gate" && git init -q . >/dev/null 2>&1
printf '| FR-ID | FID | FR 설명(1줄) | Status |\n|---|---|---|---|\n| FR-1 | 20260101-a | 가 | IMPL_DONE |\n| FR-2 | 20260101-b | 나 | IMPL_DONE |\n' > "$B/queue.md"
printf '| FR-1 | a | M1 | must | s | f |\n| FR-2 | b | M1 | must | s | f |\n' > req.md
for f in 20260101-a 20260101-b; do
  mkdir -p ".specops/$f"; : > ".specops/$f/review-base.sha"; : > ".specops/$f/evidence.md"; : > ".specops/$f/review-request.md"
  bash "$APPEND" "$f" /verify PASS "AC 3/3" >/dev/null
done
_gate() { local a b; a=$(bash "$PLUGIN/scripts/batch-state.sh" "$B" req.md 2>&1); a="$?|$a"; b=$(bash "$PLUGIN/scripts/batch-state.sh" --gate "$B" req.md 2>&1); printf '%s\n%s|%s' "$a" "$?" "$b"; }
g0=$(_gate); bash "$BC" "$B" >/dev/null 2>&1; g1=$(_gate)
[ "$(_n 20260101-a) $(_n 20260101-b)" = "1 1" ] && [ "$g0" = "$g1" ] && [ "${g0%%|*}" = 0 ] && ok "C13 ★ 끝맺음을 적어도 일괄 PR 판정이 그대로 통과한다" || nope "C13 전[$g0] 후[$g1]"

grep -qF 'batch-close.sh ".specops/$BATCH_ID"' "$PLUGIN/commands/start-all.md" && ok "C11 /start-all 이 부른다" || nope "C11"
a=$(grep -n 'batch-close.sh "' "$PLUGIN/commands/start-all.md" | head -1 | cut -d: -f1); b=$(grep -n 'progress-stage.sh` 를 실행' "$PLUGIN/commands/start-all.md" | head -1 | cut -d: -f1)
[ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] && ok "C12 ★ 진행 기록 커밋보다 앞이다(뒤면 커밋되지 않은 채 남는다)" || nope "C12 [$a $b]"

# ── F: 새 작업의 첫 기록(`/specify 진행` · `/analyze 진행`) ──
mkdir -p "$ROOT/first" && cd "$ROOT/first" && git init -q . >/dev/null 2>&1
mkdir -p .specops/20261221-new
bash "$APPEND" 20261221-new /specify 진행 "명세 시작" >/dev/null
out=$(bash "$REC" 20261221-new 2>&1)
grep -qE '앞섬|DESYNC' <<< "$out" && nope "F1 시작 기록을 끝난 명세로 읽는다 [$out]" || ok "F1 ★ 시작 기록만으로 명세가 끝났다고 읽지 않는다"
echo '# s' > .specops/20261221-new/spec.md; bash "$APPEND" 20261221-new /specify 완료 "spec.md" >/dev/null
out=$(bash "$REC" 20261221-new 2>&1)
grep -q '정합 — 기록(specify)' <<< "$out" && ok "F2 완료 기록은 종전대로 읽는다" || nope "F2 [$out]"
_after() { awk -v a="$2" '/git-branch-create\.sh/ && !n { g = NR } index($0, a) && !n { n = NR } END { exit !(g && n && n > g && n - g < 8) }' "$1"; }
_after "$PLUGIN/skills/specifying-ko/procedure.md" '/specify 진행' && ok "F3 specifying-ko 가 작업을 만들 때 첫 기록을 남긴다" || nope "F3"
_after "$PLUGIN/skills/analyzing-ko/SKILL.md" '/analyze 진행' && ok "F4 analyzing-ko 가 작업을 만들 때 첫 기록을 남긴다" || nope "F4"

finish
