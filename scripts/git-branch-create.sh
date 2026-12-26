#!/usr/bin/env bash
set -euo pipefail
FID="${1:?FID required}"
# FID 가드 — git ref 금지문자(공백·~·^·: 등) + 연속 점(..) 차단. emit-context.sh 규칙 + .. 보강
# 빈 슬러그(trailing dash = `YYYYMMDD-`) + 과길이(60자 초과)도 2차 차단 (LLM FID 생성 가드)
if ! grep -Eq '^[A-Za-z0-9._-]+$' <<< "$FID" \
   || grep -q '\.\.' <<< "$FID" \
   || grep -qE -- '-$' <<< "$FID" \
   || [ "${#FID}" -gt 60 ]; then
  echo "ERROR: invalid FID format: '$FID' (허용: A-Za-z0-9._- · '..'·trailing '-' 금지 · ≤60자)" >&2
  exit 1
fi
BRANCH="feat/$FID"
[ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = true ] \
  || { echo "ERROR: git 저장소가 아니다($PWD) — \`git init\` 을 먼저 실행하거나 저장소 폴더에서 부른다" >&2; exit 1; }
# 기본 브랜치 위면 원격 최신으로 당긴 뒤 딴다 (20261226) — GitHub 에서만 머지된 코드가 빠진 채 시작하지 않게. 실패해도 막지 않는다.
if ! git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_internal/branch-start.sh" sync || true
fi
if ! git show-ref --verify --quiet "refs/heads/$BRANCH" && [ "$(git symbolic-ref --short -q HEAD)" != "$BRANCH" ]; then
  git checkout -q -b "$BRANCH"   # 실패하면 git 의 사유가 그대로 나온다 — 없는 브랜치를 재사용한다고 말하지 않는다(20261226)
  echo "branch: $BRANCH"
else
  # 기존 브랜치 재사용 — 같은 FID 재진입(정당) 또는 슬러그 충돌(주의) 양쪽 가능. 무경고 덮어쓰기 방지 가시화(H1).
  echo "WARN: 기존 브랜치 '$BRANCH' 재사용 — 다른 기능이면 FID 슬러그를 바꿔 재실행" >&2
  [ "$(git symbolic-ref --short -q HEAD)" = "$BRANCH" ] || git checkout "$BRANCH"
  echo "branch: $BRANCH (재사용)"
fi
