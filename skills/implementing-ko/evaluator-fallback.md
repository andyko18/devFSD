# Evaluator 모델 불가 fallback (implementing-ko 보조 문서)

> `skills/implementing-ko/procedure.md` 에서 참조 — Phase B/C Evaluator dispatch 가 모델 불가로 실패했을 때 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

## Evaluator 모델 불가 fallback (P1 — 20260718 test2 정주행 회고)

Phase B/C Evaluator 는 frontmatter 별칭 모델(spec sonnet·code opus)로 고정이다. 지정 모델이 **불가**(한도 소진·overload·접근 불가)해 Evaluator dispatch 가 실패하면 Generator↔Evaluator 분리가 위협받는다. **아래 순서를 강제**한다:

1. **같은 Evaluator 를 독립 서브에이전트로 재dispatch** 하되 **가용 모델을 override**(Agent 도구 `model` 인자로 세션 모델 등 지정, 실패한 모델 아님 — `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` 설정 시 불가). fresh 서브에이전트 = **부모와 분리된 컨텍스트**라 Generator↔Evaluator 불변식이 보존된다 — 독립성은 **모델 차이가 아니라 컨텍스트 분리**에서 온다.
2. **절대 부모 self-review 로 후퇴 금지** — 부모(생성자)가 자기 산출을 리뷰하면 Evaluator=Generator 편향(자기평가)이다. **test2 실측 근거**: 부모(opus) self-review 가 놓친 Critical(I-1 self-gate exit 마스킹)을 **독립 서브에이전트 리뷰어가 잡았다**. 즉 **독립-약한 모델 ≫ 편향-강한 모델**.
3. `dispatch-log.md` 에 degradation 명시: `Phase C: code-reviewer-ko (모델 fallback: <지정 모델> 불가 → <모델>) PASS/FAIL` (원칙 1·5 — 투명성·한계 고백).
4. **메트릭 (Wave C, 필수)**: fallback 직후 `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/_internal/record-metric.sh --fid <FID> --task <task-id> --phase evaluator-degradation --fallback true --model <override-model>` 실행. 프롬프트·사유 원문은 넣지 않는다(스키마 식별자만).
5. 이건 **graceful floor** 지 지정 모델 등가가 아니다 — 리뷰 깊이가 낮아질 수 있으니, 한도 복구 후 **보안·인증·DB·migration 등 고위험 FID 는 지정 모델로 재리뷰 필요**(dispatch-log 플래그 + 위 메트릭 한 줄이 근거).
