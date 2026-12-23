#!/usr/bin/env bash
# 내용이 그대로인 파일 이동 찾기 (20261224) — basic-path.sh seal 이 "계획 때 없던 위험 신호" 를 볼 때만 쓴다.
# Usage: printf '%s\n' <변경 파일…> | pure-moves.sh <기준 커밋>
#   stdout: `<옛 경로>\t<새 경로>\t<옛 폴더 조각>\t<새 폴더 조각>` 한 줄에 한 쌍 · rc 0 (없으면 빈 출력 · 판단할 수 없으면 쌍으로 치지 않는다)
#
# 쌍이 되는 조건(전부): ① 기준 커밋에 있던 파일이 작업 트리에서 사라졌고 같은 이름의 새 파일이 생겼다
#   ② 옛 폴더 이름을 새 이름으로 바꾸면(`a/b` 와 `a.b` 두 꼴) 내용이 바이트까지 같다 ③ 파일의 위치가 동작을 정하지 않는 언어다.
#   JS·TS·PHP·SQL·yml 은 넣지 않는다 — 폴더가 곧 주소(라우트)·실행 순서·워크플로인 틀이 있어 옮기기만 해도 동작이 바뀐다.
#   옛 파일 하나는 새 파일 하나와만 짝이 된다(복사본은 새 파일이다).
# risk-profile.sh 의 `--no-renames` 는 그대로 둔다 — 코드를 문서로 개명해 면제를 받는 길을 막는 장치다(test-risk-profile.sh T9).
set -u
BASE="${1:-}"
git rev-parse --verify --quiet "$BASE^{commit}" >/dev/null 2>&1 || exit 0

# 두 경로의 다른 가운데 조각 — 폴더 이름의 부분 문자열로 엉뚱한 곳이 바뀌지 않게 앞 폴더 하나를 붙인다.
#   stdout: `<치환 전>\t<치환 후>\t<옛 조각>\t<새 조각>` · 한쪽 가운데가 비었으면(상위 폴더만 더함) 치환하지 않는다(앞 두 칸이 `-`).
_mids() {  # <옛 경로> <새 경로>
  awk -v o="$1" -v n="$2" 'BEGIN {
    a = split(o, x, "/"); b = split(n, y, "/"); i = 1
    while (i < a && i < b && x[i] == y[i]) i++
    while (a > i && b > i && x[a - 1] == y[b - 1]) { a--; b-- }
    for (k = i; k < a; k++) om = om "/" x[k]
    for (k = i; k < b; k++) nm = nm "/" y[k]
    pre = (i > 1) ? x[i - 1] : ""
    if (om != "" && nm != "" && pre != "") printf "%s\t%s", pre om, pre nm; else printf "-\t-"
    # 위험 신호를 견줄 조각 — 앞뒤 폴더를 하나씩 붙인다(신호 규칙이 `/api/` 처럼 경계를 본다)
    printf "\t%s\t%s\n", "/" pre om "/" ((x[a] == x[split(o, z, "/")]) ? "" : x[a] "/"), "/" pre nm "/" ((y[b] == y[split(n, z, "/")]) ? "" : y[b] "/")
  }'
}
_same() {  # <옛 경로> <새 경로> <치환 전> <치환 후>
  if [ "$3" = "-" ]; then git show "$BASE:$1" 2>/dev/null | cmp -s - "$2"; return; fi
  git show "$BASE:$1" 2>/dev/null | O="$3" N="$4" perl -0777 -pe '
    BEGIN { ($o, $n) = ($ENV{O}, $ENV{N}); ($od, $nd) = ($o, $n); tr{/}{.} for $od, $nd }
    s/(?<![\w])\Q$od\E(?![\w])/$nd/g; s/(?<![\w])\Q$o\E(?![\w])/$n/g' | cmp -s - "$2"
}

gone=""; came=""
while IFS= read -r f; do
  case "$f" in *.java|*.kt|*.scala|*.groovy|*.cs|*.swift) ;; *) continue ;; esac
  case "$f" in *"	"*) continue ;; esac
  if git cat-file -e "$BASE:$f" 2>/dev/null; then [ -e "$f" ] || gone="$gone$f
"; elif [ -f "$f" ] && [ ! -L "$f" ]; then came="$came$f
"; fi
done
[ -n "$gone" ] && [ -n "$came" ] || exit 0

while IFS= read -r new; do
  [ -n "$new" ] || continue
  while IFS= read -r old; do
    [ -n "$old" ] && [ "${old##*/}" = "${new##*/}" ] || continue
    IFS='	' read -r from to octx nctx <<EOF
$(_mids "$old" "$new")
EOF
    _same "$old" "$new" "$from" "$to" || continue
    printf '%s\t%s\t%s\t%s\n' "$old" "$new" "$octx" "$nctx"
    gone=$(printf '%s' "$gone" | grep -vxF -- "$old")
    break
  done <<EOF
$gone
EOF
done <<EOF
$came
EOF
exit 0
