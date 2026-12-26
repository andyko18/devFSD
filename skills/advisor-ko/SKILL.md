---
name: advisor-ko
description: 기획·분석·설계·개발 중 스스로 확신이 없거나 모르는 지점이 생길 때, 또는 사용자가 결정을 맡기며 불확실함을 드러내거나 판단 근거의 검증을 요청할 때 호출 — 독립된 자문을 받아 단정·합리화·circular 검증을 차단
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.47.0
used_by: using-specops-ko (cross-cutting 상시 — 기획·분석·설계·구현 중 애매성 발생 시 ambient 적용), clarifying-ko · planning-ko · analyzing-ko · verifying-evidence-ko (자문 절차 참조)
user-invocable: false
---

# Advisor 활용 원칙

자문은 **결정한 사람과 다른 눈**에게 묻는 일이다. 단정·합리화·자기-편향 (self-confirmation bias) 을 차단해 specops-ko 의 5 원칙 (특히 원칙 1 투명성 · 원칙 5 한계 고백) 을 강화한다.

**자문 경로는 도구 유무로만 고른다** (날짜·버전·모델로 추측하지 않는다):

| 세션 도구 목록 | 경로 |
|---|---|
| `advisor` 가 있다 | `advisor()` — 아래 원칙 1~4 |
| 없다 | 아래 「advisor 도구가 없을 때」 — 주 세션이 `devfsd:fresh-advisor-ko` 1회 |

**트레이드오프:** 자문은 latency + 토큰 비용을 발생시킨다. 자명한 작업 (typo fix, 단순 rename, 1 줄 변경 등) 은 호출하지 않는다. **애매성 / 미확신 / 결정 갈래** 가 있을 때만 호출.

---

## 원칙 1 — 호출 시점 (When)

**다음 시점에 애매성이 남아 있으면 호출한다.** 자명한 작업은 원칙 4 로 제외한다.

- **substantive work 직전** — 첫 파일 편집·첫 commit·첫 결정 발화 직전
- **task 완료 직전** — 산출물 (spec/plan/evidence 등) durable 하게 저장한 후, 종결 발화 전
- **stuck 상태** — 같은 에러 2 회 이상 / 접근 불일치 / 결과가 가설과 안 맞음
- **접근 변경 고려 시** — 다른 방향 검토 의도 발생 시
- **circular 검증 위험** — 본 세션이 작성한 산출물을 본 세션이 검증하는 패턴 감지 시

---

## 원칙 2 — 단계별 호출 시점 (Where)

| 단계 | skill | 자문 시점 (도구가 없으면 아래 세 조건에 들 때만) | 산출물 반영 |
|---|---|---|---|
| **기획** | `specifying-ko` | spec.md §유형 분류 모호 / NFR 미확신 / YAGNI 경계 모호 | spec.md §N 메모 |
| **분석** | `analyzing-ko` | impact 5 항목 작성 중 외부 영향 범위 모호 / 회귀 위험 미확신 | impact-analysis.md §N 메모 |
| **설계** | `planning-ko` | (이미 강제) bite-sized task 분해 중 의존 관계 모호 | **plan.md §8 자문 기록** (의무) |
| **개발** | `implementing-ko` | 서브에이전트 dispatch 전 task 의도 모호 / DAG 분기 결정 | dispatch-log.md 섹션 |
| **검증** | `verifying-evidence-ko` | structural-only 검증의 circular 위험 감지 시 | evidence.md §자문 기록 |
| **§auto 무인** | `clarifying-ko` · `planning-ko` · `verifying-evidence-ko` | best-guess 자동응답·cap 자동통과 시 고영향 가정 보조 자문 (결정 대행 아님 — 보조 입력) | 가정 근거·dispatch-log·escalations + **ASSUMED 유지(사용자 최종 확인)** |

---

## 원칙 3 — 호출 형식 (How)

**`advisor()` 는 파라미터가 없다.** 호출 시 본 세션의 전체 conversation 이 자동 전송된다 — task 설명, 모든 tool call 과 result, 사고 과정 모두 포함.

**호출 후 처리:**
- advisor 권고를 진지하게 수용. 단순 self-test 통과는 advisor 권고 반박 근거 아님
- empirical 증거 (파일 내용 / 테스트 결과 / 1 차 출처) 가 advisor 와 충돌하면 한 번 더 advisor 호출 (reconcile call) — 단순 swap 금지
- advisor 의 specific 주장을 검증할 때만 추가 도구 호출

**specops-ko 연결:** 원칙 4 주권 (사용자 명시 지시 우선) — advisor 도 1 의견, 사용자 결정 최우선

---

## 원칙 4 — 회피 시점 (When NOT)

**호출하지 않을 때:**
- 단순 lookup (정확한 file path 알고 있음, 단순 grep 결과 확인)
- typo fix / 1 줄 rename / 기계적 변환
- 직전 tool result 가 명확히 다음 행동 지시
- 사용자가 explicit 결정 명시 ("X 로 진행해" 같은 직접 지시)
- 동일 task 에서 advisor 1 회 이상 호출 후 새 정보 없음

**호출 빈도:** 긴 작업에서 1 회 이상 (commit 전 + 종결 직전 권장). 짧은 reactive task 는 0~1 회.

**specops-ko 연결:** 원칙 2 문지기 (회색지대 만들지 말 것 — binary 결정)

---

## 기계 검증 — R-5 실호출 증거 게이트 (20260806)

`## N. 자문 기록`(옛 문서의 `Advisor 협의 기록` 도 같다) 에 **표를 쓰는 것만으로는 통과하지 않는다.** 협의를 **주장**하면 transcript 의 실호출 증거를 요구한다 (`governance-lib.sh:_advisor_exec_evidence`).

| 섹션 상태 | transcript 증거 | R-5 판정 |
|---|---|---|
| `해당 없음` (정직 선언) | 불요 | 통과 — 원칙 5 한계 고백 |
| data row 1+ | `server_tool_use`(name=advisor) ↔ `advisor_tool_result`(비-error) | 통과 |
| data row 1+ | `Agent`(`devfsd:fresh-advisor-ko`) dispatch + 비-error 결과 | 통과 |
| data row 1+ | `critic-ask.sh` 실행 + 의견 수신(`CRITIC: SKIP`·`FAIL` 은 불인정) | 통과 |
| data row 1+ | 없음 | **위반 기록** — 자기발급 면제표 |
| 섹션 부재·빈 섹션 | — | 위반 (기존) |

- advisor 는 서버사이드 도구라 일반 `tool_use`/`tool_result` 가 **아니다** — `server_tool_use`/`advisor_tool_result` 로 기록된다(실측 확인).
- **fail-open**: transcript 부재·jq 실패·content 블록 0건은 판정 불가로 두고 기존 관대 동작 유지.
- 강도는 `Stop` 훅 **warn**(friction-log 기록) — 커밋·PR 을 막지 않는다. advisor 는 비용·latency 트레이드오프가 있어 hard block 대상이 아니다.
- 함의: **자문을 받지 않았으면 표를 쓰지 말고 `해당 없음` + 사유를 쓴다.** dispatch 기록은 물었다는 증거일 뿐 권고를 반영했다는 증거가 아니다 — 채택 여부 칸을 사실대로 적는다.

---

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 skill 적용 |
|---|---|
| 1 **투명성** | 자문 결과를 plan.md §8 또는 spec.md §9 자문 기록에 명시 |
| 2 **문지기** | 자문 시점에 해당하는데 묻지 않음 = 원칙 2 위반 (자명한 작업은 원칙 4 로 제외) |
| 3 **깊이** | advisor 의견과 자체 근거 충돌 시 reconcile call 의무 |
| 4 **주권** | advisor 판단이 사용자 결정과 충돌 시 사용자 개입 요청 |
| 5 **한계 고백** | 자문을 받지 않았으면 "자체검토만" 상태 명시 |

## advisor 도구가 없을 때

Claude Code 의 `advisor` 도구는 2027년 1월에 꺼진다(구독·Console 계정 1월 5일 UTC — 공식 문서). **도구가 없는 것이 정상이다** — 사용자에게 `/advisor` 를 켜라거나 모델을 바꾸라고 안내하지 않는다. 사용자가 계속 쓰고 싶다고 물으면 그때만 사용자 설정의 `CLAUDE_CODE_ENABLE_DEPRECATED_ADVISOR=1`(2.1.353 이상)을 알려 준다.

**부르는 때 — 셋 중 하나일 때만, 사안당 1회.** "작업 시작 전"·"끝내기 전" 이라는 이유로는 부르지 않는다(그 자리는 plan·스펙·코드 리뷰어가 맡는다).

1. **되돌리기 어려운 결정**이 근거 없이 갈린다 — 아키텍처·저장소·프로토콜·데이터 구조·외부 계약
2. **같은 실패가 2회 이상** 이어지거나 결과가 가설과 맞지 않는다
3. 사용자가 판단 근거의 검증이나 다른 의견을 요청했다

**부르는 법** — `Agent`(`subagent_type: devfsd:fresh-advisor-ko`, 포그라운드). 이 대화를 보지 못하므로 프롬프트에 **질문 1개 · 볼 파일 절대경로 · 배제한 방법과 근거(출력 원문)** 를 적는다. **내가 기운 답은 적지 않는다** — 적으면 그 답이 확인되어 돌아온다. 비밀(키·토큰·`.env` 값)은 싣지 않는다.

- **주 세션만** 부른다. 서브에이전트는 불확실한 점을 자기 보고에 적어 부모에게 넘긴다.
- 권고는 1 의견이다. 실행 결과·파일과 충돌하면 다시 부르지 말고 1차 근거를 따르며 이유를 적고, 사용자 결정과 충돌하면 사용자에게 묻는다.
- 실패·미응답이면 다시 부르지 말고 자체검토로 진행하며 원칙 5 로 "자체검토만" 을 적는다.

## 외부 모델 위탁 (선택 — 자동으로 부르지 않는다)

동종 모델 편향이 걱정될 때 **파일 기반 산출물**을 다른 모델에 물을 수 있다. 산출물이 외부 CLI 로 나가므로, 아래 연결 지점의 절차가 시키거나 사용자가 요청할 때만 쓴다 — advisor 가 없다는 이유로 대신 부르지 않는다.

```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/critic-ask.sh "${CLAUDE_PLUGIN_ROOT}"/templates/critic-prompt-plan.md --files .specops/<FID>/plan.md
```

- 한계: 외부 CLI 는 본 세션의 conversation 에 접근할 수 없다(파일 기반만).
- CLI 부재·실패면 `CRITIC: SKIP/FAIL` — chain 을 막지 않고, 자문 증거로도 치지 않는다.
- 연결 지점: planning-ko (plan.md) · requesting-code-review-ko (diff) — 모두 advisory (판정 권한 없음)

## 참조

- `skills/planning-ko/SKILL.md` — `## 8. 자문 기록` 섹션 (이미 강제)
- `agents/fresh-advisor-ko.md` — 도구가 없을 때의 자문 담당 (읽기 전용)
- `skills/using-specops-ko/SKILL.md` — 메타 skill cross-cutting 주입 위치

---

*2026-12-26 · specops-ko 독자 추가 (자문 활용 패턴 · advisor 도구 종료 대응)*
