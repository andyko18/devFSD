---
name: test
disable-model-invocation: true
description: "[조회·실행] 프로젝트 테스트만 따로 돌린다 — 전체·바뀐것·기능(FID) 범위 · 통과/실패/흔들림/환경 분류 · 실패 발췌·trace · 화면 접근성 · 기록 누적 (커밋 게이트 증거 아님)"
triggers:
  - "/test"
mode: ask
specops_version: 5.25.0
specops_layer: Lifecycle-Tool
reference_upstream: specops-ko 독자 추가
---

# /test [전체 | 바뀐것 | <FID>] [--url <주소>]... [--rerun <0~5>]

## 목적

lifecycle 밖에서 **테스트만** 돌려 지금 코드가 어떤 상태인지 본다. 명세·계획·리뷰를 만들지 않는다. 고칠 것이 나오면 "고쳐줘" 한 마디로 수정 경로에 넘기고, 고친 뒤 같은 범위로 다시 돌려 확인한다.

**커밋 게이트 증거가 아니다.** 실행기는 `VERIFY:` 줄을 내지 않고 판정 상태(`verification-state.json`)·`evidence.md` 를 건드리지 않는다. 커밋 전 검증은 lifecycle verify(`run-verification.sh`)의 몫이다 — 증거 경로를 둘로 만들면 우회 구멍이 된다.

## 범위

| 인자 | 무엇을 돌리나 |
|---|---|
| (없음) · `전체` | 프로젝트 테스트 명령 전부 — `.specops/config.yaml` 의 `test.commands`(목록)·`test.command` → 없으면 매니페스트(package.json·gradle·maven 등)에서 감지 |
| `바뀐것` | 기준 브랜치 대비 + 작업 트리의 바뀐 파일에 닿는 테스트만 (jest·vitest 의 related · node:test·pytest 의 같은 이름 테스트 파일 · go 패키지). **하나라도 못 대면 전체로 대체**하고 그렇게 적는다 — 닿는 테스트를 빠뜨리는 쪽으로 틀리지 않는다 |
| `<FID>` | 그 기능의 `tasks.md` 태스크별 `test_command` + **수용 기준(AC) 대조표** + 그 기능의 실제 브라우저·모바일 시나리오(`FID:` 표지가 있는 `*.e2e.*`·`.maestro/` flow — 있을 때만) |
| `--url <주소>` | 이미 떠 있는 화면을 실제 브라우저로 열어 **접근성(axe)**·넘침·콘솔 오류를 본다(`ui-probe` · config `test.urls` 도 읽는다). 서버는 띄우지 않는다 |
| `--rerun <N>` | 실패한 명령을 다시 돌리는 횟수(기본 2 · config `test.rerun`) |

## 판정 (명령마다 → 종합)

| 판정 | 뜻 |
|---|---|
| 통과 `PASS` | 종료 코드 0, 그리고 테스트가 1건 이상 실행됐다 |
| 실패 `FAIL` | 다시 돌려도 실패 — 진짜 실패. 실패 줄 발췌와 로그 전문 경로, Playwright trace(이번 실행에서 생긴 것)를 보인다 |
| 흔들림 `FLAKY` | 처음 실패, 다시 돌려 통과 — 코드 결함이 아닐 수 있다(순서·시간·외부 의존) |
| 환경 `ENV` | 명령 없음(rc 127)·도구 미설치·서비스 연결 실패·시간 초과 — 판정 못 함 |
| 건너뜀 | 테스트 0건 실행·허용 밖 명령(실행 안 함)·시나리오/화면 점검 판정 못 함 |

종합은 실패 > 환경·건너뜀 > 흔들림 > 통과 순으로 가장 나쁜 것이다. **판정하지 못한 것은 통과로 적지 않는다.** 마지막 줄: `TEST-RUN: PASS|FAIL|FLAKY|SKIP (범위 … · 항목 N · 통과 · 실패 · 흔들림 · 환경 · 건너뜀)`.

> 흔들림 판정의 단위는 **명령**이다 — 다시 돌릴 때 실패한 개별 테스트만 고르지 않고 그 명령을 통째로 다시 돈다. 무거운 스위트라면 `--rerun 0` 으로 끈다.

## Process

1. 인자를 그대로 넘겨 실행한다(포그라운드 — 결과를 기다린다):
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}"/scripts/test-run.sh [전체|바뀐것|<FID>] [--url <주소>]... [--rerun N]
   ```
   명령은 검증 러너와 **같은 허용 형식**만 실행한다(`npm|pnpm|yarn test` · `pytest` · `go test` · `./gradlew test` · `bash scripts/*.sh` …). 다른 형식은 `bash scripts/test.sh` 같은 래퍼에 담아 `test.commands` 에 적는다.
2. 출력을 **요약 없이** 보인다 — 명령별 판정 줄, 실패 발췌, AC 대조표, 기록 경로, 마지막 `TEST-RUN:` 줄. 통과 수를 지어 말하지 않는다.
3. 종합 판정별 다음 한 줄:
   - `FAIL` → "고쳐줘" 라고 하면 고친다.
   - `FLAKY` → 고치기 전에 흔들린 원인을 먼저 본다(코드 결함으로 단정하지 않는다).
   - `SKIP` → 무엇이 판정되지 않았는지(환경·0건·허용 밖)와 할 일(도구 설치·서비스 기동·`.specops/local-env`·`test.commands`)을 말한다.

## "고쳐줘" (FAIL 다음)

1. 실패 발췌와 로그를 읽고 원인을 1~2줄로 말한다.
2. 몇 줄짜리로 보이면 사용자가 칠 명령을 그대로 보인다 — `/quick-fix "<실패 요약>"`. **`/quick-fix` 는 슬래시 전용이라 "고쳐줘" 에서 고르지 않는다**(갈래 추론 금지 — 메타 skill).
3. 그냥 "고쳐줘" 면 유지보수 신호로 받아 메타 skill 의 진입 분기를 따른다 — `basic-path.sh route maintain "<실패 요약>"` 으로 갈래를 판정하고 그 절차로 간다. **테스트를 고쳐 통과시키지 않는다** — 테스트가 틀렸다고 판단하면 그 근거를 말하고 사용자에게 묻는다.
4. 고친 뒤 **같은 범위로** `/test` 를 다시 돌려 결과를 보인다. 커밋은 그 경로의 게이트를 따른다.

## 기록

- `.specops/test-runs/<시각>.md`(전체·바뀐것) · `.specops/<FID>/test-runs/<시각>.md`(FID) — 범위, **커밋 해시와 작업 트리 깨끗함 여부**, 명령별 판정·시도·시간·사유, 실패 발췌, AC 대조, trace 경로.
- 같은 이름 폴더에 명령별 로그 전문(커밋하지 않도록 `test-runs/.gitignore` 를 둔다).
- `.specops/` 가 없는 저장소에서는 돌리기만 하고 아무것도 만들지 않는다(관할 밖).

## config 예 (`.specops/config.yaml`)

```yaml
test:
  commands:
    - npm test
    - cd api && ./gradlew test
  urls:
    - http://localhost:5173/
  rerun: 2
```

---

*devFSD v5.25.0 · 2026-12-06 · /test command*
