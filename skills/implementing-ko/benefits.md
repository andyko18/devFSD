# 이점 — 배경 설명 (implementing-ko 보조 문서)

> `skills/implementing-ko/procedure.md` 에서 참조 — 규칙이 아니라 배경이다. 이 방식을 왜 쓰는지 설명이 필요할 때만 읽는다.

## 이점

**수동 실행 대비**:
- 서브에이전트가 자연스럽게 TDD 따름
- 태스크별 fresh 컨텍스트 (혼동 없음)
- 병렬 안전 (서브에이전트끼리 간섭 없음)
- 서브에이전트가 질문 가능 (시작 전과 진행 중 모두)

**병렬 세션 실행 대비**:
- 같은 세션 (전환 없음)
- 연속 진행 (대기 없음)
- 리뷰 체크포인트 자동

**효율**:
- 컨트롤러 컨텍스트 보존 (파일 본문 미적재 — 경로만 전달, 서브에이전트가 필요 시 직접 read)
- 컨트롤러가 `dispatch-context.md` 로 **정확히 필요한 컨텍스트 경로만** 조립
- 서브에이전트는 지정된 파일을 read 해 완전한 정보 도달
- 질문이 작업 **시작 전에** 노출 (작업 후가 아니라)

**품질 게이트**:
- 자체검토가 핸드오프 전 이슈 포착
- 2단계 리뷰: 스펙 준수 → 코드 품질
- 수정 라운드 + verify 로 수정이 실제 동작함 보장
- 스펙 준수로 과잉·부족 구축 방지
- 코드 품질로 구현이 잘 만들어졌음 보장

**비용** (`review_mode: end-loaded` 기본):
- 구현자 invoke ≈ 태스크 수(A), 리뷰어 ≈ **2**(B+C) — O(N)→O(1) 리뷰
- `per-task` opt-in 시 구현자+리뷰어 2명 / 태스크 (구 비용)
- 컨트롤러 사전 작업(컨텍스트 조립) + 리뷰 루프 이터레이션
- end-loaded는 태스크 중반 피드백이 늦어질 수 있음 — verify FAIL·fix_loop(≤3)가 안전망

## 통합

**필수 워크플로 스킬**:
- `devfsd:planning-ko` — 본 스킬이 실행할 플랜 작성
- `devfsd:verifying-evidence-ko` — 전체 구현 후 검증
- `devfsd:requesting-code-review-ko` — 리뷰어 서브에이전트용 리뷰 템플릿

**서브에이전트가 사용해야 하는 스킬**:
- `devfsd:tdd-ko` — 서브에이전트는 각 태스크를 TDD로

**실패 시**:
- `devfsd:systematic-debugging-ko` — BLOCKED 블로커가 버그성이면 호출

## 참조

- `docs/harness-principles.md` 「생성·평가 분리」 — 2단계 리뷰(스펙·품질) 분리 원칙
- `docs/harness-principles.md` 「컨텍스트 리셋」 — fresh 서브에이전트 세션 보장
- `skills/karpathy-ko/SKILL.md` — Think·Simplicity·Surgical·Goal 4원칙 (cross-cutting)

## 사용 시점

```
구현 플랜 있음?
    ↓ yes
태스크 대체로 독립적?
    ↓ yes
본 세션에서 진행?
    ↓ yes
→ implementing-ko (본 스킬)
   단일 세션 내 독립 leaf 2+ → DAG-AWARE PARALLEL 분기 (v0.4a부터 지원)
   단일 leaf 또는 chain → SEQUENTIAL 분기

↓ no (다른 세션 병렬) → 별도 실행 흐름 (현재 미지원 — 본 세션 내 직렬 처리)
```

태스크가 밀접하게 결합돼 있으면 → decomposing-ko 복귀해 재분해.
