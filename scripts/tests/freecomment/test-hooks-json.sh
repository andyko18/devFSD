#!/usr/bin/env bash
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
HOOKS_JSON="$PLUGIN/hooks/hooks.json"

# T3.a 자유작업 Stop 캡처 훅은 걷어냈다 (20261217) — 자유작업은 관제판 모듈이 편집마다 기록한다(scripts/freework-ledger.sh)
if jq -e '.hooks.Stop' "$HOOKS_JSON" >/dev/null 2>&1 && ! grep -q 'freecomment-capture' "$HOOKS_JSON" \
   && [ ! -e "$PLUGIN/hooks/freecomment-capture.sh" ]; then
  PASS=$((PASS+1)); echo "PASS T3.a Stop 캡처 훅 미등록·파일 없음"
else
  FAIL=$((FAIL+1)); echo "FAIL T3.a freecomment-capture 가 남아 있다"
fi
echo "---"; echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
