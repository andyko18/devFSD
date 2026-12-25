# §batch 분기 — plan-reviewer DEFER (planning-ko 보조 문서)

> `skills/planning-ko/procedure.md` 「[§batch 분기] plan-reviewer DEFER (Phase 2 batch 1회)」 에서 참조 — 그 절이 말하는 조건일 때 읽는다.

### [§batch 분기] plan-reviewer DEFER (Phase 2 batch 1회)

```bash
grep -qE '^\*\*§batch\*\*:' .specops/<FID>/spec.md && echo BATCH || echo SINGLE
```

**`**§batch**` 감지 시** (`/start-all` Phase 1):

0. **계약 메모** — `.specops/<batch-id>/contracts.md` 가 있으면(`/start-all` Phase 1 병렬 · batch-id 는 spec 의 `**§batch**` 값) 읽고 따른다: 이 FR 이 맡는 모듈·공개 이름, 이음새의 이름과 모양, 공유 파일 순서. 어긋나야 하면 plan 리스크 표에 「contracts 이탈: <무엇> — <이유>」 행을 둔다(Phase 2 plan-review 가 대조한다).
1. 자체 검토(위 절)까지 완료 후 **`plan-reviewer-ko` dispatch 하지 않음**
2. 외부 critic(`critic-ask.sh`) **per-FR 미호출**
3. decomposing-ko 진입 **허용** — 아래 「FAIL 시 decomposing 차단」HARD GATE는 **본 경로에 적용하지 않음**(검사는 `/start-all` Phase 2)
4. `.specops/<FID>/dispatch-log.md`에 기록:
   `| <N> | <ISO-8601> | plan-reviewer | DEFERRED | — | Phase 2 batch |`
5. session-progress: `/plan 완료 "plan.md (plan-reviewer DEFERRED → Phase 2 batch)"`
6. handoff Remaining에 `plan-reviewer DEFERRED → Phase 2 batch` 명시
7. 즉시 `## 실행 전환` / `## 다음 skill`(decomposing-ko)

**금지**: §batch인데 Phase 1에서 plan-reviewer를 돌리는 것(비용·시점 계약 위반).

**비-batch** (`/start`·foundation 등 §batch 부재): 아래 기존 독립 리뷰 절차 **그대로**.
