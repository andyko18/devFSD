---
name: init-project
description: devFSD 한국어 자율 Lifecycle 진입 — 한국 SI 표준 14종(풀스택 기준 · 종류·선택별 7~14종) 산출물 자동 부트스트랩
triggers:
  - "/init-project"
mode: ask
specops_version: 4.0.14
specops_layer: Lifecycle-Bootstrap
reference_upstream: specops-ko 독자 추가
---

# /init-project [<프로젝트명>] [<기존 기획 문서 경로>]

## 목적

프로젝트 **최초 1회** 실행. PRD/CLAUDE/DESIGN/architecture 등 **한국 SI 표준 14종 산출물**(풀스택 기준 — 종류·선택별 7~14종)을 자동 부트스트랩한다.

**흐름**: Intake 1 → Skeleton → Light enrich(게이트 1) → **Commit 1**. bash 단계는 화면 파일을 만들지 않는다(이름 목록만) — 화면 본문은 Phase 11 이 만든다(UI 종류): **첫 마일스톤(M1) 범위는 화면·인터페이스를 설계 완료까지**(§M1 설계 완료 규약 — 설계 리뷰 1회 포함) 하고, 그 밖은 초안(미확정 마커 허용)으로 둔다. `/start-all` Phase 2.5 는 설계 완료 표지가 붙은 것을 다시 설계하지 않고 새로 생기거나 달라진 것만 다룬다.

## Process

**단계 표시** (소요 측정 — 각 단계가 끝날 때 한 줄): `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-project.sh --mark <이름>`. 이름은 `phase0`(명령 시작 직후) · `answers`(답변 파일을 다 쓴 뒤) · `interview`(Phase 11.5 끝) · `enrich`(보강 끝) · `review`(전문가·설계 리뷰 끝) · `approved`(승인 `y` 직후). bash 단계의 시작·끝은 스크립트가 스스로 남긴다. 종결 커밋이 구간별 소요를 출력한다 — 그 줄을 사용자에게 그대로 전한다. `.specops/` 가 아직 없으면 아무것도 남지 않는다(정상).

**질문은 두 번으로 묶는다** (20261113 — 실기록에서 소요의 대부분이 질문 왕복이었다):
- **① 입력 확정 — 한 메시지**: 근거 문서를 쓸지 · 그 문서에서 읽은 PRD 6필드 초안 · **스택 프로필**(아래 §스택 프로필) · 답변 파일 키(헌법·디자인 방향·화면 이름·DB·API) 가운데 근거 문서로 정해지지 않는 것. 아래 0-b2·0-c 의 "사용할까요?" 와 6필드 확인, 1번의 키 질문을 **따로따로 묻지 않는다** — 근거 문서를 먼저 읽어 초안과 키 값을 만들고, "이 문서를 근거로 이렇게 읽었다" 를 출처와 함께 한 번에 보인 뒤 고칠 것만 받는다. 이 확인 전에는 아무것도 쓰지 않는다(자동 소비 금지는 그대로다 — 사용자가 문서 사용을 거절하면 그 문서에서 온 값을 버리고 다시 묻는다).
- **② Phase 11.5 인터뷰 — 한 메시지**: 최대 10문항(업무 규칙 최대 7 + 그 밖 최대 3 · 헌법 원칙 포함) — 질문마다 추천안을 함께 적는다.
- 그 밖에 묻는 곳은 승인 게이트뿐이다. 근거 문서가 없으면 ①은 수동 입력 한 번이다.
- **①에는 이 프로젝트에 해당하는 질문만 싣는다** (실주행 20261203: 해당 없는 질문이 노출됐다) — `scope` 를 먼저 정하고, 그 종류에 없는 키는 묻지 않는다(UI 가 없으면 `design`·`screens`, API 가 없는 종류면 `api`·`api.consumer`, CLI·라이브러리면 DB 질문은 `db=n` 한 줄로 확인만). 저장소·근거 문서로 이미 정해진 키는 묻지 않고 읽은 값만 보인다. 키 목록은 `--answers-template` 출력에서 해당하는 것만 고른다.
- **번호 체계는 하나만 쓴다** — 사용자에게는 `scope` 이름(프론트엔드만·백엔드만·풀스택·CLI/라이브러리·기타)으로만 묻는다. 종류 번호(`kind` 1~6)는 `scope` 에서 계산되는 내부 값이라 선택지로 내놓지 않고, 사용자에게 번호로 답하게 하지 않는다.
- **화면 이름 제약을 먼저 알린다** — 화면 이름(`screens`)은 파일 이름이 되므로 영문·숫자·`-`·`_` 1~64자만 쓸 수 있다(한글·공백 불가). 사용자가 한글로 말하면 영문 이름을 제안해 확인받고(`주문 목록` → `order-list`), 한글 표시 이름은 화면 문서 제목에 쓴다. 제약을 어긴 값을 적으면 bash 가 rc=2 로 멈춘다.

0. **PRD 6필드 초안 합성** (bash 호출 전 — LLM 레이어). 근거 문서 탐색은 4단 우선순위:
   - **0-a. 명시 경로** — args 에 파일 경로가 포함되면(`/init-project 쇼핑몰 docs/기획서.md`) 그 문서가 최우선 근거.
   - **0-b. 브레인스토밍 메모** — `find .specops/memory -maxdepth 1 -type f -name 'brainstorming-*.md' 2>/dev/null | sort | tail -1` 존재 시 사용(글롭을 셸에 맡기지 않는다 — zsh 는 맞는 파일이 없으면 `no matches found` 오류를 낸다 · 파일 이름의 날짜순이라 마지막이 최신이다).
   - **0-b2. plan 모드 산출물** (20260820 신설 — plan 은 파일로 안 남지만 transcript 에는 남는다):
     ```bash
     bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/extract-plan-from-transcript.sh
     ```
     - **rc=0** — stdout 이 plan 전문, stderr 에 `PLAN-SOURCE:`(출처·경과시간)가 오고, plan 에 `# ` 제목줄이 있으면 `PLAN-TITLE:`(제목)도 온다(**제목 없으면 생략** — 실패 아님). **사용자 확인 필수**(주권 — 자동 소비 금지): "직전 plan(`<PLAN-TITLE>` — 없으면 파일명, <N>시간 전)을 PRD 초안 근거로 사용할까요? [y/n]". `n` 이면 무시하고 0-c 로 내려간다.
     - **rc≠0** — 조용히 0-c 로 하강한다(디렉토리 부재·plan 0건·빈 plan·창 초과=1, `jq` 부재=2). 어떤 경우에도 `/init-project` 를 막지 않는다.
     - 기본 시간 창은 24시간 — `SPECOPS_PLAN_MAX_AGE_HOURS` 로 조정한다. 오래된 plan 을 근거로 끌어오는 stale 을 막는다.
   - **0-c. 기존 기획 문서 auto-discovery** (20260716 신설 — 온보딩 마찰 해소: 실무는 PRD 가 이미 파일로 존재하는 게 보통):
     ```bash
     find . docs -maxdepth 1 -type f \( -iname 'PRD*.md' -o -iname 'requirements*.md' -o -name '기획*.md' -o -name '요구사항*.md' \) 2>/dev/null   # 글롭을 셸에 맡기지 않는다 — zsh 는 맞는 파일이 없는 패턴 하나로 명령 전체를 거부한다
     ```
     - 발견 시 **사용자 확인 필수**(주권 — 자동 소비 금지): "기존 문서 `<경로>` 를 PRD 초안 근거로 사용할까요? [y/n]". `n` 이면 무시.
     - 복수 발견 시 목록 제시 → 사용자 선택 (전체·일부·없음).
     - **루트의 `prd.md` 주의** — 대소문자를 구분하지 않는 파일시스템(macOS 기본)에서는 산출물 `PRD.md` 와 **같은 파일**이다. bash 가 쓰기 전에 rc=2 로 멈추고 두 선택지를 알려 준다 — 사용자에게 물어 고른다(임의로 옮기지 않는다): ① 기획 원문으로 남긴다 → 다른 이름으로 옮긴다(`git mv prd.md docs/prd-source.md`) → init 이 `PRD.md` 를 새로 쓴다 ② 그 파일을 그대로 PRD 로 쓴다 → `git mv prd.md PRD.md` → `PRD.md` 는 보존되고 확정한 6필드는 `CLAUDE.md`·`README.md` 의 한 줄 설명과 FR 시드에만 쓰인다.
     - **`PRD.md` 가 이미 있어 보존될 때도 `prd.*` 6키를 적는다** — 필수는 아니지만, 적어야 `CLAUDE.md`·`README.md` 의 한 줄 설명과 FR 시드가 채워진다(`PRD.md` 자체는 고치지 않는다).
     - `requirements*.md` 가 이미 **FR 표를 포함**하면 Phase 8a 에서 해당 파일 보존(`_should_skip` 정책)되도록 안내 — 초안 근거와 산출물 보존은 별개.
   - 위 어느 경로든 문서 확보 시: 읽고 **6필드 초안**(한 줄/페르소나/가치제안 3개/M1/M2/M3)을 합성해 사용자에게 제시 → 확인/수정 → **확정값을 답변 파일의 `prd.*` 키로 적는다**(아래 1번).
   - 문서에 없는 필드는 창작하지 말고 사용자에게 질문 (사실성 계약 — 근거 4원의 ① 이 "사전 문서"로 확장됨).
   - **넷 다 부재 시 현행 수동 입력** 그대로 (fallback — 초안 단계 skip).
**§스택 프로필** (20261203 — ① 입력 확정에 함께 싣는다. 종전엔 스택을 구조적으로 묻는 곳이 없어 부트스트랩 직후 프론트·백엔드·DB·인증·배포가 전부 미확정이었다):

- **먼저 읽는다**: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/detect-stack.sh` — 저장소의 매니페스트(`package.json`·`build.gradle`·`pom.xml`·`pyproject.toml`·`go.mod`·`pubspec.yaml`·`*.xcodeproj`·`Dockerfile`)에서 읽힌 값을 `키=값<TAB>출처` 로 낸다. 근거 문서에 스택이 적혀 있으면 그것도 읽는다. **읽은 값은 출처와 함께 표로 보이고 확인받는다 — 확인 없이 답변 파일에 넣지 않는다.** 같은 키가 여러 출처에서 다르게 읽히면 둘 다 보이고 고르게 한다.
- **읽히지 않은 칸만 묻는다** — 아래 순서의 선택지로, 앞 답에 해당하는 것만(한 메시지에 다 싣고 해당하는 번호만 답하게 한다 · 모든 칸에 "나중에"와 "직접 입력"이 있다):
  1. **무엇을 만드나** (`scope`): 프론트엔드만 `frontend` · 백엔드/API만 `backend` · 풀스택 `fullstack` · CLI/라이브러리 `cli` · 기타 `other`
  2. **프론트엔드** (`frontend`·`fullstack` 일 때) — **플랫폼**(`frontend.platform` · 여러 개 가능): 웹 `web` · 모바일 `mobile` · 데스크톱 `desktop`. 고른 플랫폼마다:
     - 웹: 방식(`frontend.web.type`) SPA `spa` · SSR `ssr` · 정적 `static` → 스택(`frontend.web.stack`) React · Vue · Svelte · Angular · Next.js · Nuxt
     - 모바일: 방식(`frontend.mobile.type`) 크로스플랫폼 `cross` · 네이티브 `native` · 웹뷰 `webview`. 크로스플랫폼·웹뷰는 스택(`frontend.mobile.stack`) React Native(Expo) · Flutter. **네이티브는 대상 OS**(`frontend.mobile.os`) `ios` · `android` · `both` 를 묻고 OS 별 스택(`frontend.mobile.ios` SwiftUI · UIKit / `frontend.mobile.android` Jetpack Compose · XML 뷰)
     - 데스크톱: 방식(`frontend.desktop.type`) 웹 기술 기반 `web` · 네이티브 `native` → 스택(`frontend.desktop.stack`) Electron · Tauri · SwiftUI · WinUI · Qt
  3. **백엔드** (`backend`·`fullstack` 일 때): 언어(`backend.lang`) → 프레임워크(`backend.framework`) → 빌드(`backend.build` — Java·Kotlin 이면 Gradle · Maven). 웹 스택이 Next.js·Nuxt 면 첫 선택지는 "같은 프레임워크로 처리" 다(`backend.framework` 에 그 이름).
  4. **DB** (`db.engine`): 없음 · PostgreSQL · MySQL · Oracle · SQL Server · MongoDB · 클라이언트 저장소 — 보조 저장소(`db.extra` · Redis 등). 엔진을 적으면 `db` 는 적지 않는다(쓰지 않으면 `db.engine=없음`). 둘을 어긋나게 적으면 bash 가 멈춘다.
  5. **인증**(`auth`) · **배포**(`deploy`) — 기본 답은 "나중에" 다(초기에 정하지 않은 값을 굳히지 않는다).
- **표준 구성** (스택 세부 — 20261203): 프레임워크가 정해지면(읽혔든 골랐든) `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/stack-preset.sh <영역> "<스택 이름>"` 로 그 스택의 표준 구성을 얻는다(영역 = `backend` · `web` · `ios` · `android` · `mobile`(크로스플랫폼·웹뷰) · `desktop` — 고른 플랫폼·스택마다 한 번씩. 출력이 없으면 표준 구성이 없는 스택이다 — 묻지 않고 넘어간다). 출력의 `<영역>.<칸>` 키(언어·빌드·라우팅·데이터 접근·마이그레이션·단위 테스트 `test`·화면 테스트 `e2e`·폴더 `dir` 등)를 **묶음째 한 표로 보이고 한 번에 확인받는다**: `이 구성으로 할까요? [그대로 / 고친다 / 나중에]`. `그대로` 면 그 키들을 답변 파일에 적고(이미 적은 키와 겹쳐도 **값이 같으면** 그대로 옮겨 적는다 — bash 가 받는다. 값이 다르면 이미 정한 값을 두고 그 줄은 옮기지 않는다 — 두 값이 다른 중복은 rc=2 다), `고친다` 면 고친 칸만 바꿔 적고, `나중에` 면 적지 않는다(**확인 없이 옮겨 적지 않는다** — 표준 구성은 초안이다). 저장소에서 읽힌 값이 표준 구성과 다르면 읽힌 값이 먼저다(빈 칸에만 제안한다). ① 입력 확정 메시지 안에서 스택 질문 바로 뒤에 싣는다 — 스택을 그 메시지에서 처음 고르는 경우(빈 저장소)에는 주요 스택의 구성을 함께 적어 `그대로` 를 한 번에 받을 수 있게 한다(목록: `stack-preset.sh --list`). 적힌 값은 bash 가 프론트·백엔드 구조 문서, `data-model.md` §6 마이그레이션 도구, `test-strategy.md` §2 의 단위·E2E 도구, `project-context.md` §2 폴더 배치에 적는다(출처 `init 입력`) — **사용자 결정이므로 보강 단계가 `가정:` 으로 다시 정하지 않는다**.
- **고른 것에 맞춘 문서** (bash 가 한다): 모바일·데스크톱만 고르면 프론트 구조 문서를 그 플랫폼의 절로 만든다(웹 기준의 Vite·라우터·브레이크포인트 칸이 없다) · 웹과 함께 고르면 웹 골격 끝에 플랫폼 절을 덧붙인다 · `architecture.md` §1 구성요소 표는 고른 것만 적는다(예시 블록의 Cache·MQ·Storage 는 처음부터 없다 — §2 이후의 예시는 보강 단계가 이 표에 맞춰 바꾼다) · 백엔드 프레임워크가 웹 스택과 같으면(Next.js·Nuxt·SvelteKit 이 서버까지 맡는다) `backend-architecture.md` 를 만들지 않는다.
- **테스트 명령**(`test.command`): `detect-stack.sh` 가 래퍼(`gradlew`·`mvnw`)나 `package.json` 의 `test` 스크립트를 실제로 찾았을 때만 낸다 — 확인받아 적으면 `CLAUDE.md` 의 테스트 명령 칸에 들어간다. 읽히지 않았으면 비워 두고 보강 단계가 스택에 맞춰 채운다(지어 넣지 않는다).
- **해당 없는 칸은 bash 가 `없음` 으로 적는다** — 백엔드만·CLI 의 프론트, 프론트엔드만의 백엔드, DB 를 쓰지 않는 프로젝트의 데이터. 모바일 하나만 고른 프로젝트는 스택이 정하는 언어·빌드(SwiftUI→Swift · Jetpack Compose→Kotlin · Flutter→Dart)도 프론트 구조 문서에 적는다.
- **`kind` 는 `scope` 에서 계산된다** — `scope` 를 적으면 `kind` 를 비워 둔다(프론트엔드만: 모바일만 고르면 5 · 그 밖은 1 / 백엔드 2 / CLI 3 / 풀스택 4 / 기타 6). 풀스택은 플랫폼이 모바일·데스크톱이어도 4 다.
- **정하지 않은 칸은 비우거나 `later`** — 값을 지어 넣지 않는다. bash 가 적힌 값만 다음 칸에 적는다(출처 `init 입력`): `project-context.md` §2 의 프론트·백엔드·데이터·인증·배포·UI 유무 · `frontend-architecture.md` §1 주 프레임워크 · `backend-architecture.md` §1 주 프레임워크·언어·빌드 · `data-model.md` §1 유형. `architecture.md` §1 구성요소 표와 표준 구성으로 확인받은 세부 칸은 위 「표준 구성」·「고른 것에 맞춘 문서」대로 bash 가 적는다. **그 밖의 세부 칸(런타임·`architecture.md` §2 이후의 통신·배포·구성도 등)은 bash 가 채우지 않는다** — 보강 단계가 `project-context.md` §2 를 읽고 채운다.
- **인터뷰에서 다시 묻지 않는 것**: ① `project-context.md` §2 에 출처 `init 입력` 으로 값이 적힌 칸 ② 답변 파일(`.specops/.init-answers`)에 `later` 로 적힌 키(`auth=later`·`deploy=later` — 사용자가 이미 "나중에" 를 골랐다. 미확정 마커로 두고 승인 요약에 싣는다). 답변 파일에 **키가 없거나 값이 빈** 주제만 인터뷰 후보다. 값이 적힌 칸은 보강 **시작 때** `decisions.md` 결정 표에 행으로 옮긴다(출처 `init Phase0` · 승인을 기다리지 않는다 — 사용자가 직접 정한 값이다. `가정:` 으로 정한 것은 종전대로 승인 뒤에 옮긴다). 결정 표의 `(예시)` 행은 첫 행을 옮길 때 지운다.

1. **답변 파일을 쓰고 bash 를 호출한다** — 질문의 답은 순서가 아니라 **키**로 준다:
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-project.sh --answers-template   # 키 목록·설명 (아무것도 쓰지 않는다)
   # → 사용자와 정한 값을 .specops/.init-answers 에 키=값 으로 적는다 (순서 무관)
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-project.sh --answers .specops/.init-answers [--resume] "<프로젝트명>"
   ```
   - 인자를 비우면 프로젝트명은 `basename $PWD`.
   - **빠진 키·잘못된 값·모르는 키가 있으면 rc=2 로 전부 알려 주고 아무것도 쓰지 않는다** — 알려 준 항목을 채워 같은 명령을 다시 실행한다. 어떤 키가 필요한지는 저장소 상태와 종류에 따라 다르므로(이미 있는 파일의 질문은 생략된다) 스크립트 원문을 읽어 추측하지 말고 이 출력에 따른다.
   - **사용자가 정하지 않은 값을 지어 넣지 않는다** — 스택 프로필(`scope`·`frontend.*`·`backend.*`·`db.*`·`auth`·`deploy`)·종류(`kind`)·헌법 원칙(`principles`)·DB 사용(`db`)·디자인 방향(`design`)·화면 이름(`screens`)·API 방식(`api`)은 사용자에게 묻거나 Phase 0 근거 문서에서 확인한 값만 적는다. (실기록: 묻지 않고 `skip`·`n` 을 넣어 헌법이 빈 채로 굳었다.)
   - **API 정의 방식(`api`)에도 "나중에" 가 있다** — 사용자가 방식을 아직 정하지 않았으면 `api=later` 로 적는다. bash 는 `api-spec.md` 를 Markdown 표(§1)로 우선 만들고 채택한 방식 칸을 미확정 마커로 남긴다(고른 것처럼 체크하지 않는다). 방식을 지어 `1` 로 적지 않는다.
   - **답을 stdin 으로 순서대로 넣지 않는다.** stdin 모드는 터미널에서 사람이 직접 답할 때 쓴다. 질문 수가 종류·기존 파일·메모 유무로 달라져 한 줄만 밀려도 전부 어긋난다 — 그래서 터미널이 아닌데 입력이 모자라거나 선택지가 아닌 값이 들어오면 스크립트가 rc=2 로 멈춘다.
   - **DB 엔진만 미뤘으면 `db.engine=later`** — DB 는 쓰는 것으로 보고 테이블 설계서를 만들며 엔진 칸은 미확정으로 남는다(`db` 줄은 적지 않아도 된다). DB 를 쓸지부터 정하지 않았으면 사용자에게 묻는다.
   - **산출물과 이름이 같은 파일이 이미 있으면 `conflict` 를 사용자에게 묻고 적는다** — 답변 파일을 쓰기 전에 `PRD.md`·`CLAUDE.md`·`README.md`·`DESIGN.md` 가 있는지 보고, 있으면 첫 질문 묶음에서 "보존(skip) / 덮어쓰기(overwrite)" 를 묻는다. 묻지 않고 `conflict=skip` 을 적지 않는다(실주행 20261203: 키가 빠져 rc=2 가 난 뒤 묻지 않고 정했다).
   - **답변 파일은 Write 도구로 쓰고, `init-project.sh` 는 그 뒤 단독 Bash 호출로 실행한다** — 파일 쓰기(heredoc)·`--mark`·`--answers` 를 한 호출에 묶지 않는다. 묶으면 실행 전 검사가 판정하지 못해 막힌다(실주행 6건 중 4건에서 1~3회 헛돌았다).
   - `.specops/.init-answers` 는 `.specops/.gitignore` 의 `.init-*` 규칙으로 무시된다. **종결 스크립트가 지운다** — 직접 지우거나 사용자에게 지울지 묻지 않는다.
   - `--resume`: 기존 파일 보존·누락 파일만 생성 (부분 부트스트랩 재개 시 사용). 화면 목록 표와 `.specops/.gitignore` 도 보존 대상이다 — 표에는 새 이름만 덧붙고, `.gitignore` 는 빠진 규칙만 파일 위쪽에 보충한다(사용자 규칙이 뒤에 있어 우선한다 · 구 규칙 `…-*/` 은 `…-*/*` + `intent.md` 예외로 이관).
2. **bash 10 Phase 진행** (그 뒤는 Phase 11.5 인터뷰 → Phase 11 보강 순서다 — 번호와 실행 순서가 다르다):
   - Phase 1: 사전검사 (git/.specops/memory 검사 + 14종 파일별 표(존재 여부 — 활성은 Phase 2 KIND 가 정한다) + 충돌 정책). 브레인스토밍 메모 있으면 **BM_REF=y 자동**(Phase 0 확인 후 재질문 없음).
   - Phase 2: 종류 분류 (Web/UI · BE/API · CLI/lib · 풀스택 · 모바일 · 기타). 고른 종류는 Phase 10 이 `project-context.md` 머리에 `<!-- specops:project-kind: N -->` 로 적는다 — foundation 필수 판정과 다음 `--resume` 이 추정 대신 이 값을 쓴다(`--resume` 이고 종류가 기록돼 있으면 `kind` 를 비워 두거나 생략할 수 있다 — 기록이 없는 기존 프로젝트는 답해야 한다).
   - Phase 3: 헌법 5원칙 입력 ('skip' 가능)
   - Phase 4: PRD — 답변 파일의 `prd.*` 6키 (stdin 모드는 numbered list · 구 `.init-prd-fields` 도 읽는다)
   - Phase 5: CLAUDE.md 자동 생성 (PRD §1 + constitution 원칙 5개 인용). 산출물 인덱스는 Phase 10 이 이 프로젝트에 없는 문서의 줄을 뺀다(init 이 쓴 CLAUDE.md 만)
   - Phase 6: DESIGN.md (UI/풀스택/모바일만) — 디자인 방향 카탈로그(`templates/design-directions.md`, 9개)에서 1택 → 방향 선언·다이얼·§1 팔레트 9색·§8 방향 특성을 채운다
   - Phase 7: 화면 **이름 목록만** → `screens-overview.md` 표. **`screens/*.{md,html}` 껍데기 미생성**. 표가 이미 있으면 **보존**하고 표에 없는 이름만 끝에 덧붙인다(기존 행·손으로 쓴 줄 무변경)
     - **★ 이 목록의 소비자**: `/design-screen(s)`(fence 갱신) · **`/start-all` Phase 2.5-A**(Step 1 `list` 로 화면셋에 합류 · `designed` 로 설계 완료분 제외 · Step 4 `sync` 로 갱신 · `diff` 로 잔여 고지 — 20260906 배선). 마스터에만 있고 어느 FR 도 언급하지 않은 화면은 **queue 헤더에 고지**되며, 비차단이므로 batch 는 계속 진행된다.
   - Phase 8: 종류별 산출물 매트릭스 (8a~8i: requirements/architecture/frontend/backend/data-model/api-spec/api-spec-consumer/test-strategy/process-design)
     - `api-spec-consumer.md`(8g)는 **14종 밖**이다 — UI·모바일 + 소비 계약 `y` 일 때만 생성된다.
   - Phase 9: README.md 자동 생성 (PRD §1 인용)
   - Phase 10: `.specops/.gitignore`(없으면 생성 · 있으면 **병합** — 사용자 규칙 보존) + session-progress + **원장 골격**(`project-context.md`·`decisions.md`) + **스테이징만**(커밋은 Phase 11 단일 · 범위는 init 산출물뿐 — 미리 stage 돼 있던 다른 파일·기존 앱의 `screens/` 는 건드리지 않는다). `SPECOPS_INIT_COMMIT_NOW=1` 이면 bash에서 즉시 커밋. 종결 커밋은 Phase 11 의 `init-finalize.sh` 가 수행.
3. **Phase 11 — Light enrich** (bash 종료 후, 아래 §Phase 11 섹션 준수)
4. **설계 통합 뷰 생성** (생성물이라 커밋 대상이 아니다): `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/design-overview.sh` 를 실행하고 출력된 경로를 사용자에게 알린다("전체 설계를 한 화면에서 보려면 `<경로>` 를 브라우저로 여세요"). **두 번 만든다** — ① Phase 11 승인 게이트 직전(보강·설계 리뷰 반영 뒤 — 사용자가 이 HTML 로 화면·인터페이스 설계를 보고 승인한다 · 수정 요청을 반영해 게이트를 다시 받을 때마다 다시 만든다) ② 종결 커밋 뒤(커밋된 내용과 같은 지문으로 남긴다). 실패(rc≠0 — python3 부재 등)는 1줄 고지만 하고 부트스트랩을 실패로 만들지 않는다 — 게이트는 요약만으로 받는다. `--enrich` 도 같다.
5. 종료 후 안내는 **종류를 따른다** — bash 가 Phase 10 끝에 낸 "그다음:" 줄을 그대로 전한다. UI·백엔드·풀스택·모바일은 `/start-foundation`(공통부) → `/start-all`(일괄), CLI·기타는 `/start` 다. `/start-all` 은 앞의 네 종류에서 공통부가 끝나지 않았으면 Phase 0 에서 멈추므로 `/start-all` 을 먼저 권하지 않는다.

## Phase 11 — Light enrich (bash 종료 후)

bash 10 Phase 가 생성한 산출물은 템플릿 골격이다. Phase 11 에서 LLM 이 **핵심 문서만** 프로젝트 특화 초안으로 보강한다.

**용도 선언**: 산출물은 **개발 기준 문서**다 — specifying·planning·implementing 이 재작성 없이 인용·소비한다. 보강은 정확·상세·정직해야 한다.

**문서별 보강 깊이 (Light enrich) — 최소 깊이 기준**:

**보강 순서 (고정)** — 앞 단계의 산출이 뒤 단계의 입력이다:
1. `requirements.md` — M1 FR 분해와 `[공통]` 표기
2. **M1 범위표** `.specops/.init-design/m1-scope.md` — M1 FR(`[공통]` 제외)마다 화면·엔드포인트·테이블을 근거(PRD·근거 문서의 문장)와 함께 적는다. 근거가 없는 것은 넣지 않는다. 범위표에 **업무 규칙** 절을 둔다 — 수치·기한·상한이 있는 규칙마다 한 문장으로, 단위(날짜인가 시각인가)·경계(포함인가 미만인가)·기준(요청 시점인가 오늘인가 · 시간대)까지 적는다. 뒤 단계의 모든 문서는 이 문장을 그대로 따른다(문서마다 다시 풀어 쓰지 않는다). **규칙의 정본은 `requirements.md` 의 `## 업무 규칙 (M1)` 절이다** — 범위표에 적은 문장을 번호(R1…)째 그 절에 그대로 옮기고, 커밋되는 문서(화면 스펙·`api-spec`·`data-model`·`process-design`)는 범위표가 아니라 그 절의 번호를 가리킨다. 범위표는 `.init-*` 로 무시되는 로컬 파일이라 다른 곳에서 받으면 없다(실주행 20261203: 규칙 원문이 커밋된 문서 어디에도 없었다). 규칙이 없으면 절을 만들지 않는다
3. `process-design.md` — 범위표의 화면·API·테이블을 프로세스로 잇는다
4. M1 화면(스펙 + 목업 + 촬영) → 5. 인터페이스(`api-spec`·`data-model`)
6. 나머지 깊게 대상(`PRD`·구조 3종·`test-strategy`·`DESIGN`)과 M2 이후 화면 초안 — 이 중 화면·인터페이스가 읽지 않는 문서(구조 3종·`test-strategy`)와 M2 이후 화면 초안은 8번의 화면 전문가가 도는 동안 쓴다(아래 규약). `DESIGN` 과 `PRD` 는 7번 전에 끝낸다 — 자가 점검이 `DESIGN` 의 원형·상태 표현과 `PRD` 의 가정을 읽는다
7. 리뷰 전 자가 점검 → 8. 화면 전문가 → 설계 리뷰 (§M1 설계 완료 규약)

범위표를 먼저 확정하는 이유: 종전엔 범위를 같은 단계에서 쓰는 `process-design.md` 로 정해 순환이었다. 화면·인터페이스를 설계하다 범위가 늘면 **범위표를 먼저 고친다** — 범위표에 없는 엔드포인트·테이블은 설계에 넣지 않는다. 전문가·리뷰어 프롬프트에 범위표 경로를 함께 준다. `.init-*` 규칙으로 무시되는 로컬 파일이다.

**깊게** (원칙: bash 생성분 · 해당 KIND만 — 예외: `screens/<name>.md` 는 bash 비생성분이라 보강이 아니라 **새로 만든다**. `process-design.md` 는 bash 가 골격을 만들며 KIND 조건이 붙지 않는다):
- `PRD.md` — **사용자가 준 6필드 값(한 줄·페르소나·가치제안 3개·M1~M3)은 건드리지 않는다**(사용자 응답 덮어쓰기 금지 — 절 전체가 아니라 그 값이다). 보강 대상은 그 밖에 자리표시자·`<TODO>` 가 남은 칸 전부다: 목적·성공 판정 · 부차적 페르소나(없으면 `해당 없음`) · NFR · 제외 범위 · 기술 스택(`project-context.md` §2 를 따른다). e2e V21 이 `PRD.md` 를 스캔 대상으로 **지정**하므로 담당이 비면 게이트가 검사만 하고 채우는 주체가 없다(20260806 실측: 부트스트랩 직후 원시 `<TODO>` 10곳 잔존).
- `requirements.md` — M1 FR 세부 분해(must) + M2/M3 시점 명시(should). **분해 규칙 — 번호를 다시 매기지 않는다**: bash 가 만든 시드 3행(FR-1~3 = M1~M3)과 `<!-- seed-fr: FR-1,FR-2,FR-3 -->` 줄은 **그대로 둔다**. 세부 FR 은 `FR-4` 부터 표 끝에 덧붙이고 마일스톤 칸에 부모 시드의 마일스톤을 적는다(M1 세부를 먼저, 그 뒤 M2·M3 — 한 번 매긴 번호는 바꾸지 않는다 · 나중에 늘면 끝 번호 다음을 쓴다). 시드 행은 같은 마일스톤에 세부 FR 이 생기면 `/start-all` 이 묶음 제목으로 보고 건너뛴다(`seed-decomposed`) — 시드를 지우거나 세부 FR 로 바꿔 쓰지 않는다. §5 마일스톤별 분기의 `포함 FR` 에 덧붙인 번호를 적는다
- `api-spec.md` · `data-model.md` — PRD에서 도출된 실 엔드포인트·엔티티. M1 범위는 §M1 설계 완료 규약까지 간다. **`<!-- specops:example:start -->`…`:end -->` 예시 블록은 마커째 삭제**한다(전자상거래 샘플 — ERD·엔티티 표·인덱스 표·오류 형식 예·방식별 스키마 예. 남기면 유령 스키마가 설계 계약이 되고 **종결 커밋이 멈춘다**). 블록을 지웠으면 그 블록을 가리키던 머리의 `⚠️ … 예시이며 …` 안내 줄도 지운다(가리킬 예시가 없다 — `architecture.md` 도 같다).
- `frontend-architecture.md` · `backend-architecture.md` — 스택 표 실값
- `architecture.md` — 이 프로젝트의 실제 구성요소·통신·배포·구성도. §1~§3 표·§5 구성도·§6 매핑의 예시 블록(Cache·MQ·CDN 등)은 실제 구성으로 바꾸고 마커째 지운다 — 쓰지 않는 구성요소를 남기지 않는다(20261113 깊게 승격 — specifying 이 읽는다)
- `test-strategy.md` — 테스트 도구·실행 명령·mock 정책. 스택이 정해졌으면 그 스택의 실제 도구와 명령으로 채우고 `CLAUDE.md` 의 `<TEST_COMMAND>` 도 같은 명령으로 채운다(`CLAUDE.md` 는 얕게 대상이지만 **이 칸은 예외**다). 칸에 이미 명령이 있으면(저장소에서 읽어 확인받은 `test.command`) 그대로 둔다. 저장소에 아직 래퍼·`package.json` 이 없으면(빈 저장소) 스택에서 정해지는 명령을 적되 바로 윗줄에 `<!-- 가정: 스캐폴딩 전 — 공통부를 만든 뒤 실제 명령으로 확인 -->` 을 달고 다이제스트에 싣는다. 프론트·백엔드가 따로인 풀스택은 **한 줄에 하나씩 여러 줄**로 적는다(예: `cd backend && ./gradlew test` / `cd frontend && npm test` — `&&` 로 한 줄에 잇지 않는다). 커버리지 임계값처럼 사용자가 정하지 않은 값은 미확정 마커다(지어내지 않는다). §4·§4.5·§6.5 는 플러그인 계약이라 고치지 않는다(20261113 깊게 승격 — planning·tdd·테스트 전문가·코드 리뷰어가 읽는다)
- `screens/<name>.md` + `screens/<name>.html` — **UI KIND일 때만**. 입력은 `screens-overview.md` fence 안 화면 이름 목록. 상세는 아래 §화면 보강 규약 · M1 범위 화면은 §M1 설계 완료 규약
- `process-design.md` — 업무 프로세스 설계. `templates/process-design.md` 기반으로 `.specops/memory/process-design.md` 를 **채운다** — 골격은 bash Phase 8i 가 만든다(정본 14종 편입, 20261008). 골격이 없으면(`--enrich` 로 들어온 구 프로젝트) 같은 템플릿으로 새로 만든다. **KIND 무관 항상 산출**(CLI 도 `사용자 → 명령 → 처리 → 출력` 흐름을 갖는다). 프로세스마다 트리거·행위자·화면·API·테이블·결과·예외
  - **하류 이관** (`--enrich` · `--resume` 실행 시): 구 이름 `.specops/memory/intent.md` 가 프로세스 형식(본문에 `트리거`)으로 있고 `process-design.md` 가 없으면 `git mv .specops/memory/intent.md .specops/memory/process-design.md` 를 제안한다 [y/n]. 사용자가 거절하면 그대로 둔다 — **자동 개명·덮어쓰지 않는다**. `§auto` 는 제안만 기록하고 변경하지 않는다
- `DESIGN.md` — **UI KIND일 때만**. bash 가 채우는 것은 방향 선언·다이얼·§1 팔레트 9색·§8 방향 특성뿐이다 — **나머지 대괄호 자리표시자(`[font]`·`[N]px`·`[원칙 1]` 등)와 `#______` 색을 전부 채운다**(§1 나머지 색·Gradient·Dark Mode · §2 서체 · §3 간격 · §4 컴포넌트 · §5 모션 · §8 권장 패턴 · §9 원칙·금지 패턴·추가 지침). 근거 4원으로 정해지지 않는 값은 `가정:` 을 붙여 정하고 다이제스트에 싣는다 · 쓰지 않는 항목은 `Not applicable`. 남기면 **종결 커밋이 멈춘다**(자리표시자 검사가 이 표기를 본다 — 20261203). 머리의 `디자인 방향` 선택을 `decisions.md` 결정 표에 행으로 upsert 한다(주제 `디자인 방향` · 출처 `init Phase6`) — 그 행의 이유·검토한 대안 칸도 채운다(근거가 없으면 비운다)

**얕게/스킵** (골격·placeholder 유지 허용):
- `constitution.md` · `CLAUDE.md` · `README.md` (`test-strategy.md`·`architecture.md` 는 위 깊게 대상이다 — 자리표시자가 남으면 종결 커밋이 멈춘다)
- `screens-overview.md` — 골격 유지. **예외: 화면을 보강한 행의 목적 칸만** 갱신(아래 §화면 보강 규약). 표의 나머지(이름·제목·링크)는 Phase 7 bash 소유라 건드리지 않는다. 화면을 하나라도 보강했으면 §2 화면 흐름·§5 인증 가드의 샘플을 §1 화면으로 바꾸고, §3 공통 영역·§4 반응형 정책도 **보강한 화면이 실제로 쓰는 값**(분기 폭·메뉴 배치·푸터 유무)으로 맞춘다 — 템플릿 기본값(640/1024px · 3열)을 화면과 다른 채 두면 설계 리뷰가 지적한다. 꼬리 줄 작성자가 비어 있으면 채운다(bash 가 채우지만 `--enrich` 로 들어온 옛 문서에는 남아 있다)(근거 없는 전이·권한은 미확정 마커 — 샘플을 남기면 설계 리뷰가 지적하고 종결 뒤 미채움으로 남는다)
- **헌법이 skip 으로 남았으면**(`constitution.md` 의 원칙 이름이 자리표시자 · `CLAUDE.md` 의 원칙 줄이 미확정 마커) 승인 게이트 요약에 "헌법 원칙 미작성" 을 한 줄로 알린다 — 사용자가 원칙 5개를 주면 `constitution.md` 와 `CLAUDE.md` 원칙 줄을 함께 채운다. 종결 커밋도 같은 경고를 낸다(막지 않는다). 원칙을 지어내지 않는다
- **사용자가 원칙을 직접 줬으면 규칙·근거 칸을 지어 쓰지 않는다** — bash 가 규칙 칸에 사용자의 문장을 그대로, 근거 칸에 미확정 마커를 적어 둔다. 보강은 사용자가 **말한 이유**가 있을 때만 근거 칸을 채운다. 규칙 문장을 다듬거나(MUST·범위 추가) 근거를 풀어 쓰고 싶으면 그 문장에 `가정:` 을 붙이고 승인 게이트의 가정 목록에 번호로 싣는다 — 헌법은 불변 원칙이라 확인 없이 들어간 문장이 그대로 기준이 된다(실주행 20261203: 사용자가 말한 적 없는 사실이 근거로 적혔고 가정 목록에는 없었다).

**Phase 11.5 — 단일 라운드 사전 인터뷰** (보강 전 — 대화형 전용):
- 보강 **직전**, 근거 부족으로 `가정:`·미확정 마커가 될 **결정급**만 질문으로 변환한다.
- **상한**: **총 최대 10문항 — 업무 규칙 최대 7 + 그 밖 최대 3** (단일 라운드 · 한 메시지. 20261203 — 종전 총 최대 5문항에서는 스택·헌법 문항에 밀려 업무 규칙이 범위 밖으로 처리됐다). 스택 프로필로 정했거나 `later` 로 미룬 주제는 후보에서 뺀다(위 §스택 프로필 「인터뷰에서 다시 묻지 않는 것」).
  - **업무 규칙 (최대 7)**: M1 을 설계하려면 정해야 하는 수치·경계·권한(단위·상한·기간·누가 할 수 있나 · 취소·수정 조건 · 동시 요청의 승자). 화면과 API·테이블 제약이 여기서 갈린다. 후보가 넘치면 **결정급 우선**으로 고른다 — 화면·제약이 달라지는 것부터 고르고 나머지는 `가정:` 으로 정해 다이제스트에 싣는다.
  - **그 밖 (최대 3)**: 데이터 경계 · 아직 정하지 않은 스택·인증·배포 · 헌법.
  - **질문마다 추천안을 함께 적는다** — `추천: <안> (이유 한 줄)`. 사용자가 "추천대로" 라고 답하면 추천안이 그 사용자의 결정이다(`가정:` 이 아니다 — 출처 `init Phase11.5` 로 결정 표에 적는다). 추천할 근거가 없으면 추천을 지어내지 않고 선택지만 낸다.
- **헌법이 skip 이면 「그 밖」 3문항 안에서 1문항으로 묻는다** — "헌법 원칙 5개를 지금 정할까요? [직접 입력 / 나중에]". 원칙 후보를 지어 선택지로 내놓지 않는다(근거 문서에 원칙으로 읽히는 문장이 있으면 그 문장만 인용해 보인다). "나중에" 면 그대로 두고 승인 요약과 종결 출력이 알린다. 답변 파일 단계에서 사용자가 이미 "나중에" 라고 정했으면 다시 묻지 않는다.
- 객관식 우선. **모든 질문에 "모름/나중에" 선택지 필수** — 해당 답변은 미확정 마커로 남긴다.
- **"나중에" 로 답한 질문은 주제를 한 줄씩 `.specops/.init-deferred` 에 덧붙인다**(주제 이름만 · 40자 이내 · 예: `취소 수수료 규칙`). 종결이 이 파일과 답변 파일의 `later` 키를 합쳐 "미룬 결정 N개" 로 먼저 말한다 — 적지 않으면 그 결정은 마커 수에만 섞여 보인다. 파일은 `.init-*` 규칙으로 무시되고 종결이 지운다.
- 답변은 근거 ④(인터뷰 응답)로 편입 — 마커/가정 대신 실값 기재.
- **질문 스킵 주권**: 사용자가 "질문 스킵" 응답 시 인터뷰 없이 아래 현행 흐름(가정:/마커)으로 진행.

**§화면 보강 규약** (UI KIND 전용 — `/design-screen(s)`·`specifying-ko` Step 5.5 와 동일 계약):

- **입력**: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-screens-overview.sh list` 로 마스터 화면 이름을 얻는다.
- **셸 3종 제외**: `app-shell`·`layout`·`login` 은 **생성하지 않는다** — `/start-foundation` Step 5.5 의 몫이고 그쪽만 `<!-- foundation-shell -->` 마커를 단다. init 이 먼저 만들면 foundation 이 덮어써 이름이 충돌한다. 표에는 이름만 남는다.
- **산출**: `templates/screen.md` 기반으로 `screens/<name>.md` 를, `templates/screen.html` 기반으로 `screens/<name>.html` 을 **함께** 생성한다. 양쪽의 `<!-- specops:screen-placeholder ... -->` 줄을 **삭제**한다 — `.html` 은 `design-screen.sh` 가 **마커만** 보므로 이 삭제가 곧 채움 선언이다.
- **채움**: 필수 8섹션(목적·Layout·Components·States·Interactions·필드 정의표·데이터 소스·에러 메시지)을 **모두** 둔다. PRD 로 도출되지 않는 항목은 `<미확정 — 근거 필요>` 로 채운다 — 이 마커는 `design-screen.sh` 의 "헤더+본문 존재" 판정을 통과하고 `scan-enrich-placeholders.sh` 제외 ①에도 걸리므로 **두 게이트가 함께 통과**한다. 조건부 4섹션(RBAC·반응형·접근성·진입/이탈)은 해당할 때만 넣는다.
- **DESIGN.md 준수**: `DESIGN.md` §6.1 화면 원형 · §7 상태 표현을 읽고 따른다(부재 시 skip). `/design-screen(s)` 와 동일 의무다.
- **표 목적 칸 갱신**: 보강한 화면의 `screens-overview.md` 행에서 목적 칸(셋째 칸)의 `예정 — /start-all Phase 2.5` 를 `init 보강 (미확정 <N>)` 으로 바꾼다(`<N>` = 그 화면에 남은 미확정 마커 수). **마커 수 상한은 두지 않는다** — 상한은 근거 없는 숫자이고, 남은 미확정은 `/start-all` Phase 2.5 가 FR 확정 후 메운다. M1 범위 화면이 아래 §M1 설계 완료 규약의 리뷰를 통과하면 이 칸은 `init 설계 완료 (미확정 <N>)` 이 된다.
- **비UI KIND**: 화면 보강 전체를 graceful skip 한다(FAIL 아님).

**§M1 설계 완료 규약** (20261112 — 첫 마일스톤 범위의 화면·인터페이스는 init 에서 끝낸다):

> 왜: 종전에는 init 이 화면·IF 를 초안으로 한 번 쓰고 `/start-all` Phase 2.5 가 같은 것을 다시 설계·리뷰·승인했다(설계 2회·승인 2회). 게다가 init 끝의 설계 통합 뷰에는 뒤에서 할 설계가 보이지 않았다. M1 범위만 init 에서 설계 완료로 올리고, 사용자는 init 의 승인 1회에서 통합 뷰로 확인한다.

- **범위 판정**: `requirements.md` 의 M1 FR 가운데 `[공통]`(foundation 범위)이 아닌 것이 대상이다. 그 FR 이 쓰는 화면·엔드포인트·테이블은 M1 범위표(`.specops/.init-design/m1-scope.md` — 위 「보강 순서」 2번)가 정한다. 어느 마일스톤에 속하는지 근거가 없는 화면은 M1 로 올리지 않는다(초안으로 둔다) — 추정으로 M1 에 넣으면 그 판단을 `가정:` 으로 다이제스트에 싣는다. M2 이후 범위는 위 §화면 보강 규약의 초안 그대로다(`init 보강`).
- **셸 3종은 여기서도 만들지 않는다** — `app-shell`·`layout`·`login` 과 `[공통]` FR 의 공통 API·공통 테이블은 `/start-foundation` 몫이다.
- **화면 (UI KIND)**: M1 화면은 필수 8섹션을 실값으로 채운다. 근거 4원으로 정해지지 않는 값은 `가정:` 을 붙여 정하고 다이제스트에 싣는다 — `<미확정 — 근거 필요>` 는 가정조차 세울 수 없는 것(외부 계약·사용자만 아는 수치)에만 남긴다. 목업은 `templates/frontend-design-guide.md` 를 그대로 따르고(디자인 계획을 `.md` 의 `## 디자인 계획` 절에 쓴다 · 업무 화면 보충은 `templates/screen-design-guide.md`), 화면마다 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/screen-shot.sh screens/<name>.html .specops/.init-design/shots/<name>` 로 1280·390 두 장을 찍어 Read 로 보고 1~2회 다듬는다. `SCREEN-SHOT: SKIP`(rc 3)이면 다듬기 없이 진행하고 승인 요약에 "촬영 못 함 — <name>" 을 적는다(본 것처럼 적지 않는다). 입력 접근성(label for↔id)은 `/design-screen` 과 같은 요건이다.
- **공통 테이블을 참조할 때**: M1 테이블이 `[공통]` 범위의 테이블(예: `users`)을 FK 로 가리키면 그 테이블을 `data-model.md` 에 **참조에 필요한 최소 컬럼만**, FR 칸 `공통` 으로 적는다(확정은 `/start-foundation` 몫 — 컬럼 구조는 `가정:`).
- **인터페이스 (api-spec·data-model 이 있는 KIND)**: M1 화면의 `## Interactions` 를 우선해 엔드포인트·테이블을 도출한다(화면이 없으면 M1 FR 에서). `api-spec.md` 채택 정의방식 섹션에 메서드·경로·요청/응답·인증·오류를, `data-model.md` 에 엔티티 표·ERD·인덱스를 채운다. **정합**: 서버를 부르는 Interaction 마다 대응 엔드포인트 행이, 화면의 데이터 소스·필드마다 대응 엔티티·컬럼이 있어야 한다. **추적 칸을 채운다** — 화면 스펙의 `**관련 FR**` 줄과 엔드포인트·엔티티 표의 FR 칸(공통부면 `공통`). 어느 FR 도 요구하지 않는 엔드포인트·테이블은 넣지 않는다(설계 리뷰가 고아 계약으로 지적한다). 가정 규칙은 화면과 같다.
  - **기존 저장소(코드가 이미 있는 경우)는 현행 엔드포인트를 코드에서 읽어 싣는다** (실주행 20261203: 이미 있는 FastAPI 라우트가 `api-spec.md` 에 없었다) — 라우트 선언(`@app.get`·`@RequestMapping`·`router.` 등)을 `Grep` 으로 찾아 `api-spec.md` 에 `## 현행 엔드포인트 (코드 기준)` 절로 메서드·경로·출처 파일(`path:line`)만 적는다. 요청/응답 형태는 코드에서 읽히는 것만 적고 못 읽은 칸은 미확정 마커로 둔다. 새로 설계하는 M1 엔드포인트와 섞지 않는다 — 현행은 사실, M1 은 설계다. 같은 경로를 M1 이 바꾸면 "변경" 표시를 한다. 같은 방식으로 `data-model.md` 에 기존 모델·마이그레이션이 읽히면 `## 현행 모델 (코드 기준)` 절을 둔다. 읽을 코드가 없는 빈 저장소는 이 절을 만들지 않는다.
- **리뷰 전 자가 점검** (전문가·리뷰어를 부르기 전 — 20261113): 실주행에서 설계 리뷰 1회차가 FAIL 해 재리뷰 1회(약 5분 + 반영)가 더 들었다. 리뷰어가 볼 것을 먼저 본다. 고친 화면은 다시 찍는다.
  1. **계측**: 화면마다 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-screen-quality.sh screens/<name>.md screens/<name>.html` — 리뷰어가 Important 로 올리는 품질 6종(상태 설계·접근성·디자인 토큰·문구·원형 규칙·안티패턴)이 이 출력이다. 적중을 고친다(계측기는 항상 rc 0 이다 — 출력의 적중 줄을 읽는다).
  2. **DESIGN 대조**: `DESIGN.md` §6.1 에서 그 화면 원형의 필수 요소를, §7 에서 상태 표현(로딩·빈·오류 — 오류 요약 배너 같은 공통 표현 포함)을 읽고 화면 스펙의 Layout·States 와 목업에 빠진 것이 없는지 화면마다 확인한다. 계측기는 이 대조를 하지 않는다(실주행 1회차 FAIL 의 원인이 §7 오류 요약 배너 누락이었다).
  3. **추적·정합**: `**관련 FR**` 줄과 FR 칸이 채워졌는가 · Interaction 마다 엔드포인트가, 데이터 소스마다 엔티티가 있는가 · 범위표에 없는 엔드포인트·테이블이 없는가.
  4. **업무 규칙 정합**: 범위표의 업무 규칙마다 그 규칙이 나오는 곳을 전부 `grep` 으로 찾아(requirements · decisions · PRD 가정 · api-spec 의 요청 칸과 오류 코드 카탈로그 · data-model 제약 · 화면의 필드 검증 규칙과 에러 문구) 단위·경계·기준이 범위표의 문장과 같은지 본다. 어긋난 곳은 범위표 쪽으로 맞춘다. (2차 실주행 1회차 FAIL: "2주 뒤까지" 가 한쪽은 요청 시점부터 14일(시각), 다른 쪽은 오늘+14일(날짜)였다.)
  5. **경합·재시도 정합**: 상태를 바꾸는 Interaction 마다 넷을 본다 — ① 다른 사용자가 먼저 바꾼 경우의 응답(409 등)과 그 화면 문구·복구 경로가 있는가 ② 그 문구와 버튼이 api-spec 의 멱등 정책과 맞는가(재시도 불안전인 요청에 "다시 시도" 를 권하지 않는다 · 재시도 안전이면 그 근거가 정책에 있다) ③ 같은 요청을 두 번 보내는 것(연속 클릭·새로고침)을 화면이 막는가 ④ 그 충돌을 끝내 막는 제약이 data-model 에 있는가(화면 검사만으로는 동시 요청을 막지 못한다). (2차 실주행 1회차 FAIL: 409 충돌 문구가 멱등 정책과 어긋났다.)
- **화면 전문가 1회 → 설계 리뷰 1회** (M1 화면 또는 M1 인터페이스를 하나라도 만들었을 때 · 두 프롬프트 모두에 M1 범위표 경로를 준다):
  1. M1 화면이 있으면 `Agent` 도구 `subagent_type: "devfsd:ui-designer-ko"` 1회 — **백그라운드로 띄우고**(`run_in_background`) 기다리는 동안 보강 순서 6번의 남은 문서를 쓴다(전문가가 읽는 파일은 그동안 고치지 않는다 · 실측: 기다리기만 하면 약 5분이 빈다). 입력은 경로만(M1 `screens/<name>.md`·`.html` · 촬영 폴더 `.specops/.init-design/shots/` · `requirements.md` · `DESIGN.md`), 산출은 `.specops/.init-design/experts/ui.md`(산출 경로의 `<FID>` 자리에 `.init-design` 을 쓰고 spec·AC 대신 `requirements.md` 의 M1 FR 을 본다고 프롬프트에 적는다). 지적은 반영하거나 기각해 그 파일 끝 `## 반영` 에 **지적마다 1줄**(`반영|기각|부분 반영 — 무엇을 · 기각 사유`)로 적고, `## 확인 필요` 질문은 승인 게이트에서 함께 묻는다. 답을 받기 전에는 전문가의 추천안을 `가정:` 으로 스펙에 적고 다이제스트에 싣는다(답이 오면 고친다 — 화면을 미확정으로 비워 두지 않는다). 지적이 응답 필드·엔드포인트를 요구하면 **범위표를 먼저 고치고** 인터페이스에 최소한만 반영한다. `DESIGN.md` 에 대한 지적(빠진 토큰 등)은 이 반영 단계에서 고친다(전문가가 도는 동안에는 고치지 않는다). 목업을 고친 화면은 **한 번** 다시 찍고 계측한다.
  2. `Agent` 도구 `subagent_type: "devfsd:design-reviewer-ko"` 1회 — 컨텍스트는 `init` 모드(BATCH_ID·FID 없음) · M1 FR 목록(`requirements.md`) · M1 화면 목록 · 촬영 폴더 · `api-spec.md` · `data-model.md`. 프롬프트에 "보고서 첫 줄에 `DESIGN-REVIEW-MODE: init`" 을 적는다 — 저장 훅이 그 줄을 보고 보고서 전문을 `.specops/.init-design/design-review.md` 로 옮긴다(부모가 옮겨 적지 않는다 · 리뷰 뒤 그 파일이 없으면 훅이 꺼진 환경이므로 그때만 부모가 리뷰어 출력을 그대로 저장하고 승인 요약에 "리뷰 보고서 수동 저장" 을 적는다). 프롬프트에 계측기 절대 경로(`"${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-screen-quality.sh` 를 펼친 값)를 적는다 — 리뷰어는 프로젝트 폴더에서 돌아 플러그인 위치를 모른다(실측: 경로를 안 주면 찾는 데 약 2분 반). `FAIL` 이면 이슈를 고치고 **1회만** 다시 dispatch 한다 — 재리뷰 프롬프트에는 1회차 보고서 경로와 고친 내역을 주고 범위를 "1회차 Critical·Important 가 해소됐는가 + 그 수정이 새로 만든 불일치" 로 적는다(전체를 다시 판정시키지 않는다 — 1회차가 이미 전체를 봤다 · 실측: 전체 재판정 293초 · 범위 한정 92초). 지정 모델을 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 부른다(부모가 대신 리뷰하지 않는다).
  - `.specops/.init-design/` 은 `.specops/.gitignore` 의 `.init-*` 규칙으로 무시된다(커밋 대상이 아니다).
- **설계 완료 표지 — 리뷰를 통과한 것에만 단다** (`/start-all` Phase 2.5 가 이 표지를 보고 건너뛴다):
  - 화면: `screens-overview.md` 그 행의 목적 칸을 `init 설계 완료 (미확정 <N>)` 으로 쓴다. 판독은 `check-screens-overview.sh designed`.
  - 인터페이스: `api-spec.md`·`data-model.md` 머리(제목 줄 아래)에 `<!-- specops:init-designed: M1 -->` 한 줄을 넣는다.
  - **종결 커밋이 표지를 검증한다** — 이번에 새로 단 표지를 `.specops/.init-design/design-review.md` 와 대조해, 보고서가 없거나 `SKIP` 이면 전부, `FAIL` 이면 Critical·Important 이슈 줄이 가리키는 화면(`screens/<name>.md` 표기)·인터페이스(`api-spec`·`data-model` 표기)의 표지를 `init 보강` 으로 내리고 알린다.
  - 재시도 뒤에도 `FAIL` 이면 남은 이슈가 걸린 화면에는 표지를 달지 않고(`init 보강` 으로 둔다) 이슈가 인터페이스에 걸렸으면 머리 주석도 넣지 않는다 — 남은 이슈는 승인 요약에 싣고, 표지 없는 것은 `/start-all` Phase 2.5 가 종전대로 설계·리뷰한다. 리뷰를 돌리지 못했으면 아무 표지도 달지 않는다.
- **graceful skip**: 비UI KIND 는 화면 축을, `api-spec.md`·`data-model.md` 가 둘 다 없는 KIND(CLI·라이브러리 등)는 인터페이스 축을 건너뛴다. 두 축이 다 없으면 이 규약 전체를 건너뛴다(FAIL 아님 · 전문가·리뷰 dispatch 없음).

**사실성 계약 (karpathy-ko)**:
- 서술 근거는 **근거 4원**만: ① 사전 문서(브레인스토밍 메모 · Phase 0 에서 사용자가 확인한 기존 기획 문서) ② 사용자 응답(Phase 2~8 입력) ③ 검증 가능한 사실 ④ 인터뷰 응답(Phase 11.5). 이 외 창작 금지.
- **일반론 boilerplate 금지** — 어느 프로젝트에나 맞는 문장 대신 프로젝트 특화 구체값(이름·수치·결정)으로 작성.
- 불확실 항목은 `<미확정 — 근거 필요>` 마커로 남긴다. **깊게 대상 문서**에는 원시 placeholder `<...>` 를 남기지 않는다(미확정 마커만 허용) — 얕게/스킵 문서의 골격 placeholder 는 위 깊이 규칙대로 남을 수 있고, 종결 커밋이 남은 건수를 알린다.
- **사용자가 미룬 결정의 주제에는 `가정:` 으로도 값을 정하지 않는다** — 답변 파일의 `later` 키와 `.specops/.init-deferred` 의 주제는 미확정 마커로 둔다. 목업에 보여 줄 값이 꼭 필요하면 그 자리에 "임시 표시 — 미룬 결정"이라고 적고 요구사항·설계 문서·결정 원장에는 옮기지 않는다. 미룬 결정에 **기대는** 다른 가정(예: DB 엔진을 미뤘는데 "관계형 전제"로 테이블을 설계)은 지어 넣지 말고, 꼭 필요하면 승인 게이트의 가정 목록에서 "미룬 결정 <주제> 에 걸림"이라고 밝혀 따로 묶는다 — 승인돼도 결정 원장의 확정값 칸에는 올리지 않는다(실주행 20261203: 미룬 운영시간이 목업·디자인 문서·결정 원장에, 미룬 DB 엔진의 전제가 결정 원장 확정값에 들어갔다).
- **규약 표기는 채움 대상 아님·잔존 허용** — `.specops/<FID>`·`screens/<name>` 류 문서 본문 서술은 placeholder 가 아니다 (allowlist SoT: `scripts/_internal/scan-enrich-placeholders.sh`). 스캔 통과 목적으로 규약 표기를 지우는 과보강 금지.
- 추론 항목은 `가정:` 접두 명시.
- 사용자가 이미 작성한 본문은 덮어쓰기 금지 (보강 대상 = placeholder·미확정 마커뿐).

must (구조 완결 — 위반 시 보강 미완):
- **빈 셀 금지** — 깊게 대상 문서의 표 셀·목록은 실값·`가정:`·`<미확정 — 근거 필요>` 셋 중 하나. `(미정)`·"며칠" 류 무정보 값 금지.
- 첫 마일스톤(M1) FR 분해 필수 — requirements.md 의 M1 시드를 세부 FR 로.
- **공통부 FR 표기** — 스캐폴딩·인증·공통 레이아웃·공통 API 클라이언트·공통 DB 베이스 등 `/start-foundation` 범위는 설명 선두 `[공통]`(또는 `**[공통]**`)로 쓰고, 가능하면 `<!-- foundation-fr: FR-N,… -->` 목록도 둔다. `/start-all` 은 이들을 `foundation-scope` 로 SKIP 한다 — 표기 없으면 batch PENDING 에 들어가 공통이 기능처럼 구현된다.

should (수치·상세 — 근거 없으면 마커 + 사유):
- NFR 정량화 (수치 임계값).
- M2/M3 사전 분해 — 불가 시 마커 + 분해 시점 명시.

**단일 승인 게이트 + 가정 다이제스트** (전문 재출력 금지 — 요약+변경 diff 1회):
1. 깊게 대상 전부 보강 → **1회** 요약 제시 → 게이트 `[y/번호 수정]`
   - M1 설계 완료분: 화면 목록(표지 `init 설계 완료`/`init 보강`) · 인터페이스 요약(엔드포인트·테이블 수) · 설계 리뷰 결과(Critical/Important/Minor 건수와 남은 이슈) · 화면 전문가의 `## 확인 필요` 질문
   - **통합 뷰 경로를 질문에 함께 싣는다** — "전체 설계: `<.specops/design-overview.html 경로>` (브라우저로 열어 화면·인터페이스를 확인하세요)". 생성하지 못했으면 그 사실을 1줄로 적는다
   - `가정:` 전건 번호 목록 + 결정급 ★ 표시
   - **미룬 결정·미확정 건수는 세지 않고 미리보기 출력을 그대로 옮긴다** — 게이트를 쓰기 직전에 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-finalize.sh --preview` 를 단독 호출로 실행한다(커밋하지 않는다 · 종결과 같은 셈법). 그 출력의 `미룬 결정 N개 — …` 줄을 **먼저**, `미확정 마커 U건 — …` 줄을 그다음에 옮기고 "마커 건수는 미룬 결정에 딸린 칸을 포함한 수"라고 한 줄로 밝힌다. 수와 이름을 고치거나 다시 묶지 않는다 — 헌법 원칙을 미룬 것도 이 N 에 들어 있으므로 따로 세어 더하지 않는다(실주행 20261203: 게이트가 직접 세어 미룬 결정 5개 대 종결 4개 · 마커 78건 대 종결 83건으로 어긋났다). 미리보기가 `헌법 원칙: …` 줄을 내면 그것도 옮긴다
   - **미리보기 뒤에는 문서를 더 쓰지 않는다** — 가정 다이제스트(`PRD.md`)·결정 원장·통합 뷰는 미리보기 **전에** 끝낸다. 게이트에서 수정 요청을 받아 문서를 고쳤으면 미리보기를 다시 실행하고 새 수로 게이트를 다시 낸다. 사용자가 값을 주면 채우고 다시 게이트를 받는다
   - `y` = 전체 승인, 번호 = 해당 가정만 수정 후 재제시 (루프 cap 없음 — 사용자 주권)
   - **수정 요청을 반영한 뒤에는 다시 게이트를 받는다** — 반영 직후 곧바로 종결 커밋하지 않는다(실기록: 수정 요청 뒤 재승인 없이 커밋). `y` 를 받은 내용과 커밋하는 내용이 같아야 한다
2. DESIGN.md 보강 후 `screens/*.html` 이 **이미 존재**하면(구 부트스트랩·수동 생성): `bash` 로 각 html 에 `"${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-project/lib.sh` 의 `_inject_design_palette` 재실행 — DESIGN.md 확정 색을 화면 미리보기에 반영 (**스캐폴딩 원본·사용자 미편집 상태에서만** — 편집본 덮어쓰기 금지)

**가정 다이제스트 + 결정 원장** (대화형·무인 공통):
- 승인(또는 자동수락)된 `가정:` 전건을 **PRD.md 말미 `## §보강 가정 다이제스트`** 에 기록 (PRD 단일 출처 — requirements 등 중복 금지). 재실행(--enrich 포함) 시 기존 섹션 **전건 갱신**(replace) — 중복 섹션 append 금지.
- **동시**: `.specops/memory/project-context.md` §1~2 채움(§1 `진입 모드` 는 근거 문서 없이 입력만으로 시작했으면 `신규`, Phase 0 에서 문서를 근거로 썼으면 `기존문서 기반` · §1 의 한 줄·페르소나는 bash 가 이미 채웠다 — 남은 칸만 · 머리의 `<!-- specops:project-kind: N -->` 줄은 **지우지 않는다** — 뒤 단계가 읽는 종류 기록이다) + `.specops/memory/decisions.md` 표에 행 upsert (출처=`init Phase0`/`init Phase11.5`) — 이유·검토한 대안 칸도 채운다(근거가 없으면 비운다 · 5칸 원장이면 머리·구분선 끝에 두 칸을 붙인다). specifying·clarifying이 이 원장을 소비한다.

**단일 커밋** (bash Phase 10 스테이징 + enrich 변경 통합) — **반드시 아래 1줄로 수행한다**:

```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-finalize.sh
```

이 스크립트가 **정본 산출물 목록을 소유**한다(`ARTIFACTS_ROOT[@]`·`ARTIFACTS_MEMORY[@]`) — 파일 목록을 직접 나열하지 말 것. enrich 수정분 재-add·단일 커밋·진행기록 append 를 함께 수행한다.

**종결은 승인 뒤 한 번이다** (실주행 20261203: 종결 3회·커밋 2개 — 차단 1회 → 미채움 15건을 안고 커밋 → 1건을 고쳐 다시 커밋) — rc=1 로 막혔을 때만 고치고 다시 실행한다(커밋 전이라 커밋은 1개다). **커밋한 뒤에는 문서를 고치려고 종결을 다시 돌리지 않는다.** 종결 출력의 미채움·마커 건수는 알림이다 — 커밋 전에 보강 대상 문서가 아닌 칸을 하나씩 고치지 않는다. 커밋 뒤에 정말 고칠 것이 보이면 사용자에게 알리고 `/init-project --enrich` 로 넘긴다(고쳐서 같은 종결을 또 실행하면 `chore(init)` 커밋이 2개가 된다). 승인 게이트 직전의 `--preview` 는 커밋이 아니므로 몇 번이든 된다.

**제목과 출력이 남은 미채움을 말한다** — 커밋한 문서에 자리표시자·예시 블록이 없으면 제목이 `부트스트랩+enrich (파일 N개)`, 남아 있으면 `부트스트랩 (파일 N개 · 미채움 M건 · 예시 블록 E건)`(해당하는 것만) 이고 출력에 문서별 건수가 나온다(막지는 않는다). 스캔하지 못했으면 제목은 `부트스트랩 (파일 N개)` 이다. 이 출력을 사용자에게 그대로 전한다 — 예시 블록이 남았다는 고지는 보강이 빠졌다는 신호다. 미확정 마커가 있으면 제목 끝에 `· 미확정 U건` 이 붙고 출력에 문서별 건수(많은 순 5개)가 나온다 — 자리표시자(미채움)와 따로 센다. 사용자가 미룬 결정(답변 파일의 `later` 키 · `principles=skip` + `.specops/.init-deferred`)이 있으면 제목에 `· 미룬 결정 D개` 가 그 앞에 붙고, 출력이 결정 이름(8개까지)을 마커 건수보다 먼저 말한다.

**보강이 끝나지 않았으면 커밋하지 않는다 (rc=1)** — 이번 부트스트랩이 쓴 문서에 예시 블록이 남았거나, 깊게 대상 문서(`PRD`·`DESIGN`·`requirements`·`api-spec`·`data-model`·`frontend-architecture`·`backend-architecture`·`process-design`)에 원시 자리표시자가 남았을 때다. 출력이 파일별 건수를 알려 준다 — 그 문서를 보강한 뒤 같은 명령을 다시 실행한다(우회 변수 `SPECOPS_INIT_ALLOW_UNFILLED=1` 은 사용자가 골격만 커밋하겠다고 했을 때만 쓴다). 기존 문서·`--enrich` 대상처럼 init 이 이번에 쓰지 않은 문서는 종전대로 건수만 알린다. FR 이 마일스톤 시드 3행 그대로면 경고 한 줄이 나온다 — M1 FR 분해를 확인한다.

**커밋 범위는 init 산출물뿐이다** — 루트 4종 · `.specops/memory/` · 화면 목록에 있는 `screens/<name>.{md,html}` · `.specops/.gitignore` · `session-progress.md`. 그 밖은 커밋하지 않고 **출력으로 알린다**(사용자에게 그대로 전달할 것):
- 미리 stage 돼 있던 무관한 파일 → 인덱스에 그대로 남는다.
- init 이 보존한 기존 파일 중 **미커밋 내용이 있는 것**(미추적·staged·수정 — init 이 쓴 파일이 아닌 것) → 건드리지 않는다. bash 가 Phase 1 에서 `.specops/.init-hold` 에 적고, init 이 쓴 파일은 `.specops/.init-written` 에 따로 적어 둘을 가른다(둘 다 종결 뒤 삭제). 사용자가 확인하고 직접 커밋한다. 종결 전에 다시 실행해도(`--resume` 이든 아니든) 이전 실행의 골격은 보류되지 않는다.
- 화면 목록(`screens-overview.md`)에 없는 `screens/*.md`·`*.html` → 목록에 먼저 등록한다(`/design-screen`).

 커밋 실패 시 rc=1 과 사유·재시도 안내가 출력되며 산출물은 staged 로 보존된다. bash 만 단독 실행할 때의 즉시커밋은 `SPECOPS_INIT_COMMIT_NOW=1` 이다.

**무인 계약**: e2e-test-ko·§auto 무인 진입 시 승인 게이트를 **자동수락** 하고 Phase 11.5 인터뷰·가정 **건별 승인을 생략**한다 (HARD GATE 없이 완주 설계 정합). 단 가정 다이제스트·원장 기록은 **무인에서도 수행** — 사후 감사 경로. §M1 설계 완료 규약의 전문가·리뷰 dispatch 와 표지 규칙(리뷰 통과분에만)은 무인에서도 같다.

## --enrich (소급 보강 단독 실행)

`/init-project --enrich`: Phase 1~10 부트스트랩 **skip** (Process 항목 0 PRD 초안 합성도 skip), Phase 11 만 단독 실행. **bash 스크립트를 부르지 않는다** — `--enrich` 는 이 명령의 모드이지 `init-project.sh` 의 옵션이 아니다(넘기면 rc=2).

- 대상 = 원시 placeholder(`<...>`) 또는 `<미확정 — 근거 필요>` 가 **잔존 문서만** (문서 자체가 상태 — 재실행 멱등 수렴). Light enrich 깊이 규칙 동일.
- 사용자 기작성 본문 무변경 보존.
- 기존 프로젝트(과거 부트스트랩)에 소급 적용하는 경로.
- §M1 설계 완료 규약도 같다 — 이미 `init 설계 완료` 인 화면과 머리 주석이 있는 인터페이스 문서는 다시 설계하지 않고, `init 보강` 으로 남은 M1 화면만 올린다.
- Phase 11.5 인터뷰·가정 다이제스트 게이트를 **대화형 규칙 그대로** 적용한다 (멱등 계약 유지 — 대상 판정은 위 잔존 기준(원시 placeholder·미확정 마커)과 동일하며, `## §보강 가정 다이제스트` 섹션 내 `가정:` 은 잔존 판정에서 제외).

## 사용 예

```
/init-project mychat
# 기존 기획서가 있으면: /init-project mychat docs/기획서.md (0-a)
# 또는 repo 에 기획 문서(docs/기획서.md · requirements.md 등)를 두면 0-c 가 자동 발견 → 사용 확인 [y/n]
#   (루트의 prd.md 는 macOS 에서 산출물 PRD.md 와 같은 파일이다 — 0-c 의 주의 참고)
→ Phase 0 6필드 확정
→ 종류·헌법 원칙·디자인 방향·화면 이름·DB·API 방식을 사용자와 정한다
→ .specops/.init-answers 작성:
     kind=4
     principles=skip
     prd.oneline=…  prd.persona=…  prd.values=…  prd.m1=…  prd.m2=…  prd.m3=…
     design=1
     screens=home, login, dashboard
     db=y
     api=2
→ bash … init-project.sh --answers .specops/.init-answers mychat
   (빠진 키가 있으면 rc=2 로 목록을 알려 준다 → 채워서 재실행)
→ 14종 골격(해당 KIND 활성분) + 원장 골격 스테이징
→ Phase 11.5 인터뷰 ≤10 → Light enrich → M1 화면·인터페이스 설계 완료(전문가 1회 → 설계 리뷰 1회)
→ 설계 통합 뷰 생성 → 게이트 1회 [y] (질문에 통합 뷰 경로)
→ bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/init-finalize.sh → "init-finalize: 커밋 완료 <sha> (N파일)"
→ 설계 통합 뷰 다시 생성(커밋본 기준)
→ 종류별 다음 단계 안내 — 풀스택이면 "/start-foundation 으로 공통부 → /start-all" (/start-all Phase 2.5 는 설계 완료분을 건너뛴다)
```

## 안티패턴

- **lifecycle chain 자동 진입 금지** — 본 슬래시는 부트스트랩 **단독**. spec/clarify/plan 등은 `/start` 가 진입.
- **자동 chain 강제 시도 금지** — 5원칙 4 (사용자 주권) 위반.
- **재실행으로 덮어쓰기 금지** — `.specops/memory/` 존재 시 명시 안내 후 [y/N] 확인 (Phase 1).
- **Phase 7(bash)에서 screens 파일 생성 금지** — 화면은 Phase 11 이 만든다(M1 범위는 설계 완료, 그 밖은 초안 → start-all 2.5).
- **리뷰를 통과하지 않은 화면·인터페이스에 설계 완료 표지 달기 금지** — 표지는 `/start-all` Phase 2.5 의 설계·리뷰를 건너뛰게 한다. 리뷰 없이 달면 품질 게이트가 사라진다.
- **stdin 으로 답을 순서대로 밀어 넣기 금지** — 답변 파일(`--answers`)을 쓴다. 스크립트가 rc=2 로 멈추면 출력이 알려 준 키를 채운다(기본값으로 넘어가도록 우회하지 않는다).

## 참조

- `scripts/_internal/init-project.sh` — 본 슬래시의 오케스트레이터
- `templates/{constitution,PRD,CLAUDE,README,DESIGN,project-context,decisions,...}.md` — 14종+원장 템플릿(전체 목록 — KIND 별 부분 활성)
- `skills/using-specops-ko/bootstrap-resume.md` — 프로젝트 최초 진입 감지 분기(본문 SKILL.md 가 가리킨다)
- `skills/specifying-ko/SKILL.md` — `.specops/memory/*` 자동 감지 (Step 1)

---

*specops-ko v4.0.14 · 2026-11-13 · 답변 파일 · Light enrich · M1 설계 완료 · 원장 · Phase7 목록만 · 커밋1*
