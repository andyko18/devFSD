# 기본 경로 — 근거와 갈래 비교

> `commands/basic.md` 에서 옮긴 **설명**이다. 절차가 아니므로 실행 중에 읽을 필요가 없다.

## 근거

근거(20261112 실측): 풀 경로 기계 시간 149~157분 · lite 53분 · 이 경로 42분(원인 조사 15분 포함)과 12분 — 두 건 모두 리뷰 Critical 0 · CI 통과. **표본 2건**이고 자동 분기·승격의 실제 주행은 아직 재지 않았다.

## 갈래별 차이

| | `/quick-fix` | 기본 경로 | 풀 경로 |
|---|---|---|---|
| 문서 | 없음(자동 태스크 문서) | spec 1장 (+ 조건부: 분석 문서 · 결정만 적은 계획) | intent · spec · AC · clarify · plan · tasks · 인계 |
| 승인 대기 | 없음 | 1회 | 질문 묶음 최대 2회 + 승인 1회 |
| 구현 | 주 세션 | 주 세션 | 구현자 서브에이전트 |
| 리뷰 | 코드 리뷰 | (조건부: 걸린 신호의 전문가 1종) · 스펙 + 코드 + 보안 스캔 (동시 1회) | plan 리뷰 · 전문가 · 스펙 + 코드 · 게이트 3종 |
| 화면 | 구조 변경 없음 | 목업 CSS 이식 · 브라우저 점검 1회 | 화면 전문가 · 목업 CSS 이식 · 통합 테스트의 브라우저 점검 · 데모 |
| 크기·위험 상한 | 파일 2·20줄 (훅) | 무거운 신호 없음 · 태스크 3개 이하 — 4개 이상이면 풀 (스크립트가 시작·승인·계획·봉인에서 판정) | 없음 |
| 끝나는 지점 | 커밋 | PR | PR |

## 관련 파일

- `scripts/basic-path.sh` — route · lane · start · approve · contract · plan · review · related · seal · promote · design-scope · done
- `skills/specifying-ko/basic-promote.md` — 풀 경로로 올린 뒤의 절차
- `scripts/tests/run-related.sh` — 변경 파일이 닿는 스위트 고르기(`--list`)·실행 (스위트 매핑이 있는 저장소)
- `templates/spec-basic.md` — spec 1장 골격
- `scripts/_internal/ui-probe.cjs` · `scripts/_internal/check-mock-css.sh` — 7번 화면 점검(브라우저 판정 · 목업 클래스 생존율)
- `scripts/_internal/risk-profile.sh` — 영문 위험 신호 판정(`rp::detect_strict_signals`)
- `commands/quick-fix.md` · `commands/start.md` · `commands/maintain.md` — 이웃 갈래
