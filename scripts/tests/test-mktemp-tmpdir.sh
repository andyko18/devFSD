#!/usr/bin/env bash
# specops-ko · 임시 파일이 TMPDIR 을 따르는지 검증 (20261210-sandbox-mktemp)
#   macOS 의 `mktemp`·`mktemp -d` 는 템플릿 없이 부르면 TMPDIR 을 무시하고 /var/folders/... 에 만든다(macOS 26 실측).
#   Claude Code 샌드박스는 그 폴더 쓰기를 막고 TMPDIR 로 쓸 곳을 알려 주므로, 템플릿 없는 호출은 샌드박스에서
#   첫 단계(`basic-path.sh start` → `session-progress-append.sh`)부터 rc=1 로 멈췄다(plugin eval 실측).
#   M1 = 플러그인 런타임 코드(scripts·hooks, 테스트 제외)에 템플릿 없는 mktemp 가 없다
#   M2 = 템플릿 없는 mktemp 를 거부하는 가짜 mktemp 아래에서 session-progress-append 가 기록을 남긴다
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "$0")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }

# ── M1: 정적 — 템플릿 없는 mktemp 호출 0건 ─────────────────────────────
#   주석 줄은 뺀다. `mktemp` 뒤에 (선택 `-d` 다음) 곧바로 `)`·`2>`·`||`·`;`·줄끝이 오면 템플릿이 없는 호출이다.
bare=$(cd "$PLUGIN" && git grep -n -E '(^|[^A-Za-z_-])mktemp( +-d)?( *\)| +2>| *\|\||;|$)' -- scripts hooks ':!scripts/tests' ':!*.md' 2>/dev/null \
  | grep -v -E '^[^:]+:[0-9]+:[[:space:]]*#')
[ -z "$bare" ] && ok "M1 런타임 코드에 템플릿 없는 mktemp 없음" || nope "M1 템플릿 없는 mktemp" "$(printf '%s' "$bare" | head -5)"

# ── M2: 동작 — 템플릿 없는 mktemp 가 실패하는 환경에서도 기록된다 ─────────
TD=$(mktemp -d "${TMPDIR:-/tmp}/specops-test.XXXXXX"); trap 'rm -rf "$TD"' EXIT
REAL_MKTEMP=$(command -v mktemp)
mkdir -p "$TD/bin" "$TD/tmp" "$TD/repo/.specops"
cat > "$TD/bin/mktemp" <<SHIM
#!/usr/bin/env bash
# 템플릿(마지막 인자에 XXX)이 없으면 샌드박스처럼 거부한다
for a in "\$@"; do case "\$a" in *XXX*) exec "$REAL_MKTEMP" "\$@" ;; esac; done
echo "mktemp: Operation not permitted (shim — 템플릿 없음)" >&2; exit 1
SHIM
chmod +x "$TD/bin/mktemp"
printf '# Session Progress\n' > "$TD/repo/.specops/session-progress.md"
out=$(cd "$TD/repo" && PATH="$TD/bin:$PATH" TMPDIR="$TD/tmp" bash "$PLUGIN/scripts/session-progress-append.sh" 20261210-mktemp-probe /specify 완료 "probe" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && grep -q '20261210-mktemp-probe' "$TD/repo/.specops/session-progress.md" && ! grep -q 'Operation not permitted' <<<"$out"; then
  ok "M2 템플릿 없는 mktemp 거부 환경에서 session-progress-append 성공"
else
  nope "M2 session-progress-append" "rc=$rc out=$(printf '%s' "$out" | head -3)"
fi

finish
