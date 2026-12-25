# 구현자가 DONE 이 아닌 상태로 돌아왔을 때 (implementing-ko 보조 문서)

> `skills/implementing-ko/procedure.md` 에서 참조 — 구현자가 `DONE_WITH_CONCERNS`·`NEEDS_CONTEXT`·`BLOCKED` 를 보고했을 때 읽는다. 「위 상향 규칙」은 `procedure.md` 「모델 라우팅」의 상향 규칙이다.

**DONE_WITH_CONCERNS**: 작업은 완료했으나 의문을 표시. 리뷰 전 우려사항 읽기. 정확성·범위 관련이면 **리뷰 전 처리**. 관찰(예: "이 파일이 커지고 있음")이면 메모 후 리뷰 진행. **시간 초과로 확인하지 못한 테스트**를 넘겨받으면 부모가 **`record-task-done.sh` 와 커밋 전에**, 그리고 그 태스크에 의존하는 태스크를 dispatch 하기 전에 그 파일만 다시 돌려 통과를 확인한다(다른 구현자가 돌지 않을 때 · 또 실패하면 진짜 실패로 다룬다).

**NEEDS_CONTEXT**: 제공받지 못한 정보 필요. 누락된 컨텍스트 제공 후 재dispatch.

v0.4a W2 — leaf subagent 가 다음 6 트리거 중 하나라도 발견 시 즉시 NEEDS_CONTEXT 반환 (추측 금지):
1. 5 컨텍스트(담당 AC / spec.md 섹션 / test 명령 / 수정 허용 파일 whitelist / worktree 경로) 중 1개 이상 누락
2. 담당 AC ID 가 acceptance-criteria.md 에서 발견 안 됨
3. spec.md 섹션 경로가 존재하지 않거나 빈 라인 범위
4. 테스트 명령 실행 자체가 실패 (test 파일 없음)
5. whitelist 외 파일을 수정해야 task 완수 가능 — 부모에 컨텍스트 보강 요청
6. worktree 경로 존재 안 함 또는 git worktree 가 아님

**BLOCKED**: 구현자가 태스크 완료 불가. 블로커 평가 (구현자 기본은 sonnet — 컨텍스트 보강·분해와 함께 위 상향 규칙으로 opus 1회 상향, 이후 에스컬레이션):
1. 컨텍스트 문제 → 컨텍스트 더 주고 재dispatch
2. 더 강력한 추론 필요 → 위 상향 규칙으로 opus 1회 상향, 상향 후에도 막히면 태스크를 더 작게 분해하거나 사람에게 에스컬레이션
3. 태스크가 너무 큼 → 더 작게 쪼개기
4. 플랜 자체가 잘못 → **사람에게 에스컬레이션**

에스컬레이션을 무시하거나 변경 없이 재시도하지 않는다. 구현자가 막혔다고 보고하면 컨텍스트·태스크 크기·플랜 중 무언가가 바뀌어야 한다.
