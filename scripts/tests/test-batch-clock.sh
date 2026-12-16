#!/usr/bin/env bash
# specops-ko · 일괄 묶음 시간 신호 batch-clock.sh 검증 (20261211-unattended-time)
#   무인 /start-all-auto 가 몇 시간을 혼자 돌아도 경과·남은 양을 아무도 보지 못했다 — FR 경계마다 1줄을 낸다.
#   C1 = 경과·구현 끝·보류·남음 셈(표기 장식·SKIP 제외) · 첫 호출은 평균 없음
#   C2 = 다음 호출에서 FR 평균·남은 예상 · 기록 파일 누적
#   C3 = 구 포맷 id 는 경과 생략 · queue 없음은 rc 2 무출력
#   C4 = /start-all Phase 3 이 FR 경계마다 부르고, /start-all-auto 가 같은 Phase 3 을 따른다
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "$0")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
CLOCK="$PLUGIN/scripts/_internal/batch-clock.sh"

TD=$(mktemp -d "${TMPDIR:-/tmp}/specops-test.XXXXXX"); trap 'rm -rf "$TD"' EXIT
B="$TD/batch-20261211-0900"; mkdir -p "$B"
cat > "$B/queue.md" <<'EOF'
> scope: 첫 마일스톤
| FR-ID | FID | Status |
|---|---|---|
| FR-1 | 20261211-a | IMPL_DONE |
| `FR-2` | 20261211-b | **PLAN_DONE** |
| FR-3 | 20261211-c | HELD |
| FR-4 | | SKIP |
| FR-5 | 20261211-e | PLAN_DONE |
EOF
# 초를 00 으로 못 박는다 — macOS 의 `date -j -f` 는 형식에 초가 없으면 지금의 초로 채워 START 가 호출마다 달랐다(20261215)
START=$(date -j -f '%Y%m%d%H%M%S' 20261211090000 +%s 2>/dev/null || date -d '20261211 09:00:00' +%s)

# C0 — 스크립트도 id 시각을 :00 으로 읽는다. 현재 초가 00 이면 결함이 있어도 통과하므로 분 경계(58·59·00)를 피해
#   부른다 — 초를 지금 값으로 채우면 START+3600 에서 0h59m 이 나온다.
while [ "$(date +%S)" = 00 ] || [ "$(date +%S)" -gt 57 ]; do sleep 1; done
out=$(BATCH_CLOCK_NOW=$((START + 3600)) bash "$CLOCK" "$B")
case "$out" in "BATCH-CLOCK: 경과 1h00m ·"*) ok "C0 id 시각의 초는 00 — 지금의 초가 섞이지 않는다" ;; *) nope "C0" "$out" ;; esac
rm -f "$B/clock.tsv"

# C1 — 1시간 뒤 첫 호출: 평균 없음
out=$(BATCH_CLOCK_NOW=$((START + 3600)) bash "$CLOCK" "$B")
[ "$out" = "BATCH-CLOCK: 경과 1h00m · 구현 끝 1/4 · 보류 1 · 남음 2" ] && ok "C1 경과·셈(SKIP 제외·표기 장식 흡수)·첫 호출 평균 없음" || nope "C1" "$out"

# C2 — 25분 뒤 FR-2 끝: 평균 25분 · 남은 1 × 25
sed -i.bak 's/\*\*PLAN_DONE\*\*/IMPL_DONE/' "$B/queue.md"
out=$(BATCH_CLOCK_NOW=$((START + 3600 + 1500)) bash "$CLOCK" "$B")
[ "$out" = "BATCH-CLOCK: 경과 1h25m · 구현 끝 2/4 · 보류 1 · 남음 1 · FR 평균 25분 · 남은 예상 ~25분" ] && ok "C2a FR 평균·남은 예상" || nope "C2a" "$out"
[ "$(grep -c . "$B/clock.tsv")" = 2 ] && ok "C2b 호출마다 기록 1줄" || nope "C2b" "$(cat "$B/clock.tsv")"
#   끝난 FR 이 늘지 않은 호출(재진입 등)은 평균을 바꾸지 않는다
out=$(BATCH_CLOCK_NOW=$((START + 3600 + 1500 + 600)) bash "$CLOCK" "$B")
printf '%s' "$out" | grep -q 'FR 평균 25분' && ok "C2c 진척 없는 구간은 평균에 넣지 않는다" || nope "C2c" "$out"

# C3 — 구 포맷 id · queue 없음
O="$TD/batch-20261211"; mkdir -p "$O"; cp "$B/queue.md" "$O/queue.md"
out=$(BATCH_CLOCK_NOW=$((START + 60)) bash "$CLOCK" "$O")
case "$out" in "BATCH-CLOCK: 구현 끝 2/4 ·"*) ok "C3a 시각 없는 id 는 경과 생략" ;; *) nope "C3a" "$out" ;; esac
out=$(bash "$CLOCK" "$TD/none" 2>&1); rc=$?
[ "$rc" = 2 ] && [ -z "$out" ] && ok "C3b queue 없음 → rc 2 무출력" || nope "C3b" "rc=$rc out=$out"

# C4 — 배선
SA="$PLUGIN/commands/start-all.md"
n=$(grep -c 'batch-clock.sh' "$SA")
[ "$n" -ge 2 ] && grep -q 'BATCH-CLOCK:' "$SA" && ok "C4a start-all Phase 3 시작·FR 경계에서 호출 (${n}곳)" || nope "C4a" "호출 ${n}곳"
grep -q 'BATCH-CLOCK' "$PLUGIN/commands/start-all-auto.md" && ok "C4b start-all-auto 가 시간 신호를 안내" || nope "C4b" "start-all-auto 에 BATCH-CLOCK 없음"

finish
