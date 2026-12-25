# Step 5.5 인라인 화면 설계 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — UI 기능에서 설계 승인 직후 화면을 만들기 전에 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

   > lifecycle 밖에서 개별/일괄 화면을 따로 손보려면 `/design-screen`(단수)·`/design-screens`(복수). 본 Step 5.5 는 lifecycle 내 자동 처리다.

   **[batch 분기]**: 본 Step **SKIP**. `/start-all` Phase 2.5-A가 전 FR 화면을 **1회 통합** 설계한다 — 여기서 `screens/*`를 만들거나 승인 루프를 돌리지 않는다. UI면 Step 6 §참조에 예정 화면 이름만 기재. Step 5.6도 SKIP이므로 **Step 6으로 진행**.

   **[foundation 분기] — 셸 전용 Step 5.5 (20260812)**: 전면 SKIP **아님**. UI 신호(FE arch / decisions UI 있음 / project-context 프론트 실값 — `foundation-kind.sh`와 동형)이면 **셸 screens만** 설계한다.
   - **allowlist 슬러그(정확 일치)**: `app-shell` · `layout` · `login` 만 생성·수정 허용. `dashboard`/`home` 등 기능 화면은 **거부** — "기능 화면은 `/start-all` Phase 2.5-A".
   - 각 셸 `.md` 제목 직후에 **의무** 마커: `<!-- foundation-shell -->`. 짝 `.html`은 동일 slug면 Phase 2.5-A baseline에 자동 포함.
   - 채움 요건·껍데기 판정은 아래 **[공통]**과 동일(필수 8섹션).
   - 권장 최소: `app-shell` 1장. UI KIND인데 셸 0장이면 **WARN** 1줄(`app-shell` 권장) 후 Step 5.6 진행(HARD 아님 — 순수 토큰/컴포넌트 foundation false-block 방지).
   - 비UI foundation → 본 Step **SKIP** → Step 5.6.
   - Phase 2.5-A는 이 셸을 기계적으로 불변 검사한다(`check-foundation-shell-baseline.sh`). 의도적 셸 변경은 `/start-foundation` 또는 `/design-screen`(셸 슬러그)만.

   **[공통 — 껍데기 판정·채움 요건]** (모드 무관 적용 · batch 제외 · foundation 셸에는 적용):
   - 화면 파일이 **이미 있으면** 먼저 판정한다:
     `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/design-screen.sh --check screens/{name}.md screens/{name}.html`
     - exit 1(정상) → 재사용. 재생성 금지 (false-trigger 방지). 단 `<미확정 — 근거 필요>` 중 이번 기능이 확정하는 것은 **그 마커만** 채운다(init 보강·설계 완료분).
     - exit 0(껍데기) → 재사용 금지. 아래 생성 루프를 그대로 진행해 덮어쓴다.
   - **`.md` 채움 요건**: `screens/{name}.md` 는 **필수 8섹션**(목적 · Layout · Components · States · Interactions · 필드 정의표 · 데이터 소스 · 에러 메시지)을 실제 내용으로 완성한다. 조건부 4섹션(RBAC 권한별 표시 · 반응형 브레이크포인트 · 접근성 · 진입/이탈 경로)은 **해당할 때만** 넣는다 — 미해당 섹션을 `—` 로 채우지 않는다. (`/design-screen(s)` 와 동일 요건 — lifecycle 안/밖 비대칭 해소)
   - **DESIGN.md 준수**: 화면 작성 시 `DESIGN.md` **§2 타이포·§3 간격** · §6 레이아웃 패턴 · §6.1 화면 원형 · §7 상태 표현 · §8 원칙/안티패턴 · §9 AI 지침을 읽고 따른다 (DESIGN.md 부재 시 skip).
   - **입력 접근성**: 입력(input·select·textarea)마다 label 의 for 속성과 입력 id 를 같은 값으로 짝지어 연결한다(label 이 입력을 감싸거나 aria-label 도 허용 — for 없이 형제로만 둔 label 은 연결이 아니다). 라디오·체크박스는 선택지마다 자기 label 을 두고 그룹 이름은 fieldset 과 legend 로 둔다. 템플릿 html 의 주석 속 입력 예시를 복사해 쓴다.
   - **저장 시 껍데기 마커 줄을 삭제**한다 (`.md`·`.html` 양쪽). 마커가 남으면 verify backstop 이 껍데기로 경고한다.

   - **§일괄 이면 화면을 모두 만든 뒤** 경로 목록만 승인 묶음에 싣는다 — 아래 2(보여 주고 수정 요청 수렴)·3(승인)을 화면마다 하지 않고 1 로 만든 화면을 바로 저장한다. 수정 요청은 승인 묶음에서 받는다.
   - 이 기능에 필요한 화면 목록을 자동 판단하여 명시:
     > "이 기능에 필요한 화면은 N개입니다: {name1}({설명}), {name2}({설명}) ..."
   - **[design system]**: 프로젝트 `DESIGN.md` 가 화면 스타일의 유일한 출처다 — 각 화면 생성 시 [공통] 의 DESIGN.md 준수 지시를 따른다(부재 시 `templates/screen.html` 기본 토큰).
   - 각 화면을 순서대로 설계:
     1. `templates/frontend-design-guide.md`(frontend-design 원문)를 그대로 따라 HTML 을 만든다(별도 질문 없이) — 디자인 계획(색·서체·레이아웃·원칙)을 화면 `.md` 의 `## 디자인 계획` 절에 먼저 쓰고, 흔한 기본값인지 검토한 뒤 작성한다. 업무 화면 보충(판단 지원·상태·토큰 이름)은 `templates/screen-design-guide.md`. 그 ③대로 `screen-shot.sh` 로 1280·390 두 장을 찍어 Read 로 보고 1~2회 다듬는다(찍지 못하면 그렇다고 적는다 — 20261109)
     2. 사용자에게 보여주고 수정 요청 수렴 → 수정 요청 시 재생성 루프
     3. 승인 → `screens/{name}.md` + `screens/{name}.html` 저장 (`mkdir -p screens` 선행)
   - 모든 화면 완료 후 Step 5.6 진행
