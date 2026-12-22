---
name: implementing-ko
description: "본 세션에서 구현 플랜을 태스크별로 실행할 때 사용 — 태스크별 fresh 구현(A) 후 FID 단위 스펙·코드 리뷰(B·C) 각 1회(end-loaded 기본). 레거시 per-task 리뷰는 review_mode: per-task"
layer: 2
reference_upstream: specops-ko 독자 추가
specops_version: 5.42.0
used_by: decomposing-ko (chain 진입), verifying-evidence-ko (chain 출구 · end-loaded/per-task), /start-all (FR별 implementing)
user-invocable: false
---

# Engine 스킬 — 서브에이전트 주도 구현 (implementing)

플랜을 태스크별 **fresh 서브에이전트**로 구현(A)한 뒤, FID 전체 기준으로 **스펙 준수 리뷰(B) 1회 → 코드 품질 리뷰(C) 1회**를 수행한다 (**end-loaded**, 기본).

**왜 서브에이전트**: 전문 에이전트에게 **격리된 컨텍스트**로 태스크를 위임. 지시와 컨텍스트를 **정확히** 조립해 집중·성공을 보장. 서브에이전트는 **당신 세션의 컨텍스트·히스토리를 절대 상속하지 않는다** — 필요한 것만 당신이 구성해 넘긴다. 이로써 당신의 컨텍스트도 코디네이션 용도로 보존된다.

**핵심 원칙**: 태스크별 fresh 구현(A) + FID 단위 2단계 리뷰(B→C) = **고품질 + 리뷰 비용 O(1)**. Generator↔Evaluator 분리는 유지한다(리뷰 생략 아님 — **시점만** 태스크 루프 뒤로 모음).

### 리뷰 모드 선택 (tasks.md YAML)

```bash
# tasks.md ## 의존 그래프 YAML 루트
grep -E '^review_mode:' .specops/<FID>/tasks.md
```

| `review_mode` | 동작 |
|---|---|
| **`end-loaded`** (기본, 필드 부재 시 동일) | wave = **A만** → 전부 완료 후 **B 1회 + C 1회** → verify |
| **`per-task`** (레거시) | 태스크마다 A→B→C (구 기본). 고위험 FID에서만 명시 opt-in |

`risk-profile`의 「Phase B/C 축소 금지」는 **리뷰 생략**을 금지한 것이다. end-loaded는 B·C를 **수행**하므로 allowlist 위반이 아니다.

**단축 경로 불변** (`§유형: trivial` · 옛 `**§lite**: true` spec): clarify·plan만 축약된 FID다. **Phase B(`spec-reviewer-ko`)·Phase C(`code-reviewer-ko`) 생략 금지**. end-loaded B/C 각 1회 필수. 화면·IF 설계 계약을 §6으로 소비(해당 시).

## 개발 구간 무질문

구현 시작부터 PR 게이트 직전까지 사용자에게 **묻지 않고** 진행한다 — "계속할까요?" 류 재확인 금지, 순서·리뷰 지적 처리는 기본값으로 정하고 `dev-decision.sh` 로 기록해 끝에 한 번 보고한다. wave loop **직전에** 같은 디렉터리 `dev-autonomy.md` 를 Read 한다 (알려진 외부 작업의 일괄 사전 승인 · 계약 안이면 고치고 밖이면 넘기는 기준 · 그래도 멈추는 예외).

## 설계 계약 준수 (design-first 후진 teeth)

사전 설계 산출물이 존재하면 구현은 이를 **계약**으로 준수한다 (specifying-ko 의 정방향 design-first 가 구현까지 이어지도록 — 화면·인터페이스 대칭):

- `screens/{name}.md`·`.html` — 화면 기능의 **UI 계약** (Step 5.5 산출)
- `.specops/memory/api-spec.md`·`api-spec-consumer.md`·`data-model.md` — **인터페이스(제공·소비)/스키마 계약** (Step 5.6 design-first · Phase 8g 산출)

`emit-context.sh`(decomposing Step 10b)가 설계 산출물(`api-spec.md`·`api-spec-consumer.md`·`data-model.md`·`screens/`) 존재 시 dispatch 컨텍스트의 **§6 설계 계약** 섹션에 경로를 **자동 포함**한다(Wave 2 배선 — 부재 시 §6 생략 graceful). 구현자는 §6 계약을 준수하고 임의로 벗어나지 않으며(계약을 바꿔야만 구현되면 BLOCKED 로 올린다 — `dev-autonomy.md` §2), `verifying-evidence-ko` 의 "memory 설계 동기화 점검"(역방향 안전망)이 사후 검증한다. (정방향 계약(§6 자동 emit) + 역방향 net 으로 design-first 의 전·후진 teeth 를 모두 확보)

**최소 구현**: leaf 구현 전 rung 순서 질문 — 존재 필요(YAGNI)? · 기존 헬퍼·유틸 재사용? · stdlib? · 네이티브 기능? · 설치된 의존성? · 한 줄 가능? · 아니면 최소 코드. 새 의존성·버전 올림은 공개 7일이 지난 버전만(`../planning-ko/dependency-age.md`). 검증·에러 처리·보안·접근성·AC 테스트는 절감 제외. scope 이관 시 재사용 우선. **화면 CSS 는 목업이 기준**이다 — `screens/*.html` 의 토큰·공통 클래스는 최소 구현 대상이 아니다(계획의 목업 CSS 이식 태스크를 줄이지 않는다).

## 프로세스 (다단계 wave — dag::find_ready 기반 · end-loaded 기본)

```
플랜 + tasks.md 1회 읽기 → review_mode 판정 (부재=end-loaded) → 할 일 목록 생성
    ↓
DAG 초기화 (source "${CLAUDE_PLUGIN_ROOT}"/scripts/dag/parse-dag.sh)
    yaml=$(dag::extract_yaml .specops/<FID>/tasks.md)
    done=""   ← 완료 task id 집합 (공백 구분). **재개면** `receipts/<tid>.json` 이 있는 tid 로 채운다
    ↓
[WAVE LOOP — Phase A only when end-loaded] ──────────────────
ready=$(dag::find_ready "$yaml" $done)
    ↓
ready 비어 있음? → 전부 구현 완료 → END-LOADED REVIEW (또는 per-task면 이미 B/C 끝)
    ↓
ready 내 disjoint batch 선별 (dag::find_independent_batch 로직):
    batch ≥ 2 leaf + outputs disjoint?
    ├─ yes (병렬 분기) → DAG-AWARE PARALLEL ─────────────┐
    └─ no (단일 ready 또는 chain) → SEQUENTIAL          │
                                                          │
SEQUENTIAL 분기 (1 태스크씩):                            │
  ready 중 1개 선택:                                      │
  작업 디렉터리: 별도 worktree 를 만들지 않는다 — §5 라인을      │
  repo root 절대경로로 sed 갱신(validate-context 가 절대경로 허용) │
    ┌─ 구현자 dispatch (implementer-ko)  ← Phase A        │
    │     ↓                                                │
    │  [end-loaded] B/C 여기서 하지 않음                   │
    │  [per-task] Phase B → Phase C (레거시)               │
    │     ↓                                                │
    │  receipt + 커밋 (아래 공통 규칙)                     │
    └─ TodoWrite 완료 → done에 task-id 추가              │
    ↓                                                      │
→ WAVE LOOP 재진입                                        │
                                                          │
DAG-AWARE PARALLEL 분기: ←────────────────────────────────┘
  각 batch leaf: context 확인 · validate-context · worktree (`.worktrees/<FID>-<task-id>/`)
  dispatching-parallel-agents-ko → 각 leaf implementer-ko (A only)
  결과 수집 (NEEDS_CONTEXT 재dispatch / DONE)
  **Wave 2**: emit-context.sh 산출물 사용. 부재 시 decomposing-ko 재진입 HARD GATE.
    ↓
  [per-task만] Phase B(병렬) → Phase C(병렬)
  [end-loaded] B/C 스킵 — 머지·receipt·커밋만
    ↓
  부모 머지 (R11): output count 적은 leaf 먼저 · git apply --index · 부모 commit
    - **커밋 직전 receipt (필수)**: `record-task-receipt.sh <FID> <task-id>`
      end-loaded: **Phase A DONE + 태스크 테스트 통과 후** (B/C 전). per-task: Phase C PASS 후.
      한 번에 남기기: `record-task-done.sh <FID> <task-id> [요약]` — receipt · dispatch-log 구현 행(`IMPL_DONE`) · session-progress 줄을 함께 쓴다(receipt 실패면 아무것도 쓰지 않는다). 이것을 쓰면 그 태스크의 receipt·Phase A 행·진행 줄을 따로 쓰지 않는다.
    - **커밋 분리**: `git add`와 `git commit` 별도 Bash (compound 금지)
    - **위험 프로파일**: effective를 dispatch-log 1줄. B/C **생략**·TDD/verify/receipt 면제 금지.
      end-loaded의 B/C 지연은 생략이 아님.
    ↓
  done에 batch task-id 추가 → WAVE LOOP 재진입
    ─────────────────────────────────────────────────────────
    ↓ ready 비어 있음 (전부 A 완료)
[END-LOADED REVIEW] (review_mode≠per-task 일 때 필수)
  최초 B·C 쌍: **한 메시지에서 동시 dispatch** → 「최초 B/C 쌍 병렬」(end-loaded 는 재리뷰 없음 — 「수정 라운드」)
  Phase B 1회: spec-reviewer-ko — FID 전체(전 task context·AC·diff)
    → SubagentStop 훅(hooks/save-review-report.sh)이 **task마다** reviews/<tid>-B-report.md 저장
      (판정 SoT = reviews 파일 · 훅 요약이 아니거나 report 부재면 `review-save.md` 의 fallback 저장 — 「end-loaded B/C 산출물 규약」)
    → dispatch-log 행은 부모가 기록: 각 tid 행(경로 `reviews/<tid>-B-report.md` 또는 ## task-<tid> + B 셀)
    → FAIL 시 feedback → 관련 implementer 재dispatch 1회(「수정 라운드」) → 관련 테스트 통과면 **재리뷰 없이** verify
  Phase C 1회: code-reviewer-ko — FID 전체 + B-report 경로들(최초 병렬은 `병렬 dispatch: yes (B 판정 대기)`)
    → reviews/<tid>-C-report.md (또는 -C-feedback) 동일 규약
  최종 통합 code-reviewer: **SKIP** (end-loaded C가 전체 구현을 이미 봄 — E2와 동형)
    ↓
[per-task만] 최종 코드 리뷰어 — 태스크 수==1 이면 SKIP (E2)
    ↓
devfsd:verifying-evidence-ko 호출
```

**동시 dispatch 가 기본이다 (20261112)**: ready 에 outputs 가 겹치지 않는 태스크가 2개 이상이면 **반드시 한 메시지의 `Agent` 호출 여러 개로 함께** 보낸다 — 하나씩 보내는 것은 outputs 가 겹치거나 `depends_on` 이 걸려 있을 때뿐이다. ready 가 2개 이상인데 하나씩 보냈으면 dispatch-log 에 `| <N> | <ISO-8601> | SERIAL:<tid> | - | 직렬 | <겹치는 파일 또는 의존 tid> |` 1행으로 사유를 남긴다. 구현자가 도는 동안 주 세션은 기다리기만 하지 않는다 — 다음 wave 의 context 검증(`validate-context.sh`)과 PR 본문 초안을 준비한다. 근거: 구현자 dispatch 94건 중 85%가 단독 직렬이었고, 그동안 주 세션은 94% 놀았다.

**DAG 파싱 실패 fallback (advisor 협의 13:00)**: `dag::find_independent_batch` 가 빈 출력 + stderr WARN 반환 → SEQUENTIAL 분기로 자동 fallback. 강제 차단 안 함 (v0.4a; v0.4b strict mode 옵션 검토).

### end-loaded B/C 산출물 규약 (review-audit 정합)

한 번의 Evaluator dispatch여도 **감사 teeth는 per-task 파일**을 요구한다 (`check-review-audit.sh`):

1. 리뷰어는 FID 전체를 보고 tid 마다 `<<<REVIEW …>>>` 블록으로 전문을 낸다. SubagentStop 훅(`hooks/save-review-report.sh`)이 `reviews/<tid>-B-report.md` / `reviews/<tid>-C-report.md` 로 분할 저장하고(통과 판정이 아니면 `-feedback.md` 병기) 리뷰어에게 요약 재종료를 요구한다. 판정 SoT = reviews 파일 — 부모는 반환 요약이 아니라 파일을 읽어 판정한다. B/C dispatch **직전** `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/review-saved.sh mark <FID> <B|C>` 를 남긴다. 반환이 훅 요약(`저장:` 경로 목록)이 아니거나 report 가 없으면 같은 디렉터리 `review-save.md` 를 Read 하고 그 fallback 저장 규칙(`review-saved.sh check` rc 별 처리 · 반환 전문으로 tid 별 덮어쓰기)을 따른다.

> **부모 dispatch 프롬프트 규약 (형식을 그대로 옮길 것)**: Phase B/C dispatch 시 리뷰어에게 아래 형식을 지시한다. 속성을 생략하면 훅이 저장하지 않는다 — 형식이 어긋나면 훅이 `exit 1` 로 사유를 남기고 부모 fallback 경로로 떨어진다.
>
> ```
> <<<REVIEW fid=<FID> tid=<T#> phase=<B 또는 C> verdict=<PASS|READY_TO_MERGE|NEEDS_FIX|NEEDS_DISCUSSION>>>
> (보고서 전문)
> <<<END>>>
> ```
>
> `fid` 는 `YYYYMMDD-slug`, `tid` 는 `T` + 숫자, `phase` 는 `B` 또는 `C` 다. tid 마다 블록을 하나씩 낸다.

> **판정 어휘 → 부모 처리** (본문의 "B/C FAIL" = `NEEDS_FIX`; dispatch-log 판정 열은 `PASS`/`FAIL` 로 정규화):
> - `PASS`·`READY_TO_MERGE` → 진행 · `NEEDS_FIX` → `FAIL` 기록 + implementer-ko 재dispatch(feedback 경로, 재시도 cap·상향 규칙)
> - `NEEDS_CONTEXT`(훅 정규식 밖 → 부모 fallback 저장)·`SKIP` → 컨텍스트/B-report 경로 보정 후 재dispatch (재시도 불산입)
> - C `NEEDS_DISCUSSION` → `HOLD` 기록 + **사용자 판단 대기**(trade-off 선택지 그대로 제시, `§auto` 도 자동 선택 금지, `§batch` 는 `BATCH-FR-HELD: <FID>` 출력 후 halt)
>
> **채운 예시** — 위 골격의 꺾쇠 자리표시자는 닫는 `>` 가 마커의 `>>>` 와 이어져 개수를 오독하기 쉽다. 프롬프트에는 아래처럼 **값을 채운 형태**로 적는다:
>
> ```
> <<<REVIEW fid=20260917-example-fid tid=T2 phase=B verdict=PASS>>>
> (보고서 전문)
> <<<END>>>
> ```

2. dispatch-log 행은 부모가 기록 — `dispatch-log.md`에 **tid마다** 1행 append — `reviews/<tid>-B-report.md` 경로 포함 (또는 `## task-<tid>` 섹션 + Phase 셀 `B`/`C`)
3. 금지: `all-B-report.md`만 남기고 tid 파일 0건 (audit가 `all`을 tid로 오인하거나 SKIP/FAIL)
4. dispatch-log 투명성: `| <ts> | End-loaded-B | spec-reviewer-ko | PASS|FAIL | reviews/<tid>-B-report.md |` 형태를 tid 루프에 기록

## F-12 ESCAPE HATCH 재정의 (v0.4a — 동일 파일 쌍 집약 vs DAG 병렬)

태스크 2개 이상이 **같은 파일 쌍**(예: `src/X.sh` + `tests/test-X.sh`)을 순차로 고치는 TDD 체인이면 구현자 dispatch 를 1회로 묶을 수 있다 — 묶기 **전에** 같은 디렉터리 `f12-aggregate.md` 를 Read 하고 그 조건(태스크 내부 TDD 5스텝 · B/C 생략 금지 · dispatch-log 근거)을 따른다. 그 밖(독립 leaf 2+ = DAG 병렬 · 1 leaf + chain = 순차)은 위 프로세스 그대로다.

## 최종 리뷰 right-size — 중복 제거 (E2 + end-loaded)

Wave loop 완료 후의 **최종 코드 리뷰어(전체 구현)** 는 **태스크 간 통합**(경계·교차 영향)을 검토하는 단계다.

- **`review_mode: end-loaded`(기본)**: end-loaded Phase C가 이미 FID 전체를 보므로 **최종 리뷰 항상 SKIP**. `dispatch-log.md`에 `최종 리뷰 SKIP (end-loaded C — 전체 구현 이미 리뷰, E2)` 기록.
- **`review_mode: per-task` + 태스크 수 == 1**: 동일하게 SKIP (`최종 리뷰 SKIP (단일 태스크 — Phase C 중복 제거, E2)`).
- **`review_mode: per-task` + 태스크 2개 이상**: 최종 리뷰 **유지** — per-task C가 못 보는 교차 표면.
- **금지**: Phase B/C **생략**(리뷰 0회). end-loaded는 **시점 통합**이지 생략이 아니다. risk-profile allowlist의 「B/C 축소 금지」= 생략 금지.

## Phase B/C 자동 재dispatch 정책 (Wave 2 U5)

최초 B·C 가 지적을 내면(B FAIL · C `NEEDS_FIX` · B 의 should 미충족) — 구현자를 다시 부르기 **전에** 같은 디렉터리 `fix-round.md` 를 Read 하고 그 절차(수정 라운드 1회 · end-loaded 는 재리뷰 없이 verify · cap=2 · 「cap 초과 처리」 전역 재시도 → HARD GATE · `auto_retry_count` 공유)를 따른다. C `NEEDS_DISCUSSION` 은 수정 라운드가 아니라 사용자 판단 대기다. 지적이 없으면 읽지 않는다.

## Evaluator 모델 불가 fallback (P1 — 20260718 test2 정주행 회고)

Phase B/C Evaluator dispatch 가 모델 불가(한도·overload·접근)로 실패하면 **부모 self-review 로 후퇴 금지** — 같은 디렉터리 `evaluator-fallback.md` 를 Read 하고 그 순서(같은 Evaluator 를 독립 서브에이전트로 가용 모델 override 재dispatch · dispatch-log degradation 기록 · 메트릭 1줄)를 따른다. 미기록 리뷰는 `check-review-audit.sh` 가 `VERIFY: PASS` 를 막는다.



## pre-dispatch irreversible 게이트

각 task dispatch **직전** `grep -A5 -E "id: <task-id>([^0-9A-Za-z]|$)" .specops/<FID>/tasks.md | grep "irreversible: true"` 가 맞으면 같은 디렉터리 `irreversible-gate.md` 를 Read 하고 그 3-way 분기(`§batch` 진행 · `§auto` mini HARD GATE · 단일 모드 사전 승인/Step 0)를 따른다.

## 리뷰어 출력 파일 경로

리뷰어는 read-only 다 — `reviews/<task-id>-<B|C>-report.md`·`-feedback.md` 는 SubagentStop 훅이 저장하고, 부모는 **경로만** 넘긴다(본문 페이로드 금지). 경로 목록·per-task PASS 경로·FAIL 경로 전달 규약은 `review-save.md`.

### 최초 B/C 쌍 병렬 (20261006-review-bc-parallel)

B 는 거의 항상 통과(1회차 FAIL 6/101)하는데 직렬이라 FID 당 약 8~9분이 더해졌다. end-loaded B·C 는 **한 메시지에서 동시 dispatch** 한다(per-task 는 직렬 B→C · end-loaded 는 재리뷰가 없다 — 「수정 라운드」). 두 프롬프트에 실 트리 변조 금지·임시 복사본 규칙을 반복하고, C 에는 B-report 경로 대신 `병렬 dispatch: yes (B 판정 대기)` 를 준다. 한쪽 dispatch 가 실패하면 실패한 쪽만 「Evaluator 모델 불가 fallback」 을 적용하고 다른 쪽을 기다리며 사후 대조 규칙은 동일하다. 병렬은 리뷰 축소가 아니므로 strict 위험 프로파일의 B/C 축소 금지와 충돌하지 않는다.

**사후 대조(필수)** — 둘 다 끝나면 `reviews/<tid>-B-report.md` 판정을 읽어 tid 마다 dispatch-log 에 Phase 셀 `BC-PAR-CHECK:<tid>` 행(결과·B/C 리포트 경로)을 남긴다. 이 행이 없으면 `check-review-audit.sh` 가 `PENDING(병렬` C 리포트를 FAIL 한다.
- B PASS → 결과 `B PASS`. C 판정을 채택한다.
- B FAIL → 결과 `C 폐기(B FAIL)`. C **판정**은 채택하지 않고 수정 라운드의 implementer 재dispatch 컨텍스트에 B feedback·C 보고서 경로를 함께 준다(C 의 지적은 참고 입력이다).
사후 대조는 tid 단위다 — C 는 FID 전체 1회지만 B PASS tid 의 C 판정만 채택하고 B FAIL tid 의 C 만 폐기한다. 수정 라운드는 영향 tid 만 다시 구현하고 재리뷰는 하지 않는다. 훅이 지우지 않는 옛 `-B-feedback.md` 가 남아도 행은 그 tid 의 실제 B 판정(`B PASS`·`C 폐기`)대로 쓴다.

## 전체 스위트 병행 (20261005-dedupe-test-runs)

`scripts/tests/run-all.sh` 가 있는 repo 면(`§batch` 제외) 마지막 태스크의 Phase A·receipt·커밋 뒤, B/C 에 들어가기 **전에** 같은 디렉터리 `suite-parallel.md` 를 Read 하고 그 절차(백그라운드 1회 · 증거 아님 · 수정 라운드 뒤 1회 · 리뷰어는 임시 복사본에서만 되돌려-관찰)를 따른다. 태스크마다 전체 스위트를 돌리지 않는다 — 태스크에서는 그 태스크의 `test_command` 만 돈다.

### 리뷰어 실행 예산

부모 dispatch 프롬프트는 에이전트 계약(`agents/spec-reviewer-ko.md`·`agents/code-reviewer-ko.md`) 밖의 실행을 **추가하지 않는다**. `risk-profile.json` 의 effective 가 `lite`·`standard` 면 Phase B 는 diff·AC 대조 + 핵심 실행 2회 이내, Phase C 는 되돌려-관찰 3회 이내이고 전체 소비자 스위트 재실행은 하지 않는다(병행 스위트·verify 의 몫). `strict` 는 대상 테스트 실행 B 4회 이내·C 6회 이내다(되돌려-관찰 포함 · 20261112 제안값). 전체 스위트(`run-all.sh` 류) 실행은 위험도와 무관하게 하지 않는다. 상한에 닿아 확인하지 못한 항목은 보고서에 `[검증 불가]` 로 적는다 — 조용히 통과시키지 않는다. 근거: 20261005 실측 — 리뷰 구간이 FID 당 30~40분을 차지하고 그 상당수가 리뷰어의 재실행이다.

**대상 스위트가 느린 경우**(단독 60초 이상)는 dispatch 프롬프트에 실행 상한을 숫자로 적어야 한다 — 같은 디렉터리 `slow-suite-budget.md` 를 Read 하고 그 문안(구현자 `RED 1회·GREEN 1회·되돌려-관찰 1회` 포함)을 쓴다.

## 리뷰어 dispatch 입력 계약 (20260809)

Phase B/C dispatch 시 `agents/spec-reviewer-ko.md`·`agents/code-reviewer-ko.md` 의 **받는 컨텍스트** 목록 밖 경로를 임의로 첨부하지 않는다. 두 계약은 이미 최소다 — `tasks.md`·`plan.md`·`clarifications.md` 는 **거기 없다**.

리뷰어가 더 필요하면 **`NEEDS_CONTEXT` 로 당겨간다**(push → pull). 그 반환 경로가 이미 규약에 있으므로 부모가 미리 얹을 이유가 없다.

**근거(실측 20260809)**: 계약 밖 첨부가 dispatch 당 **5~11k 토큰(8~14%)** 을 더한다. `/start-all` 에서는 **2N배**로 곱해진다.

## dispatch-log.md 자동 append (Wave 2 U5)

task 시작 시 `.specops/<FID>/dispatch-log.md` 부재면 `templates/dispatch-log.md` 복사로 생성. 매 시도(Phase A/B/C)마다 해당 task-id 블록에 1행 append:

```
| # | <ISO-8601> | <Phase> | <agent> | PASS|FAIL | <feedback path 또는 -> |
```

footer 의 `재시도 누적: B=N/2 C=N/2 (cap=2)` 카운트도 시도마다 갱신. cap 초과 시 처리는 `fix-round.md` 「cap 초과 처리」를 따른다.

## 모델 라우팅 (역할별 고정)

서브에이전트 모델·effort 는 **각 `agents/<name>.md` frontmatter 의 `model:`·`effort:` 로 역할별 고정**된다. 별칭 sonnet·opus 만 쓴다(fable 금지 — 과금·접근 불가 가능). 세션·주간 한도는 공유되고 서브에이전트는 별도 소모되므로 호출이 가장 많은 구현자는 Sonnet, 계획·코드 리뷰어는 Opus 다(덮어쓰기: README `모델 · effort 운용`). 상향 규칙 외에는 부모가 dispatch 마다 티어를 판단하지 않는다.

| 역할 | 에이전트 | model · effort |
|---|---|---|
| Generator | `implementer-ko` | sonnet · medium |
| Evaluator(Phase B·설계) | `spec-reviewer-ko`·`design-reviewer-ko` | sonnet · high |
| Evaluator(계획·Phase C) | `plan-reviewer-ko`·`code-reviewer-ko` | opus · medium |
| self-config 감사 | `red-team-ko`·`blue-team-ko`·`auditor-ko` | inherit |

**재dispatch 시 (상향 규칙)**: BLOCKED·Phase B/C FAIL 로 `implementer-ko` 를 재dispatch 할 때는 컨텍스트 보강과 함께 부모가 Agent 도구 `model` 인자로 `opus` 를 지정해 **1회 상향**한다(재dispatch 마다, 횟수·cap 불변). 상향 후에도 실패하면 B/C 는 `fix-round.md` 「cap 초과 처리」, BLOCKED 는 에스컬레이션이다. 상향한 때만 dispatch-log 에 `(모델 상향: sonnet → opus)` 를 기록한다(FORCE 설정 시 상향 불가).

## 구현자 상태 처리

구현자 서브에이전트는 다섯 가지 상태 중 하나 보고(`agents/implementer-ko.md` 반환 상태와 1:1). 각각 적절히 처리:

**DONE**: 다음 태스크로(end-loaded 기본 — 리뷰는 전 태스크 뒤 1회). `review_mode: per-task` 면 스펙 준수 리뷰로 진행.

**DONE_WITH_CONCERNS**: 구현자가 작업은 완료했으나 의문을 표시. 리뷰 전 우려사항 읽기. 정확성·범위 관련이면 **리뷰 전 처리**. 관찰(예: "이 파일이 커지고 있음")이면 메모 후 리뷰 진행.

**NEEDS_CONTEXT**: 구현자가 제공받지 못한 정보 필요. 누락된 컨텍스트 제공 후 재dispatch.

v0.4a W2 — leaf subagent 가 다음 6 트리거 중 하나라도 발견 시 즉시 NEEDS_CONTEXT 반환 (추측 금지):
1. 5 컨텍스트(담당 AC / spec.md 섹션 / test 명령 / 수정 허용 파일 whitelist / worktree 경로) 중 1개 이상 누락
2. 담당 AC ID 가 acceptance-criteria.md 에서 발견 안 됨
3. spec.md 섹션 경로가 존재하지 않거나 빈 라인 범위
4. 테스트 명령 실행 자체가 실패 (test 파일 없음)
5. whitelist 외 파일을 수정해야 task 완수 가능 — 부모에 컨텍스트 보강 요청
6. worktree 경로 존재 안 함 또는 git worktree 가 아님

부모 검증: dispatch 직전 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/dag/validate-context.sh .specops/<FID>/dispatch/<task-id>-context.md` 실행 — exit 1 시 dispatch 보류. 표준 포맷: `templates/dispatch-context.md`. 구현자는 태스크 본문을 emit-context 가 잘라 둔 `dispatch/<task-id>-task.md` 로 읽는다 — 구현자 프롬프트에 tasks.md 전체를 읽으라고 쓰지 않는다(그 파일이 없을 때만 구현자가 tasks.md 에서 절을 찾는다).

> **[스코프 이관]** 트리거 5(whitelist 밖 파일 수정 필요)면 dispatch context 만 손으로 고치지 않는다 — 같은 디렉터리 `scope-move.md` 를 Read 하고 그 순서(tasks.md outputs 먼저 → `emit-context.sh` 재실행 → 병렬 재판정 → `SCOPE-MOVED` 기록)를 따른다.

**NEEDS_APPROVAL**: 구현자가 비가역·범위 변경 작업에서 **멈추고** 승인을 요청한 것 — 무응답으로 두면 태스크가 조용히 멈춘다. 작업 요약을 사용자에게 그대로 제시하고 `NEEDS-APPROVAL: <task-id> … 진행하시겠습니까? [y/n]` 로 묻는다(`§auto` 도 예외 없음, `§batch` 는 `BATCH-FR-HELD: <FID>` 출력 후 halt). 절차 전문(승인 기록·`n` 처리·dispatch-log 행)은 같은 디렉터리 `needs-approval.md` 를 Read 한다.

**BLOCKED**: 구현자가 태스크 완료 불가. 블로커 평가 (구현자 기본은 sonnet — 컨텍스트 보강·분해와 함께 위 상향 규칙으로 opus 1회 상향, 이후 에스컬레이션):
1. 컨텍스트 문제 → 컨텍스트 더 주고 재dispatch
2. 더 강력한 추론 필요 → 위 상향 규칙으로 opus 1회 상향, 상향 후에도 막히면 태스크를 더 작게 분해하거나 사람에게 에스컬레이션
3. 태스크가 너무 큼 → 더 작게 쪼개기
4. 플랜 자체가 잘못 → **사람에게 에스컬레이션**

에스컬레이션을 무시하거나 변경 없이 재시도하지 않는다. 구현자가 막혔다고 보고하면 컨텍스트·태스크 크기·플랜 중 무언가가 바뀌어야 한다.

## 에이전트 정의 파일

이 skill 이 부르는 구현·리뷰 에이전트 3개(`agents/` 에 정의 — 계획·설계 전문가와 감사용까지 합하면 16개):

- `agents/implementer-ko.md` — 구현자 서브에이전트 (Phase A)
- `agents/spec-reviewer-ko.md` — 스펙 준수 리뷰어 (Phase B)
- `agents/code-reviewer-ko.md` — 코드 품질 리뷰어 (Phase C)

각 에이전트는 **자신의 namespace subagent_type** 으로 dispatch 한다 — Phase A 는 `subagent_type: "devfsd:implementer-ko"`, Phase B 는 `"devfsd:spec-reviewer-ko"`, Phase C 는 `"devfsd:code-reviewer-ko"` (Generator/Evaluator 분리 — 리뷰어를 implementer 로 dispatch 금지). 모두 `templates/dispatch-context.md` 포맷의 컨텍스트 파일을 입력으로 받는다.

## 레드 플래그 — 금지

다음은 하지 않는다:
- main/master 브랜치에서 **명시 동의 없이** 구현 시작
- **미해결 이슈를 두고 진행** (`backlog` 로 기록해 넘긴 계약 밖 항목은 미해결이 아니다 — `dev-autonomy.md` §2)
- 같은 파일을 수정하는(outputs 가 겹치는) 구현 서브에이전트를 병렬로 dispatch (충돌, R11). outputs 가 disjoint 한 독립 leaf 는 `dispatching-parallel-agents-ko` DAG-aware 모드로 병렬 dispatch 한다 — `dag::find_independent_batch` 가 식별한다
- 서브에이전트 프롬프트에 **파일 본문(payload)을 인라인 첨부** — 「파일 기반 전달」 위반. 경로만 전달하고 서브에이전트가 `.specops/<FID>/*.md`·`dispatch/<task-id>-context.md` 를 직접 read 해야 한다 (컨트롤러 컨텍스트 오염 방지)
- 장면 설정 컨텍스트 생략 (서브에이전트는 태스크가 어디에 맞는지 이해해야 함)
- 서브에이전트 질문 무시 (진행 전에 답하기)
- "근접함"으로 스펙 준수 인정 (스펙 리뷰어가 이슈 발견 = 미완료)
- 구현자 자체검토를 실제 리뷰로 대체 (둘 다 필요)
- per-task 에서 **스펙 준수 ✅ 전에 코드 품질 리뷰 시작** (end-loaded 의 최초 B·C 는 「최초 B/C 쌍 병렬」대로 동시에 보내고 사후 대조한다)

**서브에이전트가 질문하면**:
- 명확하고 완전히 답변
- 필요하면 추가 컨텍스트 제공
- 구현으로 몰아치지 말 것

**리뷰어가 이슈 발견하면**:
- 구현자를 새로 dispatch 해 수정
- end-loaded: 관련 테스트 통과를 확인하고 verify 로 간다(재리뷰 없음 — 「수정 라운드」)
- per-task: 리뷰어 재리뷰, 승인까지 반복
- Critical 을 고치지 못한 채 verify 로 넘기지 않는다

**서브에이전트가 태스크 실패하면**:
- **수정 서브에이전트**를 구체 지시로 dispatch
- 수동 수정 금지 (컨텍스트 오염)



## 5원칙 주입 (specops-ko 고유)

| 원칙 | 본 스킬 적용 |
|---|---|
| 1 **투명성** | 서브에이전트 dispatch 시 지시·컨텍스트 **전체 기록** (`.specops/<FID>/dispatch-log.md`) |
| 2 **문지기** | 파괴적 명령은 서브에이전트에게도 **명시 확인 루틴** 삽입 |
| 3 **깊이** | BLOCKED 상태는 에스컬레이션. 우회 금지 |
| 4 **주권 존중** | 승인받은 계약(AC·spec) 밖의 것은 **묻지 않고 만들지 않는다** — 넘기고 `dev-decisions.md` 로 끝에 보고. 비가역 작업은 반드시 승인 |
| 5 **한계 고백** | 서브에이전트 자체검토 보고를 **독립 검증 없이** 수용 금지 |

## Handoff 기록 (다음 skill 진입 직전 필수)

`verifying-evidence-ko` 호출 직전 `.specops/<FID>/handoffs/implementing.md` 작성 (「아티팩트 구조 규약」 규약 4필드: Decided/Rejected/Risks/Remaining). 특히 Remaining 섹션에 "검증이 필요한 AC story 목록" 명시.

## session-progress append (v0.4-pre P1 신설)

모든 태스크 완료 직후, verifying-evidence-ko 호출 직전에:
```
bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /implement DONE "Task 1~N 완료, PASS=N FAIL=0, 커밋 <SHA>..<SHA>"
```

## 다음 skill

모든 태스크 완료 + end-loaded(또는 per-task) B/C 통과 + 최종 리뷰 정책 충족 + session-progress append 후 즉시 호출:

```
Skill: devfsd:verifying-evidence-ko
```

verifying-evidence-ko가 "증거 기반 완료 선언"을 강제한다. 본 implementing-ko는 **verifying-evidence-ko 이외의 다음 스킬을 호출하지 않는다**.
