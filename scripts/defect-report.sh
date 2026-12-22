#!/usr/bin/env bash
# defect-report.sh — 하류 프로젝트에서 드러난 devFSD 자체 결함을 이 컴퓨터의 결함함에 모은다 (20261219)
#
# Usage: defect-report.sh add --component <플러그인 상대 경로> --symptom "<한 줄>" [--severity high|medium|low] [--source <출처>] [--kind <마찰 종류>]
#        defect-report.sh scan-text --source <출처>      stdin 글에서 플러그인 부품 이름을 찾아 보고한다(없으면 조용히 끝)
#        defect-report.sh list [--all] [--json]          열린 결함(심각도·횟수 순) · --all 은 끝난 것까지
#        defect-report.sh set <id> <상태> ["<한 줄>"]    open|fixing|pr|held|rejected|fixed
#        defect-report.sh import                         수집 서버에서 받은 JSON(stdin)을 넣는다(defect-send.sh pull 이 부른다)
# 저장: ${DEVFSD_HOME:-~/.claude/devfsd}/defects.json (0600). 이 파일은 밖으로 나가지 않는다.
#   기계가 본 bash 오류(source=runtime)와 마찰(source=friction — friction-report.sh)만 defect-send.sh 가 5가지 값으로 줄여 익명 전송한다 — 항목·끄는 법은 그 파일 머리.
# 담는 것: 부품 경로·증상 한 줄(마스킹)·횟수·버전·프로젝트 지문(해시). 프로젝트 이름·경로·코드·요청 문장은 담지 않는다.
# Exit: 0 기록·무시 · 1 기록 못 함 · 2 인자 오류
#   부르는 쪽(gbrain-append · 관제판 모듈)은 rc 를 보지 않는다 — 보고 실패가 작업을 막지 않는다.
set -u
umask 077
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
PLUGIN=$(cd "$HERE/.." && pwd) || exit 1
BOX="${DEVFSD_HOME:-$HOME/.claude/devfsd}"
DB="$BOX/defects.json"
LOCK="$BOX/.defects.lock"
SYMPTOM_MAX=300

_usage() { sed -n '4,7p' "${BASH_SOURCE[0]}" | sed 's/^# //' >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "defect-report: jq 없음" >&2; exit 1; }

_lock() {
  local i=0
  mkdir -p "$BOX" 2>/dev/null || return 1
  while ! mkdir "$LOCK" 2>/dev/null; do
    i=$((i + 1))
    # 죽은 프로세스가 남긴 잠금은 1분 뒤 치운다
    [ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ] && { rmdir "$LOCK" 2>/dev/null; continue; }
    [ "$i" -ge 50 ] && return 1
    sleep 0.1
  done
  trap 'rmdir "$LOCK" 2>/dev/null' EXIT
}
_unlock() { rmdir "$LOCK" 2>/dev/null; trap - EXIT; }
_hash() { { shasum -a 256 2>/dev/null || sha256sum; } | cut -c1-12; }
_db() { if [ -s "$DB" ]; then cat "$DB"; else echo '[]'; fi; }
_write() {  # stdin → DB (원자 교체 · 깨진 JSON 은 쓰지 않는다)
  local t; t=$(mktemp "$BOX/.defects.XXXXXX") || return 1
  if cat > "$t" && jq -e 'type == "array"' "$t" >/dev/null 2>&1; then mv "$t" "$DB"; else rm -f "$t"; return 1; fi
}

# 플러그인 안의 실제 파일만 부품으로 받는다 — 경로 이탈(..)과 없는 파일은 거른다
_component_ok() {
  case "$1" in ''|/*|*..*|*[!A-Za-z0-9._/-]*) return 1 ;; esac
  case "$1" in scripts/*|hooks/*|skills/*|commands/*|agents/*|templates/*) [ -f "$PLUGIN/$1" ] ;; *) return 1 ;; esac
}
# devFSD 저장소 자신에서 일하는 중이면 보고하지 않는다 — 개발 중인 오류는 하류 신호가 아니다
_in_source_repo() {
  local top; top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ "$(jq -r '.name // ""' "$top/.claude-plugin/plugin.json" 2>/dev/null)" = devfsd ]
}

cmd_add() {
  local comp="" sym="" sev=medium src=manual line=0 kind=""
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || _usage
    case "$1" in
      --component) comp=$2 ;; --symptom) sym=$2 ;; --severity) sev=$2 ;; --source) src=$2 ;; --line) line=$2 ;; --kind) kind=$2 ;; *) _usage ;;
    esac
    shift 2
  done
  case "$sev" in high|medium|low) ;; *) _usage ;; esac
  case "$src" in ''|*[!a-z-]*) _usage ;; esac
  [ -n "$sym" ] || _usage
  [ "${DEVFSD_AUTOFIX_CHILD:-}" = 1 ] && return 0
  _in_source_repo && return 0
  _component_ok "$comp" || { echo "defect-report: 플러그인 부품이 아니다: $comp" >&2; return 2; }
  # 기계가 본 bash 오류만 익명 전송 대상이다 — 사람·모델이 쓴 글(교훈·수동 보고)은 이 컴퓨터에만 남는다
  [ "$src" = runtime ] && bash "$HERE/defect-send.sh" send --component "$comp" --symptom "$sym" --line "$line" >/dev/null 2>&1
  # 마찰은 종류 이름만 나간다 — 증상 글(원인 낱말)은 이 컴퓨터에만 남는다
  [ "$src" = friction ] && [ -n "$kind" ] && bash "$HERE/defect-send.sh" send --component "$comp" --kind "$kind" >/dev/null 2>&1
  # 마스킹 실패면 남기지 않는다(gbrain-append 와 같은 fail-closed). 개인 경로는 ~ 로 줄인다.
  sym=$(printf '%s' "$sym" | tr '\n\r\t' '   ' | bash "$PLUGIN/scripts/_internal/redact.sh" --max "$SYMPTOM_MAX" 2>/dev/null) \
    || { echo "defect-report: 마스킹 불가 — 기록하지 않음" >&2; return 1; }
  # 패턴은 변수에 담아 넘긴다 — bash 3.2 는 ${v//"$PLUGIN/"/} 에서 경로 본문만 지워 '//scripts/…' 를 남긴다
  local plugin_prefix="$PLUGIN/"
  sym=${sym//"$plugin_prefix"/}; sym=${sym//"$HOME"/\~}
  local ts ver proj id key
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  ver=$(jq -r '.version // ""' "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null)
  proj=$(pwd -P | _hash)
  # 같은 부품의 같은 증상은 한 건이다 — 숫자(줄 번호·개수)는 달라도 같다고 본다
  key=$(printf '%s|%s' "$comp" "$sym" | tr 'A-Z' 'a-z' | sed -E 's/[0-9]+/N/g; s/[[:space:]]+/ /g')
  id=$(printf '%s' "$key" | _hash | cut -c1-8)
  _lock || { echo "defect-report: 잠금 실패" >&2; return 1; }
  # 끝난 결함이 더 새 버전에서 또 나오면 다시 연다(재발). 병합 전 PR·보류는 횟수만 올린다.
  _db | jq --arg id "$id" --arg ts "$ts" --arg c "$comp" --arg s "$sym" --arg v "$sev" --arg ver "$ver" --arg p "$proj" --arg src "$src" '
    if any(.[]; .id == $id) then map(if .id == $id then
        .count += 1 | .last_ts = $ts | .projects = ((.projects + [$p]) | unique)
        | (if .status == "fixed" and .version != $ver then .status = "open" | .note = "재발" else . end)
        | .version = $ver
      else . end)
    else . + [{id:$id, ts:$ts, last_ts:$ts, component:$c, symptom:$s, severity:$v, count:1, projects:[$p], version:$ver, source:$src, status:"open"}] end' \
    | _write
  local rc=$?
  _unlock
  [ "$rc" -eq 0 ] || return 1
  echo "DEFECT: $id $comp"
  # 자동 수정을 켠 컴퓨터(플러그인 관리자)에서만 이어진다 — 기본은 꺼짐. 마찰은 사람이 원인을 읽어야 해서 넘기지 않는다
  [ "$src" != friction ] && [ -f "$BOX/autofix.json" ] && bash "$PLUGIN/scripts/defect-autofix.sh" kick >/dev/null 2>&1
  return 0
}

# 교훈 글에 devFSD 스크립트·훅 이름이 있으면 그 부품의 결함 후보로 넘긴다(관리자가 읽기 전에는 묻혀 있던 신호다)
cmd_scan() {
  local src=learning text tok f
  [ "${1:-}" = --source ] && src=${2:-learning}
  text=$(cat)
  for tok in $(printf '%s' "$text" | grep -oE '[a-z0-9]+(-[a-z0-9]+)+(\.sh)?' | sed 's/\.sh$//' | sort -u); do
    for f in "scripts/_internal/$tok.sh" "scripts/$tok.sh" "hooks/$tok.sh"; do
      [ -f "$PLUGIN/$f" ] || continue
      cmd_add --component "$f" --symptom "$text" --source "$src"
      return 0   # 글 하나는 결함 하나다
    done
  done
  return 0
}

# 수집 서버에서 받은 목록(stdin) → 결함함. 서버 글도 믿지 않는다: 형식을 다시 검사하고, 증상은 여기서 정해진 문장으로 만든다.
#   지금 버전의 결함만 받는다 — 옛 버전의 결함은 이미 고쳐졌을 수 있어 자동 수정이 헛돈다.
cmd_import() {
  local rows ver ts n=0 comp kind line cnt id sym src
  ver=$(jq -r '.version // ""' "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null)
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  rows=$(jq -r --arg v "$ver" '
    [.defects[] | select(.version == $v)
      | select((.component | type) == "string" and (.kind | type) == "string" and (.line | type) == "number" and (.count | type) == "number")
      | select(.kind | test("^[a-z-]{1,30}$")) | select(.component | test("^[A-Za-z0-9._/-]{1,120}$"))]
    | group_by([.component, .kind, .line])[] | [.[0].component, .[0].kind, (.[0].line | floor), (map(.count) | add | floor)] | @tsv' 2>/dev/null) \
    || { echo "defect-report: 받은 목록을 읽을 수 없다" >&2; return 1; }
  _lock || { echo "defect-report: 잠금 실패" >&2; return 1; }
  while IFS=$'\t' read -r comp kind line cnt; do
    [ -n "$comp" ] && _component_ok "$comp" || continue
    id=$(printf 'remote|%s|%s|%s|%s' "$comp" "$kind" "$line" "$ver" | _hash | cut -c1-8)
    sym="bash 오류($kind) ${line}번째 줄 — 다른 사용자에게서 모인 보고"; src=remote
    case "$kind" in friction-*) sym="마찰($kind) — 다른 사용자에게서 모인 보고"; src=remote-friction ;; esac
    _db | jq --arg id "$id" --arg ts "$ts" --arg c "$comp" --arg s "$sym" --arg src "$src" --arg ver "$ver" --argjson n "$cnt" '
      if any(.[]; .id == $id) then map(if .id == $id then .count = $n | .last_ts = $ts else . end)
      else . + [{id:$id, ts:$ts, last_ts:$ts, component:$c, symptom:$s, severity:"medium", count:$n, projects:[], version:$ver, source:$src, status:"open"}] end' \
      | _write && n=$((n + 1))
  done <<< "$rows"
  _unlock
  echo "IMPORT: $n"
}

cmd_list() {
  local all=false json=0
  while [ $# -gt 0 ]; do case "$1" in --all) all=true ;; --json) json=1 ;; *) _usage ;; esac; shift; done
  local out
  out=$(_db | jq --argjson all "$all" '
    map(select($all or (.status | IN("open","fixing","pr","held"))))
    | sort_by([({"high":0,"medium":1,"low":2}[.severity] // 3), -(.projects | length), -.count, .ts])') || return 1
  [ "$json" = 1 ] && { printf '%s\n' "$out"; return 0; }
  [ "$out" = "[]" ] && { echo "DEFECTS: 0"; return 0; }
  printf '%s' "$out" | jq -r '"DEFECTS: \(length)", (.[] | "\(.id) [\(.status)] \(.severity) \(.count)회·프로젝트 \(.projects | length)곳 \(.component) — \(.symptom)" + (if (.note // "") != "" then " (\(.note))" else "" end))'
}

cmd_set() {
  local id=${1:-} st=${2:-} note=${3:-}
  case "$st" in open|fixing|pr|held|rejected|fixed) ;; *) _usage ;; esac
  _lock || return 1
  if ! _db | jq -e --arg id "$id" 'any(.[]; .id == $id)' >/dev/null; then _unlock; echo "defect-report: 없는 id $id" >&2; return 1; fi
  _db | jq --arg id "$id" --arg st "$st" --arg n "$note" 'map(if .id == $id then .status = $st | .note = $n else . end)' | _write
  local rc=$?
  _unlock
  return "$rc"
}

c=${1:-}; [ $# -gt 0 ] && shift
case "$c" in
  add) cmd_add "$@" ;;
  scan-text) cmd_scan "$@" ;;
  import) cmd_import ;;
  list) cmd_list "$@" ;;
  set) cmd_set "$@" ;;
  *) _usage ;;
esac
