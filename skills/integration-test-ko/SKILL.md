---
name: integration-test-ko
description: lifecycle chain에서 통합 표면(API 엔드포인트·DB·다중 모듈 경계) 검출 시 통합 테스트를 작성·실행·증거화. 표면 부재 시 graceful skip
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.45.0
used_by: security-review-ko (단일 모드 chain 진입), /start-all (batch 모드 직접 호출), performance-test-ko (chain 출구)
user-invocable: false
---

# Engine 스킬 — 통합 테스트 (integration-test)

## 개요

**PR 직전, 리뷰 완료된 결과물에 통합 검증을 실시한다.**

코드 리뷰는 각 구성요소를 검사했지만, **통합 표면**—API 엔드포인트·DB 왕복·서비스 간 호출·외부 인터페이스—이 실제로 연결되어 동작하는지는 별도 검증이 필요하다.

**핵심 원칙**: "주장 전에 증거." verifying-evidence-ko의 철칙을 계승. 테스트를 실행하지 않고 통과를 주장하는 것은 부정직이다.

**선결 조건**: 본 skill은 `security-review-ko` 완료 후 호출된다. 코드 리뷰 이슈·보안 스캔 결함이 미해결이면 본 skill 진입 전에 해결한다.

---

## 적용성 판정 게이트

진입 즉시 `spec.md`의 §범위·§NFR·§2 포함 항목을 읽어 **통합 표면 신호**를 검출한다.

**통합 표면 신호 (하나라도 존재 시 → 통합 테스트 단계 진행)**:
- REST / GraphQL / gRPC 엔드포인트 노출
- DB CRUD 왕복 (INSERT·SELECT·UPDATE·DELETE)
- 2개 이상 서비스/모듈 간 호출 경계
- 외부 API·메시지 큐·파일시스템 연동
- 인증/인가 흐름 (JWT·세션·OAuth 토큰 검증)
- **화면 렌더·사용자 흐름** (SPA·컴포넌트 렌더, 클릭·폼 제출·라우팅·브라우저 상호작용 — 순수 프론트 기능 포함 · 모바일 앱 화면(SwiftUI·Compose·Flutter·React Native)도 같다)

**UI 표면 검출 시 (화면 렌더·사용자 흐름 신호) — E2E 위임**:
- 브라우저 E2E 는 **downstream 프로젝트 스택(Playwright/Cypress 등)으로 작성·실행**한다(플러그인은 브라우저 인프라 미보유 — execution 은 downstream). `e2e-runner` 에이전트가 있으면 선택적으로 활용(없어도 downstream 스택 직접 지시로 graceful — 하드 의존 금지).
- 실행 환경은 **아래 Step 2 env-check 를 재사용**(별도 fallback 신설 금지) — 불가 시 `[환경 설정 후 재실행 / skip]` 질문.
- **풀스택(UI+백엔드 동시 검출)**: API 통합(supertest/httpx 등)과 UI E2E 를 **각각 수행**(Q5 — 신호 OR, 둘 다 커버).

**신호 없는 경우 (graceful skip)**:
```
INTEGRATION: SKIP — <근거: spec.md §섹션명 Lxx-yy, 표현 예: "§범위 L12-15 — CLI 단일 프로세스, DB·API·외부 IF 없음">
```
위 근거를 「증거화」 절 형식(`## /integration-test — <시각>` 머리 + `**결과**: SKIP`)으로 `evidence.md`에 append 하고 session-progress 에 SKIP 을 남긴 뒤 **`## 다음 skill`로 chain** — 머리가 없으면 PR 게이트가 기록 없음(MISSING)으로 읽는다.

> **SKIP 근거 의무** (V3): SKIP 근거에 spec.md **섹션명 + 라인 번호**를 반드시 인용한다 (예: `§NFR-1 L52`) — `§유형` 과 무관하다(`release-ready.sh` 가 인용 없는 SKIP 을 NOT_READY 로 본다). 근거 없는 SKIP 은 형식화 — 거부.
> **관측**: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/skip-tracker.sh` 로 게이트별 누적 SKIP 비율(참고)과 **근거 없는(라인인용 없는) SKIP 건수**를 확인할 수 있다 (advisory — bare SKIP 이 형식화 신호). 판정 무기록 FID 는 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/gate-coverage.sh ~/repoA ~/repoB` (scripts/README).

> 한계 고백: spec.md가 없거나 §범위 섹션이 없는 경우 → 사용자에게 "spec.md §범위 미발견 — 통합 표면을 수동으로 알려주세요 [혹은 skip?]" 1줄 질문. 사용자 응답에 따라 진행 또는 SKIP 처리.

---

## 통합 테스트 단계 (표면 신호 존재 시)

### Step 1: 테스트 파일 생성·확인

기존 통합 테스트 파일이 있으면 내용 확인. 없으면 신규 작성. downstream 프로젝트의 테스트 러너·구조에 맞춘다.

**API 엔드포인트 패턴** (Supertest/Jest 예시 — downstream 스택으로 등가 구현):

```typescript
// tests/integration/auth.test.ts
import request from 'supertest'
import { app } from '../../src/app'

describe('POST /api/auth/login', () => {
  it('유효 자격증명 → 200 + JWT 반환', async () => {
    const res = await request(app)
      .post('/api/auth/login')
      .send({ email: 'test@example.com', password: 'valid-password' })
    expect(res.status).toBe(200)
    expect(res.body).toHaveProperty('token')
  })

  it('잘못된 비밀번호 → 401', async () => {
    const res = await request(app)
      .post('/api/auth/login')
      .send({ email: 'test@example.com', password: 'wrong' })
    expect(res.status).toBe(401)
  })
})
```

**DB 왕복 패턴** (Jest + Prisma/pg 예시 — downstream 스택으로 등가 구현):

```typescript
// tests/integration/user-repository.test.ts
import { db } from '../../src/db'
import { userRepository } from '../../src/repositories/user'

beforeEach(async () => {
  await db.user.deleteMany() // 격리 초기화
})

afterAll(async () => {
  await db.$disconnect()
})

it('사용자 생성 → 조회 왕복', async () => {
  const created = await userRepository.create({
    email: 'test@example.com',
    name: 'Test User',
  })
  const found = await userRepository.findById(created.id)
  expect(found?.email).toBe('test@example.com')
})
```

> **주의**: 위 예시는 TypeScript/Jest 기준. downstream 프로젝트가 Python(pytest+httpx), Go(net/http/httptest), bash 등을 사용하면 **동등한 검증**을 해당 도구로 구현한다.

### Step 2: 실행 환경 전제 확인

테스트 실행 전 다음을 확인한다:
- DB·외부 서비스 연결 가능 여부 (환경변수·Docker Compose 등)
- 테스트 전용 환경 분리 (`.env.test`, 격리 DB 등)
- 불가 시 → 사용자에게 "통합 테스트 실행 환경이 준비되지 않았습니다. [환경 설정 후 재실행 / skip]" 질문

### Step 3: 테스트 실행 및 결과 판정

```bash
# downstream 프로젝트의 통합 테스트 명령 (예시)
npm run test:integration
# 또는
pytest tests/integration/ -v
# 또는
go test ./tests/integration/... -v
```

**결과 분기**:

| 결과 | 처리 |
|---|---|
| exit 0, 전 항목 PASS | `INTEGRATION: PASS — <테스트 수> tests, 0 failures` → evidence.md append → `## 다음 skill` |
| exit 0, skip 있음 | 1건 이상 실행됐으면 PASS(skip 이유를 evidence.md에 부기). **전부 skip 이거나 실행된 테스트가 0건이면 PASS 로 적지 않는다** — Step 2 의 환경 질문으로 돌아간다 |
| exit 1, FAIL 존재 | → **FAIL 분기** (아래) |
| 실행 자체 실패 (명령 없음 등) | → 사용자에게 "통합 테스트 명령을 찾을 수 없습니다" 보고 + 해결 후 재시도 |

### Step 3b: 브라우저 점검 (화면 렌더·사용자 흐름 신호가 있으면 필수)

하류 E2E 와 별개로, 화면을 **실제 브라우저로 여러 폭에서 열어** 찍고 기계 판정한다 — 하류 저장소에 의존성을 추가하지 않는다. 앱을 띄운 뒤(Step 2 환경) 바뀐 화면 URL 을 준다:

```bash
node "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/ui-probe.cjs --out .specops/<FID>/ui \
  --memory .specops/memory/ui-probe.json --a11y-baseline .specops/memory/ui-a11y-baseline.json \
  --vitals [--vitals-max lcp=<ms>,cls=<값>] [--flow .specops/<FID>/ui-flow.json] [--start-cmd "<서버 시작 명령>"] [--mock screens/<이름>.html ...] [http://localhost:<port>/<경로> ...]
```

- 375·768·1280 폭 스크린샷(`<화면>@<폭>.png`) · **가로 넘침** · **콘솔 오류** · 가장 넓은 폭에서 **axe-core 접근성**(WCAG 2.1 AA, critical·serious 만 실패)
- **화면 속도**: 명령에 `--vitals` 를 **늘** 붙인다(LCP·CLS 줄 — 판정 불변). §NFR 에 LCP·CLS 임계가 있을 때만 `--vitals-max` 를 더한다(초는 ms 로: `LCP < 2.5s` → `lcp=2500`) — 초과는 FAIL. 로컬 수치라 초과면 한 번 더 돌려 확인하고, `못 잼` 은 0 이 아니라 그대로 옮긴다.
- **화면 기록**: `.specops/memory/ui-probe.json` 이 있으면 URL 을 주지 않아도 된다 — 하네스는 서버를 띄우지 않으니, 기록의 `startCmd` 로 서버를 띄운 뒤 점검하고 끝나면 끈다. 기록이 없으면 서버 시작 명령·포트·화면 경로를 사용자에게 **1회만** 묻고 `--start-cmd` 와 URL 로 첫 실행한다(성공하면 기록이 쓰여 다음부터 묻지 않는다). `기록 안 함:` 줄(origin 혼합·file://·열기 실패·화면 이름 중복)은 그대로 evidence 에 옮긴다.
- **핵심 동작 확인**: Step 3c 가 꺼진 프로젝트면 바뀐 화면의 핵심 동작 1~3개를 `ui-flow.json` 에 적어 `--flow` 로 눌러 본다 — 형식·고르는 법·경고 처리는 `skills/specifying-ko/basic-ui.md` 7번. 관찰이라 판정은 바꾸지 않는다. 경고와 `못 봄` 줄은 evidence 와 끝 보고에 그대로 옮긴다.
- **목업 나란히**: 이번 FID 가 만들거나 고친 `screens/<이름>.html` 은 `--mock` 으로 넘긴다 — 폭마다 `<이름>@<폭>.mock.png` 가 구현 PNG 옆에 남는다(판정에 들어가지 않는다).
- **접근성 기준선**: 첫 실행은 하류의 기존 위반을 기준선에 기록하고 막지 않는다 — 출력의 `기준선 기록:` 줄을 evidence.md 에 그대로 옮겨 이번 FID 가 만든 위반이 섞였는지 사용자가 볼 수 있게 한다. 이후에는 기준선에 없던 새 위반(규칙이 새로 생기거나 노드 수가 늘어난 것)만 FAIL 이다. 기준선은 사용자가 정할 때만 `--a11y-baseline-update` 로 갱신한다.
- **배치 경고**: 하네스가 화면·폭마다 가로 잘림(`L-CLIP-X`)·글자 겹침(`L-OVERLAP`)을 재서 `배치 경고` 줄로 낸다 — 경고는 판정을 바꾸지 않는다(PASS·FAIL 은 넘침·콘솔 오류·접근성만). 요약 줄의 건수를 아래 브라우저 줄에 옮겨 적고, `배치 계측 못 함` 이 있으면 0 이 아니라 그렇게 적는다. 경고 줄 원문은 evidence 에 부기한다. `요청 실패 경고` 줄(4xx·5xx·연결 실패 — 판정 불변)도 같이 옮긴다.
- **로그인 화면**: `--storage-state <파일>`(또는 기록의 `storageState`)을 준다. 파일이 없거나 읽히지 않으면 `UI-PROBE: SKIP (NO_ENV …)` 이고 PASS 로 적지 않는다.
- **예상한 응답**: 계약에 적힌 4xx 응답(로그인 여부를 보려고 부르는 `/me` 의 401 등)은 브라우저가 콘솔 오류로 남겨 FAIL 이 된다 — `--expect "401 GET /api/v1/me"` 꼴로 선언한다. **spec·api-spec 이 계약으로 적은 응답만** 선언하고 근거 줄과 출력의 `예상한 응답`·`나오지 않은 선언` 줄을 evidence.md 에 옮긴다(선언은 화면 기록의 `expect` 에 남는다).
- `UI-PROBE: FAIL` → FAIL 분기와 같이 처리한다(고치고 다시). 경미한 접근성 위반은 evidence 에 부기만.
- `UI-PROBE: SKIP (NO_TOOL …)` → 안내된 1회 설치 명령을 사용자에게 보여 주고 `[설치 후 재실행 / 미실행으로 기록]` 을 묻는다. **PASS 로 적지 않는다.**

evidence.md 의 INTEGRATION 줄 아래에 **브라우저 줄을 반드시** 남긴다(화면 신호가 있는 FID):

```
**브라우저**: 실행(<N>화면·<M>폭 · UI-PROBE: PASS|FAIL · 배치 경고 <N> · 계측 못 함 <M> · 속도 초과 <N> · 속도 못 잼 <M> · 핵심 동작 <됨>/<전체>|없음 · .specops/<FID>/ui/)
**브라우저**: 미실행(NO_TOOL|NO_ENV|NO_SERVER|USER_SKIP — <한 줄 사유>)
```

`demo-ko` 는 이 폴더의 PNG 를 그대로 보여 준다.

### Step 3c: 실제 브라우저·모바일 앱 시나리오 (선택 기능 · 기본 끔)

화면 신호가 있는 FID 면 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/e2e-coverage.sh <FID>` 를 1회 실행한다. `E2E-COVERAGE: SKIP (OFF …)` 면 아무것도 하지 않고 넘어간다(알리지 않는다). 그 밖이면 같은 디렉터리 `browser-e2e.md` 를 Read 해 따른다 — 수용 기준대로 실제 브라우저(웹)·시뮬레이터(모바일 앱 · Maestro)에서 눌러 보는 시나리오를 쓰고 돌려 비율을 잰다.

---

## FAIL 분기 (chain 차단)

테스트를 실행했으나 1건이라도 FAIL이면:

```
INTEGRATION: FAIL — <N> failures:
  - <test name>: <failure message>
  ...
```

위 내용을 `.specops/<FID>/evidence.md`에 append 후 **chain 차단** → `devfsd:systematic-debugging-ko` 호출.

systematic-debugging-ko가 원인 분석·수정을 완료하면 다음 경로로 복귀:
```
수정 완료 → verifying-evidence-ko 재호출 → requesting-code-review-ko → receiving-code-review-ko → (chain 대로 security-review-ko →) integration-test-ko (재진입)
```

> 5원칙 2 문지기: FAIL을 숨기거나 "warning"으로 격하해 통과시키는 것은 금지. 1건이라도 FAIL = chain 차단.

---

## 증거화 (evidence.md append)

PASS·SKIP·FAIL 모든 경우에 `.specops/<FID>/evidence.md`에 결과를 append한다:

```markdown
## /integration-test — <ISO-8601>

**결과**: PASS | SKIP | FAIL
**근거**: <spec.md 섹션 인용 또는 테스트 출력 요약>

<테스트 명령 전문 출력 — PASS/FAIL 시>
```

미실행 상태에서 "PASS"를 주장하는 것은 **verifying-evidence-ko 철칙 위반**이다.

---

## session-progress append

evidence.md append 직후:
```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /integration-test DONE|SKIP|FAIL "<요약>"
# 예: bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh 20260605-login /integration-test SKIP "§범위 L12-15 — CLI 단일 프로세스"
# 예: bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh 20260605-login /integration-test DONE "12 tests passed"
# 예: bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh 20260605-login /integration-test FAIL "2 failures — systematic-debugging-ko 호출"
```

---

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 판정 근거를 spec.md 특정 섹션 인용으로 명시 — "아마 통합 표면 없을 것" 추측 금지 |
| 2 **문지기** | FAIL 1건 = chain 차단. "minor failure"로 격하 금지 |
| 3 **깊이** | 테스트 실행 없이 PASS 주장 금지. 출력 전문을 evidence.md에 기록 |
| 4 **주권 존중** | SKIP 처리 시 근거를 spec.md 라인 번호로 명시 — 사용자가 판단 가능하게 |
| 5 **한계 고백** | 실행 환경 미비·spec.md 미발견 시 추측 진행 금지. 사용자에게 명시 질문 |

---

## 참조

- 선행 skill: `skills/receiving-code-review-ko/SKILL.md`
- 증거 원칙: `skills/verifying-evidence-ko/SKILL.md`
- 실패 우회: `skills/systematic-debugging-ko/SKILL.md`

---

## 다음 skill

PASS 또는 SKIP + session-progress append 직후 즉시 호출:

**[batch 모드 분기]** 먼저 spec.md `**§batch**` 라벨 감지 확인:

```bash
grep -qE '^\*\*§batch\*\*:' .specops/<FID>/spec.md && echo "BATCH" || echo "SINGLE"
```

- **batch 모드** (`**§batch**` 라벨 감지) → `BATCH-INTEGRATION-DONE: <FID>` 출력 + **halt**. performance-test-ko 미호출. `/start-all` 오케스트레이터가 다음 단계(성능)를 제어한다

**[단일 모드]** (`**§batch**` 라벨 없는 경우) → 즉시 호출:

```
Skill: devfsd:performance-test-ko
```

performance-test-ko가 성능 NFR 임계값 존재 여부를 판정하고 PR 게이트까지 진행한다. 본 integration-test-ko는 단일 모드에서 **performance-test-ko 이외의 다음 스킬을 호출하지 않는다** (batch halt·FAIL 시 systematic-debugging-ko 경유 후 chain 복귀 제외).
