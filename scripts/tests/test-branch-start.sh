#!/usr/bin/env bash
# branch-start.sh — 새 작업의 시작 브랜치 점검 (20261226)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
BS="$PLUGIN/scripts/_internal/branch-start.sh"
CREATE="$PLUGIN/scripts/git-branch-create.sh"
MERGED="$PLUGIN/scripts/_internal/check-foundation-merged.sh"
export SPECOPS_BRANCH_GH_STATE=""   # gh 를 부르지 않는다
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
_has() { printf '%s' "$1" | grep -qF -- "$2"; }
_id() { git config user.email t@t.com; git config user.name T; }
_commit() { echo "$1" > "$1"; git add "$1"; git commit -qm "$1"; }

# 원격 + 내 저장소 + 동료 저장소(원격에만 있는 커밋을 만든다)
_fx() {
  mkdir -p "$ROOT/$1"; cd "$ROOT/$1" || exit 1
  git init -q --bare -b main origin.git
  git clone -q origin.git peer 2>/dev/null; cd peer || exit 1; _id; git switch -q -c main 2>/dev/null; _commit base; git push -q origin main; cd ..
  git clone -q origin.git me; cd me || exit 1; _id
}
_remote_commit() { ( cd ../peer && _commit "$1" && git push -q origin main ); }

_fx a
[ -z "$(bash "$BS" check)" ] && ok "A1 기본 브랜치가 최신이면 말하지 않는다" || nope "A1" "$(bash "$BS" check)"
_remote_commit auth.ts
out=$(bash "$BS" check)
_has "$out" "BRANCH-START: behind" && [ ! -f auth.ts ] && ok "A2 뒤처졌으면 알리기만 한다" || nope "A2" "$out"
out=$(bash "$CREATE" 20261226-next)
[ -f auth.ts ] && [ "$(git branch --show-current)" = "feat/20261226-next" ] && _has "$out" "synced" \
  && ok "A3 작업 브랜치를 만들 때 원격 최신으로 당긴다" || nope "A3" "$out"
[ -z "$(bash "$BS" check)" ] && ok "A4 방금 딴 빈 브랜치에서는 묻지 않는다" || nope "A4" "$(bash "$BS" check)"

_commit mine
out=$(bash "$BS" check)
_has "$out" "BRANCH-START: other" && _has "$out" "ASK" && [ "$(git branch --show-current)" = "feat/20261226-next" ] \
  && ok "B1 앞 작업의 브랜치 위면 묻게 하고 옮기지 않는다" || nope "B1" "$out"
_has "$(SPECOPS_BRANCH_GH_STATE=MERGED bash "$BS" check)" "이미 머지된" && ok "B2 머지된 PR 의 브랜치임을 알린다" || nope "B2"
out=$(SPECOPS_BRANCH_GH_STATE=OPEN bash "$BS" check)
_has "$out" "없는 커밋이 1개" && ! _has "$out" "머지된" && ok "B2b 열린 PR 을 머지됐다고 하지 않는다" || nope "B2b" "$out"
echo dirty >> mine
bash "$BS" fresh >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && [ "$(git branch --show-current)" = "feat/20261226-next" ] && ok "B3 커밋하지 않은 변경이 있으면 옮기지 않는다" || nope "B3" "rc=$rc"
git checkout -q -- mine
echo dirty >> base   # 두 브랜치에서 같은 파일이라 git 은 변경을 들고 옮겨 준다 — 막는 것은 이 스크립트뿐이다
bash "$BS" fresh >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && [ "$(git branch --show-current)" = "feat/20261226-next" ] && ok "B3b ★ git 이 옮겨 줄 수 있는 변경이어도 들고 가지 않는다" || nope "B3b" "rc=$rc"
git checkout -q -- base
_remote_commit more.ts
bash "$BS" fresh >/dev/null; rc=$?
[ "$rc" -eq 0 ] && [ "$(git branch --show-current)" = main ] && [ -f more.ts ] && [ ! -f mine ] && ok "B4 fresh 는 기본 브랜치 최신으로 옮긴다" || nope "B4" "rc=$rc"
git switch -q -c develop; _commit d; bad=""
for b in develop dev development trunk staging; do git switch -q -C "$b"; [ -z "$(bash "$BS" check)" ] || bad="$bad $b"; done
[ -z "$bad" ] && ok "B5 통합 브랜치(develop·dev·development·trunk·staging)에서는 묻지 않는다" || nope "B5" "$bad"

_fx c
_commit local.ts; _remote_commit remote.ts
out=$(bash "$BS" check)
_has "$out" "BRANCH-START: blocked" && _has "$out" "ASK" && ! _has "$out" "behind" && ok "C0 갈라졌으면 당기겠다고 하지 않고 묻게 한다" || nope "C0" "$out"
out=$(bash "$BS" fresh); rc=$?
[ "$rc" -eq 1 ] && _has "$out" "blocked" && ! _has "$out" "fresh —" && ok "C0b fresh 도 당기지 못하면 성공이라 하지 않는다" || nope "C0b" "rc=$rc $out"
out=$(bash "$BS" sync); rc=$?
_has "$out" "BRANCH-START: blocked" && [ "$rc" -eq 0 ] && [ ! -f remote.ts ] && ok "C1 갈라졌으면 합치지 않고 알린다" || nope "C1" "rc=$rc $out"
git remote set-url origin "$ROOT/none.git"
out=$(bash "$CREATE" 20261226-offline 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(git branch --show-current)" = "feat/20261226-offline" ] && ok "C2 원격에 닿지 못해도 시작은 막지 않는다" || nope "C2" "rc=$rc $out"

_fx d
echo mine > remote.ts; _remote_commit remote.ts
out=$(bash "$BS" check)
_has "$out" "BRANCH-START: blocked" && ok "D1 커밋하지 않은 변경이 받을 파일과 겹치면 blocked" || nope "D1" "$out"

_fx e
git switch -q -c feat/side; _remote_commit far.ts; at=$(git rev-parse HEAD)
bash "$BS" sync >/dev/null
[ "$at" = "$(git rev-parse HEAD)" ] && ok "E1 sync 는 기본 브랜치 위에서만 당긴다" || nope "E1"
git switch -q main; git fetch -q; git remote set-url origin "$ROOT/none.git"
out=$(bash "$BS" check)
_has "$out" "behind" && _has "$out" "원격을 확인하지 못해" && ok "E2 원격에 닿지 못했으면 마지막으로 받은 상태임을 밝힌다" || nope "E2" "$out"
#   원격이 응답하지 않을 때 — 기다리는 sleep 만 건너뛰게 해 실제 8초를 쓰지 않는다
mkdir -p "$ROOT/bin"; printf '#!/bin/bash\n[ "$1" = fetch ] && exec /bin/sleep 30\nexec "%s" "$@"\n' "$(command -v git)" > "$ROOT/bin/git"
printf '#!/bin/bash\necho >> "%s"\n' "$ROOT/naps" > "$ROOT/bin/sleep"; chmod +x "$ROOT/bin/git" "$ROOT/bin/sleep"
out=$(PATH="$ROOT/bin:$PATH" bash "$BS" check)
naps=$(wc -l < "$ROOT/naps")   # 0.1초씩 80번 = 약 8초
_has "$out" "원격 응답이 없어" && [ "$naps" -ge 50 ] && [ "$naps" -le 100 ] && ok "E3 원격이 응답하지 않으면 기다리다 그만두고 알린다" || nope "E3" "naps=$naps $out"

# worktree — 기본 브랜치를 다른 작업 폴더가 쓰고 있을 때
_fx w
git worktree add -q ../wt -b feat/old; cd ../wt || exit 1; _commit old.ts
bash "$BS" fresh >/dev/null; rc=$?
[ "$rc" -eq 0 ] && [ -z "$(git branch --show-current)" ] && [ ! -f old.ts ] && bash "$CREATE" 20261226-wt >/dev/null && [ "$(git branch --show-current)" = "feat/20261226-wt" ] \
  && ok "W1 worktree 에서도 기본 브랜치 최신에서 새 브랜치를 딴다" || nope "W1" "rc=$rc $(git status -sb | head -1)"

# 공통부가 GitHub 에서만 머지된 경우 — 옛 로컬 main 을 통과시키지 않는다
_fx f
mkdir -p .specops/20261220-fnd .specops/memory
printf '# s\n**§유형**: foundation\n' > .specops/20261220-fnd/spec.md
printf '<!-- specops:project-kind: 4 -->\n# 프로젝트\n' > .specops/memory/project-context.md
git switch -q -c feat/20261220-fnd; _commit fnd.ts; git switch -q main
_remote_commit fnd-squash.ts; git fetch -q origin
out=$(SPECOPS_BRANCH_GH_STATE=MERGED bash "$MERGED"); rc=$?
[ "$rc" -eq 1 ] && _has "$out" "옛것" && ok "F1 머지됐지만 로컬이 옛것이면 당기라고 한다" || nope "F1" "rc=$rc $out"
git merge -q --ff-only origin/main
SPECOPS_BRANCH_GH_STATE=MERGED bash "$MERGED" >/dev/null; rc=$?
[ "$rc" -eq 0 ] && ok "F2 당기고 나면 통과한다" || nope "F2" "rc=$rc"

cd "$PLUGIN" || exit 1
finish
