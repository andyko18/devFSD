# §auto 게이트 — 가정 다이제스트

> `performance-test-ko` 의 PR 생성 게이트에서 3-way 분기 답이 `AUTO` 일 때만 Read 한다. `y` 뒤의 §1~§4 는 SKILL.md 「PR 생성 게이트」의 절이다.

### §auto 게이트 (auto 모드 전용)

**가정 다이제스트 수집**:

```bash
# 1. clarifications.md ASSUMED 항목
grep -A5 "ASSUMED" .specops/<FID>/clarifications.md | grep -E "질문|가정 근거"

# 2. handoffs/*.md Decided 필드
grep -A10 "## Decided" .specops/<FID>/handoffs/*.md

# 3. spec.md 자동 결정 intent + 화면 + 인터페이스 (Step 1.5·5.5·5.6 auto-generated)
grep -E "자동 결정 화면|자동 결정 인터페이스|자동 결정 intent" .specops/<FID>/spec.md

# 4. auto-state.md escalations (있으면)
cat .specops/<FID>/auto-state.md 2>/dev/null | grep escalations -A10
```

수집 결과를 다음 형식으로 사용자에게 제시:

```
## §auto 가정 다이제스트 — <FID>

### 자동 응답된 명확화 질문
<clarifications.md ASSUMED Q-blocks>

### 단계별 주요 결정
<handoffs/*.md Decided 항목>

### 자동 결정 intent (Step 1.5)
<spec.md "자동 결정 intent" 목록 — 없으면 "(없음)">

### 자동 생성된 화면 (Step 5.5)
<spec.md "자동 결정 화면" 목록>

### 자동 결정된 인터페이스 (Step 5.6)
<spec.md "자동 결정 인터페이스" 목록 — 엔드포인트/테이블. 없으면 "(없음)">

### 에스컬레이션 이력
<auto-state.md escalations — 없으면 "(없음)">

### 데모
<evidence.md `## /demo` 요약 — 확인 필요 항목은 "사용자 확인 대기">

### 개발 중 결정
<`dev-decision.sh show <FID>` 출력 그대로>

---
위 가정 위에 구현됐습니다. PR을 생성하시겠습니까? [y/n]
```

- `y` → 아래 §1~§4 PR 생성 단계 진행
- `n` → "PR 생성 보류. 나중에 직접 `gh pr create` 실행 가능." → Lifecycle 종료
