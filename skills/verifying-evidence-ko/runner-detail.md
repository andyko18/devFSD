# 검증 러너 상세 — PARTIAL·NOT_RUN·review-audit (verifying-evidence-ko 보조 문서)

> `skills/verifying-evidence-ko/procedure.md` 에서 참조 — `run-verification.sh` 결과가 `VERIFY: PASS` 가 아닐 때 읽는다.

- **배치 재검증** `run-verification.sh --batch <배치 폴더>` (`/start-all` PR 직전 — `commands/start-all.md`): 끝난 기능 가운데 최신이 아닌 것만 차례로 검증하고, **그 실행 안에서만** 같은 코드·같은 명령의 통과를 나눠 쓴다. evidence.md 의 `> 재사용 — …` 줄은 이번에 돌리지 않고 다른 기능의 통과를 썼다는 뜻이다(실패·지문을 못 구한 경우는 나눠 쓰지 않는다).

- **실행되는 러너** (v1.45.0 다언어 확장 + #209 downstream 배치): `bash scripts/*.sh`·`bash tests/*.sh`·`bash test/*.sh` · `pytest`(`python -m pytest` 포함) · `npm|pnpm|yarn (run) test`(`test:unit` 같은 한 단계 접미 포함) · `npx <bin>`·`pnpm|yarn exec <bin>` · `go test` · `cargo test` · `mvn|./mvnw test|verify` · `gradle|./gradlew test|check` · `dotnet test` (앞에 `cd <하위폴더> &&`·`poetry|uv|pdm|rye run` 을 붙여도 된다 — 전체 목록은 `scripts/_internal/run-verification.sh` 의 허용 패턴). 각 패턴은 선두 앵커(`^`)로 고정 — `echo pytest`·`foo && pytest` 류 위장은 SKIP 된다. 절대경로·`lib/` 등 비테스트 디렉토리 bash 는 여전히 SKIP.
- **여전히 SKIP 되는 알려진 형태** (의도된 미지원): `go test ./...` (`..` path-traversal 가드에 먼저 걸림 — 개별 패키지 경로 `go test ./pkg/foo` 를 쓸 것) · `npm run test:unit:watch` (접미는 한 단계만). 위 러너 밖의 명령(린터·빌드 등)도 SKIP → PARTIAL 이면 아래 수동 fallback 필수.
- `기록 검사에서 막혀 테스트 명령은 돌리지 않았다` (stderr) + exit 1: AC 파일·리뷰 기록·라벨·foundation manifest 검사는 테스트보다 먼저 돈다. 위에 나온 사유를 고친 뒤 러너를 다시 실행한다 — 이 실행에는 테스트 결과가 없다.
- `VERIFY: FAIL review-audit` (stderr) + exit 1: Phase B/C 리뷰 리포트(`reviews/<task-id>-[BC]-*.md`)가 `dispatch-log.md` 에 **기록되지 않음**. 감사 추적이 비면 테스트를 돌리지 않고 막는다 (Generator↔Evaluator 분리는 기록으로만 검증 가능 — 20260721 test1 dogfood). 해당 task-id 행을 dispatch-log 에 추가하고 재실행할 것. 누락 전용 검사라 리뷰 산출물이 없으면 SKIP(fail-open).
