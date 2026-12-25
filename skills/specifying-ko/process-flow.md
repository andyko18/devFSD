# 프로세스 흐름도 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — 체크리스트의 분기·순서를 그림으로 볼 때 읽는다. 규칙은 `procedure.md` 체크리스트가 기준이다.

```
프로젝트 맥락 탐색
    ↓
args 첫 줄 = "<!-- entry: maintain -->"? ── yes ──▶ [유지보수 분기] … → Step 3
    │
    └── no ──▶ "<!-- entry: foundation -->"? ── yes ──▶ **[foundation 분기]** …
                    │
                    └── no ──▶ "<!-- entry: batch -->"? ── yes ──▶ **[batch 분기]** …
                                    │
                                    └── no ──▶ [신규 분기] ↓
    ↓
DESIGN.md 존재? ── yes ──▶ spec.md §참조에 "DESIGN.md 디자인 시스템 준수" 포함
    │                              ↓
    └── no (UI 기능이면 /init-project 안내 — Phase 6 에서 DESIGN.md 생성)
    ↓
screens/ 존재? ── yes ──▶ 기존 화면 목록 표시 (참고용)
    │
    └── no
    ↓
시각 질문 예상? ── yes ──▶ Visual Companion 제안 (단독 메시지)
    │                              ↓
    └── no ──▶ 명확화 질문 (한 번에 하나) ◀───┘
                  ↓
              2~3 접근 제안 + 추천
                  ↓
              설계 섹션 제시 ── 사용자 승인?
                  ↑                │
                  └── no, 수정     │ yes
                                   ↓
                         UI 기능? ── yes ──▶ 필요 화면 목록 자동 판단
                              │                      ↓
                              │              HTML artifact 생성 ── 수정 요청?
                              │                      ↑                  │ no
                              │                      └──────────────────┘
                              │                           승인
                              │                      ↓
                              │              screens/{name}.md + .html 저장
                              │                      ↓
                              │              화면 더 있음? ── yes ──▶ 다음 화면
                              │                      │ no
                              └── no ────────────────┘
                                   ↓
                          API/스키마 기능? ── yes ──▶ api-spec/data-model design-first 갱신 (Step 5.6)
                                   │                          ↓
                                   └── no ─────────────────────┘
                                   ↓
                              설계 문서 작성 (spec.md — §참조에 screens/ + api-spec/data-model 포함)
                                   ↓
                              데이터를 다루는 spec? ── yes ──▶ 요구사항 전문가 패스 (Step 6.5)
                                   ↓
                              화면을 만들거나 고쳤나? ── yes ──▶ 화면 전문가 패스 (Step 6.6)
                                   ↓
                              스펙 자체 검토 (인라인 수정)
                                   ↓
                              사용자 스펙 검토 ── 변경 요청?
                                   │              ↑
                                   │ 승인         │
                                   ↓              │
                              devfsd:clarifying-ko 호출
```
