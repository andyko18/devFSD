---
name: planning-ko
description: 스펙·요구사항이 확보된 다단계 작업에서 코드 건드리기 전에 사용 — 구현 플랜을 bite-sized task 단위로 작성
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.46.1
used_by: clarifying-ko (chain 진입), decomposing-ko (chain 출구), /start-all (Phase 2 batch plan-review)
user-invocable: false
---

# Engine 스킬 — 구현 플랜 작성 (planning)

입력은 `.specops/<FID>/` 의 `intent.md`(있으면)·`spec.md`·`acceptance-criteria.md`, 산출은 `.specops/<FID>/plan.md` 다.

**시작 시 선언**: "planning-ko 스킬로 구현 플랜을 작성합니다."

## 먼저 읽기 (건너뛰지 않는다)

이 파일은 안내와 관문만 담는다. 플랜을 쓰기 전에 같은 디렉터리 `procedure.md` 를 Read 로 끝까지 읽고(`offset`·`limit` 없이 — `sed`·`grep` 으로 일부만 보지 않는다) 그 절차를 따른다:

`${CLAUDE_PLUGIN_ROOT}/skills/planning-ko/procedure.md`

**대화가 압축된 뒤 planning 이 아직 끝나지 않았으면** 그 본문은 대화에 없다. 작업 도중 저절로 압축됐어도 **다음 도구 호출로** 위 파일 전체를 다시 Read 한다 — 요약에 남은 기억으로 진행하지 않는다. 이미 `decomposing-ko` 이후로 넘어갔으면 읽지 않는다.

## 순서와 관문

| 순서 | 할 일 | `procedure.md` 의 절 |
|---|---|---|
| 1 | 파일 구조를 정하고 태스크를 쓴다 — 테스트는 완성 코드, 구현은 명세만, 플레이스홀더 금지 | 범위 점검 ~ 공유 유틸 창발 중복 경고 |
| 2 | 자체 검토 8항목 | 자체 검토 |
| 3 | 사전검사 `check-plan-predispatch.sh` → 경계 대조 → 전문가 패스 발동 판단 | 독립 리뷰 앞부분 |
| 4 | 전문가·plan-reviewer·이해 검사를 한 메시지로 dispatch 하고 한 번에 반영 | 1회차 동시 dispatch ~ 외부 critic 병행 |

- **HARD GATE**: plan-reviewer 가 `FAIL` 이고 Critical≥1 이면 `decomposing-ko` 로 가지 않는다. plan.md 를 고쳐 2회차를 부른다.
- 리뷰를 부모의 자체 검토로 대신하지 않는다. 생략은 `procedure.md` 가 정한 경우(`§batch` DEFER · 작은 변경)뿐이다.
- plan.md 에 `## 7. 자체 검토`·`## 8. Advisor 협의 기록` 이 있어야 한다(없으면 R-5 가 걸린다).

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 태스크 설명은 **근거 명시**. "왜 이 파일을 먼저?" |
| 2 **문지기** | 파괴적 작업(DB 마이그레이션·프로덕션 설정 변경)은 **별도 태스크 + 명시 확인** |
| 3 **깊이** | 스펙이 모호하면 planning 중단 → specifying 복귀 |
| 4 **주권 존중** | 핵심 결정점은 사용자 리뷰 요청 |
| 5 **한계 고백** | "이 태스크는 가정 기반" 태그 |

## 실행 전환

`grep -qE '^\*\*§일괄\*\*:[[:space:]]*true' .specops/<FID>/spec.md` 가 맞으면 묻지 않고 서브에이전트 주도(`devfsd:implementing-ko`)로 간다 — 정한 사실은 handoff Decided 에 1줄. 아니면(`--step`) 같은 디렉터리 `exec-choice.md` 를 Read 하고 그 질문(서브에이전트 주도 / 인라인)을 한다.

## foundation 분기 — manifest 산출 지시

spec.md §유형=`foundation` 인 플랜은 태스크 목록 **마지막에 manifest 산출 태스크를 반드시** 둔다 — 같은 디렉터리 `foundation-manifest.md` 를 Read 하고 그 문안대로 쓴다(없으면 `verifying-evidence-ko` 의 foundation manifest 산출 게이트가 `VERIFY: FAIL`). foundation 이 아니면 읽지 않는다.

## session-progress append (v0.4-pre P1 신설)

플랜 저장 직후, decomposing-ko 호출 직전에:
```
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /plan 완료 "plan.md"
```

## Handoff 기록 (다음 skill 진입 직전 필수)

`decomposing-ko` 호출 직전 `.specops/<FID>/handoffs/planning.md` 작성 (「아티팩트 구조 규약」 규약 4필드: Decided/Rejected/Risks/Remaining).

## 다음 skill

플랜 저장 + session-progress append + 실행 방식 결정 + handoff.md 기록 후 즉시 호출:

```
Skill: devfsd:decomposing-ko
```

decomposing-ko가 플랜을 실행 가능한 태스크 리스트로 분해. 그 후 `devfsd:implementing-ko`로 전환.
