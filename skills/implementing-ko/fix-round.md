# 수정 라운드 · cap 초과 처리 (implementing-ko 보조 문서)

> `skills/implementing-ko/procedure.md` 에서 참조 — 최초 B·C 가 지적을 냈을 때(B FAIL · C `NEEDS_FIX`) 구현자를 다시 부르기 전에 읽는다.

> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

## Phase B/C 자동 재dispatch 정책 (Wave 2 U5)

### 수정 라운드 — end-loaded 는 재리뷰 없이 verify (20261112)

end-loaded(기본)에서 최초 B·C 가 지적을 내면 **수정 라운드 1회**로 끝낸다 — 고친 뒤 B·C 를 다시 부르지 않는다.

0. B 보고서의 `should`·`nice-to-have` 미충족은 판정이 PASS 라 수정 라운드 대상이 아니다 — `dev-decision.sh add <FID> backlog "<AC 번호·요지>"` 로 남긴다(PR 본문 "넘긴 것").
0-1. 지적이 사실과 다르면 고치지 않는다 — 재dispatch 전에 지적이 가리키는 코드를 읽고 `dev-autonomy.md` §2 「틀린 지적」대로 가른다(Important 는 근거를 적어 `rejected`, `must`·Critical·보안 Critical/High 는 사용자에게 묻는다). 기각한 지적은 구현자에게 "고치지 않는다" 고 알리고, 남은 지적이 없으면 재dispatch 없이 2번의 진행 기록만 남긴다(문구 `B·C 지적 0건 반영 · 기각 <N>건`).
1. B FAIL·C `NEEDS_FIX` 의 feedback 과 계약 안 Important(`dev-autonomy.md` §2)를 **한 번에 모아** 영향받은 tid 의 `devfsd:implementer-ko` 를 재dispatch 한다(feedback **경로만** · 아래 상향 규칙). 서로 outputs 가 겹치지 않는 tid 는 한 메시지에서 동시에 보낸다.
2. 구현자가 `DONE` 이고 그 태스크의 관련 테스트가 통과하면 dispatch-log 에 tid 마다 `| <N> | <ISO-8601> | REVIEW-FIX:<tid> | implementer-ko | FIXED | reviews/<tid>-<B|C>-feedback.md |` 1행을 남기고, 진행 기록에 수용 1줄을 남긴 뒤 **재리뷰 없이** `verifying-evidence-ko` 로 간다. 고친 코드의 검증은 verify(AC 대조·전체 스위트·fix_loop)가 맡는다.
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/session-progress-append.sh <FID> /receive-review 완료 "수정 라운드 — B·C 지적 <N>건 반영 · 관련 테스트 통과"
   ```
   이 줄이 없으면 PR 게이트(`release-ready.sh` 의 `crit_high`)가 보고서에 남은 Critical·`NEEDS_FIX` 를 미해결로 읽어 PR 을 막는다 — 재리뷰가 없어 보고서는 고친 뒤에도 그대로이기 때문이다(12월 하류 실측: 한 하류 저장소의 PR 3건이 모두 `UNRESOLVED_REVIEW` 로 한 번씩 막혀 손으로 이 줄을 넣었다 · 20261221). 고치지 못한 것은 3번이다 — 이 줄을 쓰지 않는다.
3. 구현자가 고치지 못하면(`BLOCKED` · 관련 테스트 FAIL · 기각 답을 받지 않은 Critical 지적을 반영하지 않은 `DONE_WITH_CONCERNS`) **Critical 미해결**이다 — 아래 「cap 초과 처리」(전역 재시도 1회 → HARD GATE)를 그대로 탄다. verify 로 넘기지 않는다.
4. C `NEEDS_DISCUSSION` 은 종전대로 사용자 판단 대기다(수정 라운드 대상이 아니다).

근거(과거 161 FID 실측): 구현 뒤 재리뷰 221행 가운데 통과가 아닌 것은 **4행**이었다(재리뷰는 B 다음 C 를 차례로 돌아 리뷰 구간을 한 번 더 썼다). 되돌리려면 tasks.md 에 `review_mode: per-task` 를 적는다(태스크별 A→B→C 와 재리뷰 루프가 종전 그대로다).

| Phase | FAIL 시 동작 | 재dispatch subagent_type | cap | cap 초과 시 |
|---|---|---|---|---|
| B (spec-reviewer-ko FAIL) | reviewer feedback (`reviews/<task-id>-B-feedback.md`) 을 추가 컨텍스트로 1회 자동 재dispatch | `devfsd:implementer-ko` | **per-task**: task 당 1회 (B=1/2) 후 B 재실행. **end-loaded**: FID 당 수정 라운드 1회(관련 task만 재구현 · 재리뷰 없음) | 아래 「cap 초과 처리」 — 전역 재시도 뒤에도 남으면 `HARD-GATE: <task-id> Phase B cap 초과` |
| C (code-reviewer-ko FAIL) | reviewer feedback (`reviews/<task-id>-C-feedback.md`) 을 추가 컨텍스트로 1회 자동 재dispatch | `devfsd:implementer-ko` | **per-task**: task 당 1회 (C=1/2) 후 C 재실행. **end-loaded**: B 와 같은 수정 라운드에 합친다 | 아래 「cap 초과 처리」 — 전역 재시도 뒤에도 남으면 `HARD-GATE: <task-id> Phase C cap 초과` |

**cap=2 (Phase별 독립 · per-task)** — Phase B 최대 2회 시도 (`B=0/2` → `B=1/2` → `B=2/2 EXCEEDED`), Phase C 최대 2회 시도 (`C=0/2` → `C=1/2` → `C=2/2 EXCEEDED`). Phase B/C 는 각자 독립된 cap 을 가지며 공유하지 않는다. end-loaded 는 리뷰 1회 + 수정 라운드 1회가 전부이고, 수정 라운드가 실패하면 cap 초과로 본다. cap 초과 시 곧바로 멈추지 않는다 — 아래 「cap 초과 처리」의 전역 재시도 1회 뒤에도 Critical 이 남을 때만 HARD GATE 다. end-loaded FAIL 시에도 feedback 파일은 **영향받은 tid마다** 저장하고 dispatch-log에 tid 행을 남긴다(감사 정합).

**cap 초과 처리** (모드 무관 — 종전엔 `§auto` 전용이었고 단일 모드는 곧바로 사용자에게 물었다):

cap 초과 시 곧바로 멈추지 않고 **systematic-debugging-ko → 전역 재시도** 흐름을 먼저 탄다 (Phase C 의 Important 만 남은 경우는 재시도 없이 `backlog` 로 넘긴다 — `dev-autonomy.md` §2):

```
auto-state.md 읽기 (.specops/<FID>/auto-state.md — 없으면 auto_retry_count=0 으로 간주)
auto_retry_count < 1?
  ├─ YES → auto_retry_count += 1 저장 + escalations 기록
  │        → devfsd:systematic-debugging-ko 호출
  │        → 복귀 후 task 재dispatch (loop 재진입)
  └─ NO  → HARD GATE (`§auto` 는 무인 종료 · 그 밖은 사용자에게 한 번에 묻는다):
           "AUTO-HARD-GATE: <task-id> Phase B/C 전역 재시도 초과 (1/1)
            FAIL: <이슈 목록>
            systematic-debugging 또는 사용자 개입 필요"
```

**auto-state.md 경로**: `.specops/<FID>/auto-state.md` (「아티팩트 구조 규약」 규약).
**카운터 공유**: implementing-ko와 verifying-evidence-ko가 동일 `auto_retry_count`를 공유 — per-FID 전역.
