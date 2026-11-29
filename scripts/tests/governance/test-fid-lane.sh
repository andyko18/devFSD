#!/usr/bin/env bash
# fid-lane.sh — 작업 갈래 판별(basic · quick · full) (20261129-false-warnings-basic-quick)
#   같은 기준을 관제판(hooks/progress-pane.tsx isBasicLane)도 쓴다 — 같은 사례를 progress-pane.test.tsx 의
#   'the basic lane is read the same way as fid-lane.sh' 가 잠근다. 한쪽 기준을 바꾸면 둘 다 고친다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
LANE="$PLUGIN/scripts/_internal/fid-lane.sh"
_t() {  # $1=기대 $2=라벨 $3=FID
  local got
  got=$(SPECOPS_ROOT="$TD/.specops" bash "$LANE" "$3")
  if [ "$got" = "$1" ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2 (got=$got)"; fi
}
TD=$(mktemp -d)
mkdir -p "$TD/.specops/20261129-basic" "$TD/.specops/20261129-promoted" "$TD/.specops/20261129-full" "$TD/.specops/20261129-quick" "$TD/.specops/20261129-norecord"
for f in basic promoted full norecord; do printf '# spec\n' > "$TD/.specops/20261129-$f/spec.md"; done
printf '# tasks\n' > "$TD/.specops/20261129-quick/tasks.md"
cat > "$TD/.specops/session-progress.md" <<'P'
## 20261129-basic · 기본
- 2026-11-29 10:05 /verify PASS (/basic)
- 2026-11-29 10:00 /basic 시작 (x)

## 20261129-promoted · 승격
- 2026-11-29 10:30 /full 승격 (x)
- 2026-11-29 10:00 /basic 시작 (x)

## 20261129-full · 풀
- 2026-11-29 10:00 /specify 완료 (x)
- 2026-11-29 09:50 /basic-ish 시작 (/basic 이 낱말 안에 있어도 명령 자리가 아니면 세지 않는다)
P
_t basic "L1 /basic 기록 · 승격 없음 → basic" 20261129-basic
_t full  "L2 /basic 뒤 /full 승격 → full" 20261129-promoted
_t full  "L3 /specify 만 · 비슷한 낱말은 명령이 아니다 → full" 20261129-full
_t quick "L4 tasks.md 만(명세 없음) → quick" 20261129-quick
_t full  "L5 기록 없음 → full(모르면 엄한 쪽)" 20261129-norecord
_t full  "L6 빈 FID → full" ""
rm -rf "$TD"
echo "==== Results: PASS=$PASS FAIL=$FAIL ===="
[ "$FAIL" -eq 0 ]
