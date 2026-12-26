#!/usr/bin/env bash
# library-only
# 기록 스크립트의 .specops 위치 (20261016-hook-worktree-target).
#
# 왜: 커밋·PR 훅은 프로젝트 폴더의 .specops 를 읽는다. 그런데 FID 를 .worktrees/<FID> 에서 구현하면
#   기록 스크립트가 현재 폴더 기준 .specops 를 찾다 실패하거나 worktree 안에 새로 만들고, 그 기록은 훅이
#   보지 않으며 worktree 를 지우면 사라진다(하류 실기록 — 사본 rsync 로 버텼다).
# 무엇을: 현재 폴더에 .specops 가 없고 linked worktree 이며 메인 worktree 에 .specops 디렉터리가 있을 때만
#   원래 폴더를 기억하고(_SR_CWD) git 조회가 이 worktree 를 보도록 GIT_DIR·GIT_WORK_TREE 를 export 한 뒤
#   메인 worktree 로 이동한다 — 이후 상대경로 .specops 가 메인 기록이 된다. 테스트 명령은 _sr_leave 로
#   원래 폴더·git env 없음 상태에서 돈다(서브셸 안에서만 부른다).
#   .specops 가 있어도(하류 기본 구조 — memory·session-progress.md·<FID>/intent.md 를 git 추적) 넘긴 FID 의 기록이 이 worktree 에 없고 메인에 있으면 이동한다(20261016-specops-root-tracked-dir).
# 왜 현재 폴더 .specops 를 먼저 보는가: 이 repo 처럼 linked worktree 자체가 프로젝트이고 자기 .specops 를
#   쓰는 형태가 있다 — 메인 worktree 에도 다른 .specops 가 있어 메인 우선이면 남의 기록에 쓴다(실측).
# 부르는 쪽 약속: 이동하면 상대경로 $0 의 뜻이 바뀐다 — 자기 경로는 이 함수를 부르기 **전에** 절대경로로 잡는다.
# 이 worktree 에도 .specops 가 있을 때(하류 기본 구조 — memory·session-progress.md·<FID>/intent.md 를 git 추적) 이동해도 되는가.
#   $1=FID $2=worktree 최상위 $3=메인 worktree. 그 FID 의 기록이 이 worktree 에 없고(git 이 추적하지 않는 파일 0건 —
#   체크아웃된 추적 파일은 기록이 아니다) 메인에 있을 때만 rc 0. FID 가 없거나 형식이 틀리거나 git 조회가 실패하면 rc 1(종전).
#   자기 기록이 있는 worktree(이 repo — .specops 전체 ignore)는 추적하지 않는 파일이 있어 rc 1 이다.
#   한계: worktree 의 .specops/<FID> 에 누가 파일을 하나라도 쓰면(rsync 사본·직접 쓴 리포트) 자기 기록으로 보아 이동하지 않는다.
# 추적하지 않는 기록 파일 목록 — 이동·판정 공용 (20261106-worktree-specops-root)
_sr_untracked_records() {
  local fid=${1:-} wt=${2:-} u
  printf '%s' "$fid" | grep -qE '^[0-9]{8}-[a-z0-9-]+$' || return 1
  # --exclude-standard 를 붙이지 않는다 — 이 repo 처럼 .specops 를 통째로 ignore 하면 자기 기록이 목록에서 빠져 메인으로 샌다
  u=$(git -C "$wt" ls-files --others -- ".specops/$fid" 2>/dev/null) || return 1
  # macOS Finder 가 만드는 .DS_Store 는 기록이 아니다 — 하나 때문에 종전 동작(추적 사본에 쓰기)으로 돌아가지 않게 뺀다
  u=$(printf '%s\n' "$u" | grep -Ev '^$|(^|/)\.DS_Store$')
  [ $? -le 1 ] || return 1   # grep 오류(rc 2)는 판정 불가 — 이동하지 않는다
  printf '%s' "$u"
}

_sr_fid_only_in_main() {
  local fid=$1 wt=$2 main=$3 untracked
  printf '%s' "$fid" | grep -qE '^[0-9]{8}-[a-z0-9-]+$' || return 1
  [ -d "$main/.specops/$fid" ] && [ ! -L "$main/.specops/$fid" ] || return 1
  [ ! -L "$wt/.specops/$fid" ] || return 1
  untracked=$(_sr_untracked_records "$fid" "$wt") || return 1
  [ -z "$untracked" ]
}

# 이 worktree 가 그 FID 의 자기 기록을 갖는가 — 훅이 판정 루트를 고를 때 쓴다(_sr_fid_only_in_main 의 반대편)
_sr_wt_owns_record() {
  local fid=${1:-} wt=${2:-} untracked
  [ -n "$wt" ] && [ -d "$wt/.specops" ] && [ ! -L "$wt/.specops" ] || return 1
  [ -d "$wt/.specops/$fid" ] && [ ! -L "$wt/.specops/$fid" ] || return 1
  untracked=$(_sr_untracked_records "$fid" "$wt") || return 1
  [ -n "$untracked" ]
}

# 하위 폴더에서 불렸을 때 (20261115) — 현재 폴더에 .specops 가 없고 이 작업 트리 최상위에 .specops 디렉터리가 있으면 최상위로 옮긴다.
#   일반 저장소에서 모델이 `cd packages/web` 한 뒤 기록·검증 스크립트를 부르면 상대경로 .specops 를 못 찾았다(진행 기록은 하위 폴더에
#   새 .specops 를 만들어 관할이 갈라지고, 검증 러너·기본 경로는 "없다" 로 끝났다). _SR_CWD 는 남기지 않는다 — 테스트 명령은
#   저장소 최상위 기준으로 적혀 있어 최상위에서 돈다. 현재 폴더에 .specops 가 있으면(모노레포 하위 프로젝트의 자기 관할) 옮기지 않는다.
specops_top_enter() {
  local wt
  [ -z "${SPECOPS_ROOT:-}" ] || return 1
  [ ! -e .specops ] && [ ! -L .specops ] || return 1
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 1
  wt=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ -d "$wt/.specops" ] && [ ! -L "$wt/.specops" ] || return 1
  cd "$wt" 2>/dev/null
}

# 관할을 **처음 여는** 쪽만 부른다 (20261226) — 작업 트리 어디에도 .specops 가 없으면 만들 자리는 최상위다.
#   종전엔 하위 폴더에서 `/start` 를 처음 부르면 backend/.specops 가 생겨, 최상위에서 연 세션의 커밋 검사·재개 안내가 꺼져 있었다.
#   현재 폴더에 .specops 가 있거나(하위 프로젝트의 자기 관할) 위치를 이미 정했으면 옮기지 않는다. 읽기만 하는 쪽은 specops_top_enter 를 쓴다.
specops_open_enter() {
  local wt
  [ -z "${SPECOPS_ROOT:-}" ] || return 1
  [ ! -e .specops ] && [ ! -L .specops ] || return 1
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 1
  wt=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  # 홈 폴더 자체가 저장소(dotfiles)면 그 아래 폴더의 관할을 홈에 열지 않는다
  [ -n "$wt" ] && ! [ "$wt" -ef "${HOME:-/}" ] || return 1
  cd "$wt" 2>/dev/null || return 1
}

specops_root_enter() {
  local gd cd main wt here=0
  specops_top_enter || true   # 하위 폴더면 먼저 이 작업 트리 최상위로 — 아래 linked worktree 판정은 그 뒤에 그대로 돈다
  [ -z "${SPECOPS_ROOT:-}" ] || return 1                                # 부르는 쪽이 위치를 정했다
  [ ! -L .specops ] || return 1                                         # 링크 .specops 는 종전대로 이동하지 않는다
  [ -e .specops ] && here=1
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 1
  wt=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ ! -L "$wt/.specops" ] || return 1
  [ -e "$wt/.specops" ] && here=1                                       # 하위 폴더에서 불러도 worktree 최상위를 본다
  gd=$(git rev-parse --absolute-git-dir 2>/dev/null) || return 1
  cd=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
  cd=$(cd "$cd" 2>/dev/null && pwd -P) || return 1
  [ "$(cd "$gd" 2>/dev/null && pwd -P)" != "$cd" ] || return 1          # 메인 worktree 자신
  main=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  [ -n "$main" ] && [ -d "$main/.specops" ] && [ ! -L "$main/.specops" ] || return 1
  [ "$here" = 0 ] || _sr_fid_only_in_main "${1:-}" "$wt" "$main" || return 1
  _SR_CWD=$PWD
  cd "$main" 2>/dev/null || { unset _SR_CWD; return 1; }
  GIT_DIR=$gd
  GIT_WORK_TREE=$wt
  export GIT_DIR GIT_WORK_TREE
  return 0
}

_sr_leave() {
  [ -n "${_SR_CWD:-}" ] || return 0
  cd "$_SR_CWD" || return 1
  unset GIT_DIR GIT_WORK_TREE
}

# 폴더를 옮기지 않고 위치만 알려 준다 (20261105-specops-root-unify).
# _sr_redirect_main FID [DIR] — DIR(기본 $PWD)이 linked worktree 이고 기록이 메인에 있을 때만 rc 0 + 메인 .specops 경로 출력.
#   조건은 specops_root_enter 와 같다(GIT_DIR·GIT_WORK_TREE 가 이미 있으면 보내지 않는 가드 포함): 메인에 .specops 디렉터리가 있고, worktree 에 .specops 가 없거나 그 FID 기록이 메인에만 있을 때.
#   git 호출: 일반 저장소 최상위 0회 · 하위 폴더·비 git 1회 · linked worktree 3회 이내.
_sr_redirect_main() {
  local fid=${1:-} dir=${2:-$PWD} wt gd cdir main rp
  [ -z "${SPECOPS_ROOT:-}" ] || return 1
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 1   # 훅이 내보낸 git env 아래에서는 판정 대상 폴더가 흐려진다 — enter 와 같다
  { [ -z "$fid" ] || printf '%s' "$fid" | grep -qE '^[0-9]{8}-[a-z0-9-]+$'; } || return 1   # 형식 틀린 FID 는 판정에 넣지 않는다
  [ ! -d "$dir/.git" ] || return 1   # 일반 저장소 최상위는 git 호출 없이 종전 경로 (NFR-2)
  rp=$(git -C "$dir" rev-parse --show-toplevel --absolute-git-dir --git-common-dir 2>/dev/null) || return 1   # 1회
  wt=$(printf '%s\n' "$rp" | sed -n 1p); gd=$(printf '%s\n' "$rp" | sed -n 2p); cdir=$(printf '%s\n' "$rp" | sed -n 3p)
  [ ! -L "$wt/.specops" ] || return 1
  cdir=$(cd "$dir" 2>/dev/null && cd "$cdir" 2>/dev/null && pwd -P) || return 1
  [ "$(cd "$gd" 2>/dev/null && pwd -P)" != "$cdir" ] || return 1
  main=$(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  [ -n "$main" ] && [ -d "$main/.specops" ] && [ ! -L "$main/.specops" ] || return 1
  if [ -e "$wt/.specops" ]; then _sr_fid_only_in_main "$fid" "$wt" "$main" || return 1; fi
  printf '%s\n' "$main/.specops"
}

# 하위 폴더 DIR 의 위치만 알려 준다 (20261115 실주행) — specops_top_enter 의 "옮기지 않는" 짝.
#   DIR 에 .specops 가 없고 그 작업 트리 최상위에 .specops 디렉터리가 있을 때만 rc 0 + 최상위 .specops 경로.
#   세션을 backend/ 같은 하위 폴더에서 열면 훅의 cwd 가 그 폴더라, 리뷰 저장 훅이 "FID 디렉터리 없음" 으로 건너뛰었다.
#   DIR 에 .specops 가 있으면(최상위 자신 · 모노레포 하위 프로젝트의 자기 관할) git 을 부르지 않고 rc 1 — 종전 경로(NFR-2).
_sr_top_dir() {
  local dir=${1:-$PWD} wt
  [ ! -e "$dir/.specops" ] && [ ! -L "$dir/.specops" ] || return 1
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 1
  wt=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
  [ -n "$wt" ] && [ -d "$wt/.specops" ] && [ ! -L "$wt/.specops" ] || return 1
  printf '%s\n' "$wt/.specops"
}

specops_root_dir() { # FID [DIR] → 기록 디렉터리
  local r
  if r=$(_sr_redirect_main "$@"); then printf '%s\n' "$r"
  elif [ -n "${SPECOPS_ROOT:-}" ]; then printf '%s\n' "$SPECOPS_ROOT"
  else _sr_top_dir "${2:-$PWD}" || printf '%s\n' "${2:-$PWD}/.specops"
  fi
}

specops_root_export() { # FID — 메인으로 보내야 할 때만 SPECOPS_ROOT 를 내보낸다 (cd·GIT_DIR 변경 없음)
  local r
  r=$(_sr_redirect_main "${1:-}") || return 0
  SPECOPS_ROOT=$r
  export SPECOPS_ROOT
}
