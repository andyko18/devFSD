#!/usr/bin/env bash
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
META="$PLUGIN/skills/using-specops-ko/SKILL.md"
# 자유작업 따라잡기 절차는 메타 skill 밖 참조 파일이다 (20261217 — 옛 pending 절차를 대체).
#   진입 명령 출력의 FREEWORK 블록이 이 파일의 절대경로를 준다. 절차 키워드는 이 파일에서 잠근다.
FREEWORK="$PLUGIN/skills/using-specops-ko/freework-sync.md"

# T5.a 따라잡기 절차의 핵심 — 승인 1회 · 코드는 고치지 않음 · resolve 로 끝냄 · 무인은 건너뜀
if grep -q '자유작업 따라잡기 절차' "$FREEWORK" && \
   grep -q '코드는 이 절차에서 고치지 않는다' "$FREEWORK" && \
   grep -q 'AskUserQuestion` \*\*한 번\*\*' "$FREEWORK" && \
   grep -q 'freework-ledger.sh resolve <N>' "$FREEWORK" && \
   grep -q '무인 진행' "$FREEWORK"; then
  PASS=$((PASS+1)); echo "PASS T5.a 따라잡기 절차 핵심"
else
  FAIL=$((FAIL+1)); echo "FAIL T5.a"
fi
# T5.b 메타 skill 에는 절차 본문이 없고 참조 파일 포인터만 있다 · 옛 pending 포인터는 없다
#   ★ 앵커 고유성: 'using-specops-ko/freework-sync.md' 는 SKILL.md 포인터 행에만 있다 (grep -c = 1)
if ! grep -q 'freework-ledger.sh resolve' "$META" && ! grep -q 'freework-pending' "$META" \
   && [ "$(grep -c 'using-specops-ko/freework-sync.md' "$META")" -eq 1 ] && [ ! -e "$PLUGIN/skills/using-specops-ko/freework-pending.md" ]; then
  PASS=$((PASS+1)); echo "PASS T5.b 메타 skill 은 포인터만 (절차 본문 없음 · 옛 pending 없음)"
else
  FAIL=$((FAIL+1)); echo "FAIL T5.b — 메타 skill 에 절차 본문 잔존·옛 포인터 잔존 또는 새 포인터 부재"
fi
# T: freework.md 템플릿 5필드 존재 (AC-7)
TPL="$PLUGIN/templates/freework.md"
if [ -f "$TPL" ] && grep -q 'type' "$TPL" && grep -q 'files' "$TPL" \
   && grep -q 'prompt' "$TPL" && grep -q '요약' "$TPL" && grep -q 'ts' "$TPL"; then
  PASS=$((PASS+1)); echo "PASS freework.md 5필드"
else
  FAIL=$((FAIL+1)); echo "FAIL freework.md 템플릿"
fi
# T4: 네 갈래(소스만·설계서만·둘 다·그 밖)와 결과 네 종류가 기록기의 것과 같다 — 둘이 어긋나면 resolve 가 rc 2 로 막는다
SH="$PLUGIN/scripts/freework-ledger.sh"
_kinds=ok; for k in docs code ok skip; do grep -q "\`$k\`" "$FREEWORK" || _kinds=no; done
if [ "$_kinds" = ok ] && grep -q '설계서를 코드에 맞출 후보' "$FREEWORK" && grep -q '코드가 따라가야 할 후보' "$FREEWORK" && grep -q '서로 맞는지 확인' "$FREEWORK" \
   && grep -q '설계서를 코드에 맞출 후보' "$SH" && grep -q '코드가 따라가야 할 후보' "$SH" && grep -q '서로 맞는지 확인' "$SH" \
   && grep -q 'docs|code|ok|skip)' "$SH"; then
  PASS=$((PASS+1)); echo "PASS T4 절차의 갈래·결과 종류 = 기록기의 것"
else
  FAIL=$((FAIL+1)); echo "FAIL T4 절차와 기록기의 갈래·결과 종류 불일치"
fi
# ★★ 이 스위트의 교훈 (T6.a·T6.b·T6.c 가 순차로 같은 결함을 냈다 — 3회차) ★★
#   grep 앵커는 **검사 대상 행에만 존재하는 고유 문구**여야 한다.
#   파일 다른 곳에도 있으면 그 행을 통째로 지워도 PASS 한다 = tautology(거짓 안심)이며,
#   mutation(행 삭제 후 FAIL 확인) 없이는 절대 발견되지 않는다.
#   앵커 추가 시 반드시: grep -c '<앵커>' SKILL.md  → 결과가 정확히 1 인지 확인할 것.
#   (실례: 'PPT' 는 L34·L153 양쪽에 있어 count=2 → 앵커로 쓰면 안 된다. 'PPT·Excel' 은 count=1.)

# T6.a 배제 조건 본체 존재 (20260713-signal-coding-gate AC-1·AC-2)
#   블랙리스트 방식: "1% 라도 호출" 유지 + 좁은 배제 + "애매하면 호출"(안전측)
#   ★ 고유 문구 앵커 — '배제 조건'·'repo 밖' 은 적색 플래그 표(L151·L153)에도 있어
#     배제 조건 정의행을 삭제해도 PASS 하던 tautology 였다 (code-reviewer Phase C mutation 실측)
if grep -q '진입을 보류' "$META" && \
   grep -q 'PPT·Excel' "$META" && \
   grep -q '애매하면 호출' "$META"; then
  PASS=$((PASS+1)); echo "PASS T6.a 배제 조건 본체 (진입 보류 + repo 밖 산출물 예시 + 애매하면 호출)"
else
  FAIL=$((FAIL+1)); echo "FAIL T6.a — 배제 조건 정의행(진입 보류/PPT·Excel) 또는 '애매하면 호출' 누락"
fi

# T6.e ★ 회귀 — repo 내 파일은 문서라도 **진입** 보장 (AC-7. false-negative 최대 위험)
#   README·CLAUDE.md 등 문서 편집을 배제로 오분류하면 코딩 작업을 통째로 놓친다.
#   ★ 고유 문구 앵커 — count=1 확인 완료
if grep -q 'README·CLAUDE.md' "$META"; then
  PASS=$((PASS+1)); echo "PASS T6.e repo 내 문서도 진입 (AC-7)"
else
  FAIL=$((FAIL+1)); echo "FAIL T6.e — repo 내 파일(문서 포함) 진입 보장 행 부재 = 배제 과잉 위험"
fi

# T6.b 배제 시 고지 + /start 탈출구 (AC-3 — false-negative 안전망)
#   ★ 고유 문구로 앵커 — '/start'·'안내' 는 이미 SKILL.md 에 존재해 tautology 였다 (plan-reviewer I-1)
if grep -q 'lifecycle 을 진입하지 않았습니다' "$META" && grep -q '강제 진입' "$META"; then
  PASS=$((PASS+1)); echo "PASS T6.b 배제 고지 + /start 강제 진입 탈출구"
else
  FAIL=$((FAIL+1)); echo "FAIL T6.b — 배제 고지 문구 또는 강제 진입 탈출구 부재"
fi

# T6.c 적색 플래그 대칭 — 과잉 발동도 적색 플래그 (AC-4)
#   ★ 고유 문구 단독 앵커 — '공회전' 은 배제 조건 블록에도 있어 행 삭제해도 PASS 하는 반쪽 tautology 였다 (code-reviewer I-2)
if grep -q '과잉 발동' "$META" && grep -q '과잉 발동도 적색 플래그다' "$(dirname "$META")/guardrails.md"; then  # 표 원문은 guardrails.md(20261112 분리) · 본문은 포인터
  PASS=$((PASS+1)); echo "PASS T6.c 적색 플래그 대칭 (과잉 발동)"
else
  FAIL=$((FAIL+1)); echo "FAIL T6.c — 적색 플래그 반대 방향 행 부재"
fi

# T6.d ★ 회귀 — "1% 라도 호출" 정신 보존 (AC-2. 화이트리스트 전환 금지)
if grep -q '1% 가능성이라도' "$META"; then
  PASS=$((PASS+1)); echo "PASS T6.d 1% 정신 보존 (블랙리스트 유지)"
else
  FAIL=$((FAIL+1)); echo "FAIL T6.d — '1% 가능성이라도' 문구 소실 = 화이트리스트 전환 위험"
fi
# T7.a 자유작업 기록은 요청을 마스킹 관문으로 거르고, 관문은 한계를 고백한다 (AC-8 · AC-10 — 20261217 기록기로 옮김)
if grep -q '_internal/redact.sh' "$PLUGIN/scripts/freework-ledger.sh" && grep -q 'redact_failed' "$PLUGIN/scripts/freework-ledger.sh" \
   && grep -q '완전 보장이 아니다' "$PLUGIN/scripts/_internal/redact.sh" 2>/dev/null; then
  PASS=$((PASS+1)); echo "PASS T7.a 기록기 마스킹·redact_failed·한계 고백"
else
  FAIL=$((FAIL+1)); echo "FAIL T7.a 기록기 마스킹·redact_failed·한계 고백"
fi
echo "---"; echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
