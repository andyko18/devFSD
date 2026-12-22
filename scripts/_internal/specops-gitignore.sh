#!/usr/bin/env bash
# library-only — `.specops/.gitignore` 규칙의 단일 소스 (20261223).
#   쓰는 곳: /init-project(phases-artifacts.sh — 만들기·병합) · session-progress-append.sh(관할을 처음 연 저장소에 만들기).
#   종전엔 init 만 만들어, init 없이 /start 로 연 저장소는 FID 산출물이 기능 커밋에 섞이고 session-progress.md.bak 이 남았다(20261223 실주행).

# `.specops/.gitignore` 규칙 본문 — 새 프로젝트는 이대로 쓰고, 기존 파일에는 빠진 규칙만 보충한다.
#   정책: memory/ · session-progress.md · <FID>/intent.md 는 commit, 그 밖의 FID 산출물은 ignore.
#   intent.md 예외(20261008): 의도 문서는 PR 리뷰어·제품 오너가 볼 수 있어야 하고 git 이력이 곧 감사 추적이다
#   (Anthropic AI-native SDLC playbook 의 intent.md 규약 — 버전 관리되는 공유 위치).
#   git 은 **무시된 디렉토리 안의 파일을 다시 포함할 수 없다** — 그래서 디렉토리(`…-*/`)가 아니라 내용(`…-*/*`)을 무시한다.
#   로컬 상태 파일(20261009): 훅이 쓰는 pending-capture 는 프롬프트 캡처라 `git add -A` 한 번에 커밋되면 안 된다.
#   자유작업 기록 freework-ledger.jsonl·넘길 일 freework-carry.jsonl(20261217)도 요청 문장을 담는 로컬 상태다 — pending-capture 는 옛 저장소 정리용으로 남긴다.
#   freelog.md 는 넣지 않았다 — 자유작업 **기록물**이라 커밋 여부는 프로젝트가 정한다.
_specops_gitignore_template() {
  cat <<'EOF'
# specops-ko 정책: memory/ · session-progress.md · <FID>/intent.md 는 commit, 그 밖의 FID 산출물은 ignore
# FID 컨벤션: YYYYMMDD-slug (8자리 날짜 + dash). 일반 디렉토리 false positive 차단.
# 디렉토리가 아니라 내용을 무시한다 — 무시된 디렉토리 안의 파일은 `!` 로 되살릴 수 없다.
[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-*/*
![0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-*/intent.md
# 설계 통합 뷰 — .md 에서 생성되는 읽기 전용 파일(/design-overview). 원본이 아니라 커밋하지 않는다.
design-overview.html
# 로컬 상태 — 훅·스크립트가 쓰는 파일(프롬프트 캡처·우회 기록·백업·init 중간 파일). 커밋하지 않는다.
pending-capture.jsonl
freework-ledger.jsonl
freework-carry.jsonl
redact-failures.log
friction-log.jsonl
*.bak
*.lock.d/
*.lock
*.lock.reap/
local-env
.init-*
# 일괄 실행(/start-all)의 진행 표지·큐·촬영본 — 커밋되면 머지 뒤에도 끝난 batch 가 "미완" 으로 읽힌다.
batch-*/
EOF
}

# `.specops/.gitignore` 를 만들거나 **병합**한다 — 통째로 다시 쓰지 않는다.
#   종전엔 실행마다 `cat >` 로 덮어써, 하류가 직접 넣은 규칙(batch-*/ · *.bak 등 — 실물 4곳 중 2곳)이
#   `--resume` 한 번에 사라졌다(20261009 재현). 기존 파일에는 두 가지만 한다:
#   ① 구 규칙(FID 디렉토리 통째 무시)을 **제자리에서** 새 규칙으로 바꾼다 — 디렉토리가 무시되면 intent.md 예외가
#      듣지 않는다. 제자리인 이유는 뒤에 오는 사용자 규칙과의 순서를 지키기 위해서다.
#   ② 본문의 규칙 중 파일에 없는 줄만 보충한다(완전 일치 비교 — 재실행해도 늘지 않는다).
_specops_gitignore_sync() {
  local gi=".specops/.gitignore" fid='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-*'
  if [ ! -f "$gi" ]; then
    _specops_gitignore_template > "$gi"
    return
  fi
  local has_new=0 has_neg=0
  grep -qxF -- "${fid}/*" "$gi" && has_new=1
  grep -qxF -- "!${fid}/intent.md" "$gi" && has_neg=1
  if grep -qxF -- "${fid}/" "$gi"; then
    LEG="${fid}/" NEW="${fid}/*" NEG="!${fid}/intent.md" HAS_NEW="$has_new" HAS_NEG="$has_neg" \
    LEGC="# specops-ko 정책: memory/ 와 session-progress.md 는 commit, FID 디렉토리는 ignore" \
    NEWC="# specops-ko 정책: memory/ · session-progress.md · <FID>/intent.md 는 commit, 그 밖의 FID 산출물은 ignore" \
    awk '
      $0 == ENVIRON["LEGC"] { print ENVIRON["NEWC"]; next }
      $0 == ENVIRON["LEG"] {
        if (!done) {
          if (ENVIRON["HAS_NEW"] != "1") print ENVIRON["NEW"]
          if (ENVIRON["HAS_NEW"] != "1" && ENVIRON["HAS_NEG"] != "1") print ENVIRON["NEG"]
          done = 1
        }
        next
      }
      { print }
    ' "$gi" > "${gi}.tmp" && mv "${gi}.tmp" "$gi"
  fi
  # ② 빠진 규칙을 **파일 맨 위에** 보충한다 — 뒤에 오는 규칙이 이기므로 사용자 규칙이 항상 우선한다.
  #    끝에 붙이면 보충한 `*.bak` 이 사용자의 `!keep.bak` 을 뒤집는다(독립 리뷰 재현).
  #    예외는 intent.md 예외 줄이다: 내용 무시 규칙 **뒤**에 있어야 들으므로, 그 규칙이 이미 파일에 있으면 바로 뒤에 끼운다.
  local line supp="" added=0 neg="!${fid}/intent.md"
  if grep -qxF -- "${fid}/*" "$gi" && ! grep -qxF -- "$neg" "$gi"; then
    NEW="${fid}/*" NEG="$neg" awk '
      { print }
      $0 == ENVIRON["NEW"] && !done { print ENVIRON["NEG"]; done = 1 }
    ' "$gi" > "${gi}.tmp" && mv "${gi}.tmp" "$gi" && added=$((added + 1))
  fi
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    grep -qxF -- "$line" "$gi" && continue
    supp="${supp}${line}
"
    added=$((added + 1))
  done <<EOF
$(_specops_gitignore_template)
EOF
  if [ -n "$supp" ]; then
    { printf '# specops-ko 가 보충한 규칙 (/init-project) — 아래에 오는 규칙이 우선한다\n%s\n' "$supp"; cat "$gi"; } \
      > "${gi}.tmp" && mv "${gi}.tmp" "$gi"
  fi
  [ "$added" -eq 0 ] || echo "→ .specops/.gitignore 기존 규칙 보존 · 빠진 규칙 ${added}줄 보충"
}

# 관할을 **방금 처음 연** 저장소에만 만든다 — 이미 쓰던 저장소의 커밋 정책은 바꾸지 않는다.
#   진행 기록이 아직 없을 때 부른다(session-progress-append.sh). 아래면 아무것도 하지 않는다:
#   규칙 파일이 이미 있다 · symlink · git 작업 트리가 아니다 · .specops 에 추적 파일이 있다 · .specops 가 통째로 무시된다.
_specops_gitignore_if_new() {
  local gi=".specops/.gitignore"
  [ -d ".specops" ] && [ ! -L ".specops" ] && [ ! -e "$gi" ] && [ ! -L "$gi" ] || return 0
  [ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || return 0
  [ -z "$(git ls-files -- .specops 2>/dev/null | head -1)" ] || return 0
  git check-ignore -q -- .specops/session-progress.md 2>/dev/null && return 0
  _specops_gitignore_template > "$gi" 2>/dev/null || return 0
}
