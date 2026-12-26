# 전문가 패스와 모델 · effort

> README 의 요약에서 넘어온 전체 문서다. 모델과 effort 의 단일 소스는 각 `agents/*.md` 의 frontmatter 다.

## 전문가 패스

긴 명세·계획서 속에 숨은 분야별 결함을 일반 리뷰어는 놓치기 쉽다. 그래서 해당 분야만 보는 별도 에이전트가 한 번 더 본다. 해당 분야를 건드릴 때만 돈다.

| 분야 | 에이전트 | 단계 | 언제 도는가 | 무엇을 잡나 | 측정 (기존 리뷰어 → 전문가) | 결함 없는 대조군 헛지적 |
|---|---|---|---|---|---|---|
| 요구사항 | `req-designer-ko` | 명세 | spec 이 데이터를 저장·계산·판정하거나 외부 소스·배치를 다룰 때 | 결측·0·모름의 의미, 빈 결과의 원인, 실패 단위, 셈의 축 | plan-reviewer 0/6 → 6/6 | 0/3 |
| 화면 | `ui-designer-ko` | 명세 | 기능 화면을 만들거나 고쳤을 때(`/start-all` 은 Phase 2.5 에서 batch 당 1회) | 로딩·오류·0건 구분, 일부 실패, 색 단독 전달, 앞서 가는 화면 값 | design-reviewer 5/6 → 6/6 | 0/3 |
| DB | `db-designer-ko` | 계획 | 마이그레이션·스키마·`data-model.md` 를 건드릴 때 | 인덱스·제약·마이그레이션·적재·테스트 DB | plan-reviewer 1/6 → 5/5 | 1/3 |
| 구조 | `arch-designer-ko` | 계획 | 새 모듈·계층·도메인 개념을 만들 때 | 모듈 경계·의존 방향·전역 상태·실행 중 산출물 | plan-reviewer 0/6 → 5/6 | 0/3 |
| API | `api-designer-ko` | 계획 | 엔드포인트를 바꿀 때 | 호환성·메서드 의미·오류·목록·멱등 | plan-reviewer 0/6 → 4/6 | 0/3 |
| 보안 | `security-designer-ko` | 계획 | 인증·인가·입력 경계·개인정보를 다룰 때 | 신뢰 경계·인가 누락·위험 기능 | plan-reviewer 0/6 → 6/6 | 0/3 |
| 테스트 | `test-designer-ko` | 계획 | 테스트 파일을 만들거나 고칠 때 | 틀린 구현도 통과하는 테스트(값 단언·변이·픽스처 경계·실패 경로) | plan-reviewer 0/6 → 6/6 | 0/3 |

계획 단계의 순서는 아래와 같다.

```mermaid
flowchart LR
    P["plan 초안"] --> X["DB·구조·API·보안<br/>(발동한 것만 동시)"]
    X --> R["반영"]
    R --> T["테스트 전문가"]
    T --> C["사전검사"]
    C --> PR["plan-reviewer"]
```

- 발동하지 않으면 부르지 않는다.
- 지적은 반영 또는 기각을 `experts/<분야>.md` 끝에 1줄씩 적는다.
- trivial 은 부르지 않는다.
- `/start-all`(batch) 에서는 계획 단계 5종이 돌지 않고 화면 전문가만 Phase 2.5 에서 batch 당 1회 돈다. 요구사항 전문가는 batch·promote·foundation 에서도 부르지 않는다.

**측정의 한계** — 실제 하류 프로젝트의 계획·명세 2건 × 3회, 결함 없는 대조군 3회, 에이전트 본문만 주입해 잰 소표본이다. DB 는 시간 초과 1회를 빼 5회 분모이고, 대조군은 결함을 채워 보강한 뒤 2/3 통과했다. 수치의 출처는 [CHANGELOG.md](../CHANGELOG.md) 의 각 전문가 항목이다.

## 모델 · effort 운용

specops 는 Claude Code 에서 **Sonnet 과 Opus 만** 쓰도록 서브에이전트의 모델과 effort 를 frontmatter 로 고정한다. 별칭만 쓰고 fable 은 쓰지 않는다(플랜에 따라 usage credits 로 과금될 수 있다).

| 서브에이전트 | 모델 · effort | 이유 |
|---|---|---|
| implementer-ko (구현) | sonnet · medium | plan 이 코드를 담아 전사에 가깝고 호출이 가장 많다. 재시도·BLOCKED 때만 부모가 opus 로 1회 상향 |
| spec-reviewer-ko · design-reviewer-ko | sonnet · high | 명세·설계 대조와 명령 실행 |
| plan-reviewer-ko · code-reviewer-ko | opus · medium | 계획 결함은 하류에 곱해지고 코드 리뷰는 최종 관문 |
| req-designer-ko (요구사항 이해 전문가) | opus · medium | 데이터가 비거나 이상할 때의 규칙 빈칸은 계획·구현 리뷰를 지나 운영에서 드러난다 — 데이터를 다루는 spec 만 집중 검토 |
| ui-designer-ko (화면·UX 전문가) | opus · medium | 화면 spec 의 빈 상태(오류가 0건으로 보임·일부 실패·앞서 가는 화면 값)는 구현 리뷰나 운영에서야 드러난다 — 기능 화면을 만들거나 고친 spec 만 집중 검토 |
| db-designer-ko (DB 설계 전문가) | opus · medium | DB 결함은 구현·운영에서 비싸다 — DB 를 건드리는 계획만 집중 검토 |
| arch-designer-ko (구조 설계 전문가) | opus · medium | 모듈 경계·전역 상태·실행 중 산출물 같은 구조 결함은 긴 계획서에 묻혀 계획 리뷰를 통과한다 — 새 모듈·계층·도메인 개념을 만드는 계획만 집중 검토 |
| api-designer-ko (API 계약 전문가) | opus · medium | API 계약 결함은 소비자가 생긴 뒤 고치기 어렵다 — 엔드포인트를 바꾸는 계획만 집중 검토 |
| security-designer-ko (보안 설계 전문가) | opus · medium | 인가·신뢰 경계 결함은 코드 뒤 스캐너가 못 잡는다 — 인증·인가·입력 경계·개인정보를 다루는 계획만 집중 검토 |
| test-designer-ko (테스트 설계 전문가) | opus · medium | 계획 리뷰를 통과한 테스트가 틀린 구현도 통과시킨다 — 테스트를 만들거나 고치는 계획의 검증력을 집중 검토 |
| comprehension-reviewer-ko (이해 검사 리뷰어) | sonnet · high | 문서만 읽는 처음 보는 독자의 재진술은 깊은 추론보다 역할 격리가 핵심이다 — plan 1회차에서 경고(Minor)만 낸다 |
| fresh-advisor-ko (자문 담당) | opus · medium | Claude Code 의 advisor 도구가 없는 세션에서 되돌리기 어려운 결정·반복 실패·사용자 요청 때만 주 세션이 1회 부른다 — 판정 권한 없음 |
| red-team-ko · blue-team-ko · auditor-ko | 세션 모델 계승 — 단 `/security-scan --self-config` 가 호출할 때 sonnet 으로 낮춘다 | 드문 self-config 감사 |

외부 critic(`scripts/critic-ask.sh`)도 기본 opus, fallback sonnet 이다(`CRITIC_CLAUDE_MODEL`·`CRITIC_CLAUDE_FALLBACK` 로 변경).

**세션 설정 권장** — 메인 대화의 모델과 effort 는 사용자가 정한다. 기본은 Sonnet 이 한도에 유리하고, 설계가 어려운 명세·계획 단계에서만 `/model` 로 Opus 를 쓴다. 단계별 effort 는 `/effort` 로 조절한다(skill frontmatter 의 effort 동작은 아래 실측을 참고 — specops 는 skill 단위로 고정하지 않는다).

| 단계 | effort 권장 |
|---|---|
| 분석·명세·계획 (analyze·specify·plan) | high — 어려운 설계는 프롬프트에 `ultrathink` |
| 명확화·분해 (clarify·decompose) | medium |
| 구현 조율·검증·리뷰 수신 (implement·verify·review) | low ~ medium |

**effort 우선순위** — 환경변수 `CLAUDE_CODE_EFFORT_LEVEL` 이 가장 높고, 그다음이 서브에이전트 frontmatter, 세션 설정(`/effort`·settings.json 의 `effortLevel`), 모델 기본값 순이다(공식 문서 기준 — 버전에 따라 다를 수 있다). 환경변수를 설정하면 위 프로파일의 effort 가 무시된다. `/doctor` 의 `effort_env` 행이 이 상태를 알린다.

<details>
<summary>실측 근거 — skill frontmatter effort · agent effort 프로파일 파일럿 (펼치기)</summary>

**skill frontmatter effort — 실측 (20261007, Claude Code 2.1.292, 헤드리스 `-p`, sonnet-5-5 1회)** — 훅으로 도구 호출 시점의 effort 를 기록해 확인했다. ① skill 이 **활성화된 이후**의 도구 호출부터 적용된다(Skill 호출 자체는 직전 레벨). ② skill 이 끝나도 **복원되지 않는다** — 같은 턴이 끝날 때까지 마지막으로 활성화된 skill 의 값이 유지된다(중첩·연쇄 모두 마지막 값). ③ 다음 사용자 턴에서 세션 값으로 돌아온다(이 증거는 약하다 — 해당 실행도 `--effort` 를 다시 줬다. 공식 문서 서술과는 일치). ④ 환경변수 `CLAUDE_CODE_EFFORT_LEVEL` 이 있으면 frontmatter effort 가 **전부 무력화**된다(skill 은 위 실험에서 전 구간 env 값으로 고정됨을 확인, agent 는 공식 문서 기준). 함의(마지막 값 유지 실측에서 나온 **추론** — effort 를 지정하지 않은 skill 이 뒤따르는 경우는 직접 측정하지 않았다): specops 는 한 턴 안에서 skill 을 연쇄 호출하므로 **일부 skill 에만 effort 를 지정하면 지정하지 않은 후속 skill 이 직전 값을 물려받을 것으로 추정된다** — 지정하려면 연쇄 전체를 명시하는 전부-또는-전무여야 한다. 그래서 specops 는 여전히 skill 단위로 고정하지 않는다(프로파일 선택은 별도 결정이고 낮춘 effort 의 품질 영향은 측정 전이다). 이 실측은 단일 환경이며, skill 종료 후 비복원·연쇄 호출 시 전파 규칙은 공식 문서에 명시되어 있지 않다.

**agent effort 프로파일 파일럿 (20261008, Claude Code 2.1.292, 헤드리스 `-p`, routed 모드, 갈래당 N=3, 총 약 $16)** — 위 표의 effort 가 근거 없이 정해졌는지 확인하려고 implementing-ko 판별 케이스를 agent 본문 주입(`SKILL_EVAL_INJECT=1`)으로 effort low·medium·high 에서 돌렸다(`SKILL_EVAL_EFFORT`·`SKILL_EVAL_MODEL`·`SKILL_EVAL_CASES`, 사용법은 `scripts/README.md`). 구현자(sonnet) e-6·e-8 은 세 effort 모두 6/6, 코드 리뷰어(opus) e-10·e-12 는 low 6/6 · medium 5/6(e-12 1회 FAIL — 채점 노이즈로 보임) · high 6/6 이다. **낮춘 effort 에서 통과율 하락은 관측되지 않았다**(현행 대비 −10%p 이내 · 판별 케이스 하락 0 — 사전 고정 규칙의 "낮춰도 무방" 방향 신호). 비용(2케이스 1실행 평균)은 구현자가 low 0.50 · medium 0.43 · high 0.47 USD 로 차이가 없고, 리뷰어는 low 1.23 · medium 1.21 · high 1.64 USD 로 high 가 약 35% 비싸다. **한계** — 케이스 2개 × N=3 의 소표본이고 거의 전 갈래가 통과하는 천장이라 effort 민감도를 변별하지 못했을 수 있으며, 짧은 단일 응답이라 실제 리뷰의 다중 파일 diff 읽기·도구 실행과 다르다. 그래서 **프로파일은 바꾸지 않았다.** 비용 절감 후보는 code-reviewer-ko 의 high → medium(약 25%↓)이며, 실제 Phase C 리뷰를 같은 diff 로 두 effort 에서 비교하는 A/B 로 확인한 뒤 판단한다.

</details>

**Opus effort medium (20261222)** — Opus 에이전트 9종을 high 에서 medium 으로 낮췄다(Opus 5.6 기본값에 맞춤). 실사용 품질 비교는 하지 않았다 — 리뷰가 놓치는 결함이 늘면 해당 `agents/*.md` 의 `effort:` 를 high 로 되돌린다.

**덮어쓰기** — Opus 를 쓸 수 없는 계정이거나 한도를 더 아끼려면 `CLAUDE_CODE_SUBAGENT_MODEL=sonnet` 과 `CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1` 로 모든 서브에이전트 모델을 강제할 수 있다(Claude Code 공식 문서 기준 — 버전에 따라 다를 수 있으니 문서로 확인). 단 `_FORCE` 를 켜면 Claude 가 Agent 도구의 model 인자로 모델을 지정할 수 없어 implementing-ko 의 opus 상향·모델 fallback override 도 적용되지 않는다.

**한도와 확인** — 세션·주간 한도는 공유되고(Opus·Sonnet 계열별 한도 메시지도 있다) 서브에이전트·병렬 작업은 별도로 소모된다. 플랜별 사용 가능 모델과 Opus 가 Sonnet 보다 한도를 얼마나 더 쓰는지는 공식 문서에 수치가 없다(문서 미확인) — 내 계정에서 `/model` 피커로 쓸 수 있는 모델을 확인하고 Claude Code 의 사용량 표시로 소모를 관찰한다. Opus 를 쓸 수 없다고 나오면 위 덮어쓰기를 쓴다.
