---
name: planning-ko
description: 스펙·요구사항이 확보된 다단계 작업에서 코드 건드리기 전에 사용 — 구현 플랜을 bite-sized task 단위로 작성
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 3.1.21
used_by: clarifying-ko (chain 진입), decomposing-ko (chain 출구), /start-all (Phase 2 batch plan-review)
user-invocable: false
---

# Engine 스킬 — 구현 플랜 작성 (planning)

## 개요

엔지니어가 **코드베이스 컨텍스트 0이고 안목도 의심스럽다**고 가정하고, 포괄적 구현 플랜을 작성한다. 각 태스크에서 건드릴 파일, 테스트(완성 코드), 구현 명세(시그니처·핵심 로직), 참조할 문서, 테스트 방법까지 모두 문서화. 전체 플랜을 **bite-sized 태스크**로 제공. DRY·YAGNI·TDD·잦은 커밋.

숙련 개발자이지만 **우리 도구 세트나 문제 도메인은 거의 모른다**고 가정. 좋은 테스트 설계도 잘 모른다고 가정.

**시작 시 선언**: "planning-ko 스킬로 구현 플랜을 작성합니다."

**컨텍스트**: 전용 worktree에서 실행 (specifying → clarifying 단계에서 생성됨).

**플랜 저장 경로**: `.specops/<FID>/plan.md`
- 사용자 선호가 있으면 그 경로 우선

- 입력: `.specops/<FID>/intent.md`(있으면) + `spec.md` + `acceptance-criteria.md` — intent 는 "왜", spec 은 "무엇", plan 은 "어떻게"
- 프로세스 입력: spec §1 에 `**프로세스**: P-NNN` 이 있으면 `.specops/memory/process-design.md` 의 그 블록을 읽는다 — **트리거→결과** 흐름이 태스크로 끊김 없이 덮이는지, **예외** 항목마다 실패 테스트가 있는지 확인하고 빠진 것은 태스크로 추가한다. 블록의 화면·API·테이블이 plan 의 파일 구조와 어긋나면 plan 을 맞추거나 불일치를 `## 8` 에 기록한다(process-design.md 자체는 여기서 고치지 않는다)

## 범위 점검

스펙이 여러 독립 서브시스템을 담으면 specifying 단계에서 서브프로젝트 스펙으로 쪼개졌어야 함. 그러지 않았다면 **지금이라도 분해 제안** — 서브시스템별 별도 플랜으로. 각 플랜은 단독으로 **동작하는·테스트 가능한 소프트웨어**를 산출해야 함.

## 파일 구조

태스크 정의 전에, 어떤 파일을 만들고 수정할지 + 각 파일의 책임을 **먼저 매핑**. 여기서 분해 결정이 확정된다.

- 명확한 경계·잘 정의된 인터페이스로 단위 설계. 각 파일은 **하나의 명확한 책임**
- 한 번에 컨텍스트에 담을 수 있는 코드일수록 추론과 편집이 정확. 작고 집중된 파일 선호
- **함께 변하는 파일은 함께 있다**. 기술 계층이 아니라 책임으로 분할
- 기존 코드베이스는 **기존 패턴 따름**. 코드베이스가 대형 파일을 쓰면 일방적 재구조화 금지. 다만 수정 중인 파일이 통제불능이면 분할을 플랜에 포함하는 것도 합당
- 매핑을 마치면 `templates/plan.md` 의 `### 경계 약속` 칸 4개(소유·범위 밖·허용 의존·다시 검토할 조건)를 채운다 — 소유에는 테스트 경로도 백틱으로 적는다

이 구조가 태스크 분해의 근거. 각 태스크는 **독립적으로 의미가 통하는** 자족적 변경을 산출해야 함.

## Bite-Sized 태스크 단위

**각 스텝 = 단일 행동 (2~5분)**:
- "실패 테스트 작성" — 스텝
- "실패 확인 위해 실행" — 스텝
- "최소 구현 작성" — 스텝
- "테스트 통과 확인 실행" — 스텝
- "커밋" — 스텝

## 플랜 문서 헤더

**모든 플랜은 이 헤더로 시작**:

```markdown
# [기능명] 구현 플랜

> **에이전트 워커용**: 필수 하위 스킬 — `devfsd:implementing-ko` (권장) 또는 `devfsd:decomposing-ko` 사용. 스텝은 체크박스 `- [ ]` 문법으로 추적.

**목표**: [한 문장 — 무엇을 만드는가]

**아키텍처**: [2~3 문장 — 접근]

**기술 스택**: [주요 기술·라이브러리]

---
```

## 태스크 구조

````markdown
### Task N: [컴포넌트명]

**파일**:
- 생성: `exact/path/to/file.py`
- 수정: `exact/path/to/existing.py:123-145`
- 테스트: `tests/exact/path/to/test.py`

- [ ] **Step 1: 실패 테스트 작성**

```python
def test_specific_behavior():
    result = function(input)
    assert result == expected
```

- [ ] **Step 2: 실패 확인 실행**

실행: `pytest tests/path/test.py::test_name -v`
예상: FAIL with "function not defined"

- [ ] **Step 3: 최소 구현 작성**

- 파일: `src/path/file.py`
- 시그니처: `def function(input: str) -> int`
- 핵심 로직: 빈 문자열은 0 · 앞뒤 공백은 떼고 센다 · 음수 결과는 없다(하한 0)
- 고정 값: 오류 문구 `"input must be str"` (Step 1 테스트가 그대로 단언)

- [ ] **Step 4: 통과 확인 실행**

실행: `pytest tests/path/test.py::test_name -v`
예상: PASS

- [ ] **Step 5: 커밋**

```bash
git add tests/path/test.py src/path/file.py
git commit -m "feat: 특정 기능 추가"
```
````

## 구현 스텝에는 본문을 쓰지 않는다 (20261112)

**테스트 코드는 완성본, 구현 코드는 명세만** 쓴다. plan 에 구현 본문 전체를 쓰면 같은 코드가 plan → tasks → 구현자 → 리뷰어를 거치며 네 번 읽히고, 구현자는 어차피 실제 파일에 맞춰 다시 쓴다.

- **테스트 스텝(Step 1)** — 종전 그대로 **실행 가능한 완성 코드**. 단언하는 값·픽스처·실행 명령·예상 출력까지 쓴다. 테스트가 계약이다.
- **구현 스텝(Step 3)** — 아래 네 가지만 쓴다. 함수 본문 전체는 쓰지 않는다.
  1. **파일 경로** — 만들거나 고치는 정확한 경로(수정이면 줄 범위).
  2. **시그니처** — 함수·메서드·타입·엔드포인트·CLI 인자의 이름과 형태(입력·반환·오류).
  3. **위험 로직** — 틀리기 쉬운 곳만: 경계 조건(빈 값·0·상한·중복) · 순서가 중요한 처리(마이그레이션 up/down 순서·락·트랜잭션 범위) · 오류 경로 · 보안 검사 · 기존 코드와 맞물리는 지점.
  4. **고정 값** — 테스트가 값으로 단언하는 문자열·상수·키·종료 코드는 **원문 그대로**(구현자가 다르게 쓰면 테스트가 영구 실패한다 — 사전검사 `dangling-lock` 이 이 원문을 plan 에서 찾는다).
- **본문을 그대로 쓰는 예외** — 내용 자체가 계약인 것: DDL·마이그레이션 SQL · 설정/스키마 파일 · 정규식 · 목업에서 옮기는 CSS 토큰 · 명세로 쓰면 코드보다 길어지는 10줄 이하 조각.

**시그니처 + 핵심 로직은 플레이스홀더가 아니다.** 아래 「플레이스홀더 금지」가 막는 것은 *무엇을 만들지 정해지지 않은* 스텝이다 — 시그니처도 위험 로직도 없이 "적절히 구현"이라고만 쓴 스텝이 그것이다. 구현자가 본문을 쓰는 데 필요한 결정(이름·형태·경계·순서·고정 값)이 모두 적혀 있으면 코드 블록이 없어도 완전한 스텝이다.

근거: plan 단계가 36~43분이고(20261112 실측) `tasks.md` 줄의 44~63% 가 `plan.md` 와 완전히 같은 줄이었다(20260809 실측 — 같은 본문이 두 문서에 실린다). 축소 효과 수치는 아직 재지 않았다. 되돌리려면 이 절을 지우고 Step 3 예시를 코드 블록으로 되돌린다.

## 플레이스홀더 금지

각 스텝은 엔지니어가 필요한 **실제 내용**을 담아야 함. 다음은 **플랜 실패** — 절대 쓰지 말 것:

- "TBD", "TODO", "implement later", "fill in details"
- "적절한 에러 처리 추가" / "유효성 검증 추가" / "엣지 케이스 처리"
- "위에 대한 테스트 작성" (실제 테스트 코드 없이)
- "Task N과 유사" (테스트 코드·시그니처를 그 태스크에 다시 적는다 — 엔지니어가 순서와 무관하게 읽을 수 있음)
- 무엇을 할지만 설명하고 **어떻게**를 보여주지 않는 스텝 — 테스트 스텝에 테스트 코드가 없거나, 구현 스텝에 시그니처·위험 로직이 없는 것(위 「구현 스텝에는 본문을 쓰지 않는다」 — 시그니처+핵심 로직을 적은 구현 스텝은 플레이스홀더가 아니다)
- 어떤 태스크에도 정의 없는 타입·함수·메서드 참조

## 기억할 것

- **정확한 파일 경로** 항상
- **테스트는 완성 코드, 구현은 시그니처·위험 로직·고정 값** — 구현 본문 전체를 plan 에 쓰지 않는다
- **정확한 명령과 기대 출력**
- DRY·YAGNI·TDD·잦은 커밋

## 화면 FID — 목업 CSS 이식 (20261109)

이 FID 가 `screens/*.html` 목업이 있는 화면을 구현하면(앱 프론트 파일을 만들거나 고치면) **목업 CSS 이식**을 **첫 태스크**로 둔다: 목업 `<style>` 의 토큰(`:root` 변수)과 공통 컴포넌트 클래스(카드·버튼·입력·표·배지·내비 등)를 앱 전역 CSS(또는 공통 컴포넌트)로 옮기고, 이후 화면 태스크는 그 클래스·토큰을 쓴다. 출력 파일에 앱 전역 CSS 경로를 적는다. Tailwind 앱이면 클래스 대신 토큰을 tailwind 설정으로 옮긴다.

근거: 같은 날 만든 두 앱이 목업 클래스 생존율 8%(stock-mng — 계획서가 12줄짜리 전역 CSS 를 직접 써서 입력·버튼 14/14 가 브라우저 기본 모양)와 91%(media — 계획서가 우연히 "목업 토큰을 합친다" 고 적음)로 갈렸다. 화면 CSS 는 목업이 기준이다 — 최소 구현(YAGNI)으로 줄이지 않는다. 구현 뒤 `check-mock-css.sh` 가 생존율을 잰다(데모 단계 — 경고 전용).

## 자체 검토

완전한 플랜 작성 후, 새 눈으로 스펙과 대조.

**1. 스펙 커버리지**: 스펙의 각 섹션/요구를 훑어보고, 그 요구를 구현하는 태스크를 짚을 수 있는가? 누락 나열.

**2. 플레이스홀더 스캔**: "플레이스홀더 금지" 섹션의 레드 플래그 검색. 수정.

**3. 타입 일관성**: 후반 태스크에서 쓴 타입·메서드 시그니처·속성명이 전반 태스크에서 정의한 것과 일치하는가? Task 3에서 `clearLayers()`였는데 Task 7에서 `clearFullLayers()`라면 버그.

**4. 기존 테스트 승계 스캔**: 이 변경이 **판정 의미**를 바꾸는가? 그렇다면 그 의미를 단언하는 **기존 어서션을 전수 나열**하고 각각 승계/무손상을 명시했는가? 특히 **양성 대조군을 요구하는 어서션**(정상값 존재를 `grep -q` 로 확인하는 형태)은 새 의미에서 표준 픽스처에 양성이 없어 **조용히 깨진다**. 픽스처를 고칠지 단언을 뒤집을지는 **양쪽을 실제로 돌려보고** 정한다 — 추론으로 정하면 틀린다.

**5. 어서션 실행 가능성**: 각 검증 절이 **구조적으로 항상 통과**하지는 않는가? `.gitignore` 로 제외된 경로를 `git diff` 로 검사하거나, 변이 앵커가 실행되지 않는 분기에 있거나, `PATH` 를 통째로 교체해 `bash` 자체를 못 찾는 경우가 실제로 있었다.

**6. 복구 절차 안전성**: 변이 실험의 복구가 **미커밋 구현을 파괴**하지 않는가? `git checkout` 은 커밋 전 작업을 지운다 — `cp` 백업을 쓰고 실험은 커밋 뒤에 한다.

**7. RED 예상 실측**: Step 2 의 예상 출력을 **추론으로 쓰지 않았는가?** 예상이 실제와 다르면 구현자가 절차에서 막힌다.

**8. 최소 태스크**: 각 태스크에 rung 순서로 질문: 존재 필요(YAGNI)? · 기존 헬퍼·유틸 재사용? · stdlib? · 네이티브 기능? · 설치된 의존성? 과잉 태스크 제거. 검증·에러·보안 절차는 제거 대상 아님.

> **4~7은 판정 질문이다 — plan 본문에 답을 길게 쓰지 말 것.** 해당 없으면 "해당 없음" 한 줄이면 된다. 이 검토의 목적은 **리뷰 재dispatch 비용 절감**인데 답이 길어지면 리뷰 대상이 늘어 **역효과**다.
>
> 근거(20260808 실측): plan-reviewer 1회차 판정이 **FAIL 3/3**, 토큰 **525k**(서브에이전트의 52%). 그중 두 건의 Critical 이 **항목 4와 동일 클래스**였다.

이슈 발견 시 인라인 수정. 자체 체크리스트는 재실행 불필요 — 수정 후 아래 독립 검증으로 진행. 스펙 요구에 태스크가 없으면 **태스크 추가**.

## 독립 리뷰 (plan-reviewer 서브에이전트)

### [§batch 분기] plan-reviewer DEFER (Phase 2 batch 1회)

`grep -qE '^\*\*§batch\*\*:' .specops/<FID>/spec.md` 가 맞으면(`/start-all` Phase 1) **plan-reviewer 를 dispatch 하지 않는다** — 같은 디렉터리 `batch-defer.md` 를 Read 하고 그 절차(DEFERRED 기록 · critic 미호출 · decomposing 직행)를 따른다. 아래 절들은 비-batch 전용이다.

### dispatch 직전 사전검사 (필수 — 20260809)

`plan-reviewer` 를 부르기 **전에** 실행한다:

```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-plan-predispatch.sh <FID>
```

- **rc=0** (`PREDISPATCH: OK` 또는 `SKIP`) → 아래 dispatch 진행
- **rc=1** → 지적대로 `plan.md` 를 수정하고 **재실행**해 통과시킨 뒤 dispatch

**근거**: plan-reviewer **1회차 FAIL 이 5/5** 이고 재dispatch 1회가 **+62~91k 토큰**이다. 검사기는 그 FAIL 을 만든 결함 중 **기계 판별 가능한 3클래스**만 본다 — ① 잠글 문자열이 repo 에도 plan 구현부에도 없어 어서션이 영구 FAIL ② propagation 레코드가 파서 스키마(`.edges[].path`)와 달라 잠금이 무음 사망 ③ Step 2 가 "이미 통과한다"고 단정하면서 실측 근거가 없음.

> **리뷰어를 대체하지 않는다** — 왕복만 줄인다. 판별이 애매하면 **통과**시키므로(미탐 선택) 놓친 것은 plan-reviewer 가 여전히 잡는다. 실 코퍼스 28건 오탐 **0**.

### 경계 대조 입력 (경고 전용 — 20261015)

사전검사 통과 뒤, plan-reviewer 를 부르기 **전에** 실행한다:

```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-plan-boundary.sh <FID> > .specops/<FID>/plan-boundary.txt 2>&1
```

- **종료 코드와 무관하게 진행한다** — 0(판정 완료·경고 포함·SKIP)도 2(판정 불가 항목 있음)도 막지 않는다. 출력은 plan-reviewer 가 `## 경계 대조` 에서 읽는다(Minor 로만).
- 출력 줄: `[경고]`(경계 약속 절·칸) · `[소유 밖] <경로>`(파일 구조 목록이 소유 경로 밖) · `RULE <ID> …`(파일이 닿는 헌법 구조 규칙) · `[판정 불가] …`(없는 것이 아니라 확인하지 못한 것).

### 전문가 패스 (DB·구조·API·보안·테스트 — 발동 판단은 여기서, 절차는 보조 파일)

경계 대조 뒤, plan-reviewer 를 부르기 **전에** 다섯 패스의 발동을 판단한다. `§batch` 는 다섯 패스 모두 미적용(기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다. 판단이 서지 않으면 부른다.

| 패스 | 발동 — plan §2 파일 구조·태스크가 이것을 만들거나 바꾸면 | 에이전트 |
|---|---|---|
| DB | 마이그레이션·SQL·스키마·ORM 모델·`data-model.md`·upsert·대량 적재·테스트 DB fixture (작은 변경이고 DDL·`data-model.md` 변경이 없으면 생략) | `devfsd:db-designer-ko` |
| 구조 | 새 폴더·모듈·계층 · 새 의존 방향 · spec 의 새 도메인 개념(엔티티·상태) | `devfsd:arch-designer-ko` |
| API | 엔드포인트 추가·변경·삭제 · 라우트·컨트롤러·GraphQL 스키마 파일 | `devfsd:api-designer-ko` |
| 보안 | 인증·인가·세션 · 외부 입력 경계(업로드·웹훅·외부 URL·LLM 호출) · 개인정보 필드 — 먼저 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-security-design.sh <FID>` 1회, `[승인 대상]` 줄이 있으면 발동 | `devfsd:security-designer-ko` |
| 테스트 | 테스트 파일(`test_*.py`·`*_test.py`·`*.test.*`·`*.spec.*`·`tests/`·`__tests__/`·`scripts/tests/`) | `devfsd:test-designer-ko` |

- **하나라도 발동하면 dispatch 전에** 같은 디렉터리 `expert-passes.md` 를 Read 하고 그 절차(입력 경로·반영·`## 반영` 줄·모델 불가·dispatch-log 기록·병렬 실행 규칙)를 따른다. 발동한 패스는 plan-reviewer 1회차와 **같은 메시지**에서 함께 dispatch 한다(아래 「1회차 동시 dispatch」).
- 발동하지 않은 패스는 dispatch-log 에 `| <N> | <ISO-8601> | <db|arch|api|security|test>-expert | - | SKIP | <표면 없음 사유> |` 1행을 남긴다(결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 구현 증거로 읽는다).

### 1회차 동시 dispatch (테스트 전문가 ∥ plan-reviewer — 20261109)

비-batch 에서 plan-reviewer 1회차를 부를 때 **항상** 적용한다(20261112 — 종전엔 테스트 전문가 패스가 발동할 때만이었고, DB·구조·API·보안 패스는 그 앞에서 따로 한 번 돌았다). 종전엔 테스트 전문가 → 반영 → 리뷰 1회차 → 반영 → 2회차가 모두 직렬이라, plan 79분 가운데 리뷰 1회차와 그 반영이 통째로 대기였다(실측 20261105-specops-root-unify: 작성+테스트 전문가 약 34분 · 1회차+반영 약 19분 · 2회차+반영 약 23분, 리뷰어 자체는 중앙값 7분).

1. 사전검사·경계 대조를 통과한 plan.md 로, 발동한 전문가 패스(DB·구조·API·보안·테스트)와 plan-reviewer 1회차를 **한 메시지의 `Agent` 호출 2개**(아래 「이해 검사」를 더하면 3개) 이상으로 함께 보낸다(전문가가 하나도 발동하지 않으면 plan-reviewer 와 이해 검사만) — 입력은 각 절 dispatch 줄 그대로, **둘 다 같은 plan.md** 다(서로의 반영 전). dispatch-log 에 `| <N> | <ISO-8601> | test-review-parallel | - | 동시 dispatch | test-designer-ko · plan-reviewer-ko(1회차) |` 1행(함께 보낸 에이전트를 비고 칸에 적는다).
2. 모두 돌아오면 **둘의 지적을 한 번에 plan.md 에 반영**한다(DB → 구조 → API → 보안 → 테스트 전문가 절의 반영 규칙 + 리뷰 지적 수정). 같은 자리를 다르게 고치라면 하나로 합쳐 쓰고, 맞서면 리뷰어 Critical 을 우선하고 다른 쪽을 `기각(근거)` 으로 적는다. 반영 뒤 사전검사·경계 대조를 1회 다시 돌린다. **기다리는 동안 먼저 돌아온 산출(`experts/*.md`)을 읽고 반영·기각을 정해 그 파일 끝 `## 반영` 줄까지 미리 쓴다**(`plan.md` 는 건드리지 않는다 — 다른 에이전트가 아직 그 파일을 읽는 중이다. 모두 돌아오면 정해 둔 것을 한 번에 적용하고, 다른 지적과 겹쳐 고치는 자리가 달라지면 그 `## 반영` 줄을 맞춘다). **`plan.md` 는 고칠 자리만 Edit 로 고친다 — 문서 전체를 다시 Write 하지 않는다**(실측: 수천 줄 plan 전문 재작성 1회가 출력 약 5만 토큰·3~4분. 자리를 못 찾거나 구조가 바뀌는 큰 개정만 예외).
3. 2회차 — **1회차에 Critical 이 있을 때만** 부른다. 판정은 눈으로 세지 않는다: 1회차 반환 전문을 `.specops/<FID>/plan-review.md` 에 저장하고 `grep -qE '^Critical:[[:space:]]*0([^0-9]|$)' .specops/<FID>/plan-review.md` 가 맞으면 Critical=0 이다(`Critical:` 줄이 없거나 형식이 다르면 Critical 이 있는 것으로 본다). Critical=0 이면 — 판정 줄이 `FAIL`(Important 만)이어도, 전문가·이해 검사 반영으로 plan.md 가 바뀌었어도 — Important 를 모두 반영하고 **2회차 없이 진행**한다. 반영할 수 없는 Important(spec·AC 를 바꿔야 하거나 사용자가 골라야 한다)가 하나라도 있으면 진행하지 않고 사용자에게 묻는다. Critical≥1 이면 고친 뒤 2회차를 부른다.
4. cap — 2회차가 다시 Critical 을 내면 아래 「cap 초과」 처리다. 2회차가 Important 만 남기면 반영하고 진행한다(3회차 없음).

근거(과거 161 FID 실측): plan 리뷰는 FID 당 평균 1.9회였다 — Important 1건으로도 FAIL 이었고 전문가 반영이 2회차를 의무화했다. 1회차 Critical 합 72건 · 2회차 Critical 합 14건. 되돌리려면 이 절 3 을 "반영으로 plan.md 가 바뀌었으면 2회차를 부른다" 로 되돌린다.

**전문가·리뷰어 실행 예산 (20261112)**: 이 절에서 보내는 dispatch 프롬프트(전문가 패스·plan-reviewer·이해 검사)마다 실행 상한을 **숫자로** 적는다 — 「실측(명령 실행)은 판정을 바꾸는 주장에만, **긴 명령(테스트 스위트·빌드·서버 기동) 실행은 2회 이내**, 전체 스위트(`run-all.sh` 류)는 실행하지 않는다. 파일 읽기·`grep`·`bash -n` 은 세지 않는다. 상한 때문에 확인하지 못한 주장은 `[검증 불가]` 로 적는다(추측 Critical 금지 규칙 그대로)」. `implementing-ko` 「리뷰어 실행 예산」의 lite·standard 상한을 plan 단계로 넓힌 것이다. 위험 프로파일은 decomposing 에서 계산되므로 plan 단계에서는 **보안 전문가 패스가 발동한 FID**(`check-security-design.sh` 의 `[승인 대상]`)를 strict 로 보고 상한을 적지 않는다. 부모는 에이전트 계약(`agents/*.md`) 밖의 점검을 프롬프트에 **추가하지 않는다**. 수치는 Phase B 상한(2회)을 옮긴 기본값이다 — plan 단계 실측으로 고친다.

**읽기 규칙도 같은 프롬프트에 싣는다 (20261114)**: 큰 문서(plan.md·spec.md)는 절 단위(offset/limit)로 읽고 같은 문서를 통째로 두 번 읽지 않는다 — 한 번은 끝까지 읽는다(각 에이전트 정의의 「읽기 상한」). 하류 실측에서 계획 리뷰어·테스트 전문가 1회가 같은 plan.md(최대 100KB)를 통째로 반복 읽어 맥락이 약 480K 까지 갔다.

**하위 단계 기록** (어디서 시간이 쓰이는지 다음 FID 부터 재기 위해 — `stage-timing.sh` 가 그대로 집계한다): plan 단계 안에서 아래 3줄을 남긴다. 결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다(재개 판독기가 구현 증거로 읽는다).
- 자체 검토 직후: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /plan-draft 완료 "plan.md 초안 + 자체 검토"`
- 전문가 반영 직후(발동한 패스가 있을 때): `… <FID> /plan-expert 완료 "전문가 반영 (<패스 목록>)"`
- 리뷰 회차마다: `… <FID> /plan-review 완료 "<N>회차 <PASS|FAIL> · Critical <n> · Important <n>"`

### 이해 검사 (comprehension-reviewer — 처음 읽는 독자, 20261111)

비-batch 에서 plan-reviewer **1회차**를 부를 때마다 — 테스트 전문가 패스가 발동했든 아니든 — 같은 메시지의 `Agent` 호출에 `devfsd:comprehension-reviewer-ko` 를 **하나 더** 넣는다(순차 추가 금지 — 이해 검사가 plan 시간을 늘리지 않게 한다).

- **입력**: 경로만 — `.specops/<FID>/spec.md` · `acceptance-criteria.md` · `plan.md`. 코드·memory·intent 는 주지 않는다.
- **제외**: `§batch`(plan-reviewer DEFER)·`§유형: trivial`·promote(`promote-fid`)·foundation 은 부르지 않고 기록 행도 남기지 않는다. 2회차에는 부르지 않는다.
- **판정 불변**: 지적은 모두 Minor 경고다. `PLAN-REVIEW-RESULT`·cap 계산·외부 critic 입력에 넣지 않는다.
- **저장·반영**: 돌아온 보고 전문을 부모가 `.specops/<FID>/experts/comprehension.md` 로 저장하고, plan-reviewer 지적과 한 번에 반영한다. 지적마다 같은 파일 끝 `## 반영` 에 `반영(plan §/Task N)` · `이월(spec·AC 는 읽기 전용 — 사용자 확인 필요)` · `기각(근거)` 중 1줄을 적는다. `[이해 불가]`·`[오독 위험]` 은 문서를 고쳐 반영하고, "작성자는 안다"·"맥락상 명확하다" 는 기각 사유가 될 수 없다. 이 반영만으로는 plan-reviewer 2회차를 부르지 않는다(2회차는 위 「1회차 동시 dispatch」 3번 — 1회차 Critical 이 있을 때만).
- **모델 불가·산출 없음**: sonnet 을 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(부모가 대신 검토하지 않는다). 보고가 없으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | comprehension | comprehension-reviewer-ko | 산출 없음 | - |` 를 남기고 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 dispatch-log 전체에서 `DONE`·`IMPL` 을 구현 증거로 읽으므로, 비고 칸에도 `COMPREHENSION-RESULT` 줄을 옮겨 적지 않는다): dispatch-log 에 `| <N> | <ISO-8601> | comprehension | comprehension-reviewer-ko | 반영 | experts/comprehension.md (지적 N · 반영 N · 이월 N · 기각 N) |`. 단계 칸이 `comprehension` 이라 `review-cost.sh` 의 plan-reviewer 라운드 집계(단계 칸에 `plan-reviewer` 를 포함한 행만)에 섞이지 않는다.

### 비-batch — plan-reviewer dispatch

**작은 변경 생략 (20261117)**: 작은 변경(구현 파일 5개 이하 — `decomposing-ko` 「작은 변경은 묶는다」 와 같은 기준)이고 **전문가 패스(DB·구조·API·보안·테스트)가 하나도 발동하지 않았으면**(문서·설정만 바꾸는 경우) plan-reviewer·이해 검사를 부르지 않고 자체 검토만으로 `## 실행 전환` 한다. dispatch-log 에 `| <N> | <ISO-8601> | plan-reviewer | - | SKIP | 작은 변경 · 전문가 패스 없음 |` 1행. 테스트·DB·API·보안·새 구조 중 하나라도 걸리면 작아도 부른다(1회차 Critical 합 72건 — 가장 큰 안전망이라 좁게만 연다). 이 SKIP 은 `§batch` DEFER 와 다르다 — 외부 critic 도 부르지 않는다.

자체 검토 통과 후 `devfsd:plan-reviewer-ko` 서브에이전트를 dispatch해 plan.md를 독립 검증한다. 이 리뷰어는 **spec 대조 2관점(스펙 커버리지·스펙 정합) + 엔지니어링 4관점(TDD·플레이스홀더·파일경계·타입일관성)** 6관점을 fresh 시각으로 수행한다 (구 general-purpose Plan Document Reviewer 의 spec 대조 역할을 전용 Evaluator 로 흡수 — 20260723, dispatch 1회로 단일화).

**dispatch:** `Agent` 도구, `subagent_type: "devfsd:plan-reviewer-ko"`
입력: `.specops/<FID>/spec.md`(요구 원본) + `.specops/<FID>/plan.md`(검토 대상) + `.specops/<FID>/plan-boundary.txt`(경계 대조 입력) 경로 (1회차에는 위 「이해 검사」 의 에이전트를 같은 메시지에 더한다 — 테스트 전문가 패스 발동 여부와 무관)

**판정 처리 (cap=2):**

`PLAN-REVIEW-RESULT: FAIL` 이고 **Critical≥1** 이면 **HARD GATE 발동**: decomposing-ko 진입 차단 + plan.md 수정 → 2회차. Critical=0(Important 만)인 FAIL 은 반영 후 진행한다(위 「1회차 동시 dispatch」 3번의 기계 판정).

| 결과 | 처리 |
|---|---|
| `PLAN-REVIEW-RESULT: PASS` | `## 실행 전환` 진행 (decomposing-ko 허용) |
| `PLAN-REVIEW-RESULT: FAIL` · Critical=0 (1회차·2회차 공통) | Important 를 모두 반영하고 진행 — 재dispatch 없음. 반영 불가 Important 가 있으면 사용자에게 묻는다 |
| `PLAN-REVIEW-RESULT: FAIL` · Critical≥1 (1회차) | **decomposing-ko 진입 차단** — 이슈 목록 기반 plan.md 수정 → 재dispatch (1회 허용) |
| `PLAN-REVIEW-RESULT: FAIL` · Critical≥1 (2회차) | 아래 「cap 초과」 → `cap-exceed.md` |

**cap 초과** (2회차도 `PLAN-REVIEW-RESULT: FAIL` · Critical≥1): 반환 전문을 `.specops/<FID>/plan-review.md` 에 저장하고, 같은 디렉터리 `cap-exceed.md` 를 Read 해 그 판정(단일 대화형 · `§auto` — 둘 다 `grep -qE '^Critical:[[:space:]]*0([^0-9]|$)'` 기계 판정, 눈으로 세지 않는다)을 따른다. Critical≥1 이면 무인이라도 `HARD-GATE` 로 멈춘다.

**Evaluator 모델 불가 fallback (P1 — 20260718)**: `plan-reviewer-ko`(opus 고정)도 모델 불가(한도·접근) 시 dispatch 가 실패한다. 이때 **부모 self-review 로 후퇴 금지** — 같은 `plan-reviewer-ko` 를 **독립 서브에이전트로 가용 모델 override 재dispatch**(Agent `model` 인자)해 Generator↔Evaluator 분리를 보존한다. dispatch-log 에 `plan-reviewer-ko (모델 fallback: <지정 모델> 불가 → <모델>)` 기록. 상세 규약은 `skills/implementing-ko/SKILL.md` "Evaluator 모델 불가 fallback" 참조(동일 원칙).

**dispatch-log.md 기록** (`.specops/<FID>/dispatch-log.md` — 부재 시 `templates/dispatch-log.md` 복사):

| <N> | <ISO-8601> | plan-reviewer | plan-reviewer-ko | PASS\|FAIL | - |

### 외부 critic 병행 (advisory — multimodel-critic)

비-batch 에서 plan-reviewer **최종 PASS 직후**(cap 초과 자동통과 포함) 1회 — 같은 디렉터리 `external-critic.md` 를 Read 하고 그 절차(`critic-ask.sh` · plan.md §8 기재 · 판정 권한 없음)를 따른다. FAIL 루프 중·`§batch` per-FR 에는 부르지 않는다.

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

## plan.md 필수 섹션

plan.md 작성 시 `templates/plan.md` 구조를 **정확히** 따른다. 특히 아래 두 섹션은 **반드시** 포함:

1. **`## 7. 자체 검토 (5원칙 체크리스트)`** — 체크리스트 4항목 모두 기재
2. **`## 8. Advisor 협의 기록`** — advisor() 호출 내역 또는 "해당 없음 — 본 plan 작성 중 불확실 지점 없음"

`## 8. Advisor 협의 기록` 부재 시 R-5 거버넌스 규칙이 트리거된다. 반드시 작성할 것.

## 참조

- `templates/plan.md` — 작성 포맷 (**정확히 따를 것**, 특히 §8 Advisor 협의 기록 섹션)
- `templates/tasks.md` — 태스크 분해 포맷
- `docs/harness-principles.md` 「아티팩트 구조 규약」 — .specops/<FID>/ 아티팩트 경로 규약
- `skills/karpathy-ko/SKILL.md` — Think·Simplicity·Surgical·Goal 4원칙 (cross-cutting)

## 공유 유틸 창발 중복 경고 (P2 — 20260718 test2 회고)

foundation-manifest 는 **사전 선언된** 공통부 재사용만 게이트한다 — 그런데 **여러 형제 FID 가 각자 만드는 유틸이 창발적으로 중복**되는 건 못 잡는다(전방 계약 ≠ 후방 탐지). test2 실측: `mask_block_comments`·`PRUNE`/`ANALYZE_EXT` 리터럴이 **4~5 FID 에 복제**돼 "sysprobe-lib 승격" backlog 가 반복 발생했다.

**plan 작성 시 판별**: 이 플랜의 태스크가 **재사용 가능한 유틸리티**(파싱 헬퍼·공유 상수·전처리 함수 등 — 이 기능 고유 로직이 아니라 형제 기능도 쓸 만한 것)를 만드는가?

- **그렇다** → 그 로직을 **공통 lib**(예: `<project>/lib` · foundation 모듈)에 배치하도록 플랜에 명시하고, `.specops/memory/foundation-manifest.md` 에 등재 후보로 기재한다. per-FID 인라인 복제 금지.
- **판단 애매** → plan.md 에 `공유후보: <유틸명> (창발 중복 리스크)` 1줄 기록 → 리뷰·후속 FID 가 인지. **advisor 자문 권장**(조기 분리 가치 — test2 learning: advisor 가 '조합 vs 재구현' 조기 포착).

**하드 게이트 아님** — 판단 도구다. 목적은 "3번째 복제가 생기기 전에 승격"이지 차단이 아니다.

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
