---
name: implementing-ko
description: "본 세션에서 구현 플랜을 태스크별로 실행할 때 사용 — 태스크별 fresh 구현(A) 후 FID 단위 스펙·코드 리뷰(B·C) 각 1회(end-loaded 기본). 레거시 per-task 리뷰는 review_mode: per-task"
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.45.0
used_by: decomposing-ko (chain 진입), verifying-evidence-ko (chain 출구 · end-loaded/per-task), /start-all (FR별 implementing)
user-invocable: false
---

# Engine 스킬 — 서브에이전트 주도 구현 (implementing)

플랜을 태스크별 fresh 서브에이전트로 구현(A)한 뒤, FID 전체 기준으로 스펙 준수 리뷰(B) 1회와 코드 품질 리뷰(C) 1회를 수행한다(**end-loaded**, 기본).

## 먼저 읽기 (건너뛰지 않는다)

이 파일은 안내와 관문만 담는다. 첫 구현자를 부르기 전에 같은 디렉터리 `procedure.md` 를 Read 로 끝까지 읽고(`offset`·`limit` 없이 — `sed`·`grep` 으로 일부만 보지 않는다) 그 절차를 따른다:

`${CLAUDE_PLUGIN_ROOT}/skills/implementing-ko/procedure.md`

**대화가 압축된 뒤 implementing 이 아직 끝나지 않았으면** 그 본문은 대화에 없다. 작업 도중 저절로 압축됐어도 **다음 도구 호출로** 위 파일 전체를 다시 Read 한다 — 요약에 남은 기억으로 진행하지 않는다. 이미 `verifying-evidence-ko` 이후로 넘어갔으면 읽지 않는다.

## 순서와 관문

| 순서 | 할 일 | `procedure.md` 의 절 |
|---|---|---|
| 1 | `review_mode` 판정 · 무질문 원칙 · 설계 계약 확인 | 리뷰 모드 선택 ~ 설계 계약 준수 |
| 2 | ready 태스크를 wave 로 dispatch(겹치지 않으면 한 메시지로 함께) → receipt → 커밋 | 프로세스 · irreversible 게이트 · 모델 라우팅 · 구현자 상태 처리 |
| 3 | 전부 끝나면 B·C 를 한 메시지로 동시 dispatch → 사후 대조 → 지적이 있으면 수정 라운드 1회 | end-loaded B/C 산출물 규약 ~ 리뷰어 dispatch 입력 계약 |

- **Phase B·C 는 생략하지 않는다**(trivial 도 같다). 부모의 자체 검토로 대신하지 않는다. 미해결 Critical 을 두고 verify 로 가지 않는다.
- 커밋 직전에 태스크 receipt 를 남긴다(`record-task-done.sh`). 주 세션이 구현자 대신 코드를 고치지 않는다.
- 압축 뒤 이어 갈 때 완료 여부는 기억이 아니라 `.specops/<FID>/receipts/`·`dispatch-log.md`·`reviews/` 로 판정한다.

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 서브에이전트 dispatch 시 지시·컨텍스트 **전체 기록** (`.specops/<FID>/dispatch-log.md`) |
| 2 **문지기** | 파괴적 명령은 서브에이전트에게도 **명시 확인 루틴** 삽입 |
| 3 **깊이** | BLOCKED 상태는 에스컬레이션. 우회 금지 |
| 4 **주권 존중** | 승인받은 계약(AC·spec) 밖의 것은 **묻지 않고 만들지 않는다** — 넘기고 `dev-decisions.md` 로 끝에 보고. 비가역 작업은 반드시 승인 |
| 5 **한계 고백** | 서브에이전트 자체검토 보고를 **독립 검증 없이** 수용 금지 |

## Handoff 기록 (다음 skill 진입 직전 필수)

`verifying-evidence-ko` 호출 직전 `.specops/<FID>/handoffs/implementing.md` 작성 (「아티팩트 구조 규약」 규약 4필드: Decided/Rejected/Risks/Remaining). 특히 Remaining 섹션에 "검증이 필요한 AC story 목록" 명시.

## session-progress append (v0.4-pre P1 신설)

모든 태스크 완료 직후, verifying-evidence-ko 호출 직전에:
```
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /implement DONE "Task 1~N 완료, PASS=N FAIL=0, 커밋 <SHA>..<SHA>"
```

## 다음 skill

모든 태스크 완료 + end-loaded(또는 per-task) B/C 통과 + 최종 리뷰 정책 충족 + session-progress append 후 즉시 호출:

```
Skill: devfsd:verifying-evidence-ko
```

verifying-evidence-ko가 "증거 기반 완료 선언"을 강제한다. 본 implementing-ko는 **verifying-evidence-ko 이외의 다음 스킬을 호출하지 않는다**.
