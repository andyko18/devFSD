# 외부 critic 병행 (planning-ko 보조 문서)

> `skills/planning-ko/procedure.md` 「외부 critic 병행 (advisory — multimodel-critic)」 에서 참조 — 그 절이 말하는 조건일 때 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

### 외부 critic 병행 (advisory — multimodel-critic)

**비-batch만**: plan-reviewer **최종 PASS 직후** 1회 (cap 초과 자동통과 경로 포함 — §auto·단일 대화형 모두. 자동통과도 진행 확정이므로 동일 호출. FAIL 루프 중에는 미호출):

1. `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/critic-ask.sh "${CLAUDE_PLUGIN_ROOT}"/templates/critic-prompt-plan.md --files .specops/<FID>/plan.md`
2. 의견 출력 시 (`CRITIC[<provider>]:`): 요지 1~2문장을 plan.md §8 에 행 추가 —
   `| <ts> | 외부 critic (<provider>) | <요지> | 참고 | §N |`
3. `CRITIC: SKIP/FAIL` → dispatch-log 1줄만 기록 (plan.md §8 미기재 — 잡음 방지)
4. **advisory**: 외부 의견은 참고 입력 — PASS/FAIL **판정 권한 없음** (판정은 plan-reviewer 소관)

**§batch**: per-FR critic **미호출**. `/start-all` Phase 2 batch plan-review **PASS 후** 오케스트레이터가 대표 plan 1개 또는 전 plan 경로로 critic **최대 1회**(또는 dispatch-log에 `CRITIC: SKIP (batch defer)`). 판정 권한 없음은 동일.
