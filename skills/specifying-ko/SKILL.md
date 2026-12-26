---
name: specifying-ko
description: 기본 경로가 아닌 진입(풀 경로·foundation·batch)에서 기능 신설·컴포넌트 구축·동작 수정 전에 반드시 사용 — 사용자 의도·요구사항·설계를 탐색. 설계 승인 전 어떤 구현 스킬도 호출하지 않는다.
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.46.1
used_by: using-specops-ko, /start, /start-foundation, /start-all, /start-all-auto, /maintain, /promote
user-invocable: false
---

# Engine 스킬 — 아이디어를 설계로 (specifying)

요청을 대화로 정교화해 `.specops/<FID>/` 의 `intent.md`·`spec.md`·`acceptance-criteria.md` 를 만들고 승인을 받는다.

<HARD-GATE>
설계를 제시하고 **사용자가 승인하기 전까지** 어떤 구현 스킬도 호출하지 않는다. 코드 작성 금지, 프로젝트 스캐폴딩 금지, 어떠한 구현 행위도 금지. 이는 **모든** 프로젝트에 적용된다 — 인지된 단순성과 무관하게.

**판정: 대화 게이트 (기계화 불가)** — "사용자가 승인했는가" 는 대화 사실이라 아티팩트가 없다. 다만 **후속 관문이 우회를 좁힌다**: `emit-context` 가 spec.md·acceptance-criteria.md 실재를 요구하고(승인 없이 구현하면 이 산출물이 없다), R-1 이 커밋 전 verify 실행 증거를 요구한다. 승인 자체는 못 잡아도 **승인 없이 만든 코드는 커밋되지 않는다**.
</HARD-GATE>

## 먼저 읽기 (건너뛰지 않는다)

이 파일은 안내와 관문만 담는다. FID 를 만들거나 질문하기 전에 같은 디렉터리 `procedure.md` 를 Read 로 끝까지 읽고(`offset`·`limit` 없이 — `sed`·`grep` 으로 일부만 보지 않는다) 그 절차를 따른다:

`${CLAUDE_PLUGIN_ROOT}/skills/specifying-ko/procedure.md`

**대화가 압축된 뒤 specifying 이 아직 끝나지 않았으면** 그 본문은 대화에 없다. 작업 도중 저절로 압축됐어도 **다음 도구 호출로** 위 파일 전체를 다시 Read 한다 — 요약에 남은 기억으로 진행하지 않는다. 이미 `clarifying-ko` 이후로 넘어갔으면 읽지 않는다.

## 순서와 관문

`procedure.md` 「체크리스트」 0~10 을 순서대로 한다: FID·브랜치 → 맥락 탐색과 분기 판정(args 주석 줄 `entry`·`step`·`split`·`full`·`promoted-from-basic`) → intent → 질문·접근·설계 → 화면(5.5)·인터페이스(5.6) → spec·AC → 전문가 패스(6.5·6.6) → 자체 검토 → 사용자 검토 게이트(모드별 — 아래).

- 분기는 args 의 주석 줄로 정한다(기억이나 요청의 말투로 추론하지 않는다). 기본은 `§일괄`(질문 묶음 1회 · 승인 묶음 1회), `<!-- step: true -->` 면 단계별 확인이다(`batch` 는 `§일괄` 이 아니다).
- **승인받는 곳은 모드마다 다르다**: `§일괄` 정상 경로는 여기서 묻지 않고 `clarifying-ko` 로 넘어가 그 끝에서 승인 묶음을 1회 받는다 · `§일괄` trivial 단축은 여기서 받는다 · `§auto`(무인 · `/start-all` 기본)는 여기서 응답을 기다리지 않는다 · 그 밖(`--step`)은 스펙 검토 응답을 기다린다.
- 압축 뒤 이어 갈 때 어디까지 했는지는 기억이 아니라 `.specops/<FID>/` 의 파일로 판정한다.

## 5원칙 주입 (specops-ko 고유)

질문·제안·설계 제시·문서화 중 다음 원칙을 항상 적용:

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 추천의 **근거**를 템플릿으로 제시. 감정 표현 금지 |
| 2 **문지기** | 모호하거나 위험한 제안(DB 삭제·배포 자동화)은 **명시 확인**. 아니면 진행 거절 |
| 3 **깊이** | 빠른 답보다 정확. "잘 모르겠으면 확인 후 답변드리겠습니다" |
| 4 **주권 존중** | 결정은 사용자가 함. 에이전트는 **옵션 제시** |
| 5 **한계 고백** | 불확실하면 "이 부분은 가정입니다" 명시 |

## Handoff 기록 (다음 skill 진입 직전 필수)

`clarifying-ko` 호출 직전 `.specops/<FID>/handoffs/specifying.md` 작성 (「아티팩트 구조 규약」 규약 4필드: Decided/Rejected/Risks/Remaining).

## 다음 skill

설계 승인 + 사용자 스펙 검토 통과 + handoff.md 기록 후 즉시 호출:

**정상 경로 (§유형 ≠ trivial)**:

```
Skill: devfsd:clarifying-ko
```

본 specifying-ko는 정상 경로에서 **clarifying-ko 이외의 어떤 스킬도 호출하지 않는다**. 다른 경로는 금지.

**신규 trivial 단축 경로 (§유형 = trivial, 사용자 승인 완료 시에만)** — clarify·plan **ceremony 만** 건너뛰고 `devfsd:decomposing-ko` 로 **직행**한다 (인라인 호출 — 이 줄은 primary edge 가 아니라 조건 분기다):

1. **정직한 SKIP 기록** (fake 아님 — 실행이 아니라 생략임을 명시):
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /clarify SKIP "trivial 신규 — clarify ceremony 축약(사용자 승인)"
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /plan SKIP "trivial 신규 — plan ceremony 축약(사용자 승인)"
   ```
2. handoff.md 는 정상 경로와 동일하게 기록.
3. 이후 `devfsd:decomposing-ko` 호출 (clarifying·planning 을 건너뜀). decomposing-ko 는 `§유형=trivial` + `plan.md` 부재를 감지해 spec.md+AC 로 **단일 태스크 tasks.md** 를 경량 생성한다 (Step 1 trivial tolerance).

**화면/IF는 이미 Step 5.5/5.6에서 완료**되어 있어야 한다.

> **teeth 불변**: 이 단축 경로는 decompose·implement·**Phase B/C**·verify·security 를 **건너뛰지 않는다**. 축약되는 것은 오직 **설계 ceremony**(clarify·plan)뿐이다. 화면·IF 제외 금지.
