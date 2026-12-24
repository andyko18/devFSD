#!/usr/bin/env bash
# init-resume-check.sh — 끝나지 않은 /init-project 를 한 줄로 알린다 (20261224 · 읽기 전용)
#
# 왜: bash 단계가 골격을 만든 뒤 보강·승인 중에 멈추면 새 세션·/status·/start 어디에서도 알리지 않았다
#   (진행 기록은 종결 때 처음 생긴다). 실사용 1건은 약 13시간 멈춰 있었고 사용자가 물어서야 이어졌다.
# 판정: `.specops/.init-written`(init 이 쓴 파일 목록 — 종결이 지운다)에 있는 파일이 아직 HEAD 에 없으면 미완이다.
#   손으로 커밋했으면 목록만 남으므로 조용하다. git 저장소가 아니면 판정하지 않는다.
# 출력: 미완이면 `INIT-UNFINISHED: …` 1줄, 아니면 무출력. 항상 rc 0 — 알림이지 차단이 아니다.
set -u

SPECOPS="${SPECOPS_ROOT:-.specops}"
LIST="$SPECOPS/.init-written"
[ -f "$LIST" ] && [ ! -L "$LIST" ] || exit 0
ROOT=$(cd "$(dirname "$SPECOPS")" 2>/dev/null && pwd) || exit 0
git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 || exit 0

n=0
while IFS= read -r f; do
  [ -n "$f" ] && [ -f "$ROOT/$f" ] || continue
  git -C "$ROOT" cat-file -e "HEAD:./$f" 2>/dev/null || n=$((n + 1))
done < "$LIST"
[ "$n" -gt 0 ] || exit 0

# 가장 멀리 간 단계 — 표시(`--mark`)는 모델이 남겨 빠질 수 있다. 없으면 골격까지로 본다.
stage="문서 골격까지 만들었다"
marks=$(cut -f2 "$SPECOPS/.init-timing" 2>/dev/null || true)
case "
$marks
" in
  *"
approved
"*) stage="승인 표시까지 있고 커밋만 남았다" ;;
  *"
review
"*) stage="설계 리뷰까지 끝났고 사용자 승인이 남았다" ;;
  *"
enrich
"*) stage="문서 보강까지 끝났고 설계 리뷰와 승인이 남았다" ;;
  *"
interview
"*) stage="인터뷰까지 끝났고 문서 보강이 남았다" ;;
esac
echo "INIT-UNFINISHED: /init-project 가 끝나지 않았다 — 커밋 전 문서 ${n}개 · ${stage}. 이어가기: /init-project --enrich"
exit 0
