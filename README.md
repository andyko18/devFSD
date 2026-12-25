<div align="center">

<img src="docs/assets/hero.svg" alt="devFSD 의 자율 Lifecycle: 명세, 명확화, 계획, 분해, TDD 구현, 검증, 리뷰, 보안·통합·성능, PR 까지의 단계 흐름" width="100%">

# devFSD

**개발 자율주행(devFSD) — Claude Code 전용 한국어 자율 Lifecycle 플러그인** (v5.45.0)

감독형 자율주행이다 — 설계 승인과 PR 병합은 사람이 한다. <sub>(이전 이름 specops-ko)</sub>

[![release](https://img.shields.io/github/v/release/andyko18/devFSD?style=for-the-badge&label=release&color=7c3aed)](https://github.com/andyko18/devFSD/releases)
[![license: MIT](https://img.shields.io/badge/license-MIT-22c55e?style=for-the-badge)](LICENSE)
![Claude Code only](https://img.shields.io/badge/Claude%20Code-only-f97316?style=for-the-badge)
![한국어](https://img.shields.io/badge/언어-한국어-0ea5e9?style=for-the-badge)
[![stars](https://img.shields.io/github/stars/andyko18/devFSD?style=for-the-badge&color=eab308)](https://github.com/andyko18/devFSD/stargazers)

[![tests](https://github.com/andyko18/devFSD/actions/workflows/test.yml/badge.svg)](https://github.com/andyko18/devFSD/actions/workflows/test.yml)

**[한눈에 보기](#출발부터-도착까지)** &nbsp;·&nbsp; **[준비물](#준비물)** &nbsp;·&nbsp; **[설치](#설치)** &nbsp;·&nbsp; **[빠른 시작](#빠른-시작)** &nbsp;·&nbsp; **[진입로](#진입로)** &nbsp;·&nbsp; **[안전장치](#안전장치)** &nbsp;·&nbsp; **[막혔을 때](#막혔을-때)** &nbsp;·&nbsp; **[더 알아보기](#더-알아보기)** &nbsp;·&nbsp; **[아키텍처 문서](docs/architecture.md)**

</div>

<br>

> **한마디면 출발한다.** `/start 로그인 기능 만들어줘` — 또는 그냥 말로.
> 슬래시 1회 또는 자연어 1회로 **spec → clarify → plan → decompose → TDD implement(끝에 스펙·코드 리뷰) → verify → security → integration-test → performance-test → PR** 전 단계를 자동으로 이어서 진행한다.
> 한글로는 **명세 → 명확화 → 계획 → 분해 → TDD 구현 → 검증 → 리뷰 → 보안 → 통합 테스트 → 성능 테스트 → PR** 이다.

<table>
<tr>
<td width="33%" valign="top" align="center">
<h3>🚗 한마디로 출발</h3>
슬래시 한 번, 또는 자연어 한 번.<br>단계마다 다음 지시를 다시 할 필요가 없다 —<br>각 단계가 <b>다음 단계를 스스로 부른다</b>.
</td>
<td width="33%" valign="top" align="center">
<h3>🛑 증거 없으면 정지</h3>
검증 없이 <code>git commit</code> · <code>gh pr create</code> 하면<br><b>훅이 실행 전에 차단</b>한다.<br>"다 됐다"는 말이 아니라 실행 기록으로 연다.
</td>
<td width="33%" valign="top" align="center">
<h3>🧑‍🔬 분야 전문가 7종</h3>
요구사항 · 화면 · DB · 구조 · API · 보안 · 테스트.<br>그 분야만 보는 별도 패스가<br><b>한 번 더</b> 본다.
</td>
</tr>
<tr>
<td valign="top" align="center">
<h3>📁 파일이 기억한다</h3>
모든 산출물이 <code>.specops/&lt;FID&gt;/</code> 에 남는다.<br>세션이 끊겨도 <b>파일만 읽고 이어 간다</b>.
</td>
<td valign="top" align="center">
<h3>🗳️ 묻는 것은 최소로</h3>
질문 묶음 최대 2회 + <b>승인 1회</b>.<br>승인 뒤에는 PR 생성까지 멈추지 않는다.<br>머지는 사람이 한다.
</td>
<td valign="top" align="center">
<h3>🖥️ 달리는 동안 보인다</h3>
입력창 위 <b>계기판</b>이 단계 · 누구 차례 · 한도를,<br>옆 <b>관제판</b>이 서브에이전트 · 백그라운드 명령 ·<br>경과 시간을 보여 준다.
</td>
</tr>
</table>

## 출발부터 도착까지

처음이라면 이 그림 하나만 보면 된다. 한 줄을 입력하면 차가 정류장을 차례로 지나고, **빨간 차단기 두 곳(승인 · 머지)에서만 사람을 기다린다.**

<img src="docs/assets/journey.svg" alt="차가 출발, 명세, 명확화, 승인, 계획, 분해, 구현, 검증, 보안·통합·성능, PR, 머지 정류장을 차례로 지나고 승인과 머지 차단기 앞에서 멈추는 움직이는 그림" width="100%">

| 정류장 | devFSD 가 하는 일 | 내가 할 일 |
|---|---|---|
| 출발 | 요청을 읽고 가벼운 작업인지 무거운 작업인지 판정한다 | 만들 것을 **한 줄로 입력**한다 |
| 명세 · 명확화 | 무엇을 만들지와 완료 기준을 문서로 쓰고, 애매한 점을 묶어서 묻는다 | 질문에 답한다 (최대 2번) |
| 🛑 **승인** | 설계 전체를 한 번에 보여 준다 | 읽고 **승인**한다 (1번) |
| 계획 · 분해 · 구현 | 방법을 짜고, 일을 작게 나누고, 테스트를 먼저 쓴 뒤 코드를 만들고 리뷰한다 | 없다 — 기다린다 |
| 검증 · 보안 · 통합 · 성능 | 테스트를 실제로 돌려 통과 기록을 남기고, 해당하는 변경만 추가 점검한다 | 없다 |
| PR | 만든 결과를 보여 주고 PR 을 만든다 | 결과를 확인한다 |
| 🛑 **머지** | 자동으로 하지 않는다 | PR 을 읽고 **병합**한다 |

가벼운 작업은 이 길을 줄여서 간다(명세 1장 → 구현 → 리뷰 1회 → 검증 1회 → PR). 어느 길로 갈지는 스크립트가 판정하고 1줄로 알려 준다 — [진입로](#진입로) 참조.

## 왜 쓰나

LLM 에이전트에게 개발을 맡길 때 반복되는 실패를, 프롬프트가 아니라 런타임의 장치로 막는다.

| 이런 일이 반복된다 | devFSD 의 답 |
|---|---|
| 🔁 단계마다 다음 지시를 다시 해야 한다 | 🔗 **자율 chain** — 각 스킬 본문의 `## 다음 skill` 이 다음 단계를 강제한다. 단계마다 지시할 필요가 없다 |
| 🧠 세션이 끊기면 맥락이 사라진다 | 📁 **파일이 기억한다** — 모든 산출물은 `.specops/<FID>/` 에 남는다. 세션이 끊겨도 파일만 읽고 이어간다 |
| 🙈 검증하지 않고 "다 됐다"고 말한다 | ✅ **주장은 증거로만** — verify 없이 `git commit`·`gh pr create` 하면 훅이 실행 전에 차단한다 (`.specops/` 가 있는 repo 에서) |
| 🔍 한 사람(한 리뷰어)이 모든 분야를 놓치지 않고 보기 어렵다 | 🧑‍🔬 **분야 전문가 7종** — 요구사항·화면·DB·구조·API·보안·테스트를 그 분야만 보는 별도 패스가 다시 본다. [전문가 패스](#전문가-패스) 참조 |
| 🙋 확인 요청이 너무 잦다 | 🗳️ **질문 묶음 최대 2회 + 승인 1회** — 설계가 끝나면 한 번에 승인받고 **PR 생성까지** 멈추지 않는다(만든 결과는 PR 앞에 화면·실행 출력으로 보여 준다 · 사용자가 보는 결과가 바뀐 작업은 초안 PR 로 만들고 확인을 청한다 · 머지는 자동으로 하지 않는다). 단계마다 확인하려면 `--step` 을 붙인다 |

```mermaid
flowchart LR
    A["/start · /maintain<br/>또는 자연어"] --> B["using-specops-ko<br/>신호 감지"]
    B --> C["명세 → 명확화 → 계획<br/>질문 묶음 최대 2회 · 승인 1회"]
    C --> D["분해 → TDD 구현<br/>태스크별 fresh 서브에이전트"]
    D --> E["검증 → 리뷰 → 보안·통합·성능"]
    E --> F["PR 생성 (승인에 포함)<br/>★ 머지는 사용자가"]
    classDef gate fill:#ddf4ff,stroke:#0969da,color:#0b3d91
    class C,F gate
```

### 무엇을 보장하고, 무엇을 보장하지 않나

| ✅ 보장하는 것 | ⚠️ 보장하지 않는 것 |
|---|---|
| 증거 없는 `git commit`·`gh pr create` 는 훅이 실행 전에 차단한다 (`.specops/` 가 있는 repo 에서) | 의도 위조는 막지 못한다 — 막는 것은 어휘적 위장(문자열·주석·heredoc)이고, 명령을 다른 명령의 인자나 이름 뒤에 숨기는 표기는 인식하지 않는다 |
| 구현자와 평가자는 다른 서브에이전트이고, 평가자는 Write/Edit 가 박탈된다 | 기록의 진실성은 검사하지 못한다 — 리뷰 기록이 존재하는지만 대조한다 |
| 산출물이 파일로 남아 세션이 끊겨도 이어갈 수 있다 | 토큰 비용이 든다 — 단계마다 서브에이전트를 띄워 "그냥 시키기"보다 비싸다 |
| 자동으로 지나간 결정은 PR 직전의 가정 다이제스트에 전부 나온다 (무인 모드) | Claude Code 전용이다 · 테스트할 코드가 없는 산출물(PPT·기획서)에는 맞지 않는다 |
| 분야 전문가 패스가 해당 분야의 빈칸을 따로 한 번 더 짚는다 | 전문가 패스는 지적을 늘리지만 놓친 결함이 없다고 보장하지 않는다 |

수치는 저자가 쓰는 6개 repo 의 `.specops/` 실측이다(대조군 없음 — 효과가 아니라 **비용**을 보여 주는 숫자다). FID 1건(spec → verify)의 **중앙값 약 2시간, p90 약 7.6시간**(`metrics.jsonl` 기록이 있는 48건)이고, 변경이 작아도 비용은 고정비에 가깝다([10회차 평가](docs/audit/2026-10-09-plugin-evaluation-10th.md)). 이 수치는 **속도 개선(v2.32~2.36: 승인 1회·리뷰 병렬·전문가 동시 실행) 전** 측정이다. 개선 뒤 수치는 아직 재지 않았다.

> **처음 쓴다면** → [docs/devFSD 사용 설명서.html](docs/devFSD%20사용%20설명서.html) — 설치부터 첫 실행까지 한 장으로 따라 한다(내려받아 브라우저로 연다).
>
> **도입을 검토 중이라면** → [docs/architecture.md](docs/architecture.md) — 무엇을 보장하고, **어떤 장치로** 보장하며, 무엇을 보장하지 **않는지**를 실측 수치와 함께 정리했다.
> 이 도구가 **자기 결함을 어떻게 다루는지는** [docs/audit/](docs/audit/) 의 자기 평가서에 있다.

---

## 준비물

| 준비물 | 필요 | 없으면 |
|---|---|---|
| [Claude Code](https://code.claude.com/docs) | **필수** | devFSD 는 Claude Code 전용 플러그인이다 |
| `git` | **필수** | 작업 브랜치·커밋·PR 을 만들 수 없다 |
| `jq` | **필수** | 안전장치(훅)가 에러 없이 꺼진다 — `brew install jq` |
| `python3` + `pyyaml` | 권장 | 작업 병렬 실행과 일부 게이트가 건너뛰어진다 |
| `gh` (GitHub CLI) | 선택 | PR 만들기만 직접 하면 된다 |

검증한 환경은 **macOS 와 Linux** 다. Windows 는 WSL 에서 쓴다. 상세는 [docs/adoption-notes.md](docs/adoption-notes.md).

---

## 설치

```bash
# 1) 설치
claude plugin marketplace add andyko18/devFSD
claude plugin install devfsd@devfsd

# 2) 확인
devfsd doctor 돌려줘        # 말로 요청한다 — `/` 메뉴에는 자주 쓰는 명령만 있다(아래 「말로 요청하는 기능」)
```

로컬 개발은 `claude plugin marketplace add /절대경로/devFSD`.

**순서대로 따라 하기**

1. 터미널에서 위 두 줄(`marketplace add` → `plugin install`)을 차례로 실행한다.
2. Claude Code 를 **다시 시작**한다 — 플러그인은 새 세션부터 켜진다.
3. 작업할 프로젝트 폴더에서 Claude Code 를 열고 `devfsd doctor 돌려줘` 라고 말한다.
4. 점검표의 `deps` 줄이 ✅ 이면 준비 끝이다. ⚠️ 가 나오면 표에 적힌 도구를 설치한다([준비물](#준비물)).

---

## 빠른 시작

**첫 실행 따라 하기** — 아래는 가벼운 작업 1건이 끝나기까지의 대화 모습이다.

<img src="docs/assets/first-run.svg" alt="start 명령 한 줄을 입력하면 질문 한 번과 승인 한 번을 거쳐 구현, 리뷰, 검증 뒤 PR 이 만들어지는 예시 터미널 화면" width="100%">

1. **입력** — `/start "CSV 줄 수 세기 CLI 만들어줘"` (슬래시 없이 말로 해도 된다)
2. **질문에 답** — 추천안이 같이 나온다. 모르겠으면 "추천대로" 라고 답한다.
3. **승인** — 명세를 읽고 "승인" 이라고 답한다. 고칠 곳이 있으면 말로 고쳐 달라고 한다.
4. **기다린다** — 구현·리뷰·검증은 묻지 않고 진행된다.
5. **PR 확인 후 병합** — 병합은 자동으로 하지 않는다. 직접 읽고 누른다.

**상황별 첫 명령**

```bash
/init-project 재고관리          # 새 프로젝트 — 표준 문서 14종(풀스택 기준 · 종류·선택별 7~14종) 부트스트랩 (1회)
/start-foundation "라우팅·인증"  # 공통 인프라 먼저 (선택, 1회)
/start "CSV 줄 수 세기 CLI"      # 기능 1건 구현
/maintain "auth.js 토큰 만료"    # 기존 코드 수정
/status                         # 지금 어디까지 왔나
```

자연어로 해도 된다 — "CSV 줄 수 세기 CLI 만들어줘" 처럼 쓰면 메타 스킬이 신호를 감지해 라우팅한다.

---

## 진입로

**처음이라면 이 셋이면 충분하다**

| 하고 싶은 일 | 명령 | 예 |
|---|---|---|
| 새 기능을 만든다 | `/start` | `/start "CSV 줄 수 세기 CLI 만들어줘"` |
| 있는 코드를 고친다 | `/maintain` | `/maintain "로그인 토큰 만료 버그"` |
| 몇 줄만 고친다 | `/quick-fix` | `/quick-fix "오타 수정"` |

전체 목록과 판정 규칙은 아래와 같다.

| 슬래시 | 용도 |
|---|---|
| `/init-project` | 프로젝트 초기화 — 표준 산출물 14종(풀스택 기준 · 종류·선택별 7~14종) 부트스트랩 (1회). 스택은 저장소에서 먼저 읽어 확인받고, 빈 칸만 묻는다(무엇을 만드나 → 프론트엔드 플랫폼·스택 → 백엔드 → DB → 인증·배포) |
| **`/start`** | 신규 기능 1건. 위험 신호(인증·권한 · DB 스키마 · 데이터 삭제·이관 · API 응답 형태 · 되돌릴 수 없는 외부 작업)를 스크립트가 판정해 **없으면 기본 경로**(spec 1장 승인 → 주 세션 직접 구현 → 스펙·코드 리뷰 + 보안 스캔 동시 1회 → 검증 1회 → PR), 가벼운 신호(인증·권한 · DB 스키마 · API 계약)면 **기본 경로 안에서 단계를 켜고**(유지보수 분석 문서 · 결정만 적은 계획 · 그 신호의 전문가 1종), 무거운 신호(데이터 삭제·이관 · 되돌릴 수 없는 외부 작업 · 결제·개인정보 · 파일 삭제·배포)거나 태스크 4개 이상이면 **풀 경로**(설계 문서·plan 리뷰·전문가 검토·게이트 3종)로 가고 어느 쪽인지 1줄로 알린다. `--full` 은 무조건 풀 |
| **`/maintain`** | 기존 코드 수정. 같은 판정 — 기본 경로는 spec 1장에 현재 동작과 "기존 동작 유지" 수용 기준(`AC-R-1`)을 받고, 풀 경로는 영향 분석을 먼저 한다 |
| **`/quick-fix`** | 몇 줄짜리 수정 — 명세·분해 문서 없이 테스트 실행 + 코드 리뷰 1회. 크기 상한과 고위험 신호를 커밋 때 훅이 판정하고, 넘으면 `/maintain` 으로 간다 |
| `/test` | 테스트를 돌리고 **실패하면 자동으로 고쳐 다시 돌린 뒤 결과를 알린다** — `전체`·`바뀐것`·`<FID>`(수용 기준 대조표 포함) 범위. 명령마다 통과·실패·흔들림(다시 돌려 통과)·환경으로 나누고, 실패 발췌·Playwright trace, `--url` 로 떠 있는 화면의 접근성(axe)까지 본다. 고치는 길은 실행기가 정한다 — 작은 수정은 `/quick-fix` 절차(코드 리뷰·범위 상한·커밋), 크거나 위험하거나 같은 실패가 되풀이되면 유지보수 경로(승인 게이트에서 멈춘다). 테스트·의존성은 고치지 않고 · 최대 3회. `--no-fix` 면 실행·보고만. 결과는 커밋 해시와 함께 `.specops/…/test-runs/` 에 쌓인다. **커밋 게이트 증거는 아니다**(커밋 전 검증은 lifecycle verify) |
| `/start-foundation` | 공통부(라우팅·인증·레이아웃·공통 스키마) 먼저 개발 (1회) |
| `/start-all` | `requirements.md` FR 표 전체 일괄 구현 (무인 변형 `start-all-auto` 는 말로 요청 — 가역 게이트 자동 통과, batch PR만 확인). 갈래 자동 고르기는 적용하지 않는다(종전 풀 경로) |
| `/design-screen(s)` · `/design-interface(s)` | lifecycle 밖 화면·인터페이스 단발 설계 · `--review` 면 브라우저에서 화면 요소에 댓글을 달아 고친다(내 컴퓨터 안에서만) |

**갈래 자동 고르기**: `/start`·`/maintain` 과 자연어 진입("X 만들어줘"·"Y 고쳐줘")은 같은 스크립트 판정(`scripts/basic-path.sh route`)을 거친다 — 모델이 "가벼워 보인다"로 고르지 않는다. 애매하면 풀이고, `--step` 을 붙여도 풀이다. 실측(20261112 · 기계 시간): 기본 경로 42분(원인 조사 15분 포함)·12분, 풀 경로 149~157분 — 표본은 기본 2건이고 자동 분기·승격의 실제 주행은 아직 재지 않았다.

**풀 경로의 기본 동작**: `/start`·`/maintain` 과 자연어 진입은 질문을 최대 2회 묶음으로 받고 intent·설계·스펙·화면·IF·답변을 **한 번에 승인**받은 뒤 PR 생성까지 멈추지 않는다 — 승인 묶음이 PR 생성을 싣는다(머지는 자동으로 하지 않는다 · 예전처럼 PR 앞에서 묻게 하려면 `.specops/config.yaml` 에 `pr_gate: ask`)(비가역·보안 Critical/High·plan 리뷰 Critical·NEEDS_DISCUSSION 은 그대로 멈춘다). 지금까지처럼 단계마다 확인하려면 `--step` 을 붙인다 — 예: `/start --step CSV 줄 수 세기 CLI`. `/start-all` 도 같다 — 질문은 체인 전·Phase 1 끝 묶음 2회, 승인은 설계 승인(2.5-E) 1회(`/start-all --step` 은 지금처럼). `/start-foundation` 도 같다(공통부 — 결정 원장에 스택이 없으면 스택 질문은 묶음에서 묻는다 · `/start-foundation --step` 은 지금처럼).

**어느 걸 고를까**

```
새 프로젝트?  → /init-project → (필요 시) /start-foundation → /start-all 또는 기능마다 /start
기존 코드를 고치나?
  ├─ 아니오 (새 산출물) → /start        (가벼운지 무거운지는 자동 — 무조건 풀: --full)
  └─ 예   (수정·제거)   → /maintain     (위와 같다 · 몇 줄짜리: /quick-fix)
```

> `/quick-fix`·`--full`·`-auto` 는 슬래시로만 진입한다. 자연어 "가볍게 해줘"·"알아서 다 해줘"로 갈래·무인을 추론하지 않는다 — 기본/풀은 스크립트 판정이다. `--step` 은 "단계마다 확인받고 진행해" 라고 말해도 켜진다.
> 무인(`/start-all-auto`)은 사람의 확인만 줄인다 — 분석 산출물·회귀 AC·리뷰·verify 는 그대로고, 되돌릴 수 없는 작업·치명 결함·보안 Critical/High 에서는 멈춘다. 자동으로 지나간 것은 PR 직전의 가정 다이제스트에 전부 나온다.

**공통부 · 일괄 진입 주의**

- `/start-all` 전 UI/BE/풀스택은 `.specops/memory/foundation-manifest.md` 필수 (Phase 0 HARD — 없으면 재사용 게이트가 침묵 SKIP)
- foundation 브랜치는 main 머지 후에 `/start-all` (`check-foundation-merged`)
- foundation IF 는 `foundation-baseline`, UI 셸은 `foundation-shell` 마커 — Phase 2.5 는 마커 밖만 건드린다
- `/start-all` 의 `queue.md` 는 `init-batch-queue.sh --classify` 가 기계 작성한다 (재개 시 재사용)
- `[공통]` FR 은 `/start-all` 에서 SKIP — 구현은 `/start-foundation` 담당

---

## 안전장치

"다 됐습니다" 라는 말은 믿지 않는다. **테스트를 실제로 돌려 통과한 기록**이 있어야 커밋과 PR 이 열린다.

<img src="docs/assets/gate.svg" alt="위 차선은 검증 없이 커밋해 빨간 차단기에 막히고, 아래 차선은 VERIFY: PASS 기록이 켜진 뒤 차단기가 열려 커밋이 저장소까지 가는 움직이는 그림" width="100%">

- **막는 것** — 검증 없이 하는 `git commit` · `gh pr create`. 실행되기 **전에** 멈춘다.
- **여는 것** — 테스트 러너가 실제로 출력한 `VERIFY: PASS`. 자기보고로는 열리지 않는다.
- **막혔다면** — 고장이 아니라 정상 동작이다. 검증을 돌린 뒤 다시 커밋한다.
- **적용 범위** — `.specops/` 폴더가 있는 저장소에서만 동작한다. 없는 저장소는 건드리지 않는다.

규칙 전체(R-1~R-6)·면제 조건은 [거버넌스 엔진](#거버넌스-엔진), 막지 못하는 것은 [무엇을 보장하고, 무엇을 보장하지 않나](#무엇을-보장하고-무엇을-보장하지-않나)에 있다.

---

## 산출물

작업하면서 만든 문서는 전부 프로젝트의 `.specops/` 폴더에 파일로 남는다. 세션이 끊겨도 이 파일을 읽고 이어 간다 — 어디까지 했는지는 `/status` 로 본다.

FID 포맷은 `YYYYMMDD-kebab-slug`.

```
.specops/
├── memory/                  api-spec.md · data-model.md · foundation-manifest.md · learnings.jsonl
├── freelog.md               lifecycle 밖 자유작업 기록
└── <FID>/
    ├── spec.md · acceptance-criteria.md · clarifications.md · plan.md · tasks.md
    ├── current-state.md · impact-analysis.md      (유지보수 진입 시)
    ├── dispatch/ · reviews/ · evidence.md
    ├── session-progress.md                        (재개용)
    └── friction-log.jsonl                         (거버넌스 위반 기록)
```

---

## 막혔을 때

| 증상 | 조치 |
|---|---|
| 커밋이 막혔다 | 고장이 아니다 — [안전장치](#안전장치)가 동작한 것이다. 검증을 돌린 뒤 다시 커밋한다 |
| 질문이 어렵다 | "추천대로" 라고 답한다. 추천안과 근거가 같이 나온다 |
| 중간에 창을 닫았다 | 같은 폴더에서 다시 열고 `/status` — 파일을 읽고 이어 간다 |
| 생각보다 오래 걸린다 | 무거운 작업은 단계가 많다. 몇 줄 수정이면 `/quick-fix` 를 쓴다 |
| `/` 메뉴에 명령이 없다 | 일부 기능은 말로 요청한다 — [말로 요청하는 기능](#말로-요청하는-기능--메뉴에-없음) |
| commit 이 verify 누락으로 deny | 정상(R-1). verify 실행 후 재시도. 불가피하면 `SPECOPS_GOVERNANCE_BYPASS=1 SPECOPS_BYPASS_BY=user SPECOPS_BYPASS_REASON='<사유>'` |
| `file_counts FAIL` | `validate-structure.sh --update-baseline` |
| `version_sync` · `readme_counts FAIL` | README 헤더/footer 버전, 자산 구조 카운트가 실측과 불일치 |
| `chain_consistency FAIL` | `chain.yaml` · SKILL.md `## 다음 skill` · 메타 스킬 목록 세 곳 동기 수정 |
| 어디까지 했는지 모름 | `/status` · 환경 이상은 doctor("devfsd doctor 돌려줘") |

---

## 한 장 요약

```
설치      claude plugin marketplace add andyko18/devFSD
          claude plugin install devfsd@devfsd        → Claude Code 재시작
확인      "devfsd doctor 돌려줘"

새 기능   /start "만들 것 한 줄"
고치기    /maintain "고칠 것 한 줄"        몇 줄이면 /quick-fix
현황      /status
테스트    /test  (전체 · 바뀐것 · <FID>)

내가 할 일   ① 질문에 답 (최대 2번)  ② 승인 (1번)  ③ PR 병합
막혔을 때    커밋 차단 = 정상 → 검증 후 다시 · 모르겠으면 "추천대로"
```

---

## 더 알아보기

여기부터는 동작 원리와 세부 규칙이다. 쓰기만 할 것이라면 위까지만 읽어도 된다.

| 궁금한 것 | 절 |
|---|---|
| 단계가 어떻게 이어지나 | [Lifecycle](#lifecycle) |
| 분야별 검토는 누가 하나 | [전문가 패스](#전문가-패스) |
| 훅이 무엇을 막나 | [거버넌스 엔진](#거버넌스-엔진) |
| 어떤 모델을 쓰나 | [모델 · effort 운용](#모델--effort-운용) |
| 도입 전에 알 것 | [알아둘 것](#알아둘-것) |
| 메뉴에 없는 기능 | [말로 요청하는 기능](#말로-요청하는-기능--메뉴에-없음) · [운영 슬래시](#운영-슬래시) |
| 저장소 구성 · 기여 | [자산 구조](#자산-구조) · [개발 · 테스트](#개발--테스트) |

---

## Lifecycle

```mermaid
flowchart TD
    IN["/start 기능 · /maintain 대상 · 자연어"] --> META["using-specops-ko (메타)<br/>신호 감지 → 신규 / 유지보수"]
    META -- 유지보수 --> ANA["analyzing-ko (분석)<br/>current-state.md · impact-analysis.md"]
    META -- 신규 --> SPEC
    ANA --> SPEC["specifying-ko (명세)<br/>spec.md · acceptance-criteria.md<br/>화면 설계 · 인터페이스 설계"]
    SPEC --> REQUI["req·ui 전문가<br/>(해당할 때만)"]
    REQUI --> CLA["clarifying-ko (명확화)<br/>clarifications.md"]
    CLA --> APP["승인 묶음 (1회)<br/>intent · 설계 · spec · 화면 · IF · 답"]:::gate
    APP --> PLAN["planning-ko (계획)<br/>plan.md"]
    PLAN --> EXP["DB·구조·API·보안·테스트 전문가(해당할 때만)<br/>∥ plan-reviewer-ko 1회차 (2회차는 Critical 일 때만)"]
    EXP --> DEC["decomposing-ko (분해)<br/>tasks.md + YAML DAG"]
    DEC --> IMP["implementing-ko (구현)<br/>태스크별 fresh dispatch · DAG 병렬<br/>Phase B spec-reviewer-ko · Phase C code-reviewer-ko"]
    IMP --> VER["verifying-evidence-ko (검증)<br/>evidence.md"]
    VER --> SEC["게이트 사전 판정 → security-review-ko → integration-test-ko → performance-test-ko<br/>해당 표면 없으면 skill 을 부르지 않고 SKIP 기록"]
    SEC --> PR["데모 → PR 생성 (승인에 포함)<br/>머지는 사용자가 → finishing-a-development-branch-ko"]:::gate
    classDef gate fill:#ddf4ff,stroke:#0969da,color:#0b3d91
```

사람이 개입하는 곳은 질문 묶음(최대 2회)·승인 묶음(1회)·머지다(무인 `/start-all-auto` 와 `--step` 은 PR 앞에서도 묻는다). `--step` 이면 단계마다 확인한다.

**전체 흐름에서 그래도 멈추는 곳**

- 비가역 작업(`irreversible`·NEEDS_APPROVAL)
- 보안 Critical/High
- plan-reviewer Critical
- B/C 한도 초과 뒤 남은 Critical
- NEEDS_DISCUSSION
- 실행 환경 없는 게이트
- FID 10태스크 이상 분할
- verify 재시도 뒤 남은 실패
- 머지(PR 생성은 승인에 들어 있다 — 무인 `/start-all-auto`·`--step` 은 PR 앞에서도 묻는다)


**질문은 설계에서, 개발은 묻지 않고** — 구현부터 PR 직전까지는 사용자에게 묻지 않는다(만든 결과는 PR 앞에서 보여 준다 — 사용자가 보는 결과가 바뀌었으면 초안 PR 로 만들고 확인을 청한다). 실 DB 적재·외부 API 호출처럼 미리 알 수 있는 작업은 구현 시작 전에 **한 번에** 승인받고, 리뷰 지적은 승인받은 계약(AC·spec) 안이면 고치고 밖이면 다음 작업으로 넘긴다. 묻지 않고 정한 것은 전부 `.specops/<FID>/dev-decisions.md` 에 남아 PR 생성 직전 끝 보고에 한 번에 보인다(넘긴 것은 PR 본문에도 실린다). 그래도 멈추는 것은 예상 못 한 비가역 작업 · 재시도 뒤에도 남은 치명 결함 · 리뷰어가 절충 선택을 요구한 경우뿐이다 — `skills/implementing-ko/dev-autonomy.md`.

**Generator ↔ Evaluator 분리** — 구현체(`implementer-ko`)와 평가자(`spec-reviewer-ko` · `code-reviewer-ko`)를 다른 서브에이전트로 나눠 자기평가 편향을 막는다. Evaluator 는 `role: evaluator` 로 Write/Edit 가 박탈된다. 기본 `review_mode: end-loaded` (FID 단위 B×1 + C×1), 레거시는 `per-task`.

---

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

**측정의 한계** — 실제 하류 프로젝트의 계획·명세 2건 × 3회, 결함 없는 대조군 3회, 에이전트 본문만 주입해 잰 소표본이다. DB 는 시간 초과 1회를 빼 5회 분모이고, 대조군은 결함을 채워 보강한 뒤 2/3 통과했다. 수치의 출처는 `CHANGELOG.md` 의 각 전문가 항목이다.

---

## 거버넌스 엔진

훅이 규칙을 강제한다. **PreToolUse** 는 위반 도구 실행을 차단하고, **PostToolUse·Stop** 은 `friction-log.jsonl` 에 기록한다. **SessionStart** 는 메타 스킬 주입 + session-progress rehydrate 를 담당하며, 조립 순서 계약은 `anchor → reconcile → batch-resume → 메타 본문 → rehydrate` 다 (행동 지시 블록이 앞). `batch-resume` 는 조건부 — `ACTIVE` 마커가 남은 미완 batch 가 있을 때만 주입된다.

```mermaid
flowchart LR
    C["git commit · gh pr create"] --> H{"PreToolUse 훅<br/>R-1 · R-2"}
    H -- "면제 4종" --> OK["실행"]
    H -- "verify 실행 증거<br/>VERIFY: PASS" --> OK
    H -- "증거 없음" --> DENY["실행 전 차단 (deny)"]
    OK --> POST["PostToolUse 감사 기록<br/>friction-log.jsonl"]
```

| Rule | 감지 조건 | 동작 |
|---|---|---|
| R-1 | `git commit` 전 verify 미호출 | 사전 차단 + 감사 |
| R-2 | `gh pr create` 전 verify 미호출 | 사전 차단 + 감사 |
| R-3 | 스킬 호출 전 "Using …" 선언 부재 | 감사 |
| R-4 | 성공 주장 + 테스트 러너 미실행 | 감사 (Stop) |
| R-5 | spec/plan 수정 + Advisor 협의 기록 누락 | 감사 (Stop) |
| R-6 | verify 후 gbrain-append 부재 | **비활성** (manual-only 설계) |

**실행-근거 gate** — verify 면제는 자기보고만으로 열리지 않는다. transcript 의 `tool_use ↔ tool_result` 를 join 해 러너가 실제로 `VERIFY: PASS` 를 출력했는지 확인한다.

**면제 4종** — `SPECOPS_GOVERNANCE_BYPASS=1`(+`SPECOPS_BYPASS_REASON` 필수 · 누가 정했는지는 `SPECOPS_BYPASS_BY=user|agent`) · docs/design-only 변경 · `.specops/` 부재(미사용 repo) · 판정 불가(fail-open).

---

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

---

## 알아둘 것

도입 전에 읽어 두면 시행착오가 줄어드는 사실 4가지다. 전체(필요한 도구 · 소요 · 적용 범위 · 저장소에 생기는 변화 · 끄는 법 · 로컬 산출물 · 설계 한 화면 · 프라이버시 · 업그레이드·삭제)는 **[docs/adoption-notes.md](docs/adoption-notes.md)** 에 있다.

- **`jq` 가 없으면 훅이 전면 fail-open** — 에러 없이 R-1~R-5 차단·감사가 꺼진다. 설치 직후 doctor(말로 요청)의 `deps` 항목으로 확인한다.
- **기본 설치(`user` 범위)는 모든 repo 의 세션 시작에 메타 스킬을 주입한다** — 일부 repo 에서만 쓰려면 `claude plugin install devfsd@devfsd --scope project`(또는 `local`)로 설치한다.
- **산출물은 기본적으로 로컬이다** — `intent.md` 만 커밋되고 spec·plan·evidence·리뷰는 저장소에 올라가지 않아 PR 리뷰어가 볼 수 없다.
- **풀 경로는 구현 구간을 새 세션에서 돌린다** — `/start`·`/maintain` 은 태스크 분해 뒤 구현~성능 게이트를 대화 맥락이 빈 자식 세션(`claude -p`)에 맡기고 결과만 받아 PR 게이트로 간다(사용자 동작 없음 · 진행은 `bash scripts/split-session.sh status <FID>`). 자식은 사용자의 권한 설정을 그대로 따르고 권한 건너뛰기 옵션은 쓰지 않는다 — 기본 권한 모드가 auto 가 아니면 나누지 않고 종전대로 한 세션에서 한다. 끄기: `--no-split` · `.specops/config.yaml` 의 `session_split.enabled: false`. `/basic`·`/quick-fix`·`/start-all` 은 나누지 않는다.
- **작업을 마치면 다음 작업은 새 세션에서 하라고 1줄 알린다** — PR 을 만든 뒤 끝 보고 마지막 줄에 지금 대화 크기와 함께(`SESSION-NEXT:`). `/start`·`/maintain` 을 이미 작업을 끝낸 대화에서 다시 시작하면 시작할 때도 1줄 알린다(새 세션의 첫 작업에는 알리지 않는다). 둘 다 묻지도 막지도 않는다 — 같은 대화에서 이어 가면 커진 대화를 호출마다 다시 읽는다(하류 실측: 비용의 약 51%). 끄기: `.specops/config.yaml` 의 `session_split.warn_context_tokens: 0`.
- **한 건에 걸리는 시간** — FID 1건(spec → verify) 중앙값 약 2시간, p90 약 7.6시간 — **속도 개선(v2.32~2.36: 승인 1회·리뷰 병렬·전문가 동시 실행) 전** 측정이다. 개선 뒤 수치는 아직 재지 않았다.

---

## 말로 요청하는 기능 (`/` 메뉴에 없음)

`/` 메뉴에는 자주 쓰는 명령만 둔다. 아래 기능은 메뉴에 없고 `/이름` 으로 입력해도 실행되지 않는다 — 말로 요청하면 Claude 가 실행한다.

| 기능 | 이렇게 말한다 | 용도 |
|---|---|---|
| `brainstorming` | "브레인스토밍 하자" | (선택) 구현 전 아이디어 탐색 |
| `doctor` | "devfsd doctor 돌려줘" | 설치·환경 건강 진단 10항목 (read-only) |
| `security-scan` | "보안 스캔 돌려줘" | 온디맨드 SAST + DAST (`--self-config` 로 자기 번들 적대감사) |
| `improve-arch` | "아키텍처 개선점 분석해줘" | deep module 기준 split/merge 권고 |
| `promote` | "이 자유작업을 lifecycle 로 승격해줘" | 자유작업 mini-FID 를 lifecycle 로 승격 |
| `statusline-install` | "devfsd 상태줄 설치해줘" | HUD 상태줄 등록 |
| `log` | "이 인사이트 기록해줘" | 자유작업 인사이트 즉석 기록 |
| `start-all-auto` | "start-all 을 무인으로 돌려줘" | `/start-all` 의 무인 변형 |
| `e2e-test` · `release` | "e2e 테스트 돌려줘" · "릴리즈 해줘" | **플러그인 개발자 전용** — lifecycle 9단계 fixture 완주 검증(수동 · 토큰 비용 · 임시 저장소에 파일 생성) · 릴리즈 자동화(플러그인 저장소에서만) |

---

## 운영 슬래시

| 슬래시 | 용도 |
|---|---|
| `/basic` | 기본 경로를 직접 지정(`/start`·`/maintain` 이 자동으로 고르는 그 경로). 진행 중 위험 신호가 나오면 만든 spec·코드를 들고 풀 경로로 올라간다 |
| `/status` | 진행 중 FID 의 단계·아티팩트 현황 (내장 `/status` 와 겹치면 `/devfsd:status`) |
| `/design-overview` | 설계 문서를 읽기 전용 HTML 한 장으로 — 구성도·프로세스 흐름·ERD 그림, 추적표, 미확정/가정 목록 (`--check` 로 낡음 확인 · 설계가 끝나는 지점마다 자동으로 다시 만든다) |
| `/gbrain` | 세션 인사이트 조회 (즉석 기록 `log` 는 말로 요청) |
| `/feedback` | 쓰다 겪은 불편을 플러그인 저장소에 알린다 — 초안을 보여 주고 확인받은 뒤 GitHub 이슈로 올린다. `--summary` 는 사용 요약(숫자만)을 붙인다. 공개 저장소라 작업 이름·경로·코드·요청 문장은 자동으로 붙지 않는다 |
| `/evolve` | 쓰는 동안 자동으로 모인 devFSD 자체 결함 목록. devFSD 스크립트의 오류는 **익명으로 자동 전송**된다 — 보내는 것은 스크립트 경로 · 오류 종류 · 줄 번호 · devFSD 버전 · 운영체제 다섯뿐이고(프로젝트 이름·코드·오류 문구·대화는 보내지 않으며 서버는 IP 를 저장하지 않는다), 첫 세션에서 한 번 알린 뒤부터 보낸다. 끄기는 `/evolve report off` 또는 `DO_NOT_TRACK=1`. 플러그인을 관리하는 사람은 `/evolve on <devFSD 저장소>` 로 자동 수정을 켠다 — 재현 테스트와 전체 스위트를 통과한 수정만 PR 로 올리고 병합은 하지 않는다(기본 꺼짐 · 건당 $5 · 하루 2건) |
| `/devfsd-gauge on` · `off` · `scene` | 계기판 켜기 · 끄기 · 배경 고르기(`scene 자동` 날마다 바뀜 · `scene 해안`·`숲`·`들판`·`사막` 고정 — 다음 세션에도 남는다 · 모드는 버튼으로만 바꾼다 · 인자 없이 치면 지금 상태·안 보이는 이유 진단·쓰는 법을 알린다 · 그릴 수 없는 세션에서 `on` 은 켰다고 하지 않고 이유를 말한다) — 입력창 바로 위 띠 (`commands/` 가 아니라 계기판 mod 가 등록) |

**계기판** — devFSD 관할 repo(`.specops/` 가 있는 폴더와 그 worktree)에서 세션을 열면 입력창 바로 위에 계기판이 자동으로 뜬다(세션 도중 `/init-project`·`/start` 가 `.specops/` 를 만들면 그 자리에서 뜬다). 그림을 그리는 화면(데스크톱 앱 등)에서는 왼쪽에 `devFSD (모델 effort)` · **지금 상태**(한 줄) · 도는 명령과 종류·작업 이름(`/start · 신규 기능 · <작업>` 한 줄 — 길면 끝을 `…` 로 줄인다) · **상태 이름**(짧은 이름과 색 — 자율주행 중 초록 · 수동 작업 중 파랑 · 승인 대기·답변 대기·실패 빨강 · 일시 멈춤·재검증 필요 호박 · 완료 파랑 · 대기 회색) · 버튼 셋, 오른쪽에 그림이 놓인다. 그림은 **모드 둘**을 버튼(`전기차 모드` · `내연기관 모드`)으로 바꾼다 — 고른 모드는 다음 세션에도 남는다. **전기차 모드(기본)** 는 리얼리티 장면이다 — 차 뒤 조금 높은 시점에서 본 탁 트인 길이다(3차선 한 방향 길의 가운데 차선 · 같은 방향으로 가는 앞차와 옆 차선 차, 코드로 그린 일러스트). 배경은 **날마다 바뀐다** — 해안도로(바다·먼 산) → 숲길 → 들판과 먼 산 → 별 하늘 사막길 순으로 현지 날짜마다 하나씩이고, `/devfsd-gauge scene 숲` 처럼 고정할 수 있다(`scene 자동` 으로 되돌린다): 파란 경로 띠 위에 남은 단계 점이 있고 달리는 동안 차선 점선이 다가온다 — 승인을 기다리면 경로가 빨강이 되고 승인 톨게이트 앞에서 브레이크등을 깜빡이며 서며, 수동 작업은 경로 없이 달린다. 하늘은 이 컴퓨터의 현지 시각을 따른다 — 아침(05~10시) 노을빛 · 낮(10~17시) 파란 하늘 · 저녁(17~20시) 노을과 가로등 · 밤(20~05시) 별·달과 가로등이고, 경로 띠·단계·경고 빨강은 때와 무관하게 같다(그림은 하루에 네 번만 바뀐다). 달리는 중에만 차선이 움직이고(동작 줄이기 설정이면 멈춘다) 5h·7d 한도는 두 모드 모두 그림 옆 글자로 보인다. 칸이 넉넉하면(60칸 이상) 그림을 **칸 전체에 깔고** 차(내연기관은 회전계)를 **가운데**에 두고 네 귀퉁이에 글자를 겹친다 — 왼쪽 위(가운데 그림 앞에서 멈추며 긴 줄은 `…`) 상태 · 큰 단계 이름 · 안내 한 줄, 왼쪽 아래 `? 도움말` `↗ 관제판` `× 숨기기`, 오른쪽 위 모델 · effort 와 한도, 오른쪽 아래 `⚡ 전기차` `⛽ 내연기관` `🌉 리얼리티` 스위치. 이때 **내연기관 모드**는 자동차 계기반이다: 회전계 바늘이 지금 단계를 가리키고(승인 · 머지 자리는 빨간 레드존), 경고등이 `승인`(빨강 깜빡임) · `재검증`(호박) · `실패`(빨강)를 알린다. 칸이 좁으면(60칸 미만) **같은 어두운 장면을 세로로 쌓는다** — 상태 · 큰 단계 이름 · 안내, 모델, 한도와 초기화까지 남은 시간, 버튼과 `⚡ 전기차` · `⛽ 내연기관` · `🌉 리얼리티` 스위치, 모드의 그림(작게 가운데) 순서다. 칸 높이가 15줄보다 낮으면 그림은 뺀다(버튼이 잘리지 않게). **자율주행과 수동 작업** — devFSD 작업이 도는 중이면 초록 `자율주행 중`(핸들이 돌고, 전기차 모드는 무지개 경로 띠)이고, devFSD 작업이 아닌데 AI 가 일하고 있으면(작업 없음 · 지난 작업 · 끝난 작업 · 직접 수정 기록) 파랑 `수동 작업 중`(핸들이 멈춰 있고, 경로·단계 없이 차만 달리며 내연기관은 바늘이 오르내린다 · 곁에 경과 시간과 도는 백그라운드 작업)이다. 경과 시간은 대화 턴이 열려 있으면 **그 턴의 시작**부터, 턴이 끝나고 백그라운드 작업만 남았으면 **큰 글자가 가리키는 작업**(가장 최근에 시작한 것)의 시작부터 센다 — 세션 시작부터 세지 않는다. 턴이 끝날 때마다 엔진이 알려 주는 진행 중 작업 목록(Stop 훅의 `background_tasks`)과 맞춰, 종료 알림 없이 사라진 작업은 빼고 Agent 호출 없이 도는 작업(SendMessage 로 이어 간 에이전트 · Workflow · 서브에이전트가 띄운 명령)과 시간 초과로 백그라운드에 옮겨진 명령은 넣는다 — 목록으로 들어온 작업의 시계는 처음 안 때부터다. 판정 표는 `docs/gauge-state-matrix.md`. 단계는 일하는 중(대화 턴·백그라운드 작업)이면 5초마다 진행 기록을 다시 읽어 따라간다 — 구현 구간을 분리된 자식 세션이 돌리는 동안에도 단계가 움직인다. 끝맺음 기록 뒤에 검증·자유작업 기록이 더 쌓여도 끝난 작업이고, 디버깅·조회 같은 보조 skill 은 `자율주행 중` 으로 바꾸지 않는다(단계 skill 과 일을 시작하는 명령만 바꾼다). 멈춘 작업이 있는 세션의 일반 요청은 그 작업을 이어 가는 말로 읽되, 그 턴이 devFSD 신호 없이 코드만 고쳤으면 `수동 작업 중` 으로 바로잡고 고친 파일을 자유작업 기록에 남긴다(코드를 고치지 않는 단계는 첫 편집에서 바로, 그 밖은 턴 끝에). 이번 대화 턴도 따진다 — 새로 시킨 일에 devFSD skill 을 아직 안 불렀으면 끝나지 않은 작업 기록이 남아 있어도 `수동 작업 중` 이고, devFSD skill 을 부른 턴(`/start` 직후 첫 기록 전 포함)이나 멈춰 있던 devFSD 작업(승인·답변 대기)을 이어 가는 턴은 `자율주행 중` 이다. `자율주행 중` 은 **이 세션에서 움직인 작업**에만 쓴다 — 작업 기록이 새로 남았거나 devFSD skill 을 부른 경우다. 어제 하다 만 작업이 남아 있어도 무관한 일은 `수동 작업 중` 이고, 그 작업을 말로만 이어 가면 첫 기록이 남기 전까지도 `수동 작업 중` 이다(관제판의 단계는 그대로 보인다). 터미널에는 그림 요소가 없어 글자 세 줄로 그린다(상태와 버튼 · 단계 점 · 모델·한도·비용). 버튼은 `? 도움말`(옆 패널에 지금 할 일 한 줄과 명령어 사용법) · `↗ 관제판` · `× 계기판 숨기기` — 도움말·관제판 버튼은 창이 없으면 열고 떠 있으면 닫는다(관제판은 세션 시작 때 자동으로 열려 있으니 첫 누름은 닫기다)(그 세션만 — 다음 세션에는 다시 뜬다 · 다시 켜기 `/devfsd-gauge on`)이고 앞의 기호에만 색을 입혀 누를 수 있음을 알린다. 관제판이 쓰는 것과 같은 상태(진행 기록을 모으는 모듈이 채운다)를 읽어 그리기만 하고 어떤 호출도 막거나 바꾸지 않는다. 빨강(승인 대기·답변 대기·실패)은 **이 세션에서 실제로 움직인 lifecycle 작업**에만 켠다 — 단계가 없는 직접 수정 기록이나 이 세션이 건드리지 않은 작업은 `대기 · 최근 <작업>` 으로 조용히 둔다. 세션을 열 때 마지막 기록이 3일 넘게 지난 작업은 **지난 작업**으로 본다 — 무관한 일을 하는 동안에도 `자율주행 중` 으로 바뀌지 않고, 관제판도 `최근 <작업>` 한 줄만 보인다. 그 작업에 새 기록이 남거나 devFSD skill 을 부르면 다시 지금 작업이 된다. **흐름을 벗어나 커밋한 작업**(마지막 단계 기록 뒤에 커밋이 있고 검증 통과·끝맺음이 없으며 커밋 뒤 5분이 지남)은 **중단**으로 본다 — 계기판은 `대기 · 최근 <작업>`, 관제판은 `최근 <작업> · 중단` 에 흐린 단계 막대다. 관제판도 일반 요청을 처리하는 중이면 `수동 작업 중` 이라고 쓰고 devFSD 작업은 `최근` 으로 낮춘다. 세션을 열 때 기록 파일을 못 읽으면 기준을 저장하지 않고 다음 갱신에서 다시 잡는다. 검증이 낡았으면(STALE·PARTIAL) 계기의 `검증` 눈금이 호박색으로 남고, 작업 중에는 `자율주행 중 · 재검증 필요` 로 알린다. 승인·답변 대기는 메인 턴이 닫혀 있고 도는 작업이 없을 때로 판정하고, 승인 대기인지는 단계 기록에서 추정한 것이라 틀릴 수 있다. Claude Code 2.1.309 이상(mod 지원)에서 동작하고, mod API 는 early access 다.

**관제판** — 세션 시작 때 자동으로 열리는 관제판은 패널을 main → devFSD → Advisor → agents → log 순으로 한 칸에 쌓고, 패널 사이는 연결선 대신 빈 줄로 나눈다. gate 패널은 설정 `panels` 에 `gate` 를 적을 때만 나타난다. 종전 ARCHITECT 패널은 Advisor 로 이름이 바뀌었고 설정 `architectLabel` 로 다른 이름을 줄 수 있다. 맨 위 헤더는 한 줄 요약(상태·현재 단계·검증·BG)이고 그 아래에 오로라 선이 흐른다.

**명령별 devFSD 칸** — 관제판의 devFSD 칸은 어느 명령이 도는가에 맞춰 달라진다. 머리줄에 명령 이름과 고유 색(`/init-project` 보라 · `/start-foundation` 파랑 · `/start-all` 주황 · `/start` 초록 · `/maintain` 노랑 · `/quick-fix` 청록), 그 아래에 진행 막대와 퍼센트, 단계를 선으로 이은 명령 흐름(지난 구간 `━━` · 남은 구간 `┄┄` · 지금 단계는 색을 채운 칸)이 온다. `/init-project` 는 작업이 생기기 전에도 초기화 여덟 단계와 단계별 소요를 보이고, `/start-all` 은 묶음 흐름(준비 → FR 명세 → 계획 리뷰 → 통합 설계 → 구현 → 통합 → PR)과 FR 목록·지금 FR 의 단계를, `/maintain` 은 기존 동작 보존(회귀 기준) 줄을, `/quick-fix` 는 범위 상한과 판정을, 풀 경로는 계획이 도는 동안 계획 안쪽 단계(초안·전문가·리뷰·확정)를 보인다. 다른 칸(main · Advisor · agents · log)은 그대로다. 명령을 판정할 수 없으면 종전 구성으로 그린다. 실제 작업 없이 보려면 `/devfsd demo`(부를 때마다 다음 명령 · `/devfsd demo start-all` 처럼 골라 보기 · `/devfsd demo off` 로 끄기) — 예시 수치로 그린다.

---

## 자산 구조

```
devFSD/
├── .claude-plugin/     plugin.json · marketplace.json
├── commands/           슬래시 진입로 27건
├── hooks/              SessionStart · PreToolUse · PostToolUse · Stop · Notification
│                       + rules.jsonl(규칙) · chain.yaml(chain edge 단일 SoT)
├── skills/             flat: skills/<name>/SKILL.md × 26
│                       layer 1 메타 · layer 2 Engine(lifecycle) · layer 3 E2E (원칙 5종은 docs/harness-principles.md)
├── agents/             ← 16건  implementer · req-designer · ui-designer · db-designer · arch-designer · api-designer · security-designer · test-designer · spec-reviewer · code-reviewer · plan-reviewer
│                              design-reviewer · comprehension-reviewer · red-team · blue-team · auditor
├── templates/          ← 44건 (lifecycle 23 + /init-project 산출 14 + 기타 7)
├── scripts/            doctor · release · gbrain · security-scan · dag/ · tests/ · _internal/
├── docs/               설계 노트 · 갭 분석 · upstream drift log · audit/(자기 평가·제안 스냅샷) · adoption-notes(도입 전 알아둘 것 상세) · assets/(히어로·설명 그림 SVG)
└── CLAUDE.md · DESIGN.md · CONTRIBUTING.md · CHANGELOG.md
```

내부 규약 상세(chain SoT · 분기 마커 · design-first 대칭)는 [CLAUDE.md](CLAUDE.md), 거버넌스 훅 상세는 [hooks/CLAUDE.md](hooks/CLAUDE.md) · frontmatter 필수 필드는 [skills/CLAUDE.md](skills/CLAUDE.md) · 테스트 명령 상세는 [scripts/tests/CLAUDE.md](scripts/tests/CLAUDE.md), 설계 근거·한계·규모 실측은 [docs/architecture.md](docs/architecture.md) 참조.

---

## 개발 · 테스트

> **clone 마다 1회**: `bash scripts/_internal/install-git-hooks.sh` — pre-commit(구조 검증 ~5s) + pre-push(전체 테스트 ~330s) 게이트 설치.

```bash
bash scripts/tests/run-all.sh                    # 전체 (릴리즈 pre-flight 게이트와 동일)
bash scripts/_internal/validate-structure.sh     # 구조 무결성
bash scripts/tests/governance/test-rules.sh      # 거버넌스 R-1~R-6
bash scripts/tests/dag/test-parse-dag.sh         # DAG 파서
bash scripts/tests/llm-eval/run-evals.sh         # LLM smoke (수동, 토큰 비용)
```

### 릴리즈 주기

- **대상은 행동 변경뿐이다** — `skills/`·`commands/`·`agents/`·`hooks/`·`templates/`·`scripts/`(테스트 제외)의 동작이 바뀐 것. 테스트·문서·주석·CHANGELOG 만 바뀐 PR 은 `[Unreleased]` 에 두고 릴리즈하지 않는다(판정 기준은 거버넌스 훅의 플러그인 런타임 예외와 같다 — `CLAUDE.md` `## 거버넌스 엔진`).
- **발행 시점은 사용자가 정한다** — 주기 상한은 두지 않는다. 훅이 정상 커밋·PR 을 막거나 설치본이 깨지는 오류는 즉시 패치 릴리즈.
- **발행은 `scripts/release.sh`(사용자 승인)로 한다.** 현재 브랜치에 같은 이름 upstream 이 없으면(main 을 다른 worktree 가 쥔 경우의 임시 브랜치·detached) worktree 모드로 `HEAD:main` 을 올린다 — origin/main 위 `CHANGELOG.md` 변경만 허용. pre-flight 의 전체 스위트는 같은 커밋 트리의 로컬 통과 기록이나 원격 CI(`run-all`·`run-all-macos`) 통과가 있으면 다시 돌리지 않는다(끄기: `SPECOPS_FORCE_FULL=1`).

최신 자기 평가는 [docs/audit/](docs/audit/) 에 있다.

---

## 라이선스

**MIT** — [LICENSE](LICENSE). `Copyright (c) 2026 andyko18`.

관제판(hooks/console.tsx 등)은 [Claude Flightdeck](https://github.com/scasella/claude-flightdeck) v0.6.0 (MIT) 을 이식했다 — NOTICE·LICENSE-flightdeck 참조.

---

*초기화: 2026-04-21 · v1.0.0 릴리즈: 2026-04-26 · **최신: v5.45.0 (2026-12-25)** · Claude Code 전용*
