# 진입 흐름 · 분류 로직 · 적색 플래그 · 5원칙

> 메타 skill `using-specops-ko/SKILL.md` 의 보조 문서다. SessionStart 는 SKILL.md 만 주입한다 — 본문이 가리킬 때 `Read` 한다. 신호 감지·배제 조건·갈래 판정의 정의는 SKILL.md 와 `commands/start.md` 가 단일 원본이다.

## 우선순위

specops-ko skill은 기본 시스템 동작을 override하나 **사용자 명시 지시가 항상 최우선**:

1. CLAUDE.md / 사용자 직접 지시 (최우선)
2. specops-ko skill (기본 시스템 override)
3. 기본 시스템 프롬프트 (최하위)

CLAUDE.md가 "TDD 쓰지 말 것"이고 skill이 "항상 TDD"라면 → 사용자 지시 따름.

## 자율 Lifecycle 진입 흐름

```
[선택] /brainstorming → brainstorming-ko (아이디어 탐색·수요 검증)
    ↓ (선택적 연결 — 강제 아님)
사용자 입력
    ↓
본 메타 skill 자동 활성 (대화 시작 시)
    ↓
신호 감지?
    ↓ YES                              ↓ NO
maintenance flag 분류        일반 응답
    ├─ false (신규)  → [풀 경로일 때] specifying-ko 직행 (args 그대로)
    └─ true (유지보수) → [풀 경로일 때] analyzing-ko 먼저 (★ HARD GATE) → specifying-ko (args 첫 줄 "<!-- entry: maintain -->" prepend)
    ↓
spec.md + acceptance-criteria.md 작성
    ↓
HARD GATE: "spec 검토. 다음 skill(clarifying-ko) 진행? [y/n]"
    ↓ y
devfsd:clarifying-ko (skill 본문이 다음 chain 명시)
    ↓
... → planning-ko → decomposing-ko → implementing-ko (subagent dispatch) → verifying-evidence-ko → security-review-ko → integration-test-ko → performance-test-ko → PR
    ↓
"PR 생성? [y/n]"   (--step 일 때만 — 기본은 승인 묶음이 PR 생성을 싣고 묻지 않는다)
```

> **기본 동작 `§일괄`**: 질문 묶음 → 승인 1회 → PR 까지 무정지. 위 단계별 확인은 `--step` — 슬래시로 주거나 사용자가 "단계마다 확인받고 진행해" 처럼 직접 말했을 때(그 밖의 말에서 추론하지 않는다).

**핵심**: Conductor 에이전트 없음. 본 메타 skill + 각 engine skill 본문이 chain 형성.

## maintenance flag 분류 로직

신호 감지 후 신규/유지보수 1 회 분류 → chain 진입 args 합성:

| flag | chain 진입 | args 합성 |
|---|---|---|
| `false` (신규) | (갈래 판정이 풀일 때) specifying-ko 직행 | 원본 args 그대로 |
| `true` (유지보수) | (갈래 판정이 풀일 때) **analyzing-ko 먼저** → specifying-ko (Phase C 적용 후) | args 첫 줄에 `<!-- entry: maintain -->` HTML 주석 prepend → 줄바꿈 후 원본 args |

**Phase C chain 재배선**:
- maintenance flag = `true` → **analyzing-ko 호출** (★ HARD GATE) → analyzing-ko 가 specifying-ko 로 chain (args 그대로 전달, 첫 줄 약속어 유지)
- analyzing-ko 가 두 산출물 (current-state.md + impact-analysis.md) 산출 후 사용자 검토 통과 시 specifying-ko Step 1 [유지보수 분기] 가 두 산출물 참조

**announce 메시지** (5 원칙 1 투명성):
- `false` → "Using specifying-ko to <purpose>"
- `true` → "Using analyzing-ko (maintenance) to <purpose>"

**분류 모호** (양쪽 신호 혼재) 시 사용자에게 1 문항 확인 — "신규 / 유지보수 어느 쪽?".

## skill 호출 방법

Claude Code: `Skill` 도구 사용. skill 호출 시 내용이 로드되어 제시됨 — 그대로 따른다. 처음 부를 때 `Read` 로 대신 읽지 않는다.
단, 본문이 가리키는 같은 폴더 문서(`procedure.md`·`freework-sync.md` 등)와 압축 뒤 안내가 시킨 SKILL.md 다시 읽기는 `Read` 로 한다.

호출 형식: skill 이름은 `devfsd:specifying-ko` 같은 namespace 포함.

## 적색 플래그 — 중단

다음 생각이 떠오르면 **중단하고 메타 skill 다시 검토**:

| 생각 | 실제 |
|---|---|
| "이건 단순 질문이라 skill 불필요" | 신호가 있는지 다시 보라 |
| "맥락 더 필요하니 clarifying부터" | specifying이 먼저. clarify는 specifying 종료 후 chain |
| "사용자가 이미 코드 보여줬으니 implementing 직진" | spec 없이 구현 금지. 5원칙 4·5 위반 |
| "skill 너무 무거워 보임" | 단순 질문이면 NO 분기로. '무겁다'는 배제 사유가 아니다 — 배제 조건(repo 밖 산출물)에 해당하지 않으면 호출 |
| "기억나는 skill이라 다시 안 읽음" | skill은 진화함. 매번 호출 |
| "PPT·요구사항서도 산출물이니 chain 태우자" | **테스트할 코드가 없으면 후속 단계가 공회전한다.** 배제 조건 확인 — 과잉 발동도 적색 플래그다 |

## 5원칙 주입

| 원칙 | 본 skill 연결 |
|---|---|
| 1 투명성 | skill 호출 시 "Using <skill> to <purpose>" 명시 — 침묵 진행 금지 |
| 2 문지기 | 신호 감지는 binary — 판정 유보 금지. 애매함은 '호출' 쪽으로 해소한다 (배제는 명백할 때만) |
| 4 주권 | HARD GATE는 engine skill이 본문에서 강제. 메타 skill은 진입만 책임 |
| 5 한계 고백 | skill이 적합하지 않다고 판단되면 후행 단계에서 사용자에게 "이 skill로 충분한가?" 질문 가능 |

## 행동 원칙·자문 (cross-cutting)

- 구현 단계는 `devfsd:karpathy-ko` 4원칙(가정 명시·단순성·외과적 변경·목표 기반 검증)을 따른다.
- 기획·분석·설계·개발 중 애매하거나 모르는 지점은 단정하지 말고 자문을 구한다(자명한 typo·1줄 rename 제외). 부르는 때와 방법(advisor 도구가 있을 때·없을 때): `devfsd:advisor-ko`.
