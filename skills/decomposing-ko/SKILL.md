---
name: decomposing-ko
description: planning-ko 완료 후 호출 — plan.md를 함께 변하는 파일 단위의 TDD 5스텝 태스크로 분해(작은 변경은 3개 이하). 모든 must AC가 최소 1 태스크에 매핑되도록 보장. bash 테스트 컨벤션 (templates/test-conventions-bash.md) 준수 점검 포함
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.46.1
used_by: planning-ko (chain 진입), implementing-ko (chain 출구), /start-all (BATCH-PHASE1-DONE halt 분기)
user-invocable: false
---

# Engine 스킬 — 태스크 분해 (decomposing)

`plan.md` 를 **함께 변하는 파일 묶음 단위의 TDD 태스크**로 나눠 `.specops/<FID>/tasks.md` 를 만든다. 모든 `must` AC 가 최소 1 태스크에 매핑돼야 한다.

<HARD-GATE>
**플레이스홀더("TBD", "TODO", "similar to N", 테스트 코드 없는 테스트 스텝, 시그니처·핵심 로직 없는 구현 스텝)**가 남은 채로 `devfsd:implementing-ko` 호출 금지. 커버리지 누락 AC가 있는 채로도 호출 금지.

**bash 테스트 파일 규약**: 생성되는 `test-*.sh` 에 shebang (`#!/usr/bin/env bash`) 또는 실행권한 (exec-bit, `chmod +x`) 이 누락된 채로 `devfsd:implementing-ko` 호출 금지. 단, 파일 첫 두 줄 내에 `# library-only` 주석 마커가 존재하면 library-only 전용 (sourced only) 으로 간주하여 exec-bit 검증 skip. shebang 은 library-only 포함 모든 bash 테스트 파일에 필수. 상세: `templates/test-conventions-bash.md`.

**Python 테스트 파일 규약**: 생성되는 `test_*.py` 에 exec-bit 및 shebang 불필요. pytest가 직접 실행. 파일명은 `test_<subject>.py` (underscore, hyphen 아님). 상세: `templates/test-conventions-python.md`.

**DAG 섹션 의무**: `tasks.md` 끝에 `## 의존 그래프` 섹션이 **YAML fenced block** 으로 작성되지 않은 채로 `devfsd:implementing-ko` 호출 금지. YAML 파싱 실패 (`source "${CLAUDE_PLUGIN_ROOT}"/scripts/dag/parse-dag.sh` 뒤 `dag::find_independent_batch` 가 stderr WARN 발화) 시도 차단. 파싱 실패 fallback 은 implementing-ko 의 sequential 분기가 맡는 안전망이고, 이 skill 은 YAML 정합한 산출만 넘긴다.

**foundation 재사용 게이트**: spec.md §유형이 `foundation` 이 **아니고** `.specops/memory/foundation-manifest.md` 가 존재하면, 각 task 에 다음 중 하나가 **반드시** 기재되어야 한다 — 누락 시 `devfsd:implementing-ko` 호출 금지:
- `**재사용 foundation**: <foundation-manifest.md 의 모듈명>` — foundation 모듈을 재사용하는 경우
- `**미재사용 근거**: <이유>` — 재사용하지 않는 경우 (예: 해당 task 가 foundation 범위 외)

> **판정 SoT = `scripts/_internal/check-foundation-reuse.sh`** (20260806 기계화). Step 10b 의 `emit-context.sh` 가 **구현 전에** 자동 호출하므로 누락 시 dispatch 자체가 열리지 않는다(디스크 작성 0 — 다른 검증과 동일 원자성). 종전엔 산문뿐이라 모델이 선언을 빠뜨리면 그대로 통과했다 — 공통부를 만들어 놓고 아무도 안 쓰는 상태가 조용히 지나간다. 빈 값·`<모듈명>` 류 placeholder 는 **미기재로 판정**한다(형식만 갖춘 통과 차단).

**최소 태스크 게이트**: 각 task 에 rung 순서 질문 — 존재 필요(YAGNI)? · 기존 헬퍼·유틸 재사용? · stdlib? · 네이티브 기능? · 설치된 의존성? 과잉 task 제거 후 매핑 유지. 검증·에러·보안 절차 task 는 제거 대상 아님.
</HARD-GATE>

## 먼저 읽기 (건너뛰지 않는다)

이 파일은 안내와 관문만 담는다. `tasks.md` 를 쓰기 전에 같은 디렉터리 `procedure.md` 를 Read 로 끝까지 읽고(`offset`·`limit` 없이 — `sed`·`grep` 으로 일부만 보지 않는다) 그 절차를 따른다:

`${CLAUDE_PLUGIN_ROOT}/skills/decomposing-ko/procedure.md`

**대화가 압축된 뒤 decomposing 이 아직 끝나지 않았으면** 그 본문은 대화에 없다. 작업 도중 저절로 압축됐어도 **다음 도구 호출로** 위 파일 전체를 다시 Read 한다 — 요약에 남은 기억으로 진행하지 않는다. 이미 `implementing-ko` 이후로 넘어갔으면 읽지 않는다.

## 순서

`plan.md` 가 없고 `§유형: trivial` 이면 `procedure.md` 「trivial 단축 분기」, 아니면 「체크리스트」 1~12 를 순서대로 한다. `emit-context.sh <FID>` 가 `EMIT:` 를 내고 `risk-profile.sh compute` 가 rc 3 이 아니어야 다음 단계로 간다.

## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 각 태스크에 AC 매핑 명시. "이 태스크가 어느 요구사항을 충족하는가" |
| 2 **문지기** | 파괴적 태스크는 별도 격리 + 승인 스텝. 합치지 말 것 |
| 3 **깊이** | 플레이스홀더 남기지 말 것. "similar to N"도 구체화 |
| 4 **주권 존중** | 파괴적 작업 승인은 사용자에게 직접 질문. 대신 결정 금지 |
| 5 **한계 고백** | 불확실한 태스크에 "추정 — 구현 중 확인 필요" 태그 |

## Handoff 기록 (다음 skill 진입 직전 필수)

`implementing-ko` 호출 직전 `.specops/<FID>/handoffs/decomposing.md` 작성 (「아티팩트 구조 규약」 규약 4필드: Decided/Rejected/Risks/Remaining).

## 다음 skill

tasks.md 저장 + AC 커버리지 100% + 플레이스홀더 0 확인 + handoff.md 기록 후:

**3-way 분기 확인**:

```bash
if grep -qE '^\*\*§batch\*\*:' .specops/<FID>/spec.md; then
  echo "BATCH"
elif grep -qE '^\*\*§auto\*\*:[[:space:]]*true' .specops/<FID>/spec.md; then
  echo "AUTO"
else
  echo "SINGLE"
fi
```

- **§batch (batch 분기)** → `BATCH-PHASE1-DONE: <FID>` 출력 후 **halt** (implementing-ko 미호출). `/start-all` 오케스트레이터가 queue.md를 PLAN_DONE으로 갱신하고 다음 FR을 처리한다.
- **§auto (auto 분기)** → implementing-ko 직행(아래 「세션 분리」 판정을 먼저 한다). §auto 라벨이 propagate되어 각 단계에서 가역 게이트 자동 통과가 계속됨.
- **단일 분기** → 아래 「세션 분리」 판정을 먼저 한다. `SPLIT: no` 면 기존 동작이다. **호출 직전 한 줄 선언**(R-3 투명성 — 20260718 test2 회고: implementing-ko 만 선언 없이 자동 호출돼 R-3 warn 12건 누적. 자동 체인이라도 전환을 1줄 명시):

```
구현 단계로 진행 — devfsd:implementing-ko 를 호출합니다.
Skill: devfsd:implementing-ko
```

**세션 분리 (풀 경로 기본 — 20261112)**: §auto·단일 분기는 implementing-ko 를 부르기 전에 판정기를 1회 실행한다.

```bash
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/split-session.sh decide <FID>
```

- `SPLIT: yes` → 같은 디렉터리 `session-split.md` 를 Read 하고 그 절차를 따른다 — 구현~성능 게이트를 대화 맥락이 빈 자식 세션이 맡고(그 세션이 `devfsd:implementing-ko` 를 호출한다), 이 세션은 결과를 받아 PR 생성 게이트로 간다. 이 세션에서 implementing-ko 를 직접 호출하지 않는다.
- `SPLIT: no (<사유>)` → 사유를 1줄 알리고 위 선언대로 이 세션에서 `devfsd:implementing-ko` 를 호출한다(trivial·`--no-split`·설정으로 끔·권한 모드 미충족 등 — 판정기가 정한다. 사유를 보고 스스로 뒤집지 않는다).

implementing-ko가 각 태스크마다 fresh 서브에이전트를 dispatch한다. 본 decomposing-ko는 **batch halt 또는 implementing-ko 이외의 다음 스킬을 호출하지 않는다**.
