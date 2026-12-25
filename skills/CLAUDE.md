# skills/ — SKILL.md 규약 · 서브에이전트 리뷰 패턴

> 루트 `CLAUDE.md` 에서 원문 그대로 분리했다(20261112). 하위 디렉터리의 CLAUDE.md 는 그 폴더의 파일을 읽거나 고칠 때만 로드된다 — 루트에는 요약과 포인터만 있다.

### SKILL.md frontmatter 필수 필드

```yaml
---
name: <스킬명>
description: <한 줄 설명>
layer: <1|2|3>
reference_upstream: specops-ko 독자 추가
specops_version: <semver>  # 본 skill 본문이 마지막으로 substantive 변경된 플러그인 버전 (자동 갱신 아님)
used_by: <호출자 목록>  # 표기 규약 — command 는 /<name>, skill 은 short name (<skill>-ko)
---
```

선택 marker 필드: skills `discipline: true` (합리화 차단표 의무 — test-skill-conventions T9 스캔), agents `role: evaluator` (Write/Edit 박탈 하드강제 — validate-structure agent_tools 스캔). 신규 discipline/evaluator 항목은 marker 만 달면 자동 검사 편입.

### 본문 길이와 압축 (20,000자)

자동 압축 뒤 Claude Code 는 호출된 skill 을 **앞 20,000 글자만** 다시 붙인다(글자 수 기준 — 토큰·바이트가 아니다 · 끝에 `[... skill content truncated for compaction …]` 표식). 그 뒤의 규칙과 `## 다음 skill` 절은 컨텍스트에서 사라진다.

- 본문이 19,500자를 넘는 skill 은 제목 바로 아래에 **압축 대비 안내 블록**을 둔다(문구는 기존 skill 의 것을 그대로). 실측(20261120 · 실제 `implementing-ko` 사본): 안내가 없으면 2만 자 뒤의 규칙을 0/6 이 적용했고, 있으면 5/6 이 파일을 다시 읽어 적용했다.
- 긴 본문의 목록은 `test-skill-conventions.sh` T14 가 잠근다 — 새 skill 은 19,500자 아래로 쓰고, 넘기려면 뒤쪽을 보조 파일로 나누는 쪽을 먼저 검토한다. 현재 허용은 `e2e-test-ko`(수동 전용) 하나다(20261206 — chain skill 5개는 분할로 상한 아래).
- **나누는 법** (20261206): 조건부 절(특정 분기·실패·발동 조건에서만 쓰는 절차)만 같은 폴더 `<이름>.md` 로 옮기고, SKILL.md 그 자리에는 **발동 조건 + 「같은 디렉터리 `<이름>.md` 를 Read 하고 따른다」 + 핵심 금지 1줄**을 남긴다. `## 다음 skill`·Handoff·HARD-GATE·적색 플래그는 옮기지 않는다. 보조 문서에 `${CLAUDE_PLUGIN_ROOT}` 가 있으면 경로 안내 줄을 단다(`check-plugin-paths.sh`). 포인터가 가리키는 파일의 실재는 T14.c 가, 옮긴 문구는 각 잠금 테스트가 보조 문서를 대상으로 본다.
- **본문 전체를 옮기는 법** (20261225 — `planning-ko` 시범 뒤 `specifying`·`decomposing`·`implementing`·`verifying-evidence` 로 확대): 압축할 때마다 그 대화에서 부른 skill 의 본문이 **끝난 단계 것까지** 되붙는다(하류 실측: 압축 직후 첫 호출 중앙 24.8만 토큰, 새 대화는 7.2만). SKILL.md 에는 선언·관문·순서 표·Handoff·`## 다음 skill` 만 5,000자 안으로 두고 본문은 `procedure.md` 로 옮긴다(이때는 레드 플래그 절도 옮길 수 있다 — `discipline: true` 는 예외이고, 핵심 금지는 관문에 남긴다). 관문 문구가 본문의 모드별 규칙(`§일괄`·`§auto`·`§batch`)과 어긋나지 않는지 대조한다. SKILL.md 에 `${CLAUDE_PLUGIN_ROOT}/skills/<이름>/procedure.md`(호출 때 절대 경로로 풀린다)와 「대화가 압축된 뒤 … 다시 Read 한다」 를 둔다. `procedure.md` 를 고치면 SKILL.md 의 `specops_version` 도 올린다(릴리즈의 자동 갱신은 SKILL.md 만 본다). T14.d 가 잠근다.
- 본문에 `$<숫자>` 를 쓰지 않는다(호출 인자로 치환된다 — bash 는 `${1}`, awk 는 `$(1)`).

### 서브에이전트 리뷰 패턴 (Generator ↔ Evaluator 분리)

Generator와 Evaluator를 엄격히 분리해 자기평가 편향을 차단한다. `agents/` 의 서브에이전트는 용도가 나뉜다:

- **구현 2단계** (`implementing-ko` 가 태스크별 fresh dispatch): **Phase B** `spec-reviewer-ko`(스펙 준수만) → PASS 후 **Phase C** `code-reviewer-ko`(코드 품질·보안·커버리지·DB 관점).
- **설계 리뷰** (`planning-ko` 가 dispatch): `plan-reviewer-ko` — TDD 커버리지·플레이스홀더·파일 경계·타입 일관성 + 실측 의무.
- **batch 화면·IF 리뷰** (`/start-all` Phase 2.5-D): `design-reviewer-ko` — Interactions↔api-spec·data-model 정합·껍데기·cross-FR + 실측 의무.
- **self-config 적대감사** (`/security-scan --self-config`): `red-team-ko`(공격 표면 탐색) → `blue-team-ko`(기존 방어 유효성 평가) → `auditor-ko`(종합 risk 등급 A~F 리포트). 플러그인 자기 hooks·rules·settings 번들을 read-only 감사.

Evaluator 에이전트는 frontmatter `role: evaluator` 로 Write/Edit 를 하드 박탈한다 (validate-structure `agent_tools` 스캔 강제).

서브에이전트의 **모델·effort 는 각 `agents/*.md` frontmatter 가 단일 소스**다(별칭 sonnet·opus 만, fable 금지 — 프로파일 표와 사용자 덮어쓰기는 `docs/agents.md` `## 모델 · effort 운용`). 값은 `test-review-evidence-rules`(Evaluator 4종)·`test-gate-presence`(구현자·상향 규칙·README 문구)가 잠근다.
