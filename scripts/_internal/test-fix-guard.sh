#!/usr/bin/env bash
# test-fix-guard.sh — /test 자동 수정이 고친 범위를 기계로 판정한다 (20261206)
#
# 사용: test-fix-guard.sh snapshot     — 지금 작업 트리를 기준점으로 남긴다 (보통 test-run.sh --fix-round 0 이 부른다)
#       test-fix-guard.sh settle       — 첫 테스트 실행 뒤 기준점을 옮기고 그 실행이 만든·바꾼 파일을 산출물로 적어 판정에서 뺀다 (test-run.sh 가 부른다)
#       test-fix-guard.sh check       — 기준점 이후 바뀐 파일을 나누어 보이고 자동 수정을 계속해도 되는지 판정한다
# 출력(check 마지막 두 줄):
#   FIX-GUARD: OK (구현 <n>개 · <m>줄 · 문서 <d>개)                   rc 0
#   FIX-GUARD: STOP (<사유>) + FIX-GUARD-NEXT: maintain|report        rc 1 — 자동 수정을 멈춘다
#     maintain = 크거나 위험한 수정이라 유지보수 경로(승인 게이트)로 넘긴다 · report = 손대면 안 되는 것을 고쳤다 — 사용자에게 보고만
#   그 위에 파일마다 `  <구현|테스트|문서|설정> <경로> (+추가 -삭제)` 한 줄
# rc: 0 OK · 1 STOP · 2 사용법·기준점 없음·git 아님·작업 트리를 못 읽음 (호출자는 0 이 아니면 전부 멈춘다)
#
# report (고치면 안 되는 것을 고쳤다):
#   - 테스트 파일·테스트 설정·스냅숏·픽스처, config 의 test.commands 가 부르는 래퍼 스크립트 — 테스트를 고쳐 통과시키지 않는다
#   - `.specops/config.yaml`·`.specops/local-env` — 무엇을 어떻게 돌릴지를 바꾸면 판정이 무의미하다
#   - 의존성·빌드 설정 · 파일 삭제 · 바이너리 · 실행 권한(모드) 변경
# maintain (크거나 위험하다):
#   - 고위험 신호(quick-fix 와 같은 정의 — risk-profile.sh: 인증·마이그레이션·공개 API·결제·개인정보·배포·파일 삭제 + 스키마·화면/인터페이스 문서)
#   - 구현 파일 TEST_FIX_MAX_FILES(기본 5)개 · TEST_FIX_MAX_LINES(기본 200)줄 초과 — 루프 전체 누적. 근거가 얇은 기본값이다
# 기준점은 `<git-dir>/devfsd-test-fix-base` — 작업 트리에 파일을 만들지 않는다. 실 인덱스·작업 트리는 바꾸지 않는다.
# 한계: .gitignore 된 파일은 보지 않는다(만들어도 모른다) · 추적 안 하는 파일의 내용을 객체 저장소에 쓴다(git stash 와 같다) ·
#   git 필터(LFS 등)가 돈다 · 첫 실행이 바꾼 파일(산출물)은 그 뒤 누가 고쳐도 보지 않는다.
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MAX_FILES="${TEST_FIX_MAX_FILES:-5}"; case "$MAX_FILES" in ''|*[!0-9]*) MAX_FILES=5 ;; esac
MAX_LINES="${TEST_FIX_MAX_LINES:-200}"; case "$MAX_LINES" in ''|*[!0-9]*) MAX_LINES=200 ;; esac
PROTECTED=".specops/config.yaml .specops/local-env"

top=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "test-fix-guard: git 저장소가 아니다" >&2; exit 2; }
gd=$(git rev-parse --absolute-git-dir 2>/dev/null) || exit 2
BASEF="$gd/devfsd-test-fix-base"; ARTF="$gd/devfsd-test-fix-artifacts"
_git() { git -C "$top" -c core.quotePath=false "$@"; }
unverify() { sed 's/VERIFY:/VERIFY(원문):/g'; }

# 작업 트리 전체를 트리 객체로 — 실 인덱스를 복사한 임시 인덱스에 add -A. 실패하면 rc 1(부분 트리를 내지 않는다)
_tree() {
  local idx ridx t
  idx=$(mktemp "${TMPDIR:-/tmp}/tfg-idx.XXXXXX") || return 1
  ridx=$(_git rev-parse --git-path index); case "$ridx" in /*) ;; *) ridx="$top/$ridx" ;; esac
  # -p 로 시각을 지킨다 — git 은 파일 시각이 인덱스 시각보다 앞서면 내용을 다시 읽지 않는다. 새 시각으로 복사하면 커밋 직후 같은 초에
  #   들어온 같은 크기의 수정을 놓친다(20261224).
  if [ -f "$ridx" ]; then cp -p "$ridx" "$idx"; else rm -f "$idx"; fi   # 인덱스가 없으면(첫 커밋 전) 빈 인덱스에서 시작
  GIT_INDEX_FILE="$idx" _git add -A -- . ':(exclude).specops' >/dev/null 2>&1 || { rm -f "$idx"; return 1; }
  t=$(GIT_INDEX_FILE="$idx" _git write-tree 2>/dev/null); rm -f "$idx"
  [ -n "$t" ] || return 1
  printf '%s' "$t"
}

_protected_sums() {
  local p
  for p in $PROTECTED; do
    if [ -f "$top/$p" ]; then printf '%s %s\n' "$(git hash-object "$top/$p")" "$p"; else printf 'none %s\n' "$p"; fi
  done
}

# config 의 test.commands 가 부르는 저장소 안 스크립트(`bash scripts/x.sh`) — 래퍼를 고치면 테스트를 고친 것이다
_wrapper_scripts() {
  [ -f "$HERE/test-run-lib.sh" ] || return 0
  ( TR_PLUGIN=$(cd "$HERE/../.." && pwd); export TR_PLUGIN
    # shellcheck source=/dev/null
    . "$HERE/test-run-lib.sh"; cd "$top" && { tr_cfg .specops/config.yaml commands; tr_cfg .specops/config.yaml command; } ) 2>/dev/null \
    | grep -oE '(^|[[:space:]&])bash[[:space:]]+[A-Za-z0-9_./-]+\.sh' | awk '{ print $NF }'
}

_is_test() {
  case "$1" in
    tests/*|test/*|Tests/*|__tests__/*|spec/*|e2e/*|cypress/*|testdata/*|fixtures/*|__mocks__/*|__snapshots__/*|.maestro/*) return 0 ;;
    */tests/*|*/test/*|*/Tests/*|*/__tests__/*|*/spec/*|*/e2e/*|*/cypress/*|*/testdata/*|*/fixtures/*|*/__mocks__/*|*/__snapshots__/*) return 0 ;;
  esac
  case "${1##*/}" in
    test_*.py|tests.py|conftest.py|*_test.*|*_spec.*|*.test.*|*.spec.*|*.e2e.*|*Test.*|*Tests.*|*.snap) return 0 ;;
    test.sh|test-*.sh|test_*.sh|run-tests*|run_tests*) return 0 ;;
    jest.config.*|jest.setup.*|setupTests.*|vitest.config.*|vitest.setup.*|playwright.config.*|cypress.config.*) return 0 ;;
    pytest.ini|tox.ini|.mocharc*|karma.conf.*|phpunit.xml*|.rspec) return 0 ;;
  esac
  printf '%s\n' "$WRAPPERS" | grep -qxF -- "$1"
}
_is_build_cfg() {
  case "${1##*/}" in
    package.json|package-lock.json|pnpm-lock.yaml|yarn.lock|pyproject.toml|requirements*.txt|Pipfile*|poetry.lock|uv.lock|setup.cfg|setup.py) return 0 ;;
    build.gradle*|settings.gradle*|gradle.properties|pom.xml|go.mod|go.sum|Cargo.toml|Cargo.lock|*.csproj|Gemfile*|composer.json|composer.lock) return 0 ;;
  esac
  return 1
}

# 첫 실행이 만든 산출물(settle 이 적은 목록)은 판정에서 뺀다 — 줄의 마지막 탭 칸이 경로다
_drop_artifacts() { awk -F'\t' -v f="$ARTF" 'BEGIN { while ((getline l < f) > 0) a[l] = 1 } NF && !($NF in a)'; }
stop() { printf 'FIX-GUARD: STOP (%s)\nFIX-GUARD-NEXT: %s\n' "$1" "$2" | unverify; exit 1; }

case "${1:-}" in
  snapshot)
    t=$(_tree) || { echo "test-fix-guard: 작업 트리를 읽지 못했다" >&2; exit 2; }
    { printf '%s\n' "$t"; _protected_sums; } > "$BASEF" || exit 2
    : > "$ARTF" || exit 2
    echo "FIX-GUARD: SNAPSHOT (${t:0:12})"; exit 0 ;;
  settle)
    # 첫 테스트 실행 뒤(아직 아무도 안 고쳤다) — 테스트가 만든·바꾼 파일(커버리지·리포트·캐시)을 산출물로 적고 기준점을 옮긴다.
    #   이 파일들은 다음 회차의 실행이 또 바꾸므로 판정에서 뺀다. 판을 바꾸는 파일(PROTECTED)은 산출물로 치지 않는다
    old=$(head -n 1 "$BASEF" 2>/dev/null); [ -n "$old" ] || { echo "test-fix-guard: 기준점이 없다 — 먼저 snapshot" >&2; exit 2; }
    t=$(_tree) || { echo "test-fix-guard: 작업 트리를 읽지 못했다" >&2; exit 2; }
    _git diff --name-only --no-renames "$old" "$t" > "$ARTF" || exit 2
    { printf '%s\n' "$t"; _protected_sums; } > "$BASEF" || exit 2
    echo "FIX-GUARD: SETTLED (산출물 $(grep -c . "$ARTF")개)"; exit 0 ;;
  check) ;;
  *) sed -n '4,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac

base=$(head -n 1 "$BASEF" 2>/dev/null)
[ -n "$base" ] || { echo "test-fix-guard: 기준점이 없다 — 먼저 snapshot" >&2; exit 2; }
now=$(_tree) || { echo "test-fix-guard: 작업 트리를 읽지 못했다" >&2; exit 2; }
# shellcheck source=/dev/null
. "$HERE/file-class.sh" 2>/dev/null || stop "판정 불가 — file-class.sh 를 읽을 수 없다" report
# shellcheck source=/dev/null
. "$HERE/risk-profile.sh" 2>/dev/null || stop "판정 불가 — risk-profile.sh 를 읽을 수 없다" report

# 판을 바꾸는 파일 — 무엇을 어떻게 돌릴지
changed_prot=$(diff <(tail -n +2 "$BASEF") <(_protected_sums) 2>/dev/null | awk '/^>/ { print $3 }' | tr '\n' ' ')
[ -z "${changed_prot// /}" ] || stop "테스트 실행 설정을 고쳤다(${changed_prot% }) — 무엇을 돌릴지 바꾸면 판정이 무의미하다" report

WRAPPERS=$(_wrapper_scripts)
raw=$(_git diff --raw --no-renames "$base" "$now") || stop "판정 불가 — git diff 실패" report
raw=$(printf '%s\n' "$raw" | _drop_artifacts)
[ -n "$raw" ] || { echo "FIX-GUARD: OK (바뀐 파일 없음)"; exit 0; }
modes=$(printf '%s\n' "$raw" | awk '$1 != ":000000" && $2 != "000000" && $1 != ":" $2 { sub(/^[^\t]*\t/, ""); print }' | head -n 3 | tr '\n' ' ')
deleted=$(printf '%s\n' "$raw" | awk -F'\t' '$1 ~ / D$/ { print $2 }' | head -n 3 | tr '\n' ' ')
numstat=$(_git diff --numstat --no-renames "$base" "$now") || stop "판정 불가 — git diff 실패" report
numstat=$(printf '%s\n' "$numstat" | _drop_artifacts)

prc=1; (cd "$top" && fc::is_plugin_repo) && prc=0   # 플러그인 저장소면 skill·command 본문은 문서가 아니라 런타임이다
files=0; lines=0; docs=0; impl=""; all=""; why=""
while IFS=$'\t' read -r add del path; do
  [ -n "$path" ] || continue
  case "$path" in '"'*) why="${why:-경로를 해석할 수 없다(${path})}"; continue ;; esac
  all="${all}${path}"$'\n'
  if _is_test "$path"; then kind=테스트; why="${why:-테스트 파일·테스트 설정을 고쳤다(${path}) — 테스트를 고쳐 통과시키지 않는다}"
  elif _is_build_cfg "$path"; then kind=설정; why="${why:-의존성·빌드 설정을 고쳤다(${path}) — 사용자가 정할 일이다}"
  elif fc::is_doc "$path" "$prc"; then kind=문서; docs=$((docs + 1))
  else
    kind=구현
    if [ "$add" = "-" ] || [ "$del" = "-" ]; then why="${why:-바이너리 파일을 고쳤다(${path})}"
    else files=$((files + 1)); lines=$((lines + add + del)); impl="${impl}${path}"$'\n'; fi
  fi
  printf '  %s %s (+%s -%s)\n' "$kind" "$path" "$add" "$del" | unverify
done <<< "$numstat"

[ -z "$deleted" ] || why="${why:-파일을 지웠다(${deleted% })}"
[ -z "$modes" ] || why="${why:-실행 권한(모드)을 바꿨다(${modes% })}"
[ -z "$why" ] || stop "$why" report

sig=""
printf '%s' "$all" | grep -qE '(^|/)screens/|(^|/)api-spec[^/]*\.md$|(^|/)data-model\.md$' && sig="${sig} ui_if"
printf '%s' "$all" | grep -qiE '(^|/)schema\.[a-z0-9]+$|\.prisma$|\.sql$' && sig="${sig} schema"
if [ -n "$impl" ]; then
  corpus=$(printf '%s' "$impl" | tr '\n' '\0' | xargs -0 git -C "$top" -c core.quotePath=false diff --no-renames -U0 "$base" "$now" --) \
    || stop "판정 불가 — 변경 내용을 읽지 못했다" report
  corpus=$(printf '%s\n' "$corpus" | grep -E '^[+-]' | grep -vE '^(\+\+\+|---) ' || true)
  for s in $(rp::detect_strict_signals "$corpus" "$impl"); do
    case "$s" in auth|db_migration|public_api|payment_pii|infra|destructive_fs) sig="${sig} ${s}" ;; esac
  done
fi
[ -z "${sig// /}" ] || stop "고위험 신호:${sig} — 자동으로 고치지 않고 유지보수 경로로 넘긴다" maintain
[ "$files" -le "$MAX_FILES" ] || stop "구현 파일 ${files}개 (자동 수정 상한 ${MAX_FILES}개)" maintain
[ "$lines" -le "$MAX_LINES" ] || stop "변경 ${lines}줄 (자동 수정 상한 ${MAX_LINES}줄 · 테스트·문서 제외)" maintain
echo "FIX-GUARD: OK (구현 ${files}개 · ${lines}줄 · 문서 ${docs}개)"
