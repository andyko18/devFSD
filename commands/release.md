---
name: release
user-invocable: false
description: devFSD 플러그인 릴리즈 자동화 — bash scripts/release.sh <semver> 실행 · 사용자가 명시적으로 요청할 때만 호출한다.
triggers:
  - "/release"
mode: ask
specops_version: 5.29.2
specops_layer: Lifecycle-Tool
reference_upstream: specops-ko 독자 추가
---

# /release — 릴리즈 자동화

## 사용법

```
/release <X.Y.Z>
```

## 동작

`bash scripts/release.sh <X.Y.Z>` 를 실행해 다음을 수행한다:

1. **사전 검증**: semver 형식 + 워킹트리 클린 + 태그 중복 + **버전 단조성**(현재 plugin.json 버전 이하 거부)
2. **pre-flight**: 같은 커밋 트리가 이미 전체 스위트를 통과했으면(로컬 통과 기록 또는 원격 CI 의 `run-all`) 다시 돌리지 않는다. 아니면 `scripts/tests/run-all.sh` 전체 스위트를 돌려 PASS 를 확인한다(`SPECOPS_FORCE_FULL=1` 은 통과 근거를 모두 무시하고 로컬에서 돈다)
3. **CHANGELOG**: `[Unreleased]` 섹션을 버전·날짜 헤딩으로 변환 + compare 링크 갱신 (멱등 — 이미 존재 시 skip)
4. **README**: 버전 배지 `(vOLD)` → `(vNEW)` + footer 최신 스탬프 갱신
5. **footer**: 직전 태그 이후 본문이 바뀐 `commands/*.md`·`skills/*/SKILL.md`·`agents/*.md` 의 frontmatter `specops_version` 을 새 버전으로 올리고, `commands/*.md` footer 를 frontmatter 에 맞춘다
6. **manifest**: `.claude-plugin/plugin.json` + `marketplace.json` 버전 bump + marketplace description 토큰 갱신
7. **post-flight**: `validate-structure.sh` 재실행 (FAIL 시 trap 롤백)
8. **git**: `chore: release vX.Y.Z` 커밋 + annotated tag 생성
9. **원격 발행 (자동)**: origin 존재 시 `git push` + 태그 push, gh CLI 설치 시 `gh release create`(CHANGELOG 본문을 노트로) 까지 **자동 수행**

> **주의**: 로컬 커밋에서 멈추지 않는다 — origin·gh 가 있으면 **자동으로 원격 push + GitHub Release 발행**까지 진행된다. origin 부재(테스트 임시 repo 등) 시에만 push/release 를 graceful skip 하고 수동 명령(`git push && git push --tags`)을 안내한다.

## 예행 연습

```
/release <X.Y.Z> --dry-run
```

파일·git 은 바꾸지 않고 예정 작업 목록을 출력한다. 단 사전 검증은 그대로 돈다 — 통과 기록이 없으면 전체 스위트(`run-all.sh`)를 실행하므로 몇 분 걸린다.

## 환경변수 (테스트용)

| 변수 | 효과 |
|---|---|
| `RELEASE_PREFLIGHT_CMD=true` | pre/post-flight skip (PASS) |
| `RELEASE_PREFLIGHT_CMD=false` | pre/post-flight FAIL (abort 트리거) |
| `RELEASE_PLUGIN_ROOT=/tmp/fixture` | 파일 루트 오버라이드 |

## 참조

- `skills/release-ko/SKILL.md` — 스킬 문서
- `scripts/release.sh` — 핵심 구현

---

*specops-ko v5.29.2 · 2026-06-08 · /release command*
