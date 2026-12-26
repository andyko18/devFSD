#!/usr/bin/env bash
# fr-done.sh — 요구사항 표의 FR 이 끝났는지 적고 읽는다 (20261226)
# Usage:
#   fr-done.sh record <FID>          검증을 통과한 FID 가 완성한 FR 의 `관련 spec` 칸에 FID 를 적는다
#   fr-done.sh list [<requirements>] 끝난 FR — `<FR-ID>|<FID,FID…>` 한 줄씩
#   fr-done.sh candidates            표에는 비어 있으나 진행 기록으로는 끝난 것으로 보이는 FR — 같은 꼴
#   fr-done.sh adopt <--all|FR-ID…>  candidates 가 낸 것 가운데 고른 것을 표에 적는다
#   fr-done.sh deferred <queue.md>   PENDING 인데 설명에 미룬 결정이 남은 FR — `<FR-ID>|<설명>`
#   fr-done.sh next                  다음에 할 마일스톤 안내 1줄(`NEXT: …`)
# Exit: 0 (읽을 것이 없으면 빈 출력) · 2 = 사용법
#
# 왜: `/start-all` 은 요구사항 표만 보고 대상을 고르는데 끝난 FR 을 표에 적는 경로가 공통부뿐이었다 — M1 을 끝내고 다시
#   부르면 M1 이 또 대상이 되고, `/start`·`/basic` 으로 만든 FR 도 다시 구현 대상이 됐다(하류 실측: M2 대상 11건 중 7건이 검증 통과).
#
# 끝났다고 보는 조건 — 칸에 FID 가 있다는 것만으로는 부족하다(손으로 미리 적은 표가 있다):
#   칸의 FID **전부**가 진행 기록에서 마지막 /verify 가 PASS(또는 검증 기록 없이 /lifecycle DONE)다. 진행 기록에 절이 없는 FID 는
#   이 컴퓨터에 spec 도 없을 때만 끝난 것으로 본다(정리된 옛 작업). 칸에 일부·진행·예정·보류가 적혀 있으면 끝나지 않은 것이다.
#   다시 만들려면 사용자가 그 칸을 비운다.
# 어느 FR 을 완성했는가: spec 의 `**§FR**: FR-27, FR-28` 줄 + batch queue 의 그 FID 행. `FR-21(일부)` 처럼 적은 것은 적지 않는다.
set -u

SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SPECOPS="${SPECOPS_ROOT:-.specops}"; SPECOPS="${SPECOPS%/}"
REQ="${FR_DONE_REQ:-$SPECOPS/memory/requirements.md}"   # worktree 에서는 기록과 표의 폴더가 다를 수 있다(session-progress-append.sh)
export FR_SET_REQ="$REQ"
SET="$SELF/fr-set-fid.sh"
CLS="$SELF/check-fr-table.sh"
FID_RE='^[0-9]{8}-[a-z0-9-]+$'
_usage() { echo "usage: $0 {record <FID> | list [<requirements>] | candidates | adopt <--all|FR-ID…> | deferred <queue.md> | next}" >&2; exit 2; }

_rows() { FR_SET_REQ="$REQ" bash "$SET" --rows 2>/dev/null; }   # <ID>\037<칸 수>\037<마지막 칸>

# 진행 기록의 FID 별 상태 — `<FID>|<done|open>` (절은 최신 줄이 위다)
_progress() {
  [ -f "$SPECOPS/session-progress.md" ] || return 0
  LC_ALL=C awk '
    function flush() { if (fid != "") print fid "|" ((v == "PASS" || (v == "" && life)) ? "done" : "open") }
    /^## / { flush(); fid = ""; v = ""; life = 0; if ($2 ~ /^[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[a-z0-9-]+$/) fid = $2; next }
    fid != "" && /^- [0-9-]+ [0-9:]+ \/verify / { if (v == "") v = $5 }
    fid != "" && /^- [0-9-]+ [0-9:]+ \/lifecycle DONE/ { life = 1 }
    END { flush() }' "$SPECOPS/session-progress.md"
}

_list() {
  local prog id n cell fids f st ok
  prog=$(_progress)
  _rows | while IFS=$'\037' read -r id n cell; do
    [ "${n:-0}" -ge 5 ] || continue
    printf '%s' "$cell" | grep -qE '일부|부분|진행|예정|보류' && continue
    fids=$(printf '%s' "$cell" | grep -oE '[0-9]{8}-[a-z0-9-]+' | sort -u)
    [ -n "$fids" ] || continue
    ok=1
    for f in $fids; do
      st=$(printf '%s\n' "$prog" | awk -F'|' -v f="$f" '$1 == f { print $2; exit }')
      case "$st" in
        done) ;;
        "") [ ! -f "$SPECOPS/$f/spec.md" ] || ok=0 ;;
        *) ok=0 ;;
      esac
    done
    [ "$ok" = 1 ] && printf '%s|%s\n' "$id" "$(printf '%s\n' "$fids" | paste -sd, -)"
  done
  return 0
}

_candidates() {
  local elig empty found
  [ -f "$REQ" ] && [ -f "$SPECOPS/session-progress.md" ] || return 0
  elig=$(bash "$CLS" --classify "$REQ" 2>/dev/null | awk -F'|' '$1 == "ELIGIBLE" { print $2 }')
  [ -n "$elig" ] || return 0
  # 칸이 빈 FR 만 — 무엇이든 적혀 있으면 사용자가 정한 것이다.
  empty=$(_rows | awk -F'\037' '$2 >= 5 && ($3 == "" || $3 ~ /^(\(TBD\)|TBD|tbd|-|—|\(미정\))$/) { print $1 }')
  # 제목에 FR 이 적힌 끝난 절(`FR-25·26` 처럼 붙여 쓴 뒤 번호도 읽는다) + 지난 batch 의 IMPL_DONE·MERGED 행
  found=$({
    LC_ALL=C awk -v prog="$(_progress | tr '\n' ' ')" '
      /^## [0-9]/ && index(" " prog, " " $2 "|done ") {
        if ($0 ~ /일부|부분|조사|검토/) next
        s = $0
        while (match(s, /FR-[0-9][0-9A-Za-z]*((·|,|\/)[0-9]+)*/)) {
          t = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
          sub(/^FR-/, "", t); gsub(/·|,|\//, " ", t); n = split(t, a, " ")
          for (i = 1; i <= n; i++) print "FR-" a[i] "|" $2
        }
      }' "$SPECOPS/session-progress.md"
    _queue_rows | awk -F'|' '$3 == "IMPL_DONE" || $3 == "MERGED" { print $1 "|" $2 }' \
      | while IFS='|' read -r id f; do _progress | grep -qxF "$f|done" && echo "$id|$f"; done
  } | sort -u)
  printf '%s\n' "$elig" | while IFS= read -r id; do
    printf '%s\n' "$empty" | grep -qxF "$id" || continue
    f=$(printf '%s\n' "$found" | awk -F'|' -v id="$id" '$1 == id { print $2 }' | paste -sd, -)
    [ -n "$f" ] && printf '%s|%s\n' "$id" "$f"
  done
  return 0
}

# 모든 batch queue 의 `<FR>|<FID>|<Status>`
_queue_rows() {
  local q
  # shellcheck source=/dev/null
  . "$SELF/queue-lib.sh" 2>/dev/null || return 0
  for q in "$SPECOPS"/batch-*/queue.md; do
    [ -f "$q" ] || continue
    awk -F'|' "$QUEUE_AWK_QNORM"' /^[[:space:]]*\|/ {
      st = ""; for (i = NF; i >= 1; i--) if (qnorm($i) != "") { st = qnorm($i); break }
      if (qnorm($2) ~ /^FR-[0-9]/) print qnorm($2) "|" qnorm($3) "|" st }' "$q"
  done
  return 0
}

case "${1:-}" in
  record)
    FID="${2:-}"
    printf '%s' "$FID" | grep -qE "$FID_RE" || _usage
    [ -f "$REQ" ] && [ ! -L "$SPECOPS" ] && [ ! -f "$SPECOPS/$FID/.fixture" ] || exit 0
    _progress | grep -qxF "$FID|done" || exit 0
    frs=$({
      sed -n 's/^\*\*§FR\*\*:[[:space:]]*//p' "$SPECOPS/$FID/spec.md" 2>/dev/null | head -1 | sed 's/·/,/g' | tr ',' '\n' \
        | grep -vE '일부|부분|<|\{\{' | grep -oE 'FR-[0-9][0-9A-Za-z]*'
      _queue_rows | awk -F'|' -v f="$FID" '$2 == f { print $1 }'
    } | sort -u)
    [ -n "$frs" ] || exit 0
    # shellcheck disable=SC2086  # FR-ID 는 공백이 없다
    SPECOPS_ROOT="$SPECOPS" bash "$SET" "$FID" $frs 2>&1 | grep -v '이미 ' | sed 's/^FR-SET-FID:/FR-DONE:/'
    ;;
  list)
    if [ -n "${2:-}" ]; then
      REQ="$2"
      case "$REQ" in */memory/requirements.md) SPECOPS=${REQ%/memory/requirements.md} ;; memory/requirements.md) SPECOPS=. ;; esac
    fi
    [ -f "$REQ" ] || exit 0
    _list
    ;;
  candidates) _candidates ;;
  adopt)
    shift; [ $# -ge 1 ] || _usage
    cand=$(_candidates)
    [ "$1" = "--all" ] && { ids=$(printf '%s\n' "$cand" | cut -d'|' -f1); } || ids=$(printf '%s\n' "$@")
    for id in $ids; do
      fids=$(printf '%s\n' "$cand" | awk -F'|' -v id="$id" '$1 == id { print $2 }')
      [ -n "$fids" ] || { echo "FR-DONE: $id — 끝난 것으로 보이는 기록이 없다" >&2; continue; }
      for f in $(printf '%s' "$fids" | tr ',' ' '); do SPECOPS_ROOT="$SPECOPS" bash "$SET" "$f" "$id" | sed 's/^FR-SET-FID:/FR-DONE:/'; done
    done
    ;;
  deferred)
    [ -f "${2:-}" ] || _usage
    awk -F'|' '/^\| *FR-/ { st = $(NF - 1); gsub(/ /, "", st); id = $2; gsub(/ /, "", id); d = $4
      if (st == "PENDING" && d ~ /미확정|미룬 결정|시점에 분해|시점에 정|착수 때|착수 시|나중에 정|추후/) { gsub(/^ +| +$/, "", d); print id "|" d } }' "$2"
    ;;
  next)
    [ -f "$REQ" ] || exit 0
    out=$(bash "$CLS" --classify --skip-done --milestone first "$REQ" 2>/dev/null) || exit 0
    sum=$(printf '%s\n' "$out" | grep '^SUMMARY|' | tail -1)
    n=$(printf '%s' "$sum" | sed -n 's/.*|eligible=\([0-9]*\).*/\1/p')
    ms=$(printf '%s' "$sum" | sed -n 's/.*|milestone=\([^|]*\).*/\1/p')
    if [ "${n:-0}" -eq 0 ]; then echo "NEXT: 요구사항 표의 기능 FR 이 모두 끝났다 — PR 을 머지하면 된다"; exit 0; fi
    ids=$(printf '%s\n' "$out" | awk -F'|' '$1 == "ELIGIBLE" { print $2 }' | paste -sd, - | sed 's/,/, /g')
    [ "$ms" = "-" ] && ms=""
    c=$(_candidates | cut -d'|' -f1 | while IFS= read -r id; do printf '%s\n' "$out" | grep -q "^ELIGIBLE|$id|" && echo "$id"; done | wc -l | tr -d ' ')
    seen=""; [ "$c" -gt 0 ] && seen=" · 이 중 ${c}건은 이미 끝난 것으로 보인다(시작할 때 확인한다)"
    echo "NEXT: PR 을 머지한 뒤 /start-all${ms:+ --milestone $ms} — ${ms:+$ms }남은 기능 ${n}건($ids)$seen"
    ;;
  *) _usage ;;
esac
exit 0
