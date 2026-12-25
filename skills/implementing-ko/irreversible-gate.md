# pre-dispatch irreversible 게이트 (implementing-ko 보조 문서)

> `skills/implementing-ko/procedure.md` 에서 참조 — tasks.md YAML 의 task 에 `irreversible: true` 가 있을 때 그 task dispatch 직전에 읽는다.

## pre-dispatch irreversible 게이트

각 task dispatch **직전**, tasks.md YAML에서 `irreversible: true` 필드를 확인:

```bash
# 해당 task-id 의 irreversible 필드 확인
grep -A5 -E "id: <task-id>([^0-9A-Za-z]|$)" .specops/<FID>/tasks.md   # 끝 경계 — T1 이 T10 을 잡지 않게
# | grep "irreversible: true"
```

**3-way 분기**:
- `§batch` 감지 → 승인 기록(`dispatch/<task-id>-approval.md` — `/start-all` 승인 묶음이 남긴다)이 있으면 그 범위 안에서 진행, 없으면 dispatch 하지 않고 `needs-approval.md` 4항대로 그 FR 만 보류한다(`BATCH-FR-HELD: <FID>`). 무인이어도 같다
- `§auto` 감지 + `irreversible: true` → **mini HARD GATE (발생 위치에서 정지)**:
  ```
  AUTO-HARD-GATE: <task-id> 비가역 작업 — 최종 게이트로 큐잉 불가
  내용: <task 헤더 요약>
  진행하시겠습니까? [y/n]
  ```
  `n` 시 → Lifecycle 종료. `y` 시 → 진행.
- 단일 모드 + `irreversible: true` → 사전 승인 기록(`dispatch/<task-id>-approval.md` — `dev-autonomy.md` §1)이 있으면 다시 묻지 않고 진행, 없으면 task 내부 Step 0
