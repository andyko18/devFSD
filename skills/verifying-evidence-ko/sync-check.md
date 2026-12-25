# memory 설계·화면 동기화 점검 (verifying-evidence-ko 보조 문서)

> `skills/verifying-evidence-ko/procedure.md` 에서 참조 — 설계 문서(`.specops/memory/` 의 api-spec·api-spec-consumer·data-model)나 저장소 루트 `screens/` 가 하나라도 있을 때 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

- [ ] **memory 설계 동기화 점검 (역방향 안전망 — design-first 보조)**: `.specops/memory/api-spec.md`·`api-spec-consumer.md`·`data-model.md` 또는 **프로젝트 루트 `screens/`**(`.specops/memory/` 하위가 **아닌** 저장소 루트 `screens/` — M-1 오독 방지) 가 하나라도 존재할 때만 (없으면 graceful skip — CLI 등).
  - **inspect-first**(코드를 진실원천으로): 이번 FID 의 **브랜치 누적 변경**에서 추출한다 — `git diff "$(git show-ref -q --verify refs/heads/main && echo main || echo master)"...HEAD` (base=main/master 자동). **주의**: `/implement` 가 태스크별로 **커밋**하므로 verify 시점엔 working-tree 가 클린 → bare `git diff`(unstaged)는 **빈 출력**이라 무탐지로 항상 통과한다(안전망 무력화). 반드시 `base...HEAD` 커밋분을 본다(R-2 거버넌스 `_detect_base_branch` 와 동일 패턴).
  - 추출 대상: 새/변경 **제공 엔드포인트**(라우트 정의 — 내부 함수 시그니처는 제외, 정방향 Step 5.6 "제공" 기준과 통일) · **외부 API 소비 호출**(신규 외부 호스트로의 fetch/axios/SDK 클라이언트 — UI·Mobile 의 소비 IF 축, `api-spec-consumer.md` 존재 시. 정방향 Step 5.6 "외부 소비" 기준과 통일 — 이 축이 빠지면 소비 IF 만 정방향 설계는 있는데 역방향 대조가 없는 반쪽 안전망이 된다) · **스키마**(테이블·필드·마이그레이션) · **클라이언트 영속 데이터**(localStorage 키(`setItem` 신규 네임스페이스)·IndexedDB objectStore — Step 5.6 클라이언트 스토리지 축과 통일) · **화면 계약**(screens/{name}.md ↔ 구현 산출물 — Step 5.5 design-first. screens-overview.md 화면목록 대비 구현 누락·드리프트).
  - **스키마 추출 heuristic** (gap5 명세 — 도구별 위치): 마이그레이션 디렉토리(`prisma/migrations/`·`alembic/versions/`·`db/migrations/`·`migrations/`·`supabase/migrations/`) 신규 파일 · ORM 스키마(`schema.prisma`·`models.py`·`*_entity.ts`) diff · raw `CREATE|ALTER TABLE` grep. **한계 고백**: `data-model.md` §2 ERD(mermaid)는 수기 문서라 자동 대조 불가 — 대조 기준은 **§3 엔티티 표**(테이블·필드 텍스트)이고, ERD 는 drift 가능성을 전제로 "§3 갱신 시 ERD 도 함께" 권고만 남긴다.
  - 추출분이 `api-spec.md`·`api-spec-consumer.md`(소비 호출↔소비 계약)·`data-model.md` 에 **반영돼 있는지 대조**. 통상 `specifying-ko` Step 5.6(정방향 인터페이스 설계)이 선반영했으면 일치한다.
  - **누락·괴리 발견 시**: evidence.md 에 `## memory 동기화 권고` 섹션 기록 — "코드의 `POST /orders` 가 api-spec 의 **채택된 정의방식 섹션**에 없음 → 반영 검토" 식으로 **무엇을 어디에** 명시 + 사용자에게 출력.
    - 화면 괴리는 evidence.md 에 `## 화면 동기화 권고` 섹션으로 기록(chain 비차단, 자동 수정 금지 — DB 동기화와 동일). screens/ 부재(CLI·순수 로직) 시 graceful skip.
    - **화면 껍데기 점검 (기존 역방향 net 확장 — 새 스크립트·훅 신설 아님)**: 루트 `screens/` 존재 시 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/design-screen.sh --check screens/*.md screens/*.html` 로 판정(태스크 1 헬퍼 재사용). exit 0(껍데기 잔존)이면 evidence.md 에 `## 화면 껍데기 경고` 섹션으로 해당 경로를 나열하고 사용자에게 출력한다.
      - **비차단**: 본 버전에서는 `VERIFY: FAIL` 로 승급하지 않는다 (사용자 결정 — 단계적 적용. 상류 Phase 2.5·Step 5.5 자동 재생성이 실질 공백을 메운다).
      - **차단 승급 조건 (차기 버전 반영 대상 — 현 버전은 위 "비차단"이 우선)**: 이 경고가 실제로 관찰되면 상류 교정 실패의 증거이므로 차단으로 승급 대상이다 (차기 유지보수에서 `VERIFY: FAIL` 승급) — 상류가 정상 동작하면 신규 생성 화면에 마커가 남을 수 없기 때문이다. **현 버전에서는 관찰돼도 승급하지 말 것** (위 "비차단" 규칙 준수).
      - `screens/` 부재(CLI·순수 로직) 시 graceful skip.
    - **화면 품질 계측 (같은 역방향 net — 단일 모드 도달점)**: 루트 `screens/` 존재 시 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-screen-quality.sh --all` 을 실행해 전 화면 계측 원문을 evidence.md `## 화면 품질 계측` 섹션에 기록한다. 사용자에게는 **상세줄이 있는 화면**만 출력한다(노이즈 최소) — 단 상세줄이 `[genre] 원형 미선언` 하나뿐인 화면(원형을 선언하지 않은 기존 화면)은 화면별로 나열하지 않고 `원형 미선언 N개` 1줄로 모은다. `genre=` 축은 `DESIGN.md` §6.1 장르 규칙이고, `genre=unknown` 은 원형 미선언이지 위반 없음이 아니다.
      - **비차단**: 계측기는 항상 exit 0 이며 이 결과로 `VERIFY: FAIL` 로 승급하지 않는다 — 휴리스틱 오탐이 chain 을 세우면 BYPASS 관성이 생긴다.
      - `screens/` 부재(CLI·순수 로직) 시 graceful skip.
    - **화면 회귀 (같은 역방향 net — 수정 경로 축소 탐지)**: 루트 `screens/` 존재 시 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-screen-quality.sh --regress` 를 실행해 각 화면을 브랜치 분기 시점(main/master merge-base)의 같은 화면과 비교한 원문을 evidence.md `## 화면 회귀` 섹션에 기록한다.
      - 사용자에게는 `[shrink]`(내용 바이트가 기준의 0.60배 미만 — `SPECOPS_SCREEN_SHRINK_RATIO` 로 조정) 또는 `[new-rule]`(이전 버전에 없던 위반)이 있는 화면과, 비교 자체를 못 한 `[scope]` 줄을 출력한다(기능이 조용히 꺼진 상태를 드러낸다).
      - main 위에서 실행하면 기준이 HEAD 라 커밋된 변경은 비교되지 않는다(미커밋분만). `new`·`shell`·`deleted`·`unknown` 은 비교하지 않았다는 뜻이지 회귀 없음이 아니다.
      - **비차단**: 이 결과로 `VERIFY: FAIL` 로 승급하지 않는다 — 임계값 근거가 얇다(표본 화면 1개 · 축소 사례 0).
      - **차단 승급 조건 (차기 버전 검토)**: `[shrink]` 경고가 실제 회귀로 확인된 사례가 쌓이고 정상 개편 오탐이 0 으로 확인되면, 차기 유지보수에서 `VERIFY: FAIL` 승급을 검토한다.
      - `screens/` 부재(CLI·순수 로직) 시 graceful skip.
  - **테스트=spec 커버 점검** (ecc inspect-first 교훈 2 — 빈틈2 해소): 이번 FID 가 **api-spec.md 에 추가·변경한 제공 엔드포인트** 각각에 대해, 브랜치 누적 변경의 테스트 파일에서 해당 라우트를 호출·검증하는 케이스가 존재하는지 대조. 미커버 엔드포인트는 evidence.md `## 미커버 엔드포인트` 섹션에 나열 (감지·권고만 — AC 매핑 커버리지는 decomposing 몫이므로 여기서는 **설계문서↔테스트의 잔여 괴리**만 잡는다. 부재 시 graceful skip).
  - **자동 수정 금지** (5원칙 4 주권 — 기준 설계문서 변경은 사용자 결정). 본 스텝은 **감지·권고만**, chain 비차단.
