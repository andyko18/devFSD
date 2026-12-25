# 유지보수 분기 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — args 첫 줄이 `<!-- entry: maintain -->` 일 때 읽는다.

   **[유지보수 분기]** (Phase C 적용 — 본문 축약, analyzing-ko 결과 참조):
     - `analyzing-ko` 가 이미 호출되어 `.specops/<FID>/current-state.md` + `.specops/<FID>/impact-analysis.md` 가 산출되어 있어야 함
     - 본 skill 은 두 산출물을 **참조만** — 재분석 안 함
     - spec.md `§참조` 에 `current-state.md` + `impact-analysis.md` 경로 자동 포함
     - Step 3 명확화 질문으로 진행 (이후 순차 체크리스트로 Step 5.5/5.6 도달)
     - **★ 기존 API/스키마 수정 시 Step 5.6(인터페이스 design-first) 적용** — 변경된 엔드포인트/테이블을 구현 전 `api-spec.md`·`data-model.md` 에 반영(신규와 동일). 파괴적 스키마는 `impact-analysis.md §2`(expand-contract·data-down)·회귀 AC-R-2(데이터 보존) 연계.

     **Phase A 단독 시점 fallback** (analyzing-ko 부재 시 — Phase A 만 적용된 환경):
     - 본 skill 이 5 항목 mini-checklist 직접 실행:
       1. 변경 대상 파일·진입점 식별 (`grep -rn`, `Read`)
       2. 호출자/의존 매핑
       3. 기존 테스트 커버리지 확인
       4. 관찰 가능 동작 1~3 건 캡처
       5. 회귀 위험 1 줄 메모
     - 산출물: `.specops/<FID>/current-state.md` (templates/current-state.md 기반)
     - ★ HARD GATE: "분석 결과 검토. 진행? [y/n]"
