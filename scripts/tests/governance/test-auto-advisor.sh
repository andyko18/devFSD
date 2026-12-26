#!/usr/bin/env bash
# §auto advisor 보조 자문 통합 회귀 — 3 분기 advisor 텍스트 + graceful fallback 문구 가드
# 한계: presence-only(문구 존재만 검증) — 삽입 위치·흐름 통합은 미검증. 본문 리워딩 시 grep 완화 필요.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }

# T1: clarifying §auto advisor + fallback + 주권
C="$PLUGIN/skills/clarifying-ko/SKILL.md"
grep -q '자문 1회(`advisor-ko` 절차)' "$C" && ok "AC-1 clarify advisor 자문" || nope "AC-1" "advisor 미존재"
grep -q '미연결' "$C" && ok "AC-R-2a clarify fallback" || nope "AC-R-2a" "fallback 미존재"
grep -q 'ASSUMED.*유지' "$C" && ok "AC-R-3a clarify 주권보존" || nope "AC-R-3a" "주권 미존재"

# T2: planning §auto cap advisor + fallback
P="$PLUGIN/skills/planning-ko/cap-exceed.md"   # 20261206: cap 초과 절을 보조 파일로 옮겼다
grep -q 'advisor().*1회 자문' "$P" && ok "AC-3 planning advisor" || nope "AC-3" "advisor 미존재"
grep -q 'graceful fallback' "$P" && ok "AC-R-2b planning fallback" || nope "AC-R-2b" "fallback 미존재"

# T3: verifying §auto fix_loop advisor + fallback
V="$PLUGIN/skills/verifying-evidence-ko/fix-loop.md"   # 20261206: fix 루프 절을 보조 파일로 옮겼다
grep -q '자문 1회 시도(advisor-ko 절차' "$V" && ok "AC-4 verify advisor" || nope "AC-4" "advisor 미존재"
grep -q 'graceful fallback' "$V" && ok "AC-R-2c verify fallback" || nope "AC-R-2c" "fallback 미존재"

# T4: advisor-ko §auto 무인 행 + 주권
A="$PLUGIN/skills/advisor-ko/SKILL.md"
grep -q '§auto 무인' "$A" && ok "AC-5 advisor §auto 행" || nope "AC-5" "§auto 행 미존재"
grep -q '결정 대행 아님' "$A" && ok "AC-R-3b advisor 주권명시" || nope "AC-R-3b" "주권 미존재"

# T5: 도구가 없을 때 (20261226) — Claude Code 의 advisor 도구는 2027-01 에 꺼진다. 도구가 없는 것이 정상이므로
#   사용자에게 재연결을 시키지 않고, 주 세션이 자문 담당(fresh-advisor-ko)을 부른다. 외부 모델로는 자동 전송하지 않는다.
F="$PLUGIN/agents/fresh-advisor-ko.md"
grep -q '## advisor 도구가 없을 때' "$A" && grep -q 'devfsd:fresh-advisor-ko' "$A" && ! grep -q 'pairing 무효\|연결 진단' "$A" \
  && ok "AC-6a 도구 부재 = 정상 · 자문 담당으로 대체(재연결 안내 없음)" || nope "AC-6a" "대체 절 부재 또는 옛 재연결 안내 잔존"
grep -q '자동으로 부르지 않는다' "$A" && ! grep -q '자동 fallback 트리거' "$A" \
  && ok "AC-6b 외부 모델 위탁은 자동이 아니다" || nope "AC-6b" "자동 외부 위탁 문구"
[ -f "$F" ] && grep -qx 'role: evaluator' "$F" && grep -qx 'model: opus' "$F" && grep -qx 'tools: Read, Grep, Glob' "$F" \
  && ok "AC-6c 자문 담당은 읽기 전용(opus)" || nope "AC-6c" "agents/fresh-advisor-ko.md 규격"
grep -q '주 세션만' "$A" && ok "AC-6d 서브에이전트는 대체 자문을 부르지 않는다" || nope "AC-6d" "주 세션 한정 문구 부재"
for d in "$C" "$V" "$PLUGIN/skills/analyzing-ko/SKILL.md"; do
  grep -q 'advisor-ko' "$d" || nope "AC-6e" "$d 가 advisor-ko 절차를 가리키지 않음"
done
for t in spec plan impact-analysis; do
  grep -qE '^## [0-9]+\. 자문 기록$' "$PLUGIN/templates/$t.md" && grep -q '^| 일시 |' "$PLUGIN/templates/$t.md" \
    && ok "AC-6f $t 양식 자문 기록 절" || nope "AC-6f" "$t"
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
