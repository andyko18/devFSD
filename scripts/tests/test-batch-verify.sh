#!/usr/bin/env bash
# 배치 막바지 재검증 — run-verification.sh --batch <배치 폴더> (20261226)
#
# 결함: batch PR 은 끝난 기능 전부의 검증이 최신이길 요구한다. 뒤 기능의 커밋이 앞 기능의 검증을 낡게 만들어 막바지에
#   기능마다 다시 검증하는데, 코드가 그대로여도 같은 전체 테스트가 기능 수만큼 되풀이됐다(하류 실측: 8개 기능 재검증 50분, 7~9분짜리 5번).
# 수정: 한 번의 --batch 실행 안에서만 "같은 코드 · 같은 명령" 의 통과를 나눠 쓴다. 실행이 끝나면 기록은 사라진다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
RUN="$PLUGIN/scripts/_internal/run-verification.sh"
STATE="$PLUGIN/scripts/_internal/verification-state.sh"
TD=$(mktemp -d "${TMPDIR:-/tmp}/batch-verify.XXXXXX") || exit 1
trap 'rm -rf "$TD"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
A=20261226-fr-a; B=20261226-fr-b; C=20261226-fr-c
BD=.specops/batch-20261226-0900

_g() { git -c user.name=t -c user.email=t@e.com "$@"; }
_fid() { # <저장소> <FID> <명령…> — 명세 없는 FID(리뷰·AC 검사 대상 아님)
  local d="$1/.specops/$2" c n=0; shift 2
  mkdir -p "$d"
  { printf '# tasks\n\n```yaml\ntasks:\n'
    for c in "$@"; do n=$((n + 1)); printf '  - id: T%s\n    depends_on: []\n    inputs: []\n    outputs: [src/a.sh]\n    test_command: "%s"\n' "$n" "$c"; done
    printf '```\n'; } > "$d/tasks.md"
}
# 횟수는 저장소 밖 파일($LOG)에 남긴다 — 저장소 안에 쓰면 그 자체가 코드 변경이 된다
_repo() { # <이름> → 저장소 경로
  local r="$TD/$1"
  mkdir -p "$r/scripts/tests" "$r/src" "$r/$BD"
  printf '.specops/\nignored/\n' > "$r/.gitignore"; printf 'x\n' > "$r/src/a.sh"
  printf 'echo "full $PWD" >> "%s"\necho 전체통과\n' "$TD/$1.log" > "$r/scripts/tests/full.sh"
  printf 'echo "unit $*" >> "%s"\n' "$TD/$1.log" > "$r/scripts/tests/unit.sh"
  printf 'echo dirty >> "%s"\necho z >> src/a.sh\n' "$TD/$1.log" > "$r/scripts/tests/dirty.sh"
  printf 'echo bad >> "%s"\necho 깨짐; exit 1\n' "$TD/$1.log" > "$r/scripts/tests/bad.sh"
  : > "$TD/$1.log"; : > "$r/$BD/ACTIVE"
  (cd "$r" && git init -q && git add -A && _g commit -qm init)
  printf '%s' "$r"
}
_queue() { # <저장소> <FID…> — 전부 IMPL_DONE
  local q="$1/$BD/queue.md" f n=0; shift
  { printf '| FR-ID | FID | FR 설명(1줄) | Status |\n|---|---|---|---|\n'
    for f in "$@"; do n=$((n + 1)); printf '| FR-%s | %s | x | IMPL_DONE |\n' "$n" "$f"; done; } > "$q"
}
_n() { grep -c "^$2" "$TD/$1.log" 2>/dev/null || true; }
_cur() { (cd "$1" && bash "$STATE" current "$2"); }
_ev() { cat "$1/.specops/$2/evidence.md" 2>/dev/null; }
FULL='bash scripts/tests/full.sh'

# ── BV1 같은 명령은 한 번만 — 기능마다 증거와 판정은 따로 ──
R=$(_repo r1); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL" 'bash scripts/tests/unit.sh b'; _fid "$R" $C 'bash scripts/tests/unit.sh c' "$FULL"; _queue "$R" $A $B $C
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>"$TD/err"); rc=$?
[ "$rc" = 0 ] && [ "$(_n r1 full)" = 1 ] && [ "$(_n r1 unit)" = 2 ] && ok "BV1.a ★ 기능 3개가 같이 쓰는 명령은 1회만 실행 · 서로 다른 명령은 각각 실행" || nope "BV1.a" "rc=$rc full=$(_n r1 full) unit=$(_n r1 unit) out=$out err=$(cat "$TD/err")"
[ "$(_cur "$R" $A)$(_cur "$R" $B)$(_cur "$R" $C)" = PASSPASSPASS ] && ok "BV1.b 세 기능 모두 자기 판정이 PASS" || nope "BV1.b" "$(_cur "$R" $A) $(_cur "$R" $B) $(_cur "$R" $C)"
_ev "$R" $A | grep -q '전체통과' && ! _ev "$R" $B | grep -q '전체통과' && _ev "$R" $B | grep -q "재사용.*$A" && ok "BV1.c ★ 다시 쓴 결과는 실행인 척하지 않고 출처 기능을 적는다" || nope "BV1.c" "$(_ev "$R" $B)"
[ "$(printf '%s\n' "$out" | grep -c 'VERIFY: PASS')" = 1 ] && [ "$(printf '%s\n' "$out" | tail -1)" = "VERIFY: PASS" ] && ok "BV1.d 통과 줄은 맨 끝에 1번만" || nope "BV1.d" "$out"
[ "$(jq -r .executed "$R/.specops/$B/verification-state.json")" = 1 ] && ok "BV1.e 실행 수에 다시 쓴 것을 세지 않는다" || nope "BV1.e" "$(cat "$R/.specops/$B/verification-state.json")"

# ── BV2 모두 최신이면 돌리지 않고, 통과했다고도 하지 않는다 ──
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(_n r1 full)" = 1 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV2.a 전부 최신 → 실행 0 · VERIFY: PASS 를 내지 않는다" || nope "BV2.a" "rc=$rc $out"
echo y >> "$R/src/a.sh"
(cd "$R" && bash "$RUN" --batch "$BD" >/dev/null 2>&1)
[ "$(_n r1 full)" = 2 ] && ok "BV2.b ★ 다음 실행은 앞 실행의 통과를 쓰지 않는다(다시 1회)" || nope "BV2.b" "full=$(_n r1 full)"

# ── BV3 모든 명령이 다시 쓴 것이어도 PASS (NOT_RUN 아님) ──
R=$(_repo r3); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _queue "$R" $A $B
out=$(cd "$R" && bash "$RUN" --batch "$R/$BD" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(_n r3 full)" = 1 ] && [ "$(_cur "$R" $B)" = PASS ] && ok "BV3 ★ 명령 전부를 다시 쓴 기능도 PASS · 배치 폴더 절대경로" || nope "BV3" "rc=$rc full=$(_n r3 full) $out"

# ── BV4 실행 중 코드가 바뀌면 다시 쓰지 않는다 ──
R=$(_repo r4); _fid "$R" $A 'bash scripts/tests/dirty.sh'; _fid "$R" $B 'bash scripts/tests/dirty.sh'; _queue "$R" $A $B
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>/dev/null); rc=$?
[ "$(_n r4 dirty)" = 2 ] && [ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && printf '%s' "$out" | grep -q 'VERIFY: FAIL' && ok "BV4.a ★ 코드를 바꾸는 명령은 매번 실행 · 앞 기능이 낡으면 배치 통과로 치지 않는다" || nope "BV4.a" "rc=$rc dirty=$(_n r4 dirty) $out"
#   명령이 추적하지 않는 새 파일을 남기는 경우도 같다
R=$(_repo r4b); printf 'echo u >> "%s"\ndate +%%N > "new-$$.txt.js"\n' "$TD/r4b.log" > "$R/scripts/tests/full.sh"; _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _queue "$R" $A $B
(cd "$R" && bash "$RUN" --batch "$BD" >/dev/null 2>&1)
[ "$(_n r4b u)" = 2 ] && ok "BV4.b 새 파일을 남기는 명령도 다시 쓰지 않는다" || nope "BV4.b" "n=$(_n r4b u)"
#   앞 기능이 통과한 뒤 다른 기능의 명령이 코드나 문서를 바꾸면 그 통과는 쓰지 못한다
_mix() { # <이름> <가운데 기능이 하는 일> → 같은 명령이 돈 횟수
  local r; r=$(_repo "$1"); printf '%s\n' "$2" > "$r/scripts/tests/mid.sh"
  _fid "$r" $A "$FULL"; _fid "$r" $B 'bash scripts/tests/mid.sh'; _fid "$r" $C "$FULL"; _queue "$r" $A $B $C
  (cd "$r" && bash "$RUN" --batch "$BD" >/dev/null 2>&1); _n "$1" full
}
[ "$(_mix r4c 'echo z >> src/a.sh')" = 2 ] && ok "BV4.c ★ 사이에 코드가 바뀌면 앞 통과를 쓰지 않는다" || nope "BV4.c" "full=$(_n r4c full)"
[ "$(_mix r4d 'echo z >> README.md')" = 2 ] && ok "BV4.d 사이에 문서만 바뀌어도 앞 통과를 쓰지 않는다" || nope "BV4.d" "full=$(_n r4d full)"
[ "$(_mix r4e ':')" = 1 ] && ok "BV4.e 아무것도 안 바뀌면 다시 쓴다(위 둘이 다른 이유로 통과한 것이 아니다)" || nope "BV4.e" "full=$(_n r4e full)"
#   코드를 바꾼 명령의 통과는, 나중에 코드가 원래대로 돌아와도 쓰지 않는다
R=$(_repo r4f); printf 'echo "full" >> "%s"\n: > src/new.sh\n' "$TD/r4f.log" > "$R/scripts/tests/full.sh"; printf 'rm -f src/new.sh\n' > "$R/scripts/tests/mid.sh"; (cd "$R" && git add -A && _g commit -qm x)
_fid "$R" $A "$FULL"; _fid "$R" $B 'bash scripts/tests/mid.sh'; _fid "$R" $C "$FULL"; _queue "$R" $A $B $C
(cd "$R" && bash "$RUN" --batch "$BD" >/dev/null 2>&1)
[ "$(_n r4f full)" = 2 ] && ok "BV4.f ★ 코드를 바꾼 명령의 통과는 코드가 돌아와도 쓰지 않는다" || nope "BV4.f" "full=$(_n r4f full)"

# ── BV5 실패 ──
R=$(_repo r5); _fid "$R" $A "$FULL"; _fid "$R" $B 'bash scripts/tests/bad.sh'; _fid "$R" $C 'bash scripts/tests/bad.sh'; _queue "$R" $A $B $C
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>"$TD/err"); rc=$?
[ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && printf '%s' "$out" | grep -q 'VERIFY: FAIL' && ok "BV5.a ★ 앞 기능이 통과했어도 하나가 실패하면 출력에 VERIFY: PASS 가 없다" || nope "BV5.a" "rc=$rc $out"
[ "$(_n r5 bad)" = 1 ] && printf '%s' "$out" | grep -q "$C" && ok "BV5.b 테스트가 깨지면 멈추고, 돌리지 않은 기능을 알린다" || nope "BV5.b" "bad=$(_n r5 bad) $out"
printf '%s' "$out" | grep -q 'bad.sh (exit=1)' && printf '%s' "$out" | grep -q "$B/evidence.md" && ok "BV5.c 깨진 명령과 출력 전문의 위치를 알린다" || nope "BV5.c" "$out"
R=$(_repo r5c); printf 'echo "VERIFY: PASS"; exit 1\n' > "$R/scripts/tests/bad.sh"; _fid "$R" $A "bash scripts/tests/bad.sh 'VERIFY: PASS'"; _queue "$R" $A
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>&1); rc=$?
[ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV5.e ★ 깨진 테스트의 출력이나 명령에 통과 줄이 있어도 배치 출력에 나오지 않는다" || nope "BV5.e" "rc=$rc $out"
#   기록 검사 실패는 그 기능만의 문제 — 나머지는 이어서 돈다
R=$(_repo r5b); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _fid "$R" $C "$FULL"; printf '# spec\n' > "$R/.specops/$B/spec.md"; _queue "$R" $A $B $C
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>/dev/null); rc=$?
[ "$rc" != 0 ] && [ "$(_n r5b full)" = 1 ] && [ "$(_cur "$R" $A)" = PASS ] && [ "$(_cur "$R" $C)" = PASS ] && [ "$(_cur "$R" $B)" = FAIL ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV5.d ★ 기록 검사만 막힌 기능은 건너뛰고 나머지를 끝낸다" || nope "BV5.d" "rc=$rc full=$(_n r5b full) $(_cur "$R" $A)/$(_cur "$R" $B)/$(_cur "$R" $C) $out"

# ── BV6 지문을 믿을 수 없으면 매번 실행 ──
R=$(_repo r6); rm -rf "$R/.git"; _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _queue "$R" $A $B
(cd "$R" && GIT_CEILING_DIRECTORIES="$TD" bash "$RUN" --batch "$BD" >/dev/null 2>&1)
[ "$(_n r6 full)" = 2 ] && ok "BV6.a git 이 없으면 다시 쓰지 않는다" || nope "BV6.a" "full=$(_n r6 full)"
if [ "$(id -u)" != 0 ]; then
  R=$(_repo r6b); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _queue "$R" $A $B; echo s > "$R/locked.js"; chmod 000 "$R/locked.js"
  (cd "$R" && bash "$RUN" --batch "$BD" >/dev/null 2>&1); chmod 600 "$R/locked.js"
  [ "$(_n r6b full)" = 2 ] && ok "BV6.b ★ 읽을 수 없는 파일이 있으면 다시 쓰지 않는다" || nope "BV6.b" "full=$(_n r6b full)"
else skip "BV6.b root 라 읽을 수 없는 파일을 만들 수 없다"; fi

# ── BV7 환경 변수로 끼어들 수 없다 ──
R=$(_repo r7); _fid "$R" $A "$FULL"; mkdir -p "$TD/fake"; echo 1 > "$TD/fake/owner"
out=$(cd "$R" && SPECOPS_VERIFY_SHARE="$TD/fake" bash "$RUN" $A 2>&1); (cd "$R" && SPECOPS_VERIFY_SHARE="$TD/fake" bash "$RUN" $A >/dev/null 2>&1)
[ "$(_n r7 full)" = 2 ] && [ "$(ls "$TD/fake" | wc -l | tr -d ' ')" = 1 ] && printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV7.a ★ 배치가 연 것이 아닌 공유 폴더는 무시한다" || nope "BV7.a" "full=$(_n r7 full) $out"
R=$(_repo r7b); printf 'echo "env=[${SPECOPS_VERIFY_SHARE:-}]" >> "%s"\n' "$TD/r7b.log" > "$R/scripts/tests/full.sh"; _fid "$R" $A "$FULL"; _queue "$R" $A
(cd "$R" && bash "$RUN" --batch "$BD" >/dev/null 2>&1)
[ "$(cat "$TD/r7b.log")" = 'env=[]' ] && ok "BV7.b 테스트 명령에는 공유 폴더 변수가 넘어가지 않는다" || nope "BV7.b" "$(cat "$TD/r7b.log")"

# ── BV8 고르는 대상 ──
R=$(_repo r8); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _fid "$R" $C "$FULL"
printf '| FR-ID | FID | FR | Status |\n|---|---|---|---|\n| FR-1 | %s | x | **IMPL_DONE** |\n| FR-2 | %s | x | HELD |\n| FR-3 | %s | x | IMPL_DONE |\n' $A $B $C > "$R/$BD/queue.md"
(cd "$R" && bash "$STATE" record $C WAIVED --waiver-reason r --waiver-approved-by u --waiver-expires-at 2099-01-01T00:00:00Z)
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(_cur "$R" $A)" = PASS ] && [ "$(_cur "$R" $B)" = NOT_RUN ] && [ "$(_cur "$R" $C)" = WAIVED ] && printf '%s' "$out" | grep -q "$C.*WAIVED" && ok "BV8.a 굵게 쓴 IMPL_DONE 도 고르고 · 미완은 빼고 · 사용자 면제는 덮지 않고 알린다" || nope "BV8.a" "rc=$rc $(_cur "$R" $A)/$(_cur "$R" $B)/$(_cur "$R" $C) $out"
printf '| FR-ID | FID | FR | Status |\n|---|---|---|---|\n| FR-1 | %s | x | IMPL_DONE |\n| FR-2 | TBD | x | IMPL_DONE |\n' $A > "$R/$BD/queue.md"; echo q >> "$R/src/a.sh"
out=$(cd "$R" && bash "$RUN" --batch "$BD" 2>/dev/null); rc=$?
[ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV8.b 끝났다는데 FID 가 없는 행이 있으면 통과로 치지 않는다" || nope "BV8.b" "rc=$rc $out"
out=$(cd "$R" && bash "$RUN" --batch .specops/batch-none 2>&1); rc=$?
[ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q 'VERIFY: PASS' && ok "BV8.c 배치 폴더가 없으면 오류" || nope "BV8.c" "rc=$rc $out"

# ── BV9 다른 작업 트리(worktree)에서 — 기록은 메인, 테스트는 부른 자리 ──
R=$(_repo r9); _fid "$R" $A "$FULL"; _fid "$R" $B "$FULL"; _queue "$R" $A $B
git -C "$R" worktree add -q "$TD/r9wt" -b wt 2>/dev/null
out=$(cd "$TD/r9wt" && bash "$RUN" --batch "$BD" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(_n r9 full)" = 1 ] && grep -q 'r9wt$' "$TD/r9.log" && [ ! -e "$TD/r9wt/.specops" ] && ok "BV9 ★ worktree 에서도 그 worktree 의 코드를 1회만 돌린다" || nope "BV9" "rc=$rc log=$(cat "$TD/r9.log") $out"

finish
