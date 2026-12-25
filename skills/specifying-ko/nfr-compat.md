# NFR 호환성 작성 규약 (specifying-ko 보조 문서)

> `skills/specifying-ko/procedure.md` 에서 참조 — spec §NFR 에 호환성(런타임 최저 버전) 항목을 적을 때 읽는다.

### NFR 작성 규약

spec §NFR 의 호환성 항목 (`bash 4+`, `Python 3.10+`, `Node.js 18+` 등) 은 **실측 최저 버전 우선 기재**. 확신 없거나 검증 미완료 시 `<ver>+ (실측 미확인)` 형식으로 한계 고백 (원칙 5). 기존 아티팩트의 NFR 을 맹목 복제 금지.

예:
- ✅ `bash 3.2+ (macOS 실측 · Linux 미검증)`
- ❌ `bash 4+` (실제로 bash 3.2 에서 동작하는데 과도 기재)

**근거**: dogfood FID `20260422-csv-lines` 에서 spec NFR-2 가 `bash 4+` 로 기재됐으나 실측 bash 3.2.57 에서 9/9 PASS — 구현 자체가 bash 4+ 전용 문법 (연상배열 · `[[ ]]`) 미사용. specifying-ko 가 `wc-lines` NFR-2 를 맹목 복제한 흔적. 「스프린트 계약」(`docs/harness-principles.md`) 상 spec 은 후속 단계 읽기 전용이라 재진입 전까지 수정 불가 — 작성 시점에 정확해야 함 (FRICTION-LOG F-13).
