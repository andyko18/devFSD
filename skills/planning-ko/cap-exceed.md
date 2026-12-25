# plan-reviewer cap 초과 처리 (planning-ko 보조 문서)

> `skills/planning-ko/procedure.md` 「비-batch — plan-reviewer dispatch」 에서 참조 — **2회차도 Critical≥1** 일 때만 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

**cap 초과 — 단일 대화형** (`§auto`·`§batch` 아님): 반환 전문을 `.specops/<FID>/plan-review.md` 에 저장하고 [§auto 모드] 와 같은 grep 으로 Critical=0 을 판정한다(눈으로 세지 않는다).
- Critical=0 이고 남은 Important 를 **모두** plan.md 에 반영할 수 있으면 반영 후 3회차 리뷰 없이 진행 — 기록: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/dev-decision.sh add <FID> skip "plan-reviewer 3회차 생략 — Important <N>건 반영" "<요지>"`(PR 직전 보고에 보인다) · dispatch-log 판정 칸 `FAIL→진행(Critical 0 · Important <N> 반영)` · 비고 칸 `Critical: 0건 · Important: <N>건 반영`. 외부 critic 은 반영 **후** 1회.
- 아니면 `HARD-GATE: plan-reviewer cap 초과 — 사용자 결정 필요` 로 중단 — Critical≥1 · `Critical:` 줄 없음 · spec·AC 변경이나 사용자가 골라야 하는 Important · 애매함.

**[§auto 모드]** (`grep -qE '^\*\*§auto\*\*:[[:space:]]*true' .specops/<FID>/spec.md`):
cap 초과 시 리뷰어 반환 전문을 `.specops/<FID>/plan-review.md` 에 저장하고 **그 파일을 기계 판정**한다 — `grep -qE '^Critical:[[:space:]]*0([^0-9]|$)' .specops/<FID>/plan-review.md` 가 맞을 때만 Critical=0 이다(plan-reviewer 는 `Critical: <N>건` 줄을 낸다. 줄이 없거나 형식이 다르면 Critical 이 있는 것으로 본다). 눈으로 세지 않는다 — 무인에서 오판하면 Critical plan 이 자동 통과하고 사람이 없다. **Critical≥1 이면 무인이라도 `HARD-GATE: plan-reviewer Critical cap — 사용자 결정` 으로 정지**한다(`/start-all` Phase 2·2.5-D 와 같은 판정 — 진입 경로에 따라 답이 달라지지 않는다). **Critical=0(Important 만 남음)** 일 때만 HARD GATE 대신 **자동 통과** (가역 — plan은 verify/review 단계가 검증). dispatch-log.md에 "plan-reviewer cap 초과(Important <N>건) → §auto 자동통과" 기록. cap 초과 자동통과 **직전** `advisor()` 1회 자문 시도 → 권고 요지를 dispatch-log.md에 기록(보조 입력 — plan 판정 권한 없음, 가역 게이트라 자동 진행). `advisor()` 미연결 시 자문 없이 자동통과 진행(graceful fallback — 하드 의존 금지).
