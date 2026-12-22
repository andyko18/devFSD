# 실행 전환 — --step 질문 (planning-ko 보조 문서)

> `skills/planning-ko/SKILL.md` 「실행 전환」 에서 참조 — 그 절이 말하는 조건일 때 읽는다.

## 실행 전환

**[§일괄 모드]** (`grep -qE '^\*\*§일괄\*\*:[[:space:]]*true' .specops/<FID>/spec.md`): 아래 질문을 하지 않는다 — 묻지 않고 서브에이전트 주도(`devfsd:implementing-ko`)로 간다 — 승인 묶음이 이미 승인했다. 정한 사실은 handoff Decided 에 1줄 남긴다. 아래 질문은 `--step` 일 때만 한다.

플랜 저장 후 실행 방식 선택 제시:

> "플랜을 `.specops/<FID>/plan.md`에 저장했습니다. 두 가지 실행 옵션:
>
> **1. 서브에이전트 주도 (권장)** — 태스크별 fresh 서브에이전트 dispatch, FID 말미 스펙·코드 리뷰 각 1회, 빠른 반복
>
> **2. 태스크마다 리뷰** — 같은 서브에이전트 방식이되 태스크 하나가 끝날 때마다 스펙·코드 리뷰(`review_mode: per-task` · 느리지만 일찍 잡는다)
>
> 어느 쪽으로 할까요?"

**서브에이전트 주도 선택 시**:
- 필수 하위 스킬: `devfsd:implementing-ko`
- 태스크별 fresh 서브에이전트 + 2단계 리뷰

**태스크마다 리뷰 선택 시**:
- 하위 스킬: `devfsd:decomposing-ko` → `devfsd:implementing-ko` (두 선택 모두 이 경로다 — 본 세션 인라인 실행 방식은 없다)
- `.specops/config.yaml` 의 `review_mode: per-task` 로 돈다
