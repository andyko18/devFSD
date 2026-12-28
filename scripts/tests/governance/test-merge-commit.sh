#!/usr/bin/env bash
# 합치기 커밋 — 태스크가 남은 FID 도중의 merge 를 여는 길과 닫는 길 (20261228 · merge-commit.sh)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
# shellcheck source=/dev/null
source "$PLUGIN/scripts/tests/lib/exec-transcript.sh"
PRE="$PLUGIN/hooks/pretool-governance.sh"
POST="$PLUGIN/hooks/posttool-governance.sh"
MC="$PLUGIN/scripts/_internal/merge-commit.sh"
FIXT="$PLUGIN/scripts/tests/governance/fixtures/transcripts"
TD=$(mktemp -d) || exit 1
trap 'rm -rf "$TD" "$_TRF_DIR"' EXIT
export GIT_CONFIG_GLOBAL="$TD/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@e.com\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
FID=20261228-big

# main 에서 갈라진 feat(지금 브랜치)와 other — 둘 다 이미 커밋돼 있다. FID 는 T2 가 남아 검증 전이다
_mk() {  # $1=경로
  local r="$1"
  git init -q "$r"; mkdir -p "$r/.specops/$FID" "$r/src" "$r/docs" "$r/scripts/tests"
  printf '*/*\n' > "$r/.specops/.gitignore"
  printf 'test:\n  command: "bash scripts/tests/test-all.sh"\n' > "$r/.specops/config.yaml"
  printf '#!/usr/bin/env bash\n! grep -q BROKEN src/*.sh && echo "3 passed"\n' > "$r/scripts/tests/test-all.sh"
  printf 'a\n' > "$r/src/a.sh"; printf 'd\n' > "$r/docs/d.md"
  printf '<!-- active-fid: %s -->\n## %s\n- 2026-12-28 09:00 /implement 진행 (T1)\n' "$FID" "$FID" > "$r/.specops/session-progress.md"
  printf '# spec\n' > "$r/.specops/$FID/spec.md"
  { printf '# tasks\n\n## %s\n\n%syaml\n' '의존 그래프' '```'
    printf 'tasks:\n  - id: T1\n    test_command: "bash scripts/tests/test-all.sh"\n    outputs: [src/a.sh]\n  - id: T2\n    test_command: "bash scripts/tests/test-later.sh"\n    outputs: [src/later.sh]\n%s\n' '```'; } > "$r/.specops/$FID/tasks.md"
  (cd "$r" && git add -A && git commit -qm init
   git checkout -q -b other; printf 'o\n' > src/other.sh; printf 'd-other\n' > docs/d.md; git add -A; git commit -qm other
   git checkout -q -b other-code main; printf 'a-other\n' > src/a.sh; git add -A; git commit -qm other-code
   git checkout -q -b feat main; printf 'f\n' > src/feat.sh; git add -A; git commit -qm feat) >/dev/null 2>&1
}
_in() { jq -nc --arg c "$1" --arg d "$2" --arg t "$3" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d,transcript_path:$t}'; }
_hook() { _in "$2" "${3:-$1}" "$(_tr_for "$1" "$FIXT/r1-commit-without-verify.jsonl")" | (cd "$1" && CLAUDE_PROJECT_DIR="$1" bash "$PRE" 2>/dev/null); }
_dec() { printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision // (if .continue then "allow" else "?" end)'; }
_why() { printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""'; }
C="git commit -m 'merge: other'"
_is() {  # $1=이름 $2=저장소 $3=명령 $4=기대 [$5=사유에 있어야 할 글자]
  local r; r=$(_hook "$2" "$3"); LAST=$(_why "$r")
  if [ "$(_dec "$r")" = "$4" ] && { [ -z "${5:-}" ] || grep -qF -- "$5" <<< "$LAST"; }; then ok "$1"; else nope "$1" "dec=$(_dec "$r") $(head -4 <<< "$LAST")"; fi
}

A="$TD/a"; _mk "$A"
# MC-0 대조 — 합치는 중이 아닌 코드 커밋은 종전대로 막히고 합치기 안내가 없다
printf 'x\n' >> "$A/src/feat.sh"; git -C "$A" add src/feat.sh
_is "MC-0 합치는 중이 아님 → 종전 deny" "$A" "$C" deny
grep -q '합치기' <<< "$LAST" && nope "MC-0b" "합치기 안내가 붙었다" || ok "MC-0b 합치기 안내 없음"
bash "$MC" check >/dev/null 2>&1 < /dev/null; (cd "$A" && bash "$MC" check); [ $? -eq 2 ] && ok "MC-0c check rc 2" || nope "MC-0c"
git -C "$A" reset -q --hard

# ① 새로 쓴 코드 없음
git -C "$A" merge -q --no-commit --no-ff other >/dev/null 2>&1
_is "MC-1 ★ 충돌 없는 합치기 → allow" "$A" "$C" allow
_is "MC-1b --no-edit → allow" "$A" "git commit --no-edit" allow
_is "MC-1c 파이프가 섞이면 deny · 맨 커밋 안내" "$A" "$C 2>&1 | head -40" deny "만 따로 실행하세요"
_is "MC-1d -a 는 열지 않는다" "$A" "git commit -am 'merge'" deny
_is "MC-1e 명령 묶음은 열지 않는다" "$A" "echo x >> src/a.sh && git add -A && $C" deny
# 따옴표 속에 숨은 것 — 훅이 볼 때 인덱스는 깨끗하지만 커밋에는 새 코드가 실린다 / 다른 작업 폴더에 커밋한다
_is "MC-1g ★ 메시지 치환 안에서 파일을 바꾸면 deny" "$A" 'git commit -m "$(printf x >> src/a.sh; git add -A; echo m)"' deny
B="$TD/b"; _mk "$B"
_is "MC-1h ★ 따옴표 친 cd 로 옮긴 커밋 → deny" "$A" "$(printf 'cd "%s"\ngit commit -m x' "$B")" deny
_is "MC-1i ★ 따옴표 친 -C → deny" "$A" "git -C \"$B\" commit -m x" deny
_is "MC-1j 흔한 heredoc 메시지 꼴 → allow" "$A" "$(printf 'git commit -m "$(cat <<%sEOF%s\nmerge: other (a)\n\n본문\nEOF\n)"' "'" "'")" allow
_is "MC-1k heredoc 메시지 뒤에 다른 명령이 붙으면 deny" "$A" "$(printf 'git commit -m "$(cat <<%sEOF%s\nm\nEOF\n)" && git push' "'" "'")" deny
_is "MC-1l ★ 실행되는 heredoc 본문(따옴표 없는 구분자 + 치환) → deny" "$A" "$(printf 'git commit -m "$(cat <<EOF\n$(git add -A)\nEOF\n)"')" deny
_is "MC-1f 합치는 중이어도 PR 은 열지 않는다" "$A" "gh pr create --title t --body b" deny
printf 'sneak\n' >> "$A/src/other.sh"; git -C "$A" add src/other.sh
_is "MC-2 ★ 합치기에 코드를 얹으면 deny · 파일 이름" "$A" "$C" deny "src/other.sh"
git -C "$A" merge --abort 2>/dev/null || git -C "$A" reset -q --hard

# 문서만 충돌
printf 'd-feat\n' > "$A/docs/d.md"; git -C "$A" commit -qam doc
git -C "$A" merge -q --no-commit other >/dev/null 2>&1
git -C "$A" ls-files -u | grep -q docs/d.md && ok "MC-3 전제: 문서 충돌" || nope "MC-3 전제"
_is "MC-3a 풀지 않은 충돌 → deny" "$A" "$C" deny
printf 'both\n' > "$A/docs/d.md"; git -C "$A" add docs/d.md
_is "MC-3b ★ 문서 충돌만 푼 합치기 → allow" "$A" "$C" allow
git -C "$A" commit -qm merged

# ② 코드 충돌
printf 'a-feat\n' > "$A/src/a.sh"; git -C "$A" commit -qam code
git -C "$A" merge -q --no-commit other-code >/dev/null 2>&1
git -C "$A" add src/a.sh
_is "MC-4 ★ 충돌 표시째 스테이징 → deny" "$A" "$C" deny "src/a.sh"
printf 'a-both\n' > "$A/src/a.sh"; git -C "$A" add src/a.sh
_is "MC-5 ★ 코드 충돌을 풀었으나 검증 전 → deny · 여는 법 안내" "$A" "$C" deny "merge-commit.sh' verify"
printf 'stray\n' > "$A/src/stray.sh"
(cd "$A" && bash "$MC" verify) >"$TD/o" 2>&1; rc=$?
[ "$rc" -eq 1 ] && grep -q 'src/stray.sh' "$TD/o" && ok "MC-6 스테이징 안 한 코드가 있으면 검증 거부" || nope "MC-6" "rc=$rc $(tail -2 "$TD/o")"
rm "$A/src/stray.sh"
printf 'BROKEN\n' > "$A/src/a.sh"; git -C "$A" add src/a.sh
(cd "$A" && bash "$MC" verify) >"$TD/o" 2>&1; rc=$?
[ "$rc" -eq 1 ] && ok "MC-7 ★ 테스트 실패 → 검증 실패" || nope "MC-7" "rc=$rc $(tail -2 "$TD/o")"
_is "MC-7b 실패 뒤에도 deny" "$A" "$C" deny
printf 'a-both\n' > "$A/src/a.sh"; git -C "$A" add src/a.sh
(cd "$A/src" && bash "$MC" verify) >"$TD/o" 2>&1; rc=$?
[ "$rc" -eq 0 ] && grep -q '^MERGE-VERIFY: PASS' "$TD/o" && ok "MC-8 합친 상태 전체 테스트 통과(하위 폴더에서)" || nope "MC-8" "rc=$rc $(tail -4 "$TD/o")"
grep -q '^VERIFY: ' "$TD/o" && nope "MC-8b" "VERIFY 줄이 나왔다" || ok "MC-8b FID 검증 증거로 읽히는 줄은 없다"
_is "MC-8c ★ 검증 뒤 → allow (태스크가 남아도)" "$A" "$C" allow
printf 'note\n' >> "$A/docs/d.md"; git -C "$A" add docs/d.md
_is "MC-9 검증 뒤 문서만 바뀜 → allow" "$A" "$C" allow
printf 'after\n' >> "$A/src/a.sh"; git -C "$A" add src/a.sh
_is "MC-10 ★ 검증 뒤 코드가 바뀜 → deny" "$A" "$C" deny "src/a.sh"
printf 'a-both\n' > "$A/src/a.sh"; git -C "$A" add src/a.sh
git -C "$A" commit -qm "merge: other"

# posttool 감사 — 이렇게 열린 커밋을 "검증 부재" 로 적지 않는다 · 보통 커밋은 적는다
FL="$A/.specops/$FID/friction-log.jsonl"
_post() { rm -f "$FL"; _in "$1" "$A" "$(_tr_for "$A" "$FIXT/r1-commit-without-verify.jsonl")" | (cd "$A" && CLAUDE_PROJECT_DIR="$A" bash "$POST" >/dev/null 2>&1); grep -c '"rule_id":"R-1"' "$FL" 2>/dev/null; }
n=$(_post "$C"); [ "${n:-0}" = 0 ] && ok "MC-11 감사: 합치기 커밋은 기록 없음" || nope "MC-11" "n=$n"
printf 'plain\n' >> "$A/src/a.sh"; git -C "$A" commit -qam plain
n=$(_post "git commit -m plain"); [ "${n:-0}" -ge 1 ] && ok "MC-11b 대조: 보통 커밋은 기록" || nope "MC-11b" "n=$n"
_is "MC-12 옛 검증 기록은 다음 커밋을 열지 않는다" "$A" "$C" deny

# ③ 판정하지 못한 테스트 — 통과로 치지 않고 푸는 법을 알린다
git -C "$B" merge -q --no-commit --no-ff other >/dev/null 2>&1
printf 'fixed\n' >> "$B/src/other.sh"; git -C "$B" add src/other.sh
printf 'test:\n  commands:\n    - "bash scripts/tests/test-all.sh"\n    - "make check"\n' > "$B/.specops/config.yaml"
(cd "$B" && bash "$MC" verify) >"$TD/o" 2>&1; rc=$?
[ "$rc" -eq 1 ] && grep -q 'test.commands' "$TD/o" && [ ! -e "$B/.git/devfsd-merge-receipt" ] && ok "MC-14 ★ 판정 못 한 명령 → 실패 · 안내 · 기록 없음" || nope "MC-14" "rc=$rc $(tail -2 "$TD/o")"
printf 'test:\n  commands:\n    - "bash scripts/tests/test-all.sh"\n' > "$B/.specops/config.yaml"
(cd "$B" && bash "$MC" verify) >"$TD/o" 2>&1
_is "MC-14b 설정을 고쳐 통과 → allow" "$B" "$C" allow

# 연결된 worktree — 셸이 worktree 면 그 합치기를 본다
W="$TD/wt"; git -C "$A" worktree add -q "$W" -b wtb feat >/dev/null 2>&1; W=$(cd "$W" && pwd -P)
git -C "$W" reset -q --hard main; git -C "$W" merge -q --no-commit --no-ff other >/dev/null 2>&1
r=$(_hook "$A" "$C" "$W"); [ "$(_dec "$r")" = allow ] && ok "MC-13 worktree 의 합치기 → allow" || nope "MC-13" "$(_why "$r" | head -4)"
# 설정이 메인 폴더에만 있는 worktree 도 그 설정으로 검증한다
printf 'w\n' >> "$W/src/other.sh"; git -C "$W" add src/other.sh; rm -f "$W/.specops/config.yaml"
git -C "$W" rm -q --cached --ignore-unmatch .specops/config.yaml
(cd "$W" && bash "$MC" verify) >"$TD/o" 2>&1; rc=$?
[ "$rc" -eq 0 ] && grep -q 'bash scripts/tests/test-all.sh' "$TD/o" && ok "MC-15 메인 폴더의 테스트 설정을 읽는다" || nope "MC-15" "rc=$rc $(tail -3 "$TD/o")"
finish
