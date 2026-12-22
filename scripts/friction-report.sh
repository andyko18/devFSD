#!/usr/bin/env bash
# friction-report.sh — 커밋·PR 차단이 되풀이되거나 우회로 나가면 결함함에 올린다 (20261222)
#
# Usage: friction-report.sh deny --rule <R-1|R-2> [--exec <값>] [--anchor <값>] [--receipt <값>]
#        friction-report.sh bypass [--cat <우회 분류>]
#   cwd = `.specops` 가 있는 프로젝트 폴더. pretool-governance.sh 가 차단·인라인 우회 때 뒤에서 부른다.
#
# 왜: 차단과 우회는 프로젝트의 friction-log 에만 남아 개발자에게 닿지 않았다. 하류 실측(20261222)에서 같은 커밋이
#   10분에 4번 막히고 우회로 2번 나갔는데 결함함에는 0건이었다 — 오류 없이 틀리게 도는 결함은 bash 오류 감시에 안 잡힌다.
# 무엇을 올리나 (한 번 막힌 것은 정상 동작이라 올리지 않는다):
#   · 반복 — WINDOW 초 안의 REPEAT 번째 차단 (그 뒤 차단은 창이 비워질 때까지 다시 올리지 않는다)
#   · 차단 뒤 우회 — 창 안에 차단이 있는데 인라인 우회로 나갔다
#   · 차단 없는 우회 — 막히기 전에 우회부터 썼다(낮음)
# 담는 것: 규칙 이름과 판정기가 낸 원인 낱말(정해진 값)뿐이다. 명령·파일 이름·우회 사유 글은 담지 않는다.
#   익명 전송은 종류 이름 하나만 나간다 — 항목·알림·끄는 법은 defect-send.sh 머리가 유일한 정의다.
# 올리지 않는 때: `.specops` 없음 · 임시 폴더의 프로젝트(테스트 픽스처) · devFSD 저장소 자신(defect-report 가 거른다)
# Exit: 항상 0 — 보고 실패가 훅을 막지 않는다.
set -u
umask 077
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 0
WINDOW=900
REPEAT=3
STREAK=".specops/.friction-streak"
COMPONENT=hooks/pretool-governance.sh

# 판정기 낱말만 통과시킨다 — 빗금은 `n/a` 하나만 받는다(소문자뿐인 경로 `/home/x/secret` 이 낱말로 통과하던 것 · CI 리눅스가 찾음)
_tok() { case "${1:-}" in n/a) printf 'n/a' ;; ''|*[!a-z0-9-]*) printf 'unknown' ;; *) printf '%s' "$1" | cut -c1-30 ;; esac; }
_in_temp() {
  [ "${DEVFSD_FRICTION_ALLOW_TMP:-}" = 1 ] && return 1
  local here t; here=$(pwd -P)
  for t in "${TMPDIR:-/tmp}" /tmp /private/tmp /var/folders /private/var/folders; do
    t=$(cd "$t" 2>/dev/null && pwd -P) || continue
    case "$here/" in "$t"/*) return 0 ;; esac
  done
  return 1
}
# 원인 축 — receipt(영수증 창이 열려 있다) > stale(검증 뒤 바뀜) > exec(실행 증거) > anchor(기록) > other
_axis() {  # <exec> <anchor> <receipt>
  case "$3" in open-*|quick-*) echo receipt; return ;; esac
  case "$1:$2" in vstale:*|*:stale) echo stale; return ;; esac
  case "$1" in ok|unknown|n/a) ;; *) echo exec; return ;; esac
  case "$2" in ok|unknown|n/a) echo other ;; *) echo anchor ;; esac
}
_report() {  # <kind> <severity> <증상>
  bash "$HERE/defect-report.sh" add --component "$COMPONENT" --symptom "$3" --severity "$2" --source friction --kind "$1" >/dev/null 2>&1
}
_recent() {  # 창 안의 줄만
  [ -f "$STREAK" ] && [ ! -L "$STREAK" ] || return 0
  awk -F'\t' -v min="$(( $(date +%s) - WINDOW ))" '$1 ~ /^[0-9]+$/ && $1 >= min' "$STREAK"
}

[ -d .specops ] && [ ! -L .specops ] || exit 0
_in_temp && exit 0
[ ! -L "$STREAK" ] || exit 0

cmd=${1:-}; [ $# -gt 0 ] && shift
rule="" ex="" an="" rc="" cat=""
while [ $# -ge 2 ]; do
  case "$1" in --rule) rule=$2 ;; --exec) ex=$2 ;; --anchor) an=$2 ;; --receipt) rc=$2 ;; --cat) cat=$2 ;; esac
  shift 2
done

case "$cmd" in
  deny)
    case "$rule" in R-[0-9]) ;; *) exit 0 ;; esac
    ex=$(_tok "$ex"); an=$(_tok "$an"); rc=$(_tok "$rc")
    kept=$(_recent)
    line=$(printf '%s\t%s\t%s\t%s\t%s' "$(date +%s)" "$rule" "$ex" "$an" "$rc")
    printf '%s\n' ${kept:+"$kept"} "$line" > "$STREAK" 2>/dev/null || exit 0
    n=$(grep -c '' "$STREAK" 2>/dev/null || echo 0)
    [ "$n" -eq "$REPEAT" ] || exit 0
    _report "friction-repeat-$(_axis "$ex" "$an" "$rc")" medium \
      "커밋·PR 차단이 $((WINDOW / 60))분 안에 ${REPEAT}회 반복됐다 — ${rule} exec=${ex} anchor=${an} receipt=${rc}"
    ;;
  bypass)
    cat=$(_tok "$cat")
    last=$(_recent | tail -1)
    if [ -n "$last" ]; then
      IFS=$'\t' read -r _ rule ex an rc <<< "$last"
      rm -f "$STREAK"
      _report "friction-bypass-$(_axis "$ex" "$an" "$rc")" medium \
        "차단 뒤 우회로 나갔다 — 직전 차단 ${rule} exec=${ex} anchor=${an} receipt=${rc} · 우회 분류 ${cat}"
    else
      _report friction-bypass-cold low "차단 없이 우회로 나갔다 — 우회 분류 ${cat}"
    fi
    ;;
esac
exit 0
