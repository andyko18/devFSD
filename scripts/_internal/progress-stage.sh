#!/usr/bin/env bash
# progress-stage.sh — 마무리 기록 중 아직 커밋되지 않은 파일을 1줄로 알려 준다 (20261223)
#
# 왜: 종결 줄을 커밋·PR 뒤에 쓰면 추적 파일인 session-progress.md 가 고쳐진 채 남아 `git switch` 가 거부되고
#   finishing 스킬의 미커밋 검사에도 걸린다. 종결 기록을 먼저 쓰고 이 줄의 파일을 커밋에 넣는다.
#
# 인자(선택): 함께 볼 `.specops/` 안의 상대 경로 — 기본 경로가 고친 계약 문서(memory/api-spec.md 등).
# 출력: `STAGE: <경로…>` (git add 에 그대로 넘긴다) · `STAGE: none — <사유>`
# 스테이징·커밋은 하지 않는다 — 커밋은 훅(R-1)이 보는 자리에서 한다. 항상 rc 0.
set -u
SPECOPS="${SPECOPS_ROOT:-.specops}"

[ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || { echo "STAGE: none — git 저장소가 아니다"; exit 0; }
list=""
for f in session-progress.md freelog.md .gitignore "$@"; do
  # 무시되는 파일은 status 에 나오지 않는다 — .specops 를 통째로 무시하는 저장소는 none 이 된다.
  [ -n "$(git status --porcelain -- "$SPECOPS/$f" 2>/dev/null)" ] || continue
  list="$list $SPECOPS/$f"
done
# 요구사항 표 — 검증 통과 때 스크립트가 적은 `관련 spec` 칸(fr-done.sh). FR 행만 바뀌었을 때 싣는다(사용자가 고치던 글은 섞지 않는다).
r="$SPECOPS/memory/requirements.md"
d=$(git diff HEAD -- "$r" 2>/dev/null | grep -E '^[-+]' | grep -vE '^(\+\+\+|---) ')
note=""
if [ -n "$d" ] && ! printf '%s\n' "$d" | grep -qvE '^[-+]\|[ *`]*FR-[0-9]'; then
  case " $list " in *" $r "*) ;; *) list="$list $r" ;; esac
elif printf '%s\n' "$d" | grep -qE '^\+\|[ *`]*FR-[0-9]'; then
  note="NOTE: $r 에 다른 수정이 섞여 있어 뺐다 — 완료 기록(관련 spec 칸)을 이 PR 에 넣으려면 내용을 확인하고 직접 git add 한다"
fi
if [ -n "$list" ]; then echo "STAGE:$list"; else echo "STAGE: none — 커밋할 기록이 없다"; fi
[ -z "$note" ] || echo "$note"
exit 0
