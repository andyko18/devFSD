#!/usr/bin/env bash
# 문서 명령 조각 검사 (20261223) — 명령·스킬·에이전트 문서에 적힌 대로 실행하면 깨지는 곳을 잡는다.
#
# 왜 필요한가: 20261222 점검에서 "문서대로 하면 깨지는 곳" 27건이 나왔는데 스위트는 전부 통과했다 —
#   스위트는 스크립트를 보고, 문서 속 조각은 아무도 실행해 보지 않았다. 이 스위트가 실제 문서 전체를 검사기로 돌리고(S1),
#   검사기가 각 종류를 정말 잡는지 픽스처로 잠근다(S2~).
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-convention)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
C="$PLUGIN/scripts/_internal/check-doc-snippets.py"
command -v python3 >/dev/null 2>&1 || { skip "python3 없음 — 문서 조각 검사 생략"; finish; exit $?; }

# ── S1 실제 문서 전체 ──
out=$(python3 -I "$C" "$PLUGIN" 2>&1); rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '^DOC-SNIPPETS: OK' \
  && ok "S1 ★ 이 저장소의 명령·스킬·에이전트 문서 — 깨지는 조각 0건" \
  || nope "S1 ★ 문서에 깨지는 조각이 있다" "$(printf '%s' "$out" | head -8)"

# ── 픽스처: 최소 플러그인 루트 ──
TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
mkdir -p "$TD/commands" "$TD/skills/x-ko" "$TD/agents" "$TD/scripts/_internal" "$TD/scripts/dag"
printf '#!/usr/bin/env bash\ncase "$1" in --dry-run) ;; esac\n' > "$TD/scripts/real.sh"
: > "$TD/scripts/dag/parse-dag.sh"
_doc() { printf '%s\n' "$@" > "$TD/commands/a.md"; }
_chk() { out=$(python3 -I "$C" "$TD" 2>&1); rc=$?; }
_hit() { [ "$rc" = 1 ] && printf '%s' "$out" | grep -qF -- "$2" && ok "$1" || nope "$1" "rc=$rc $(printf '%s' "$out" | head -3)"; }

_doc '# a' '```bash' 'bash "${CLAUDE_PLUGIN_ROOT}"/scripts/real.sh <FID> --dry-run' 'x=$(echo <low|medium|high>)' '```'
_chk; [ "$rc" = 0 ] && ok "S2 깨끗한 문서 → 0 · <자리표시자>(파이프 든 것 포함)는 문법 오류로 보지 않는다" || nope "S2" "$out"

_doc '```bash' 'if [ -f x ]; then' 'echo y' '```'
_chk; _hit "S3 ★ 닫히지 않은 if → syntax" '[syntax] commands/a.md:1'

_doc '실행: `bash "${CLAUDE_PLUGIN_ROOT}"/scripts/gone.sh <FID>`'
_chk; _hit "S4 ★ 없는 스크립트 호출 → script (블록 밖 인라인도 본다)" '없는 스크립트를 부른다: scripts/gone.sh'

_doc '`bash scripts/real.sh --force`'
_chk; _hit "S5 ★ 스크립트에 없는 옵션 → flag" 'scripts/real.sh 에 없는 옵션: --force'

_doc '```bash' 'n=$(grep -c foo "$f" 2>/dev/null || echo 0)' '```'
_chk; _hit "S6.a 함정 — grep -c || echo 0" 'grep-c-echo0'
_doc '`bash "${CLAUDE_PLUGIN_ROOT}"/scripts/dag/parse-dag.sh`'
_chk; _hit "S6.b 함정 — source 용 라이브러리를 bash 로 실행" 'bash-on-lib'
_doc '```bash' 'git add a.md b.md c.md 2>/dev/null' '```'
_chk; _hit "S6.c 함정 — 여러 파일 git add 의 오류 버리기" 'git-add-multi-devnull'
_doc '```bash' 'for m in .specops/batch-*/ACTIVE; do echo "$m"; done' '```'
_chk; _hit "S6.d 함정 — 가드 없는 glob 루프" 'for-glob-unguarded'
_doc '```bash' 'x "$(cat <<EOF' 'a' 'EOF' ')"' '```'
_chk; _hit "S6.e 함정 — \$( ) 안 heredoc" 'cat-heredoc-in-subst'

# 스킬 하위 문서·에이전트 문서도 본다
rm -f "$TD/commands/a.md"; printf '`bash scripts/gone2.sh`\n' > "$TD/skills/x-ko/sub.md"; printf '`bash scripts/gone3.sh`\n' > "$TD/agents/r.md"
_chk; [ "$rc" = 1 ] && printf '%s' "$out" | grep -qF 'skills/x-ko/sub.md:1' && printf '%s' "$out" | grep -qF 'agents/r.md:1' \
  && ok "S7 스킬 보조 문서·에이전트 문서도 검사 대상" || nope "S7" "$out"
rm -f "$TD/skills/x-ko/sub.md" "$TD/agents/r.md"

# 예외 목록 — 종류·문서·글자가 모두 맞을 때만 뺀다
_doc '예시: `bash scripts/gone.sh` 같은 래퍼' '`bash scripts/gone4.sh`'
printf '# 사유\nscript commands/a.md gone.sh` 같은 래퍼\n' > "$TD/scripts/_internal/.doc-snippet-allow"
_chk; [ "$rc" = 1 ] && ! printf '%s' "$out" | grep -qF 'gone.sh' && printf '%s' "$out" | grep -qF 'gone4.sh' \
  && ok "S8 ★ 예외는 적힌 그 줄만 뺀다 — 같은 문서의 다른 줄은 그대로 잡는다" || nope "S8" "$out"
printf 'trap commands/a.md gone.sh\n' > "$TD/scripts/_internal/.doc-snippet-allow"
_chk; printf '%s' "$out" | grep -qF '없는 스크립트를 부른다: scripts/gone.sh' && ok "S8.b 종류가 다른 예외는 듣지 않는다" || nope "S8.b" "$out"
rm -f "$TD/scripts/_internal/.doc-snippet-allow"

python3 -I "$C" "$TD/없음" >/dev/null 2>&1; r1=$?; python3 -I "$C" a b >/dev/null 2>&1; r2=$?
[ "$r1" = 2 ] && [ "$r2" = 2 ] && ok "S9 플러그인 루트 아님·인자 과다 → rc 2" || nope "S9" "$r1/$r2"

# 예외 목록의 줄마다 실제로 쓰이고 있는가 — 죽은 예외가 쌓이면 진짜 결함을 가린다
AL="$PLUGIN/scripts/_internal/.doc-snippet-allow"; dead=""
while IFS= read -r line; do
  case "$line" in ''|'#'*) continue ;; esac
  kind=${line%% *}; rest=${line#* }; doc=${rest%% *}; needle=${rest#* }
  grep -qF -- "$needle" "$PLUGIN/$doc" 2>/dev/null || dead="$dead [$doc: $needle]"
done < "$AL"
[ -z "$dead" ] && ok "S10 예외 목록의 줄이 모두 살아 있다(가리키는 글자가 그 문서에 있다)" || nope "S10" "죽은 예외:$dead"

finish
