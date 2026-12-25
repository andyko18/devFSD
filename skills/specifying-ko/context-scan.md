# 맥락 자동 인용 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — Step 1 에서 `.specops/memory/`·`CONTEXT.md`·`docs/adr/`·learnings 중 하나라도 있을 때 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

   - **`.specops/memory/*` 부트스트랩 산출물 자동 감지** (v2.0 신규 — `/init-project` 산출):
     - `.specops/memory/` 부재 → **graceful skip** (기존 dogfood 회귀 보호 — 부트스트랩되지 않은 프로젝트도 specifying-ko 정상 동작)
     - 존재 시: `ls .specops/memory/*.md 2>/dev/null` 결과를 spec.md `§참조` 에 자동 인용 (Step 6 작성 시):

       | 감지 파일 | spec.md §참조 인용 (bullet) |
       |---|---|
       | `constitution.md` | 헌법 준수 — `.specops/memory/constitution.md` |
       | `requirements.md` | FR/NFR 마스터 — `.specops/memory/requirements.md` |
       | `architecture.md` | 시스템 컴포넌트 — `.specops/memory/architecture.md` |
       | `frontend-architecture.md` | 프론트 아키텍처 — `.specops/memory/frontend-architecture.md` |
       | `backend-architecture.md` | 백엔드 아키텍처 — `.specops/memory/backend-architecture.md` |
       | `api-spec.md` | IF 설계서 — `.specops/memory/api-spec.md` |
       | `data-model.md` | 테이블 설계서 — `.specops/memory/data-model.md` |
       | `process-design.md` | 프로세스 설계서 — `.specops/memory/process-design.md` |
       | `screens-overview.md` | 화면 목록 마스터 — `.specops/memory/screens-overview.md` |
       | `test-strategy.md` | 테스트 전략 — `.specops/memory/test-strategy.md` |
       | `project-context.md` | 프로젝트 컨텍스트 — `.specops/memory/project-context.md` |
       | `decisions.md` | 결정 원장 — `.specops/memory/decisions.md` |

     - **프로세스 연결** — `process-design.md` 가 있으면 이 기능이 속한 프로세스 ID(`P-NNN`)를 찾아 spec §1 에 `**프로세스**: P-NNN <이름>` 을 적고, 그 블록의 트리거·결과·예외를 AC 도출의 입력으로 쓴다. 대응 프로세스가 없으면 `**프로세스**: 해당 없음 (신규 — process-design.md 갱신 필요)` 로 적는다(문서 자체는 여기서 고치지 않는다)
     - 레거시: `memory/intent.md` 가 프로세스 형식으로 남아 있으면 프로세스 설계서로 인용하고 `process-design.md` 로의 이관을 1줄 안내한다(자동 변경 금지)

     - **`.specops/memory/brainstorming-*.md` PRD-first 합성** (v2.2 신규):
       - `ls .specops/memory/brainstorming-*.md 2>/dev/null` — 부재 시 graceful skip (AC-1)
       - 존재 시: 최신 파일(`ls -t | head -1` 수정 시간 기준) 읽기 → 핵심 인사이트(문제·대상·방향) 추출 → spec.md **§1 개요** 하단에 아래 블록 주입 (AC-2):
         ```markdown
         > **브레인스토밍 컨텍스트** (`<실제 파일명>`):
         > - 문제: <Startup: ## 현재 상태 요약 / Builder: ## 핵심 감탄 포인트 요약>
         > - 대상: <Startup: ## 고객 증거 §Q3 인물 / Builder: ## 핵심 감탄 포인트에서 추론 — 없으면 "미명시">
         > - 방향: <Startup: ## 최소 버전 Spec / Builder: ### 선택된 방향>
         ```
       - §참조에도 동일 파일 citation bullet 추가 (기존 패턴 유지, AC-3)
     - 위 표에 없는 `.specops/memory/*.md` 추가 산출물도 동일 패턴 (`brainstorming-*.md` 제외 — 위 PRD-first 합성 처리). (AC-5)
     - **회귀 보호 계약**: 본 분기는 spec.md §참조에 **인용만 추가**한다. 다른 섹션·내용을 변경하지 않는다 (T24 회귀 검증 대상). 단, `brainstorming-*.md` 감지 시 §1 개요 합성은 예외 (PRD-first 패턴, AC-4).
   - **`CONTEXT.md` 프로젝트 컨텍스트 자동 감지** (v2.1 신규):
     - `ls CONTEXT.md 2>/dev/null` — 부재 시 graceful skip
     - 존재 시: spec.md `§참조`에 `"프로젝트 컨텍스트 — \`CONTEXT.md\`"` 인용
   - **`docs/adr/*.md` Architecture Decision Records 자동 감지** (v2.1 신규):
     - `ls docs/adr/*.md 2>/dev/null | wc -l` — 0이면 graceful skip
     - N > 0이면: spec.md `§참조`에 `"아키텍처 결정 기록 — \`docs/adr/\` (N건)"` 인용
   - **gbrain 과거 인사이트 환류** (v2.3 신규 — learning-loop):
     - `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/gbrain-recall.sh "<args 원문 — entry HTML 주석 줄 제외>"` 실행
     - learnings.jsonl 부재 또는 매칭 0건 → graceful skip (환류 블록 미출력)
     - 결과 있으면 (≤3건): spec.md `§참조` 에 각 건을 `- 과거 인사이트 (gbrain, <fid>): <insight>` bullet 로 인용
     - **회귀 보호 계약**: §참조에 인용만 추가 — 다른 섹션·내용 무변경 (memory 감지 표와 동일)
