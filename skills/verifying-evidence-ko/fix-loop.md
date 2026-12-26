# Bounded verify→fix 루프 (verifying-evidence-ko 보조 문서)

> `skills/verifying-evidence-ko/procedure.md` 「Bounded verify→fix 루프 (P2-2)」 에서 참조 — 그 절이 말하는 조건일 때 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

## Bounded verify→fix 루프 (P2-2)

검증 FAIL 시 즉시 HARD GATE 대신 **bounded 자율 수렴**.

### 루프 상태 파일

`.specops/<FID>/verify-loop.md` — 루프 카운터 + 마지막 FAIL 항목 기록:

```markdown
fix_count: 0
last_fails: []
```

파일 부재 시 `fix_count=0`으로 간주 (graceful init).

### 루프 흐름

```
[VERIFY LOOP — 상한 3회]
    ↓
검증 실행 (run-verification.sh or 수동)
    ↓
FAIL 항목 존재?
    ├─ NO (전부 PASS) → verify-loop.md 삭제 → session-progress append → 다음 skill
    └─ YES →
        fix_count = verify-loop.md 의 fix_count + 1
        ├─ fix_count > 3 → HARD GATE: 출력 후 중단
        │   "VERIFY-HARD-GATE: <FID> fix_loop 상한 초과 (3/3)
        │    FAIL: <AC 목록>
        │    원인 분석 필요 — systematic-debugging-ko 또는 사용자 결정"
        └─ fix_count ≤ 3 →
            동일 실패 지문 검사 — fix task dispatch 직전, 스크립트가 판정한다:
              bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/attempt-fp.sh check <FID>
              ├─ rc 1 (ATTEMPT-STOP) → fix task dispatch 없이 cap 초과와 같은 경로로 처리:
              │   단일 모드: HARD GATE "VERIFY-HARD-GATE: <FID> 동일 실패 지문 <n>회 연속 (fp=<앞8자>) — 원인 분석 필요"
              │   §auto: 아래 "[§auto 모드]" 흐름 (systematic-debugging-ko → 전역 재시도)
              └─ rc 0 (지문 상이·PASS 개재·기록 부재 포함) → 계속
            verify-loop.md 갱신 (fix_count, last_fails)
            fix task 컨텍스트 작성:
              - FAIL AC ID 목록
              - evidence.md 에서 실패 출력 발췌
              - 수정 허용 파일 범위 (관련 task outputs)
            implementing-ko 호출 (targeted fix scope)
                ↓
            ← VERIFY LOOP 재진입
```

### [§auto 모드] fix_loop cap 초과 처리

**`§일괄`** (`grep -qE '^\*\*§일괄\*\*:[[:space:]]*true' .specops/<FID>/spec.md`)도 이 흐름을 탄다 — 아래 `§auto 감지?` 를 `§auto` 또는 `§일괄` 로 읽는다. 다만 전역 재시도 뒤에도 남으면 무인 종료가 아니라 같은 `AUTO-HARD-GATE` 내용을 사용자에게 보이고 판단을 받는다.

fix_count > 3 **또는 `attempt-fp.sh check` rc 1(동일 실패 지문 연속)** 시 HARD GATE 대신 **systematic-debugging-ko → 전역 재시도** 흐름:

```
§auto 감지? (grep -qE '^\*\*§auto\*\*:[[:space:]]*true' .specops/<FID>/spec.md)
  ├─ NO  → 기존 HARD GATE: "VERIFY-HARD-GATE: <FID> fix_loop 상한 초과 (3/3)..."
  └─ YES → auto-state.md 읽기 (.specops/<FID>/auto-state.md — 없으면 auto_retry_count=0)
           auto_retry_count < 1?
           ├─ YES → auto_retry_count += 1 저장 + escalations 기록
           │        → verify-loop.md 초기화 (fix_count=0)
           │        → 자문 1회 시도(advisor-ko 절차 · 보조 입력 — 근본 원인 가설) + escalations 기록. 실패 시 skip(graceful fallback)
           │        → devfsd:systematic-debugging-ko 호출
           │        → 복귀 후 VERIFY LOOP 재진입
           └─ NO  → HARD GATE (무인 종료):
                    "AUTO-HARD-GATE: <FID> verify fix_loop 전역 재시도 초과 (1/1)
                     FAIL: <AC 목록>
                     systematic-debugging 또는 사용자 개입 필요"
```

**auto_retry_count 공유**: implementing-ko Phase B/C cap 초과와 동일 카운터 사용 (per-FID 전역, `.specops/<FID>/auto-state.md`).

### 동일 실패 지문 정지 (attempt fingerprint)

- `run-verification.sh` 가 FAIL·PASS 판정마다 `.specops/<FID>/attempts.jsonl` 에 실패 출력 정규화 해시 1줄을 기록한다(원문 미저장 · PARTIAL·NOT_RUN 은 기록 안 함). 이 파일은 스크립트 전용 기록이다 — 모델은 읽거나 쓰지 않고 `check` 의 rc 만 따른다.
- `check` rc 1 = 같은 지문의 FAIL 연속 2회(`ATTEMPT_FP_MAX=2`, env 로 못 바꾼다) — cap(3) 이내여도 fix 를 더 돌리지 않는다. rc 0 = 계속(기록 부재·판독 불가는 fail-open — 기존 cap 경로). 지문이 달라져도 `fix_count` 상한은 그대로다 — cap 은 우회되지 않는다.
- 정지 시 session-progress BLOCK 줄은 `fix_loop=3/3 초과` 대신 `동일 실패 지문 <n>회 연속` 으로 쓴다.
- 한계: 실패 줄에 키워드가 없는 출력(한글 전용 메시지·`set -e` 중단·go 상세 줄·긴 메시지만 다른 같은-테스트 실패)과 8자 이상 hex/10진 id(`test_deadbeef01` vs `test_cafebabe02`)는 CMD·EXIT·테스트 id 단위로 같은 지문에 접힌다 — 정지 시 재료 부족일 수 있다.

### 규칙

- fix task는 **FAIL AC에 직접 연결된 파일만** 수정 범위로 제한 (scope creep 금지)
- 각 루프 시도는 `evidence.md`에 `## Fix loop N` 섹션으로 append (투명성)
- `fix_count=1/3`, `2/3`, `3/3` 형태로 사용자에게 진행 상황 고지
- implementing-ko 내 Phase B/C cap은 루프당 독립 리셋 (verify-loop과 별개)
