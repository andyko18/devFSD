---
name: verifying-evidence-ko
description: 작업이 완료·수정·통과됐다고 주장하기 직전, 커밋·PR 생성 전 반드시 사용 — 검증 명령을 실행하고 출력을 확인한 뒤에만 성공 주장 허용
layer: 2
discipline: true
reference_upstream: specops-ko 독자 추가
specops_version: 5.45.0
used_by: implementing-ko (chain 진입), requesting-code-review-ko (chain 출구)
user-invocable: false
---

# Engine 스킬 — 증거 기반 검증 (verifying-evidence)

## 개요

검증하지 않은 완료 주장은 틀린 결과를 완료로 둔갑시킨다. 주장 전에 증거를 먼저 만든다.

## 철칙

```
NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE
새 검증 증거 없이 완료 주장 금지
```

본 메시지에서 검증 명령을 실행하지 않았다면 **통과한다고 주장할 수 없다**.

## 먼저 읽기 (건너뛰지 않는다)

이 파일은 안내와 관문만 담는다. 검증 명령을 실행하기 전에 같은 디렉터리 `procedure.md` 를 Read 로 끝까지 읽고(`offset`·`limit` 없이 — `sed`·`grep` 으로 일부만 보지 않는다) 그 절차를 따른다:

`${CLAUDE_PLUGIN_ROOT}/skills/verifying-evidence-ko/procedure.md`

**대화가 압축된 뒤 검증이 아직 끝나지 않았으면** 그 본문은 대화에 없다. 작업 도중 저절로 압축됐어도 **다음 도구 호출로** 위 파일 전체를 다시 Read 한다 — 요약에 남은 기억으로 진행하지 않는다. 이미 다음 게이트 이후로 넘어갔으면 읽지 않는다.

## 순서와 관문

`procedure.md` 「검증 체크리스트」 를 실제로 실행한다: `run-verification.sh <FID>` → 전체 스위트 신선도 → 스펙·RED 증거·설계 동기화 → 자동 점검 결과 → `evidence.md`.

- `VERIFY: PASS` 만 통과다. `NOT_RUN`·`FAIL` 과 빈 출력은 통과가 아니고, `PARTIAL` 은 수동 검증이 더 필요하다(`runner-detail.md`).
- FAIL 이 있으면 fix 를 dispatch 하기 전에 같은 디렉터리 `fix-loop.md` 를 Read 한다.

## 레드 플래그 — 중단

- 검증 명령을 실행하지 않은 채 통과·완료·수정됨을 말하려 한다("should"·"probably" 로 완곡하게 말하는 경우 포함)
- 검증 없이 커밋·푸시·PR 을 하려 한다
- 에이전트의 성공 보고나 부분 검증(일부 테스트·린터만)을 전체 검증 대신 쓰려 한다
- "이번만"·"지쳤다" 같은 이유로 게이트를 건너뛰려 한다

## 합리화 차단표

| 변명 | 실제 |
|---|---|
| "이제 동작할 것" | 검증을 **실행**하라 |
| "확신한다" | 확신 ≠ 증거 |
| "이번만" | 예외 없음 |
| "린터 통과" | 린터 ≠ 컴파일러 |
| "에이전트가 성공했다 함" | **독립 검증** |
| "지쳤다" | 피로 ≠ 변명 |
| "부분 검사로 충분" | 부분은 아무것도 증명 못 함 |
| "출력이 비었으니 없다/0이다" | 필터·가공으로 빈 출력은 부재와 구별되지 않는다 — **재확인** |
| "다른 단어라 규칙 무관" | **문구가 아니라 정신** |

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 검증 명령과 출력을 **`evidence.md`에 전문 기록**. 요약 금지 |
| 2 **문지기** | 증거 없는 완료 주장은 **즉시 반려**. "거의" 불가 |
| 3 **깊이** | 부분 검증은 부분만 증명. 누락된 검증 항목을 **나열** |
| 4 **주권 존중** | 사용자가 "통과했다고 하자"는 주장에도 반드시 증거 요구 |
| 5 **한계 고백** | 검증할 수 없는 항목은 "검증 불가" 라벨 + 이유 |

## session-progress append (v0.4-pre P1 신설)

evidence.md 작성 + 모든 검증 PASS 직후, 다음 skill 호출 직전에:
```
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /verify PASS "evidence.md, AC N/N"
```

검증 실패 + fix_loop 상한 초과 시 (BLOCK):
```
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /verify BLOCK "evidence.md (AC-X 미충족), fix_loop=3/3 초과 — HARD GATE"
```

## 다음 skill

모든 검증 항목 PASS + verify-loop.md 삭제 + session-progress append 후:

**1. 리뷰 단계 통과 기록** — `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/review-skip-pass.sh <FID>` 를 실행한다.
- rc 0 (`review-skip-pass: OK`)이면 requesting·receiving-code-review-ko 를 **호출하지 않고** 2 로 간다 — 두 단계가 남기던 산출물(review-skip.md·session-progress 두 줄)을 스크립트가 이미 남겼다.
- rc 1 이면(per-task·§batch·리포트 누락·review-skip.md/review-request.md 기존재 등) 아래 기본 경로다 — `devfsd:requesting-code-review-ko` 를 호출한다(그 skill 이 receiving → security 로 이어 간다).
- 판정이 애매하면 rc 1 로 본다.

> 종전엔 requesting·receiving-code-review-ko 가 chain 의 고정 단계였다. end-loaded B/C 가 FID 전체 diff 를 이미 리뷰하므로 20261112 에 고정 단계에서 뺐다(10월 이후 두 skill 의 실제 실행 0건 — 전부 위 스크립트가 통과시켰다). per-task·§batch 는 rc 1 로 종전 경로를 그대로 탄다.

**2. 게이트 사전 판정** — `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/gate-preflight.sh <FID>` 를 한 번 실행하고 출력의 `NEXT:` 줄의 skill 을 호출한다.
- 스크립트는 보안·통합·성능 게이트 가운데 표면이 분명히 없는 것만 SKIP 으로 판정해 evidence.md 와 session-progress 에 근거(spec 절·줄 인용)와 함께 기록한다 — SKIP 으로 기록된 게이트의 skill 은 **호출하지 않는다**.
- `NEXT: performance-test-ko` 는 성능 게이트가 SKIP 이어도 나온다(그 skill 이 PR 생성 게이트를 담고 있다). rc 1 이면(판정 불가) 아무것도 기록되지 않았다 — 아래 기본 경로대로 `devfsd:security-review-ko` 부터 차례로 호출한다.
- 스크립트 출력에 없는 SKIP 을 직접 써넣지 않는다.

기본 경로 — 즉시 호출:

```
Skill: devfsd:security-review-ko
```

본 verifying-evidence-ko는 정상 chain 전진 시 **security-review-ko 이외의 다음 스킬을 호출하지 않는다** (예외: 위 1 의 rc 1 → requesting-code-review-ko, 위 2 의 `NEXT:` 가 가리키는 integration-test-ko·performance-test-ko, 아래 fix_loop 상한 초과 복구).

fix_loop 상한(3회) 초과 시: `devfsd:systematic-debugging-ko` 호출 (근본 원인 분석 후 chain 복귀).
