#!/usr/bin/env bash
# fid-lane.sh — 작업(FID)이 어느 갈래로 진행됐는지 판별한다 (20261129-false-warnings-basic-quick).
# Usage: fid-lane.sh <FID>         → stdout 1줄: basic | quick | full   (항상 exit 0)
#        source 해서 fid_lane <FID> 로도 부른다. 기록 폴더는 SPECOPS_ROOT(없으면 .specops).
#
# 판정 — 관제판(hooks/progress-pane.tsx 의 isBasicRecs · governance-lib 의 _quick_structure)과 같은 기준이다:
#   quick : 태스크 문서(tasks.md)는 있고 명세(spec.md)가 없다 — /quick-fix 의 작업.
#   basic : 진행 기록의 그 작업 절에 `/basic` 줄이 있고 `/full`(승격) 줄이 없다.
#   full  : 그 밖 전부 — 판별할 수 없는 작업도 여기다. 풀 경로 규칙이 가장 엄해서, 모르면 엄한 쪽으로 본다.
# 이 판정을 쓰는 곳: release-ready.sh(기본 경로는 통합·성능 게이트를 돌리지 않는다) ·
#   check-review-presence.sh(몇 줄 수정은 코드 리뷰만 한다) · governance-lib R-5(기본 경로 문서에는 Advisor 절이 없다).
#   기준을 바꾸면 scripts/tests/governance/test-fid-lane.sh 가 관제판 쪽과 함께 잠근다.

fid_lane() {
  local fid="${1:-}" root="${SPECOPS_ROOT:-.specops}"
  if [ -z "$fid" ]; then echo full; return 0; fi
  if [ -f "$root/$fid/tasks.md" ] && [ ! -f "$root/$fid/spec.md" ]; then echo quick; return 0; fi
  local cmds
  cmds=$(awk -v fid="$fid" '
    /^## / { inside = ($2 == fid); next }
    inside && /^- [^ ]+ [^ ]+ \/[a-z-]+ / { print $4 }
  ' "$root/session-progress.md" 2>/dev/null)
  if printf '%s\n' "$cmds" | grep -qx '/basic' && ! printf '%s\n' "$cmds" | grep -qx '/full'; then
    echo basic
  else
    echo full
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  fid_lane "${1:-}"
fi
