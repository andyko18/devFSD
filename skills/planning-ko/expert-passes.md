# 전문가 패스 — DB·구조·API·보안·테스트 (planning-ko 보조 문서)

> `skills/planning-ko/procedure.md` 「전문가 패스」 표에서 참조 — 다섯 패스 중 하나라도 발동하면 dispatch 전에 읽는다. 아래 「1회차 동시 dispatch」·「사전검사」·「경계 대조 입력」 은 `procedure.md` 의 절이다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

### 전문가 패스 병렬 실행 (DB·구조·API·보안 — 20261024)

아래 DB·구조·API·보안 네 절의 **발동 판단**은 각 절 기준 그대로 먼저 끝내고, 발동한 패스는 **한 메시지에서 동시에 dispatch** 한다 — 각 절 첫 줄의 "X 전문가 패스 뒤" 는 읽는 순서이지 실행 순서가 아니다. `§batch` 는 네 절 모두 미적용(각 절 그대로).

1. 판단 — 보안 절이 쓰는 `check-security-design.sh` 를 먼저 1회 실행한 뒤 네 절의 발동 여부를 정한다. 발동하지 않은 절은 각 절 SKIP 기록 행을 남긴다.
2. dispatch — 발동한 패스를 한 메시지의 `Agent` 호출 여러 개로 함께 보낸다. 입력은 각 절 `dispatch` 줄 그대로다(모두 같은 plan.md — 서로의 반영 전). dispatch-log 에 `| <N> | <ISO-8601> | expert-parallel | - | 동시 dispatch | <발동한 패스 목록> |` 1행(2개 이상 발동했을 때만 — 0~1개면 이 행 없이 각 절 그대로).
3. 반영 — 모두 돌아오면 DB → 구조 → API → 보안 순서로 반영한다(각 절 반영 규칙 그대로). 두 전문가가 같은 plan 자리를 다르게 고치라고 하면 하나로 합쳐 쓰고 두 파일의 `## 반영` 에 같은 1줄(`반영(… — <다른 전문가> 지적과 합침)`)을 남긴다. 합칠 수 없게 맞서면 각 절 규칙대로 한쪽을 `기각(근거)` 으로 적는다.
3-1. 묻지 않고 정한 답 (다섯 패스 공통 — 20261224) — `## 확인 필요` 질문을 사용자에게 묻지 않고 정했으면, **확인하지 못한 전제**이거나 **사용자가 겪을 동작을 바꾸는 선택**이면 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/dev-decision.sh add <FID> assumed "<정한 것>" "<확인 못 한 이유 · 틀리면 생기는 일>"` 로 남긴다 — 끝 보고와 PR 본문에 실린다. 코드로 확인해 끝난 기술 질문은 남기지 않는다. `experts/*.md` 는 사용자가 보지 않는다.
4. 실패 — 한 패스가 모델 불가·산출 없음이면 그 패스만 각 절 규칙대로 다시 부른다. 나머지 반영은 그 결과를 기다리지 않고 진행하고, 다시 부른 패스는 돌아온 뒤 맨 뒤에 반영한다(이 패스만 반영 순서와 "서로의 반영 전" 입력의 예외 — 다른 반영이 끝난 plan.md 를 받는다).
4-1. 재판단 — 반영으로 plan.md 가 바뀌었으면 `check-security-design.sh` 를 다시 1회 실행하고, 발동하지 않았던 절은 바뀐 plan 으로 발동 기준을 다시 본다. 새로 발동한 패스는 반영이 끝난 plan.md 로 부르고 맨 뒤에 반영한다(4 의 예외와 같은 방식 — SKIP 행은 두고 반영 행을 더한다).
5. 다음 — 이 절의 패스가 돌아오기를 기다리지 않는다. 발동한 패스와 테스트 전문가 패스·plan-reviewer 1회차를 **같은 메시지**에서 함께 dispatch 하고(아래 「1회차 동시 dispatch」), 3 의 반영과 사전검사·경계 대조 재실행 1회는 모두 돌아온 뒤 한 번에 한다.

### DB 전문가 패스 (DB 를 건드릴 때만 — 20261020)

경계 대조 뒤, plan-reviewer 를 부르기 **전에** 판단한다. plan §2 파일 구조나 태스크가 **DB 산출물**(마이그레이션·SQL·스키마·ORM 모델·`data-model.md`·upsert·대량 적재 코드·테스트 DB fixture)을 만들거나 바꾸면 발동한다. 단어가 언급되기만 하고 그런 파일·태스크가 없으면 발동하지 않는다. 파일 구조·태스크로 판단이 서지 않으면 부른다(긴 plan 에서 DB 결함은 plan-reviewer 를 통과했다: 하류 실제 계획서 2개 0/2). `§batch` 는 이 패스 미적용(후속 FID — 기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다.

- **작은 변경 생략 (20261117)**: 작은 변경(plan §2 구현 파일 — 테스트·문서 제외 — 5개 이하, `decomposing-ko` 「작은 변경은 묶는다」 와 같은 기준)이고 **마이그레이션·DDL·`data-model.md` 변경이 없으면**(upsert 호출·테스트 DB fixture 수준) 이 패스를 부르지 않는다. dispatch-log 에 `| <N> | <ISO-8601> | db-expert | - | SKIP | 작은 변경 · DDL 없음 |` 1행. 스키마·마이그레이션이 있으면 작아도 부른다(DB 결함이 plan-reviewer 를 통과한 실측 0/2). 절감 1.6~2.8달러 은 추정 — 품질 영향 미측정.

- **dispatch**: `Agent` 도구, `subagent_type: "devfsd:db-designer-ko"` · 입력은 경로만 — `.specops/<FID>/spec.md` · `plan.md` · `.specops/memory/data-model.md`(있으면) · `${CLAUDE_PLUGIN_ROOT}/skills/planning-ko/db-expert/engines/`.
- **반영**: 에이전트가 쓴 `.specops/<FID>/experts/db.md` 의 지적과 `## 확인 필요` 질문마다(질문은 코드베이스·사용자에게 전제를 확인한 뒤) plan.md 에 반영하거나 기각하고, 같은 파일 끝 `## 반영` 절에 `반영(plan §/Task N)` 또는 `기각(근거)` 1줄씩 적는다. plan.md 가 바뀌었으면 위 '사전검사'(check-plan-predispatch.sh)와 '경계 대조 입력'(check-plan-boundary.sh) 의 두 스크립트를 다시 실행한 뒤 plan-reviewer 를 부른다 — 뒤의 전문가 패스(구조·API·보안·테스트)도 돌면 재실행은 마지막 전문가 패스 뒤에 한 번만 한다(입력은 그대로 — 전문가 파일을 넘기지 않는다).
- **모델 불가·산출 없음**: opus 를 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(plan-reviewer 의 모델 불가 fallback 과 같은 원칙 — 부모가 대신 검토하지 않는다). `experts/db.md` 가 만들어지지 않았으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | db-expert | db-designer-ko | 산출 없음 | - |` 를 남기고 plan-reviewer 로 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기 `reconcile-check.sh` 가 구현 증거로 읽는다): dispatch-log 에 `| <N> | <ISO-8601> | db-expert | db-designer-ko | 반영 | experts/db.md (지적 N · 반영 N · 기각 N) |`. 발동하지 않으면 `| <N> | <ISO-8601> | db-expert | - | SKIP | DB 표면 없음 |` 1행.

### 구조 전문가 패스 (새 모듈·계층·도메인 개념을 만들 때만 — 20261023)

DB 전문가 패스 뒤, plan-reviewer 를 부르기 **전에** 판단한다. plan §2 파일 구조가 **새 폴더·새 모듈·새 계층**을 만들거나, 경계 약속의 허용 의존에 **새 의존 방향**이 생기거나, spec 에 **새 도메인 개념**(엔티티·상태)이 생기면 발동한다. 기존 파일 수정뿐이거나 문서·테스트만 바꾸면 발동하지 않는다. 파일 구조·태스크로 판단이 서지 않으면 부른다(하류 실제 계획 2건에서 구조 결함은 plan-reviewer 0/6 · 이 전문가 5/6 · 결함 없는 대조군 헛지적 0/3). `§batch` 는 이 패스 미적용(기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다.

- **dispatch**: `Agent` 도구, `subagent_type: "devfsd:arch-designer-ko"` · 입력은 경로만 — `.specops/<FID>/spec.md` · `plan.md` · `.specops/memory/backend-architecture.md`·`frontend-architecture.md`(있으면) · `${CLAUDE_PLUGIN_ROOT}/skills/planning-ko/arch-expert/patterns/`.
- **반영**: `.specops/<FID>/experts/arch.md` 의 지적과 `## 확인 필요` 질문마다(질문은 코드베이스·사용자에게 전제를 확인한 뒤) plan.md 에 반영하거나 기각하고, 같은 파일 끝 `## 반영` 절에 `반영(plan §/Task N)` 또는 `기각(근거)` 1줄씩 적는다. 앞의 전문가 패스와 이 패스 중 하나라도 plan.md 를 바꿨으면 '사전검사'·'경계 대조 입력' 의 두 스크립트는 마지막 전문가 패스 뒤에 한 번만 다시 실행하고 plan-reviewer 를 부른다.
- **모델 불가·산출 없음**: opus 를 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(부모가 대신 검토하지 않는다). `experts/arch.md` 가 만들어지지 않았으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | arch-expert | arch-designer-ko | 산출 없음 | - |` 를 남기고 다음 전문가 패스로 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 구현 증거로 읽는다): dispatch-log 에 `| <N> | <ISO-8601> | arch-expert | arch-designer-ko | 반영 | experts/arch.md (지적 N · 반영 N · 기각 N) |`. 발동하지 않으면 `| <N> | <ISO-8601> | arch-expert | - | SKIP | 구조 표면 없음 |` 1행.

### API 전문가 패스 (엔드포인트를 바꿀 때만 — 20261021)

구조 전문가 패스 뒤, plan-reviewer 를 부르기 **전에** 판단한다. plan 이나 `api-spec.md` 가 엔드포인트를 추가·변경·삭제하거나, plan §2 가 라우트·컨트롤러·GraphQL 스키마 파일을 만들거나 고치면 발동한다. 읽기 전용 내부 함수만 바꾸면 발동하지 않는다. 파일 구조·태스크로 판단이 서지 않으면 부른다. 빈칸·형식(경로·명명·상태코드·페이지 크기·멱등 정책·미정 칸)은 판정기(check-api-contract.sh)가 먼저 잡고 전문가는 판단이 필요한 계약(호환성·메서드 의미·응답 형태·오류·커서·멱등 키)을 본다. `§batch` 는 이 패스 미적용(batch 는 design-reviewer-ko 가 본다 — 기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다.

- **dispatch**: `Agent` 도구, `subagent_type: "devfsd:api-designer-ko"` · 입력은 경로만 — `.specops/<FID>/spec.md` · `plan.md` · `.specops/memory/api-spec.md`(있으면) · `${CLAUDE_PLUGIN_ROOT}/skills/planning-ko/api-expert/patterns/`.
- **반영**: `.specops/<FID>/experts/api.md` 의 지적과 `## 확인 필요` 질문마다(질문은 코드베이스·사용자에게 전제를 확인한 뒤) plan.md 에 반영하거나 기각하고, 같은 파일 끝 `## 반영` 절에 `반영(plan §/Task N)` 또는 `기각(근거)` 1줄씩 적는다. 앞의 전문가 패스와 이 패스 중 하나라도 plan.md 를 바꿨으면 '사전검사'·'경계 대조 입력' 의 두 스크립트는 마지막 전문가 패스 뒤에 한 번만 다시 실행하고 plan-reviewer 를 부른다.
- **모델 불가·산출 없음**: opus 를 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(부모가 대신 검토하지 않는다). `experts/api.md` 가 만들어지지 않았으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | api-expert | api-designer-ko | 산출 없음 | - |` 를 남기고 plan-reviewer 로 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 구현 증거로 읽는다): dispatch-log 에 `| <N> | <ISO-8601> | api-expert | api-designer-ko | 반영 | experts/api.md (지적 N · 반영 N · 기각 N) |`. 발동하지 않으면 `| <N> | <ISO-8601> | api-expert | - | SKIP | API 표면 없음 |` 1행.

### 보안 전문가 패스 (인증·인가·입력 경계·개인정보를 다룰 때만 — 20261022)

API 전문가 패스 뒤, plan-reviewer 를 부르기 **전에** 판단한다. plan §2 파일 구조나 태스크가 **인증·인가·세션**(로그인·토큰·권한 검사·역할), **외부 입력 경계**(파일 업로드·웹훅 수신·서버가 가져오는 외부 URL·LLM 호출), **개인정보 필드**(새 컬럼·응답 필드)를 만들거나 바꾸면 발동한다. 판단 전에 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/check-security-design.sh <FID>` 를 한 번 실행해 `[승인 대상]` 줄이 있으면 발동한다(plan §2 파일 경로·tasks outputs 의 위험 기능 신호를 판정기가 읽는다). 단어가 언급되기만 하고 그런 파일·태스크가 없으면 발동하지 않는다. 파일 구조·태스크로 판단이 서지 않으면 부른다. 칸 빈칸·문서로 보이는 결함(Auth 칸·URL 민감정보·응답 민감 필드·CORS·미정 칸·승인 대상)은 판정기가 먼저 잡고 전문가는 판단이 필요한 설계(신뢰 경계·인가·토큰 수명·재설정·mass assignment·보존·삭제)를 본다. `§batch` 는 이 패스 미적용(후속 FID — 기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다.

- **dispatch**: `Agent` 도구, `subagent_type: "devfsd:security-designer-ko"` · 입력은 경로만 — `.specops/<FID>/spec.md` · `plan.md` · `.specops/memory/api-spec.md`·`data-model.md`(있으면) · `${CLAUDE_PLUGIN_ROOT}/skills/planning-ko/security-expert/patterns/`.
- **반영**: `.specops/<FID>/experts/security.md` 의 지적과 `## 확인 필요` 질문마다(질문은 코드베이스·사용자에게 전제를 확인한 뒤) plan.md 에 반영하거나 기각하고, 같은 파일 끝 `## 반영` 절에 `반영(plan §/Task N)` 또는 `기각(근거)` 1줄씩 적는다. 앞의 전문가 패스와 이 패스 중 하나라도 plan.md 를 바꿨으면 '사전검사'·'경계 대조 입력' 의 두 스크립트는 마지막 전문가 패스 뒤에 한 번만 다시 실행하고 plan-reviewer 를 부른다.
- **모델 불가·산출 없음**: opus 를 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(부모가 대신 검토하지 않는다). `experts/security.md` 가 만들어지지 않았으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | security-expert | security-designer-ko | 산출 없음 | - |` 를 남기고 plan-reviewer 로 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 구현 증거로 읽는다): dispatch-log 에 `| <N> | <ISO-8601> | security-expert | security-designer-ko | 반영 | experts/security.md (지적 N · 반영 N · 기각 N) |`. 발동하지 않으면 `| <N> | <ISO-8601> | security-expert | - | SKIP | 보안 표면 없음 |` 1행.

### 테스트 전문가 패스 (테스트 파일을 만들거나 고칠 때 — 20261022)

보안 전문가 패스 뒤, plan-reviewer 를 부르기 **전에** 판단한다. plan §2 파일 구조나 태스크가 **테스트 파일**(`test_*.py`·`*_test.py`·`*.test.*`·`*.spec.*`·`tests/`·`test/`·`__tests__/`·`scripts/tests/` 같은 테스트 경로)을 만들거나 고치면 발동한다. 문서·설정만 바꾸는 plan 은 발동하지 않는다 — grep 으로 문서를 확인하는 RED 스텝만 있고 테스트 파일을 고치지 않는 plan 도 마찬가지다. 판단이 서지 않으면 부른다(하류 저장소에서 테스트 검증력 결함 79건이 plan-reviewer 를 통과했다 — 틀린 구현도 통과하는 단언·규칙을 안 태우는 픽스처·공허한 가드). 반영 순서는 전문가 패스 가운데 마지막이다(실행은 다른 패스·plan-reviewer 1회차와 동시다 — 「1회차 동시 dispatch」). `§batch` 는 이 패스 미적용(후속 FID — 기록 행도 남기지 않는다) · `§auto` 는 그대로 부른다.

- **dispatch**: `Agent` 도구, `subagent_type: "devfsd:test-designer-ko"` · 입력은 경로만 — `.specops/<FID>/spec.md` · `acceptance-criteria.md` · `plan.md` · `.specops/memory/test-strategy.md`(있으면).
- **반영**: `.specops/<FID>/experts/test.md` 의 지적과 `## 확인 필요` 질문마다(질문은 코드베이스·사용자에게 전제를 확인한 뒤) plan.md 에 반영하거나 기각하고, 같은 파일 끝 `## 반영` 절에 `반영(plan §/Task N)` 또는 `기각(근거)` 1줄씩 적는다. 수용 기준별 설계표의 "떨어뜨리는 잘못된 구현" 칸은 plan 의 해당 테스트 스텝에 옮긴다(구현자의 되돌려-관찰 대상이 된다). 앞의 전문가 패스와 이 패스 중 하나라도 plan.md 를 바꿨으면 '사전검사'·'경계 대조 입력' 의 두 스크립트는 마지막 전문가 패스 뒤에 한 번만 다시 실행하고 plan-reviewer 를 부른다.
- **모델 불가·산출 없음**: opus 를 쓸 수 없으면 같은 에이전트를 가용 모델 override 로 다시 dispatch 한다(부모가 대신 검토하지 않는다). `experts/test.md` 가 만들어지지 않았으면 1회 다시 부르고, 그래도 없으면 dispatch-log 에 `| <N> | <ISO-8601> | test-expert | test-designer-ko | 산출 없음 | - |` 를 남기고 plan-reviewer 로 진행한다.
- **기록** (결과 칸에 `DONE`·`IMPL` 을 쓰지 않는다 — 재개 판독기가 구현 증거로 읽는다): dispatch-log 에 `| <N> | <ISO-8601> | test-expert | test-designer-ko | 반영 | experts/test.md (지적 N · 반영 N · 기각 N) |`. 발동하지 않으면 `| <N> | <ISO-8601> | test-expert | - | SKIP | 테스트 파일 없음 |` 1행.
