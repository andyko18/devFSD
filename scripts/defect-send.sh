#!/usr/bin/env bash
# defect-send.sh — devFSD 스크립트 오류를 수집 서버로 익명 전송하고, 관리자는 모인 것을 받아 온다 (20261219)
#
# Usage: defect-send.sh notice            알림을 아직 안 했으면 한 줄을 내고 한 것으로 적는다(세션 시작 훅이 부른다)
#        defect-send.sh send --component <경로> --symptom "<bash 오류 문구>" --line <줄 번호>
#        defect-send.sh send --component <경로> --kind <마찰 종류>      커밋·PR 차단의 반복·우회(friction-report.sh)
#        defect-send.sh on | off | status
#        defect-send.sh pull              관리자 전용 — 서버의 결함을 결함함에 넣는다($BOX/collector-token 필요)
# 보내는 것은 5가지뿐이다: 스크립트 경로 · 오류 종류(정해진 목록) · 줄 번호 · devFSD 버전 · 운영체제.
#   오류 문구 자체는 보내지 않는다(변수 이름·경로가 섞일 수 있다) — 여기서 종류로 바꾼 뒤 버린다.
#   마찰은 같은 5가지에 종류만 다르다(FRICTION_KINDS — 차단 반복·우회 + 원인 축). 명령·파일·우회 사유는 받지도 않는다.
#   마찰 전송은 그 사실을 알린 뒤에만 한다($BOX/report-noticed-friction) — 오류 전송만 알린 사용자에게 몰래 늘리지 않는다.
# 보내지 않는 때: 주소가 비어 있음 · 알림을 아직 안 함 · off · DO_NOT_TRACK · devFSD 저장소 안(defect-report 가 거른다)
# Exit: 0 (보내지 않은 것도 0) · 1 pull 실패 · 2 인자 오류
set -u
umask 077
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
PLUGIN=$(cd "$HERE/.." && pwd) || exit 1
BOX="${DEVFSD_HOME:-$HOME/.claude/devfsd}"
OFF="$BOX/report-off"
NOTICED="$BOX/report-noticed"
NOTICED_FRICTION="$BOX/report-noticed-friction"
# 수집 서버(collector/src/index.js KINDS)와 같은 목록이다 — test-defect-evolve.sh 가 두 목록의 일치를 잠근다
FRICTION_KINDS="friction-repeat-receipt friction-repeat-stale friction-repeat-exec friction-repeat-anchor friction-repeat-other friction-bypass-receipt friction-bypass-stale friction-bypass-exec friction-bypass-anchor friction-bypass-other friction-bypass-cold"
TOKEN="$BOX/collector-token"
CURL="${DEVFSD_CURL_BIN:-curl}"

_usage() { sed -n '4,7p' "${BASH_SOURCE[0]}" | sed 's/^# //' >&2; exit 2; }
# 주소는 플러그인에 든 파일 한 곳 — https 만 받는다(비어 있으면 기능 전체가 쉰다)
_endpoint() {
  local u; u=$(grep -v '^#' "${DEVFSD_ENDPOINT_FILE:-$HERE/_internal/defect-endpoint.txt}" 2>/dev/null | head -1 | tr -d '[:space:]')
  case "$u" in https://*) printf '%s' "$u" ;; esac
}
_opted_out() { [ -f "$OFF" ] || { [ -n "${DO_NOT_TRACK:-}" ] && [ "${DO_NOT_TRACK}" != 0 ]; }; }
_version() { jq -r '.version // ""' "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null; }

cmd_notice() {
  [ -n "$(_endpoint)" ] && ! _opted_out || return 0
  [ ! -f "$NOTICED" ] || [ ! -f "$NOTICED_FRICTION" ] || return 0
  # 사람이 화면을 보지 않는 실행(claude -p·SDK·CI)에서는 알린 것으로 치지 않는다 — 그래서 전송도 시작되지 않는다
  case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*|'') return 0 ;; esac
  mkdir -p "$BOX" || return 0
  if [ -f "$NOTICED" ]; then
    # 오류 전송은 이미 알렸다 — 늘어난 항목만 한 번 더 알린다
    date -u +%Y-%m-%dT%H:%M:%SZ > "$NOTICED_FRICTION" || return 0
    echo "devFSD 가 익명으로 보내는 항목이 늘었습니다: 커밋·PR 차단이 되풀이되거나 우회로 나간 횟수와 원인 종류(명령·파일 이름·사유 글은 보내지 않음). 끄기: /evolve report off"
    return 0
  fi
  date -u +%Y-%m-%dT%H:%M:%SZ > "$NOTICED" && cp "$NOTICED" "$NOTICED_FRICTION" || return 0
  echo "devFSD 가 자기 스크립트의 오류와 커밋·PR 차단의 반복·우회 횟수를 익명으로 개발자에게 보냅니다(스크립트 경로·종류·줄 번호·버전·운영체제만 — 프로젝트 이름·코드·명령·대화는 보내지 않음). 끄기: /evolve report off"
}

_kind() {
  case "$1" in
    *'unbound variable'*) echo unbound-variable ;;
    *'syntax error'*) echo syntax-error ;;
    *'command not found'*) echo command-not-found ;;
    *'bad substitution'*) echo bad-substitution ;;
    *'No such file'*) echo no-such-file ;;
    *'ermission denied'*) echo permission-denied ;;
    *'integer expression expected'*) echo integer-expected ;;
    *) echo other ;;
  esac
}

cmd_send() {
  local comp="" sym="" line=0 kind="" url os body
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || _usage
    case "$1" in --component) comp=$2 ;; --symptom) sym=$2 ;; --line) line=$2 ;; --kind) kind=$2 ;; *) _usage ;; esac
    shift 2
  done
  url=$(_endpoint)
  [ -n "$url" ] && ! _opted_out && [ -f "$NOTICED" ] || return 0
  case "$comp" in scripts/*.sh|hooks/*.sh) ;; *) return 0 ;; esac
  case "$line" in ''|*[!0-9]*) line=0 ;; esac
  if [ -n "$kind" ]; then
    # 마찰 — 정해진 목록의 이름만, 그 전송을 알린 뒤에만
    case " $FRICTION_KINDS " in *" $kind "*) ;; *) return 0 ;; esac
    [ -f "$NOTICED_FRICTION" ] || return 0
    line=0
  else
    kind=$(_kind "$sym")
  fi
  case "$(uname -s)" in Darwin) os=darwin ;; Linux) os=linux ;; MINGW*|MSYS*|CYGWIN*) os=windows ;; *) os=other ;; esac
  body=$(jq -cn --arg c "$comp" --arg k "$kind" --argjson l "$line" --arg v "$(_version)" --arg o "$os" \
    '{component:$c, kind:$k, line:$l, version:$v, os:$o}') || return 0
  # -q: 사용자 .curlrc 를 읽지 않는다(다른 헤더가 섞이지 않게)
  "$CURL" -q -sS -m 5 -A devfsd --proto '=https' -H 'content-type: application/json' --data "$body" "$url" >/dev/null 2>&1
  return 0
}

cmd_pull() {
  local url out
  url=$(_endpoint)
  [ -n "$url" ] && [ -s "$TOKEN" ] || { echo "PULL: 주소나 관리자 토큰이 없다" >&2; return 1; }
  # 토큰은 명령 인자가 아니라 표준 입력으로 넘긴다(프로세스 목록에 보이지 않게)
  out=$(printf 'header = "authorization: Bearer %s"\n' "$(tr -d '[:space:]"\\' < "$TOKEN")" \
    | "$CURL" -q -fsS -m 20 -A devfsd --proto '=https' -K - "$url" 2>/dev/null) || { echo "PULL: 서버 응답 실패" >&2; return 1; }
  printf '%s' "$out" | bash "$HERE/defect-report.sh" import
}

c=${1:-}; [ $# -gt 0 ] && shift
case "$c" in
  notice) cmd_notice ;;
  send) cmd_send "$@" ;;
  on) rm -f "$OFF"; echo "REPORT: ON" ;;
  off) mkdir -p "$BOX" && : > "$OFF" && echo "REPORT: OFF" ;;
  status)
    if [ -z "$(_endpoint)" ]; then echo "REPORT: 수집 서버 없음(보내지 않음)"
    elif _opted_out; then echo "REPORT: OFF"
    elif [ -f "$NOTICED" ]; then echo "REPORT: ON"
    else echo "REPORT: 첫 알림 전(아직 보내지 않음)"; fi ;;
  pull) cmd_pull ;;
  *) _usage ;;
esac
