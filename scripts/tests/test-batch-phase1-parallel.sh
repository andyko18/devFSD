#!/usr/bin/env bash
# /start-all Phase 1 병렬 — 판정기(batch-phase1-mode.sh)와 문서 계약 잠금 (20261207-startall-phase1-parallel)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
M="$PLUGIN/scripts/_internal/batch-phase1-mode.sh"
unset SPECOPS_PHASE1_PARALLEL SPECOPS_PHASE1_MAX_WORKERS SPECOPS_CONFIG

TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
mkdir -p "$TD/.specops/batch-x"
Q="$TD/.specops/batch-x/queue.md"
# $1=mode 줄(빈 문자열이면 없음) $2…=FR 상태들
_q() { local m=$1; shift; { echo "# batch-x 큐"; [ -n "$m" ] && echo "> $m"; echo; echo "| FR-ID | FID | FR 설명(1줄) | Status |"; echo "|---|---|---|---|"
  local i=1 st; for st in "$@"; do echo "| FR-$i | — | 기능 $i | $st |"; i=$((i+1)); done; } > "$Q"; }
_run() { (cd "$TD" && bash "$M" "$Q" 2>&1); }

_q "mode: 일괄" PENDING PENDING PENDING SKIP
out=$(_run); [ "$out" = "PHASE1: parallel max=3 pending=3" ] && ok "P1 일괄 · PENDING 3 → 병렬 상한 3" || nope "P1" "$out"
_q "mode: step" PENDING PENDING
out=$(_run); printf '%s' "$out" | grep -q '^PHASE1: serial — mode 일괄 아님' && ok "P2 --step → 직렬(질문이 섞인다)" || nope "P2" "$out"
_q "" PENDING PENDING
out=$(_run); printf '%s' "$out" | grep -q '^PHASE1: serial — mode 일괄 아님' && ok "P3 mode 줄 없음(무인·옛 batch) → 직렬" || nope "P3" "$out"
_q "mode: 일괄" PENDING PLAN_DONE SKIP
out=$(_run); printf '%s' "$out" | grep -q '^PHASE1: serial — PENDING FR 1 개' && ok "P4 PENDING 1개 → 직렬" || nope "P4" "$out"
_q "mode: 일괄" '**PENDING**' PENDING
out=$(_run); [ "$out" = "PHASE1: parallel max=3 pending=2" ] && ok "P5 강조 표기 PENDING 도 센다" || nope "P5" "$out"
_q "mode: 일괄" PENDING PENDING
out=$(cd "$TD" && SPECOPS_PHASE1_PARALLEL=0 bash "$M" "$Q" 2>&1); printf '%s' "$out" | grep -q '^PHASE1: serial — 스위치 꺼짐' && ok "P6 환경변수 0 → 직렬" || nope "P6" "$out"
printf 'start_all:\n  phase1_parallel: false   # 끔\n  phase1_max_workers: 5\n' > "$TD/.specops/config.yaml"
out=$(_run); printf '%s' "$out" | grep -q '^PHASE1: serial — 스위치 꺼짐(phase1_parallel: false)' && ok "P7 config phase1_parallel: false → 직렬" || nope "P7" "$out"
printf 'start_all:\n  phase1_max_workers: 5\nother:\n  phase1_parallel: false\n' > "$TD/.specops/config.yaml"
out=$(_run); [ "$out" = "PHASE1: parallel max=5 pending=2" ] && ok "P8 config 상한 5 · 다른 블록의 같은 키는 읽지 않는다" || nope "P8" "$out"
out=$(cd "$TD" && SPECOPS_PHASE1_MAX_WORKERS=99 bash "$M" "$Q" 2>&1); [ "$out" = "PHASE1: parallel max=3 pending=2" ] && ok "P9 범위 밖 상한 → 3" || nope "P9" "$out"
rm -f "$TD/.specops/config.yaml"
{ echo "# batch-x 큐"; echo "> mode: 일괄"; echo; echo "| FR-ID | FID | FR 설명(1줄) | Status |"; echo "|---|---|---|---|"
  echo "| FR-11 | — | 기능 | PENDING |"; echo "| FR-11b | — | 기능 | PENDING |"; echo "| FR-12 | — | 기능 | SKIP |"; } > "$Q"
out=$(_run); [ "$out" = "PHASE1: parallel max=3 pending=2" ] && ok "P9b ★ 접미 붙은 FR(FR-11b)도 센다 — 안 세면 1개로 보고 직렬이 된다" || nope "P9b" "$out"
bash "$M" >/dev/null 2>&1; rc1=$?; bash "$M" "$TD/없음.md" >/dev/null 2>&1; rc2=$?
[ "$rc1" = 2 ] && [ "$rc2" = 2 ] && ok "P10 입력 없음·읽기 불가 → rc 2" || nope "P10" "$rc1/$rc2"

# ── 문서 계약 ──
SA="$PLUGIN/commands/start-all.md"
_has() { local id=$1 f=$2 miss="" n; shift 2; for n in "$@"; do grep -qF -- "$n" "$f" || miss="$miss [$n]"; done
  [ -z "$miss" ] && ok "$id" || nope "$id" "없음:$miss"; }
_has "D1 start-all Phase 1-0 판정·계약 메모" "$SA" '### Phase 1-0 — 실행 방식 판정과 계약 메모' 'batch-phase1-mode.sh' '`templates/batch-contracts.md`' 'phase1_parallel: false'
_has "D2 start-all 병렬 — 한 메시지 · 주 세션만 queue · intent 한 커밋 · 실패 FR 직렬" "$SA" '#### Phase 1 병렬 (`PHASE1: parallel`)' '**한 메시지에서**' '<!-- phase1-worker: true -->' '**주 세션이** 부른다' '한 커밋으로' '직렬 절차로 돈다' '금지: git commit · queue.md 쓰기'
_has "D3 1c 답이 이음새를 바꾸면 contracts 먼저" "$SA" 'contracts.md 를 먼저 고치고'
_has "D4 Phase 2 plan-review 가 contracts 대조" "$SA" '`.specops/<BATCH_ID>/contracts.md` 가 있으면 그 경로도'
_has "D5 specifying — 작업자는 intent 커밋 안 함" "$PLUGIN/skills/specifying-ko/procedure.md" '`<!-- phase1-worker: true -->` 면(`/start-all` 병렬 작업자) 커밋하지 않는다'
_has "D6 planning batch-defer — contracts 따르고 이탈은 리스크 표" "$PLUGIN/skills/planning-ko/batch-defer.md" 'contracts.md' '「contracts 이탈: <무엇> — <이유>」'
_has "D7 계약 메모 템플릿 5절" "$PLUGIN/templates/batch-contracts.md" '## 1. FR 마다 맡는 것' '## 2. FR 사이 이음새' '## 3. 공유 파일과 순서' '## 4. 테스트 이음새' '## 5. 물결'
finish
