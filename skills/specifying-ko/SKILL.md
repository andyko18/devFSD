---
name: specifying-ko
description: 모든 창작 작업 전에 반드시 사용 — 기능 신설·컴포넌트 구축·동작 수정 전 사용자 의도·요구사항·설계를 탐색. 설계 승인 전 어떤 구현 스킬도 호출하지 않는다.
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 3.1.21
used_by: using-specops-ko, /start, /start-foundation, /start-all, /start-all-auto, /maintain, /promote
user-invocable: false
---

# Engine 스킬 — 아이디어를 설계로 (specifying)

아이디어를 자연스러운 대화로 완성된 설계·스펙으로 탈바꿈시킨다. 현재 프로젝트 맥락을 먼저 이해한 뒤, 아이디어를 정교화하는 질문을 **한 번에 하나씩** 던진다. 무엇을 만들지 이해되면 설계를 제시하고 사용자 승인을 받는다.

<HARD-GATE>
설계를 제시하고 **사용자가 승인하기 전까지** 어떤 구현 스킬도 호출하지 않는다. 코드 작성 금지, 프로젝트 스캐폴딩 금지, 어떠한 구현 행위도 금지. 이는 **모든** 프로젝트에 적용된다 — 인지된 단순성과 무관하게.

**판정: 대화 게이트 (기계화 불가)** — "사용자가 승인했는가" 는 대화 사실이라 아티팩트가 없다. 다만 **후속 관문이 우회를 좁힌다**: `emit-context` 가 spec.md·acceptance-criteria.md 실재를 요구하고(승인 없이 구현하면 이 산출물이 없다), R-1 이 커밋 전 verify 실행 증거를 요구한다. 승인 자체는 못 잡아도 **승인 없이 만든 코드는 커밋되지 않는다**.
</HARD-GATE>

## 안티패턴: "너무 간단해서 설계 불필요"

할 일 목록, 단일 함수 유틸, 설정 변경 — 전부 이 프로세스를 거친다. "간단한" 프로젝트가 **점검되지 않은 가정**으로 가장 많은 낭비를 만든다. 설계는 짧아도 된다(정말 단순하면 몇 문장). 하지만 **반드시 제시하고 승인**받는다.

## 체크리스트

다음 각 항목을 순서대로 태스크로 만들어 완료한다:

0. **[신규 분기] FID 생성 + 브랜치 생성** — args에서 슬러그를 추출해 FID를 결정하고, 디렉토리와 feat 브랜치를 함께 생성한다.

   ```bash
   # FID 결정 (날짜 + 기능 설명 슬러그)
   # 슬러그 규칙: 소문자 kebab-case, 영숫자+하이픈만, 최대 40자(초과 시 의미 단위로 절단),
   #   추출 불가(빈값·특수문자만·이모지) 시 fallback `feature-<HHMM>` 사용 — trailing dash 금지
   #   args 의 주석 줄(`<!-- step: true -->` 등)은 슬러그에서 뺀다
   FID="YYYYMMDD-<slug>"
   mkdir -p .specops/$FID
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/git-branch-create.sh $FID
   # 단계 소요 측정의 기준점 — 실패해도 chain 을 막지 않는다(graceful).
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/record-metric.sh --fid $FID --phase fid-start >/dev/null 2>&1 || true
   ```

   기존 `.specops/<FID>/` 디렉토리가 있으면 (유지보수 분기 재진입) 스킵.
   [유지보수 분기]는 analyzing-ko Step 0이 브랜치 생성을 담당하므로 본 스텝 적용 제외.

   **[승격 진입]**: args 주석 줄에 `<!-- promoted-from-basic: <FID> -->` 가 있으면(기본 경로에서 올라온 FID) 본 스텝을 생략하고 같은 디렉터리 `basic-promote.md` 를 Read 해 따른다.

   **[batch 분기]**: args 첫 줄이 `<!-- entry: batch -->` 이면 → `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/git-branch-create.sh` **호출 금지** (브랜치는 `/start-all` 오케스트레이터가 이미 생성). 둘째 줄 `<!-- batch-id: <id> -->` 에서 batch-id를 추출해 Step 6에서 `**§batch**: <id>` 라벨 기재에 사용.

1. **프로젝트 맥락 탐색** — 파일·문서·최근 커밋 확인
   - 프로젝트 루트 `DESIGN.md` 존재 확인 (`ls DESIGN.md`)
     → **있으면**: 생성하는 `spec.md` §참조에 "`DESIGN.md` 디자인 시스템 준수" 포함
     → **없으면**: UI 컴포넌트 포함 기능이면 (HTML/CSS/React/Vue 등 시각 렌더링 포함) `/init-project` 실행 안내 (Phase 6 에서 DESIGN.md 생성)
   - 프로젝트 루트 `screens/` 존재 확인 (`ls screens/ 2>/dev/null`)
     → **있으면 + UI 기능**: 기존 화면 목록 표시 — "현재 N개 화면: {name1}, {name2} ..." (신규는 Step 5.5 · **batch는 Phase 2.5-A**에서 설계)
     → **있으면 + 비UI 기능**: 무시 (screens/ 존재만 확인)
     → **없으면 + UI 기능**: `screens/` 자동 생성 예정 (신규: Step 5.5 · **batch: `/start-all` Phase 2.5-A → 2.5-B IF**)
   - **맥락 자동 인용** — `.specops/memory/`·`CONTEXT.md`·`docs/adr/`·`.specops/memory/learnings.jsonl` 중 하나라도 있으면 같은 디렉터리 `context-scan.md` 를 Read 하고 따른다(§참조 인용 · 프로세스 연결 · brainstorming §1 합성 · gbrain 환류). 모두 없으면 graceful skip. **회귀 보호 계약**: §참조에 인용만 추가한다(brainstorming §1 합성만 예외).
   - **유지보수·foundation·batch 분기 진입 신호 검사** (Phase A) — **순서 고정**:
     - args 첫 줄이 `<!-- entry: maintain -->` HTML 주석이면 [유지보수 분기] 진입
     - args 첫 줄이 `<!-- entry: foundation -->` HTML 주석이면 **[foundation 분기]** 진입 — Step 5.5는 **셸 전용**(allowlist `app-shell`·`layout`·`login` + `<!-- foundation-shell -->`). 기능 화면 금지. 공통부 컴포넌트(라우팅·레이아웃·인증·공통 UI·DB 스키마)를 spec.md §2 포함 항목으로 DAG 의도 추출(독립/의존 표기). **단 Step 5.6(인터페이스 설계)은 적용한다** — foundation 은 DB 스키마·공통 API 의 본진이므로 design-first 가 가장 중요: 공통부 DB 스키마는 `data-model.md`, 공통 제공 API 는 `api-spec.md` 에 **먼저 반영**. (**역할 분리**: §2 DAG 추출 = 구현 **태스크 분해** 단위 / Step 5.6 `data-model`·`api-spec` 갱신 = **설계 기준 계약** — 둘은 다른 산출물이며 **모두 수행**한다.) spec.md §참조에 `.specops/memory/frontend-architecture.md`·`backend-architecture.md`·`data-model.md`·`api-spec.md` 자동 인용(기존 memory 감지 표 재사용)
     - args 첫 줄이 `<!-- entry: batch -->` HTML 주석이면 **[batch 분기]** 진입 — Step 0 git-branch-create skip. **Step 5.5·5.6 SKIP**(화면·인터페이스 본설계는 `/start-all` Phase 2.5에서 **화면→인터페이스** 순으로 통합 1회). UI면 §참조에 예정 화면 이름만, API/스키마면 예정 엔드포인트·테이블 이름만 남기고 상세 생성·승인 루프는 하지 않는다. Step 6에서 spec.md §1에 `**§batch**: <batch-id>` 라벨 기재(둘째 줄 `<!-- batch-id: ... -->` 에서 추출). **추가로 셋째 줄이 `<!-- auto: true -->` 이면 spec.md §1에 `**§auto**: true` 도 동시 기재** (무인 batch — `/start-all-auto` 진입. 다운스트림 §auto 자동통과 전파).
     - 그렇지 않으면 [신규 분기] (현재 동작 — DESIGN.md / screens/ 점검)
       - **★ 유지보수 오분류 백스톱** (soft — 하드강제 아님, 5원칙4 주권): [신규 분기]로 왔으나 요청이 **이미 구현된 코드·동작의 수정**(버그 수정·리팩터·기존 기능 변경)이면, 메타스킬 유지보수 분류나 `<!-- entry: maintain -->` 라벨이 누락됐을 수 있다(라벨은 모델-prepend 프로즈라 훅 강제 없음). 신규로 계속하기 전 사용자에게 **1회 확인**: "이 요청이 기존 코드 수정이면 `analyzing-ko` 선행이 회귀 안전망(current-state·impact-analysis + 회귀 AC-R 데이터/동작 보존)을 켭니다 — [신규 진행 / 유지보수 전환]?". `유지보수 전환` 응답 시 `analyzing-ko` 부터(★ HARD GATE) 재진입. **오탐 방지 계약**: 순수 신규 창작이 "개선·변경" 어휘를 포함하는 건 흔하므로, **기존 산출물(코드·스키마·API)을 실제로 건드리는 경우에만** 확인한다 — 신규 창작이면 묻지 말 것. 근거: 라벨 누락 시 analyzing HARD GATE 통째 skip → 유지보수가 신규로 처리돼 회귀 AC 미적용(커맨드 감사 20260719).
     - **§일괄 판정 (기본 — 20261023)**: 신규·유지보수·foundation 분기에서 args 앞쪽 주석 줄에 `<!-- step: true -->` 가 없으면 `§일괄` 이다(`batch` 는 해당 없음). Step 6 에서 spec §1 에 `**§일괄**: true` 를 적고, spec 이전(Step 1~5.6)과 `analyzing-ko` 는 이 args 판정을 쓴다. `§일괄` 이면 이 skill 의 사람 확인 — 명확화 질문 · 접근 선택 · intent 게이트 · 설계 섹션 승인 · 화면별 승인 · IF 확인 · 계약 칸 질문 · 유지보수 오분류 확인 · trivial 축약 제안 · 스펙 검토 — 은 같은 디렉터리 `once-approval.md` 를 Read 해 따른다(질문은 Step 3 에서 묶음 1회, 나머지는 승인 묶음). `<!-- step: true -->` 면 각 절의 기존 동작 그대로다. `<!-- step: true -->` 줄은 FID 슬러그·대상 설명에서 뺀다(주석 줄).

   **[유지보수 분기]**: `analyzing-ko` 산출 `current-state.md`·`impact-analysis.md` 를 **참조만** 한다(재분석 금지) — 같은 디렉터리 `maintain-branch.md` 를 Read 하고 따른다(§참조 자동 포함 · 기존 API/스키마 수정 시 Step 5.6 적용 · analyzing-ko 산출이 없으면 Phase A mini-checklist fallback + ★ HARD GATE).

1.5. **Intent 캡처 (spec 이전)** — 요청을 요청자의 말로 옮긴 `.specops/<FID>/intent.md` 를 먼저 남긴다. 5절: 문제(요청 원문 인용) · 기대 결과 · 영향 사용자·시스템 · 제약 · 열린 질문(IQ-n · 없으면 `- 없음`). 템플릿 `templates/intent.md`. **판정 SoT = `scripts/_internal/check-intent.sh`** (구현 직전 emit-context 가 존재·채움 재검 — 도입 전 FID·비날짜 FID 는 SKIP). 승인된 intent 는 **커밋해 공유한다**(PR 에서 보이고 git 이력이 감사 추적이 된다): `git check-ignore -q .specops/<FID>/intent.md` 가 rc 1(추적 대상)일 때만 `git add .specops/<FID>/intent.md` → 별도 호출로 `git commit -m "docs(intent): <FID>"`. 무시되는 프로젝트(구 `.specops/.gitignore`)는 건너뛴다 · `<!-- phase1-worker: true -->` 면(`/start-all` 병렬 작업자) 커밋하지 않는다 — 주 세션이 묶어 커밋한다.

   | 분기 | 내용 | 게이트 |
   |---|---|---|
   | 신규 · foundation (`--step`) | 5절 전체 | ★ 독립 HARD GATE — "intent 초안이 의도와 맞습니까? [y/수정]" · 승인 시 `Status: accepted` |
   | 유지보수 | 문제는 요청 + `current-state.md` §4·§5 | Step 5 설계 제시에 intent 동봉 → **설계 승인과 통합**(게이트 1회) |
   | batch | **FR 행** + PRD §1·§3 에서 도출 · `Status: draft` | per-FR 게이트 없음 → `/start-all` Phase 2.5-E 일괄 확인 |
   | auto (`/start-all-auto` batch) | 추정 항목에 `(ASSUMED)` · spec §1 에 `**자동 결정 intent**` 1줄 | 자동 통과(PR 게이트 다이제스트로 집계) |
   | §일괄 (기본 · 신규·유지보수·foundation) | 분기별 내용 그대로 | 독립 게이트·설계 승인 통합 없음 → 승인 묶음에 싣는다(`once-approval.md`) · 승인되면 `Status: accepted` |

2. **Visual Companion 제안** (시각 질문이 예상되면) — 자체 메시지로만. 명확화 질문과 섞지 말 것. `visual-companion.md` 참조
3. **명확화 질문** — 한 번에 하나, 목적·제약·성공 기준 이해 · **§일괄**: 질문을 한 번에 묶어 1회(많아야 4개 — `once-approval.md`)
4. **2~3 접근 제안** — 트레이드오프와 권고 제시 · **§일괄**: 고르게 하지 않고 추천안으로 설계하고 버린 대안을 승인 묶음에 싣는다
5. **설계 제시** — 섹션을 복잡도에 맞춰 스케일, 각 섹션 후 사용자 승인 확인 (**§일괄**: 섹션별 승인 없이 승인 묶음에 싣는다)
5.5. **[UI 기능인 경우] 인라인 화면 설계** — 설계 승인 직후 실행:

   UI 기능이면 화면을 만들기 **전에** 같은 디렉터리 `screen-design.md` 를 Read 하고 따른다 — [batch 분기] SKIP(Step 6 §참조에 예정 화면 이름만) · [foundation 분기] 셸 전용(allowlist `app-shell`·`layout`·`login` + `<!-- foundation-shell -->` · 기능 화면 금지) · [공통] 껍데기 판정·필수 8섹션 · 화면별 생성 루프(§일괄 은 경로 목록만 승인 묶음). 비UI 면 Step 5.6. lifecycle 밖은 `/design-screen`·`/design-screens`.
5.6. **[API/스키마 기능인 경우] 인라인 인터페이스 설계** — 설계 승인 직후 실행 (화면 Step 5.5 와 **대칭** — 인터페이스도 design-first):

   **적용 조건**: 이번 기능이 **API 엔드포인트**(제공) · **DB 스키마**(테이블·필드) · **클라이언트 영속 데이터**(localStorage·IndexedDB) 중 하나를 신설·변경하면 같은 디렉터리 `interface-design.md` 를 Read 하고 따른다 — [batch 분기] SKIP · [foundation 분기] `<!-- foundation-baseline:start -->` 마커 의무 · `api-spec.md`·`data-model.md` 를 **구현 전에 먼저 갱신** · 계약 칸·보안 칸 점검(경고 전용). 순수 UI·CLI 로직이면 skip. lifecycle 밖은 `/design-interface`·`/design-interfaces`.
   **[통합 뷰 갱신 — 5.5·5.6 직후 1회]**: 5.5·5.6 에서 화면·인터페이스를 만들거나 고쳤으면 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/design-overview.sh` 를 1회 실행해 출력된 경로를 알리고 사용자 검토(8) 질문(§일괄 은 승인 묶음)에 싣는다. rc≠0 은 1줄 알림만(막지 않는다). batch 분기면 실행하지 않는다(Phase 2.5-E 몫).
6. **설계 문서 작성** — `.specops/<FID>/spec.md` + `acceptance-criteria.md`로 저장하고 커밋(git 이 무시하는 경로면 커밋 생략 — `git check-ignore -q`)
   - **AC 필수 필드 (기계 검증)** — AC 블록마다 `### AC-<n>: <제목>` 헤더 + **Given·When·Then·우선순위** 를 반드시 채운다. `**우선순위**` 값은 `must`·`should`·`nice-to-have` 중 하나. 판정 SoT = `scripts/_internal/check-ac-format.sh` (구현 직전 `emit-context.sh` 가 자동 호출 — 미충족 시 dispatch 가 열리지 않는다). **`**우선순위**` 는 서식이 아니라 스위치다** — 없으면 `emit-context` 의 must AC 역방향 커버리지 검사가 그 AC 를 보지 못해, 필수 AC 가 태스크 매핑 없이 통과하고 영영 구현되지 않는다. 쓰지 않는 템플릿 골격 AC(`<...>`·`...`)는 **남기지 말고 삭제**한다(골격 잔존도 차단 대상).
   - **AC 개수 상한 (should — 하드 게이트가 아니다)** — 코드 변경이 **50줄 미만이면 AC 6건**을 넘기지 않는 것을 권고한다. 넘어간다면 **계약이 아니라 설명을 쓰고 있는지** 의심하라. AC 가 늘면 plan·tasks·리뷰 대상이 함께 늘어 **비용이 곱으로 번진다** (실측 20260808: 코드 **18줄** 변경에 AC **12건** → plan 558줄·tasks 468줄·plan-reviewer 2회 dispatch). `check-ac-format.sh` 는 개수를 **검사하지 않는다** — 계약이 진짜로 필요하면 6건을 넘겨도 된다. 이 상한은 **되묻는 장치**지 금지가 아니다. (반대 방향 주의: 상한을 지키려고 **must AC 를 빠뜨리면** `emit-context` 의 역방향 커버리지가 막는다 — 줄일 것은 AC 개수가 아니라 **설명으로 쓴 AC** 다.)
   - **Intent 추적**: spec §1 에 `**Intent**: .specops/<FID>/intent.md` 를 적고, §1 목적·성공 판정을 intent 의 문제·기대 결과에서 도출한다
   - **§일괄 라벨**: Step 1 의 §일괄 판정이 참이면 spec §1 의 `**§유형**` 줄 다음에 `**§일괄**: true` 를 적는다(`--step`·무인·batch 는 적지 않는다).
   - **§분리 라벨**: args 앞쪽 주석 줄에 `<!-- split: false -->` 가 있으면(`/start`·`/maintain` 의 `--no-split`) `**§유형**` 줄 아래에 `**§분리**: off` 를 적는다 — `decomposing-ko` 의 세션 분리 판정기(`split-session.sh decide`)가 읽어 구현을 이 세션에서 하게 한다. 없으면 적지 않는다(풀 경로 기본은 분리).
   - **열린 질문 처리**: intent 의 IQ 를 spec §8 에 `IQ-n → 답변(§섹션)` 또는 `IQ-n → 이월(Qn)` 로 적는다(IQ 가 없었으면 "해당 없음")
   - UI 기능이면 §참조에 `screens/{name}.md` 목록 자동 포함
   - API/스키마 기능이면 §참조에 `.specops/memory/api-spec.md`·`data-model.md` 자동 포함 (Step 5.6 갱신분)
   - **§유형 라벨 자동 기재** (Phase A — 신규 추가): spec.md §1 개요 의 `**§유형**` 라벨을 다음 규칙으로 자동 부여 — 진입 신호 + current-state.md §1 라인 범위 메타 합산 기반:

     | 진입 신호 | current-state.md §1 라인 범위 합산 / 예상 산출 규모 | 라벨 |
     |---|---|---|
     | 신규 분기 (소규모 + 사용자 trivial 승인) | 예상 산출 ≤ 1 파일·소규모 (수 라인) | `**§유형**: trivial` (신규 단축 경로 — 아래 ★ 참조) |
     | 신규 분기 (기본) | 위 조건 미충족 | `**§유형**: 신규` |
     | foundation 분기 | N/A | `**§유형**: foundation` (**`§batch` 기재 금지** — hybrid HARD) |
     | 유지보수 분기 | ≤ 5 | `**§유형**: trivial` (사용자가 자기선언으로 거부 가능) |
     | 유지보수 분기 | > 5 또는 미산출 | `**§유형**: 유지보수` |
     | batch 분기 | N/A | `**§유형**: 신규` + `**§batch**: <batch-id>` (**`§유형=foundation` 금지** — hybrid HARD) |

     **★ hybrid 금지 (20260812)**: `§유형=foundation` 과 `§batch` 를 **같은 spec.md 에 쓰지 않는다**. 공통부는 `/start-foundation`(foundation only), 기능은 `/start-all` batch(`신규`+`§batch`). 겹치면 `check-spec-label-compat.sh` 가 emit-context·verify 에서 FAIL.

     **근거**: trivial 판정은 analyzing-ko current-state §1 메타(단독이면 Step 1 mini-checklist)로 한다. 라벨은 clarifying-ko 에서 갱신 가능.

     **★ 신규 trivial 단축 경로**: 신규 분기에서 설계 승인 직후 예상 산출이 **단일 파일·소규모(수 라인)** 면 — 제안하기 **전에** 같은 디렉터리 `trivial-shortcut.md` 를 Read 하고 따른다(**사용자 승인해야만** `§유형: trivial` · clarify·plan ceremony 만 생략 · `batch`·`foundation` 제외 · `<!-- full: true -->` 면 제안하지 않고 유지보수 `≤ 5` 자동 `trivial` 도 붙이지 않는다).

     라벨이 `유지보수` 면 acceptance-criteria.md 의 "## 회귀 방지 AC (유지보수 FID 필수)" 섹션이 자동 활성 — 「스프린트 계약」 evaluator 가 `AC-R-*` ≥ 1 강제(**AC-R-1** 동작 보존 필수 · DB·스키마를 바꾸면 AC-R-2 데이터 보존).

   - **성공지표 작성 유도 (권장 — should)**: §유형이 `trivial`이 아니면 spec.md §1 개요 하위 `### 성공지표` 서브섹션에 measurable target을 작성한다(정량 우선, 불가 시 정성+검증방법). **권장 — 미작성이 evaluator FAIL은 아니나**, 기능 가치 입증·learning-loop 추적을 위해 작성 강력 권고. trivial FID는 면제.
6.5. **[데이터를 다루는 spec] 요구사항 전문가 패스** — spec·AC 저장 직후, 자체 검토(7) 전. spec 이 입력 데이터를 받아 저장·계산·판정하거나 외부 소스·배치를 다루면 발동(판단이 서지 않으면 부른다). 제외: `§batch`·`§유형: trivial`·promote·foundation(기록 행도 없음). 발동하면 같은 디렉터리 `expert-passes.md` 의 「6.5」를 Read 하고 따른다(`devfsd:req-designer-ko` dispatch · `experts/req.md` 반영 · dispatch-log 기록). 발동하지 않으면 dispatch-log 에 `| <N> | <ISO-8601> | req-expert | - | SKIP | 데이터 표면 없음 |` 1행.
6.6. **[기능 화면을 만들거나 고친 FID] 화면 전문가 패스** — 6.5 뒤, 자체 검토(7) 전. Step 5.5 에서 기능 화면 `screens/<name>.md` 를 만들거나 고쳤으면 발동. 제외: `§batch`·`§유형: trivial`·foundation 셸 화면만 바꾼 경우(기록 행도 없음). 발동하면 같은 디렉터리 `expert-passes.md` 의 「6.6」을 Read 하고 따른다(`devfsd:ui-designer-ko` dispatch · `experts/ui.md` 반영 · dispatch-log 기록). 화면 변경이 없으면 `| <N> | <ISO-8601> | ui-expert | - | SKIP | 화면 변경 없음 |` 1행.
7. **스펙 자체 검토** — 플레이스홀더·모순·모호성·범위 인라인 점검 (아래 참조)
8. **사용자 스펙 검토** — 파일 검토를 사용자에게 요청, 승인 대기 (**§일괄**: `### 사용자 검토 게이트` 의 [§일괄 모드])
9. **session-progress append** — `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /specify 완료 "spec.md, AC.md" "<기능명>"` (첫 진입이라 신규 FID 섹션 생성)
10. **구현으로 전환** — `devfsd:clarifying-ko` 스킬 호출

## 프로세스 흐름

흐름도는 같은 디렉터리 `process-flow.md` (규칙은 위 체크리스트가 기준).

**종착점은 `devfsd:clarifying-ko` 호출이다**(사용자가 승인한 trivial 단축 경로만 `decomposing-ko` 직행 — `## 다음 skill`). 구현 스킬은 호출하지 않는다(설계 승인 전 구현 방지).

## 프로세스 세부

### 아이디어 이해

- **현재 프로젝트 상태 먼저** — 파일·문서·최근 커밋
- 세부 질문 전에 **규모 점검**: 요청이 여러 독립 서브시스템(예: "채팅+파일스토리지+결제+분석")을 담으면 **즉시 표시**. 분해 필요한 프로젝트에 세부 질문하지 말 것
- 프로젝트가 단일 스펙으로 너무 크면, 서브 프로젝트로 분해 돕기: 독립 조각은 무엇인가, 어떻게 연결되는가, 어떤 순서로 만들 것인가. 그 뒤 첫 서브 프로젝트를 정상 설계 흐름으로. 각 서브 프로젝트는 자체 spec → plan → implementation 사이클
- 적절한 규모면 질문을 하나씩 refine
- **객관식이 가능하면 객관식**. 열린 질문도 OK
- **한 메시지당 한 질문** (`--step`; §일괄은 묶음 1회) — 한 주제에 탐색이 더 필요하면 여러 질문으로 쪼갠다
- 목적·제약·성공 기준에 집중
- **질문 상한**: 명확화 질문은 **최대 4 회 (Q1~Q4)** 까지 수집한 뒤 설계 초안을 제시한다. Q5 이상 추가 명확화가 필요하다고 판단되면 **그 질문을 spec.md §8(열린 질문)에 기재**해 `devfsd:clarifying-ko` 로 위임 — 본 skill 의 책임은 "구현 가능한 최소 초안" 까지 (FRICTION-LOG F-15). §8 기재가 곧 위임 메커니즘이다 — clarifying-ko 는 §8 카운트로 BLOCKING 존재 여부(경량/풀 모드)를 판정하므로(clarifying-ko `## 경량 모드`), 구두 언급만으로는 위임이 성립하지 않는다.

### 접근 탐색

- 2~3 접근을 **트레이드오프와 함께** 제시
- 대화체로, 추천 옵션을 **먼저** 제시하며 이유 설명
- 권고를 앞세우되 대안도 함께

### 설계 제시

- 이해했다고 판단되면 설계 제시
- 각 섹션을 복잡도에 맞게 스케일 (단순하면 몇 문장, 미묘하면 200~300 단어)
- **각 섹션 후** 맞는지 확인
- 아키텍처·컴포넌트·데이터 흐름·에러 처리·테스트를 다룸
- 말이 안 되면 되돌아가 명확화

### 격리와 명확성을 위한 설계

- 시스템을 더 작은 단위로 분해 — 하나의 명확한 목적, 잘 정의된 인터페이스, 독립 이해·테스트 가능
- 각 단위는 답할 수 있어야 함: 무엇을 하는가, 어떻게 쓰는가, 무엇에 의존하는가
- 내부를 읽지 않고 단위의 역할을 이해할 수 있는가? 내부 변경이 소비자를 깨지 않는가? 아니면 경계 재설계
- 작고 잘 구획된 단위는 당신(Claude)에게도 유리 — 한 번에 컨텍스트에 담을 수 있는 코드일수록 추론이 정확하고 편집이 안정적. 파일이 커지는 건 **너무 많은 일**을 하고 있다는 신호

### DAG 의도 추출 (v0.4b 신규)

설계 제시 단계에서 **반드시** 컴포넌트 간 의존 구조를 판단하고 spec.md §2 포함 항목에 명시:

**PARALLEL 신호** — 독립 컴포넌트 2개 이상:
- "A, B, C 각각 독립된 도구/파일/모듈"
- "서로 의존성 없음", "각각 독립", "3개 독립"
- 여러 도구가 공유 상태 없이 동등한 위치
- → spec.md §2 포함에 `(독립 — 병렬 구현 가능)` 표기

**CHAIN 신호** — 단계적 의존:
- "양방향", "파이프라인", "A → B → C 순서"
- 후속 단계가 전 단계 산출물을 입력으로 사용
- → spec.md §2 포함에 `(의존: <선행 컴포넌트>)` 표기

**표기 예시**:
```markdown
## 2. 범위
### 포함
- b64enc: Base64 인코더 (독립 — 병렬 구현 가능)
- b64dec: Base64 디코더 (독립 — 병렬 구현 가능)
- b64val: Base64 검증기 (독립 — 병렬 구현 가능)
- 통합 검증 (의존: b64enc, b64dec, b64val)
```

이 표기는 decomposing-ko가 DAG leaf를 자동 인식하는 데 사용된다. **모호하면 PARALLEL보다 CHAIN을 택하고 clarifying-ko에서 확인.**

### 기존 코드베이스 작업

- 변경 제안 전 현재 구조 탐색. **기존 패턴 따름**
- 기존 코드에 작업과 관련된 문제가 있다면(너무 커진 파일, 불분명한 경계, 얽힌 책임) 설계의 일부로 **타겟팅된 개선** 포함 — 좋은 개발자가 작업 중인 코드를 개선하듯이
- 관련 없는 리팩터링은 금지. 현재 목표에 집중

### NFR 작성 규약

spec §NFR 에 호환성 항목(`bash 3.2+`·`Python 3.10+` 등)을 적을 때는 **실측 최저 버전**을 쓴다 — 적기 전에 같은 디렉터리 `nfr-compat.md` 를 Read 한다(미확인이면 `(실측 미확인)` · 기존 NFR 맹목 복제 금지).

## 설계 이후 단계

### 문서화

- 검증된 설계(스펙)를 `.specops/<FID>/spec.md`로 작성
  - 사용자 선호가 있다면 그 경로 우선
- 커밋 (`git add` + 메시지 "spec: <topic>" · 무시 경로면 생략)

### 스펙 자체 검토

스펙 작성 후 새 눈으로 확인:

1. **플레이스홀더 스캔** — "TBD"·"TODO"·미완성 섹션·모호 요구. 수정
2. **내부 일관성** — 섹션 간 모순? 아키텍처가 기능과 일치?
3. **범위 점검** — 단일 구현 플랜으로 집중됐는가? 분해 필요?
4. **모호성 점검** — 두 가지로 해석될 요구? 하나 고르고 명시
5. **intent 추적** — spec 이 intent 의 문제를 푸는가 · 기대 결과가 관찰 가능한 성공 판정·AC 로 내려왔는가 · IQ 전건이 답변 또는 이월로 처리됐는가
6. **최소 범위** — 각 요구에 rung 순서로 질문: 존재 필요(YAGNI)? · 코드베이스 재사용? · stdlib? · 네이티브 기능? · 설치된 의존성? · 한 줄 가능? · 모두 아니면 최소 구현. 검증·에러·보안·접근성은 절감 대상 아님
7. **기존 동작 보존 설계** (기존 코드를 고칠 때) — 설계가 기존 변환·흐름의 **순서나 경로를 바꾸면**, 기존 경로는 그대로 두고 대상 입력만 전·후처리로 분리하는 대안을 먼저 검토한다. 순서를 바꾸는 설계는 테스트에 없는 경계 사례를 연쇄로 깬다(실측 20261008: 그 설계 하나로 수정 라운드 3회 — trivial 은 plan 검토가 없어 여기가 마지막 설계 점검이다)

인라인 수정. 재검토 불필요.

### 사용자 검토 게이트

**[§auto 모드]** (`grep -qE '^\*\*§auto\*\*:[[:space:]]*true' .specops/<FID>/spec.md`):

자체 검토 완료 즉시 **자동 통과** — 사용자 응답 대기 없이 다음 단계로 간다(clarifying-ko). handoff/dispatch-log에 "spec auto-approved (§auto mode)" 기록.

**[trivial 게이트 통합]** (`§유형: trivial` + 신규 trivial 단축 경로): 같은 디렉터리 `trivial-shortcut.md` 「사용자 검토 게이트 통합」을 따른다(설계와 내용 동일할 때만 통합 통과 · 아니면 게이트 유지).

**[§일괄 모드]** (`grep -qE '^\*\*§일괄\*\*:[[:space:]]*true' .specops/<FID>/spec.md`): `§유형: trivial` 단축 경로면 여기서 `once-approval.md` 의 승인 묶음을 제시하고, 승인되면 그 문서의 기록을 남긴 뒤 `## 다음 skill` 의 단축 경로로 간다. 정상 경로는 묻지 않고 clarifying-ko 를 호출한다 — 승인 묶음은 clarifying-ko 끝에서 받는다. 아래 기존 동작은 `--step`(`<!-- step: true -->`)일 때만 적용한다. 위 trivial 통합 규칙(설계 승인 + 축약 승인 2회 전제)은 `§일괄` 에 적용하지 않는다 — 이 문단이 대신한다.

**[§auto·trivial 이외 모드]** (기존 동작):

자체 검토 후 사용자에게:

> "스펙을 `.specops/<FID>/spec.md`에 작성했습니다. 검토 후 변경 사항을 말씀해 주세요. 진행해도 되면 `devfsd:clarifying-ko` 스킬을 호출해 다음 단계(명확화)로 진행하겠습니다."

**응답 대기**. 변경 요청 시 수정하고 자체 검토 루프 재실행. 승인 후에만 진행.

## 5원칙 주입 (specops-ko 고유)

질문·제안·설계 제시·문서화 중 다음 원칙을 항상 적용:

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 추천의 **근거**를 템플릿으로 제시. 감정 표현 금지 |
| 2 **문지기** | 모호하거나 위험한 제안(DB 삭제·배포 자동화)은 **명시 확인**. 아니면 진행 거절 |
| 3 **깊이** | 빠른 답보다 정확. "잘 모르겠으면 확인 후 답변드리겠습니다" |
| 4 **주권 존중** | 결정은 사용자가 함. 에이전트는 **옵션 제시** |
| 5 **한계 고백** | 불확실하면 "이 부분은 가정입니다" 명시 |

## 핵심 원칙

- **한 번에 한 질문** (`--step`; §일괄은 묶음 1회 — `once-approval.md`)
- **객관식 선호** — 열린 질문보다 답하기 쉬움
- **YAGNI 철저** — 모든 설계에서 불필요 기능 제거
- **대안 탐색** — 결정 전 항상 2~3 접근 제시
- **점진 검증** — 설계 제시, 승인 후 다음으로
- **유연성** — 말이 안 되면 되돌아가 명확화

## Visual Companion

시각 질문(목업·레이아웃·다이어그램)이 예상될 때만 — 제안하기 **전에** 같은 디렉터리 `visual-companion.md` 를 Read 하고 따른다(단독 메시지로 1회 동의 · 질문별 브라우저/터미널 결정). 도구이지 모드가 아니다.

## 참조

- `docs/harness-principles.md` 「아티팩트 구조 규약」 — 스펙 파일 경로 규약
- `templates/spec.md` · `templates/acceptance-criteria.md` — 작성 포맷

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
