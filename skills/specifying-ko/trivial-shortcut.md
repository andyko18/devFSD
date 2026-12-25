# 신규 trivial 단축 경로 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — 신규 분기에서 예상 산출이 단일 파일·소규모라 축약을 제안하기 전에 읽는다.

     **★ 신규 trivial 단축 경로 (완주율 개선 — 20260714-trivial-new-shortcut)**: 신규 분기에서 설계 승인 직후, 예상 산출이 **단일 파일·소규모(수 라인)** 라 판단되면 사용자에게 **명시적으로** 제안한다 — "이 작업은 소규모라 clarify·plan 단계를 생략(specify → decompose → implement → verify)할 수 있습니다. 축약할까요?". **사용자가 승인해야만** `§유형: trivial` 부여 (자기선언 우선 — 오분류 안전판). 이 경로는 **clarify·plan ceremony 만** 건너뛴다 — decompose·implement·**verify/TDD/security teeth 는 그대로 유지**되므로 오분류돼도 검증 게이트가 안전망이다. `batch`·`foundation` 분기는 이 축약 대상이 아니다 (요구 규모가 본질적으로 크므로). args 에 `<!-- full: true -->` 줄이 있으면(`--full`) 이 단축을 제안하지 않고 유지보수 `≤ 5` 의 자동 `trivial` 도 붙이지 않는다(`유지보수`).

## 사용자 검토 게이트 통합

**[trivial 게이트 통합]** (`§유형: trivial` + 신규 trivial 단축 경로 — 20260716 dogfood 관찰 A): 사용자는 직전에 **설계 승인 + trivial 축약 승인** 2회를 이미 응답했다. spec.md 가 승인된 설계와 **내용 동일**하면(자체 검토에서 신규 논점·범위 변화 없음 확인) 본 게이트를 **통합 통과** — 별도 스펙 승인 응답을 요구하지 않고 "스펙 저장 완료(설계 승인 내용과 동일) — decomposing 진행" 1줄 고지 후 진행한다. **단** spec 작성 중 설계 제시에 없던 결정·범위 변화가 생겼으면 게이트를 **유지**한다(동일 내용일 때만 통합 — 주권 불변). trivial 4연속 게이트(포맷Q·설계승인·축약승인·스펙승인)의 마지막 중복 1개를 제거해 단축 경로의 완주율 이득을 보전한다.
