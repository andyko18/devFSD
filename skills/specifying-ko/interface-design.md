# Step 5.6 인라인 인터페이스 설계 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — API·DB 스키마·클라이언트 영속 데이터를 신설·변경하는 기능에서 설계 승인 직후 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

   > **적용 조건**: 이번 기능이 **API 엔드포인트**(제공) · **DB 스키마**(테이블·필드) · **클라이언트 영속 데이터**(localStorage·IndexedDB) 중 하나를 신설·변경한다. 순수 UI·CLI 로직만이면 본 스텝 skip.
   > **대상 산출물**: `.specops/memory/api-spec.md`(IF 설계서) · `.specops/memory/data-model.md`(테이블 설계서) — 영향받는 것만. 화면이 `screens/`(화면별 파일)을 생성하듯, 인터페이스는 이 **마스터 문서의 해당 섹션을 갱신**한다.
   > **원칙**: 구현이 이 설계를 따른다(design-first). 구현 중 불가피하게 벗어나면 `verifying-evidence-ko` 의 "memory 설계 동기화 점검"(역방향 안전망)이 사후 감지한다.
   > lifecycle 밖에서 개별/일괄 인터페이스를 따로 손보려면 `/design-interface`(단수)·`/design-interfaces`(복수). 본 Step 5.6 은 lifecycle 내 자동 처리다. (분업 기준: `commands/design-interface.md` §인터페이스 설계 경로 분업)

   **[batch 분기]**: 본 Step **SKIP**. `/start-all` Phase 2.5-B가 전 FR 인터페이스를 **화면 설계(A) 직후** 1회 통합한다 — 여기서 api-spec/data-model을 갱신하지 않는다. API/스키마면 Step 6 §참조에 예정 엔드포인트·테이블 이름만 기재 후 **Step 6으로 진행**.

   **[foundation 분기] — baseline 마커 의무 (20260812)**: 공통 테이블·공통 API(라우팅·auth·health·베이스 스키마 등)를 `api-spec.md`·`data-model.md`에 쓸 때 **반드시** 아래 마커 안에 둔다. Phase 2.5-B 는 이 구간을 기계적으로 불변 검사한다(`check-foundation-if-baseline.sh`).
   ```html
   <!-- foundation-baseline:start -->
   … 공통 엔드포인트 행 / 공통 엔티티 …
   <!-- foundation-baseline:end -->
   ```
   - 마커 **밖**에 FR 전용 엔티티를 foundation이 쓰지 않는다(공통부 범위).
   - 공통 IF를 실제로 안 건드린 foundation(순수 모듈·프론트 셸만)은 마커 0 허용 → 이후 Phase 2.5 검사는 SKIP.
   - 의도적 baseline 변경은 batch가 아니라 `/start-foundation` 또는 `/design-interface`로만.

   - **§일괄 이면 바꾸는 인터페이스를** 명시하고 확인을 묻지 않은 채 아래대로 memory 문서를 갱신한다 — 바꾼 행은 승인 묶음에 싣는다. memory 문서가 없어 생성 여부를 물어야 하는 경우와 계약 칸 점검 `WARN` 도 승인 묶음에 싣는다.
   - 이번 기능이 건드리는 인터페이스/스키마를 명시:
     > "이 기능은 다음 인터페이스를 추가/변경합니다: {POST /orders — 주문 생성}, {orders 테이블 — id·user_id·status ...}"
   - 사용자 확인 후 해당 memory 문서 섹션을 **구현 전에 먼저 갱신**:
     - `api-spec.md`: **채택된 정의방식 섹션**(§1 Markdown 표 또는 §2 OpenAPI/§3 GraphQL/§4 RPC 중 init 8f 에서 선택·보존된 것)에 엔드포인트·요청/응답 스키마·인증 반영 (동일 메서드+경로/테이블 행이 이미 있으면 신규 추가 대신 **해당 행 갱신** — 중복 행 금지)
     - `data-model.md`: §3 엔티티 표·§2 ERD·§4 인덱스 반영
     - **클라이언트 스토리지**(localStorage·IndexedDB): `data-model.md` §1 유형=해당 스토리지(localStorage/IndexedDB)로 §3 엔티티·저장 키 반영 (기존 서버 DB 유형이 있으면 §1 에 `+` 복수 표기 — 덮어쓰기 금지) (HTTP api-spec 아님). 부재 시 생성 확인
   - memory 문서가 **부재**하면(예: UI-only 로 init 되어 api-spec 미생성) → 생성 여부를 사용자에게 확인 (제공 API 인지 외부 소비 인지 구분 — 제공이면 `templates/api-spec.md`, 외부 소비면 `templates/api-spec-consumer.md` 기반 생성)
   - 반영 완료 후 Step 6 진행
   **[계약 칸 점검 — 경고 전용 (20261021)]**: `api-spec.md` 를 고쳤으면 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-api-contract.sh <FID>` 를 한 번 실행한다(바꾼 행만 · Status 열·오류 형식·오류 코드·목록 정책·멱등 정책·rate limit·버전 전략). `WARN` 줄이 있으면 대화형은 사용자에게 보여 주고 지금 채울지 묻는다. 막지 않는다 — 종료 코드와 무관하게 Step 6 진행(같은 판정을 검증 러너가 evidence.md `### api-contract` 에 다시 남긴다). **보안 칸**: `api-spec.md` 또는 `data-model.md` 를 고쳤으면 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-security-design.sh <FID>` 를 한 번 실행한다(바꾼 행의 Auth 칸·URL 민감정보·응답 민감 필드 · 인증 방식·권한 모델·CORS·CSRF·개인정보 분류·보존·삭제 칸 · 위험 기능 결정) — `WARN` 은 위와 같이 다루고, 이것도 막지 않는다(같은 판정을 검증 러너가 evidence.md `### security-design` 에 다시 남긴다).
