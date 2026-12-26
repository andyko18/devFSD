#!/usr/bin/env bash
# screen-review.sh — 화면 목업(screens/<name>.html)에 브라우저에서 댓글을 달고 Claude 가 반영하는 로컬 도구 (20261218)
# Usage: screen-review.sh <start|stop|status|list|reply|resolve|wait|snapshot> [인자…]
#   start [<name>]          작은 로컬 서버(127.0.0.1 임의 포트)를 띄우고 REVIEW-URL: 줄을 낸다 (이미 떠 있으면 재사용)
#   stop                    서버를 끈다 (화면 탭을 모두 닫고 2시간이 지나면 스스로 꺼진다 — 열린 탭은 2초마다 묻는다)
#   status                  떠 있으면 REVIEW-URL:, 아니면 REVIEW-STOPPED
#   list <name> [--pending] 댓글 스레드 (--pending = "Claude 에게 보내기" 한 것만)
#   reply <name> <n> <글>   Claude 답글 · resolve <name> <n> 해결로 닫기
#   wait <name> [--timeout 초]  보낸 댓글이 생길 때까지 기다린다 (0=생김 · 3=시간 초과)
#   snapshot <name>         고치기 전 html 사본 (화면의 "이전 버전")
# Exit: 0 성공 · 2 사용 오류·python3 없음·화면 없음 · 3 wait 시간 초과
#
# 왜 필요한가: 말로 "왼쪽 위 두 번째 카드"를 설명하지 않고 화면에서 바로 집어 댓글을 단다. 원본 html 은 건드리지 않고
#   서버 응답에만 댓글 도구를 덧붙인다. 댓글은 screens/.review/<name>.json 에 남는다. 외부 전송 없음 · python3 표준 라이브러리뿐.
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PY="$HERE/_internal/screen-review/review.py"
ROOT="${SCREEN_REVIEW_ROOT:-$PWD}"
RUN="$ROOT/screens/.review"
PIDF="$RUN/server.pid"; PORTF="$RUN/server.port"

die() { echo "screen-review: $*" >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || die "python3 가 필요하다"
py() { python3 -E -B "$PY" "$@"; }

_ours() {  # pid 파일의 번호가 지금도 이 댓글 서버인가 — 꺼진 뒤 같은 번호를 받은 다른 프로그램을 끄지 않는다
  local p; p=$(cat "$PIDF" 2>/dev/null) || return 1
  case "$p" in ''|*[!0-9]*) return 1 ;; esac
  ps -p "$p" -o command= 2>/dev/null | grep -q 'review\.py serve'
}
_alive() {
  [ -f "$PIDF" ] && [ -f "$PORTF" ] || return 1
  _ours
}
_url() {  # $1 = 화면 이름(없으면 목록)
  local port; port=$(cat "$PORTF")
  if [ -n "${1:-}" ]; then echo "REVIEW-URL: http://127.0.0.1:$port/review/$1"
  else echo "REVIEW-URL: http://127.0.0.1:$port/"; fi
}
_need_screen() {
  [ -n "${1:-}" ] || die "화면 이름이 필요하다"
  case "$1" in */*|.*) die "화면 이름이 올바르지 않다 — $1" ;; esac
  [ -f "$ROOT/screens/$1.html" ] || die "화면 없음 — screens/$1.html"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  start)
    [ -n "${1:-}" ] && _need_screen "$1"
    [ -d "$ROOT/screens" ] || die "screens/ 폴더가 없다 — 프로젝트 루트에서 실행한다"
    if _alive; then _url "${1:-}"; exit 0; fi
    mkdir -p "$RUN"
    rm -f "$PORTF"
    nohup python3 -E -B "$PY" serve "$ROOT" "$PORTF" --idle-min "${SCREEN_REVIEW_IDLE_MIN:-120}" \
      >"$RUN/server.log" 2>&1 &
    echo $! > "$PIDF"
    for _ in $(seq 1 $(( ${SCREEN_REVIEW_START_SEC:-15} * 10 ))); do
      [ -s "$PORTF" ] && { _url "${1:-}"; exit 0; }
      kill -0 "$(cat "$PIDF")" 2>/dev/null || break
      sleep 0.1
    done
    # 늦게라도 뜨면 아무도 모르는 서버가 남는다 — 이번에 띄운 것을 끈다
    kill "$(cat "$PIDF")" 2>/dev/null; rm -f "$PIDF" "$PORTF"
    die "서버를 띄우지 못했다 — $RUN/server.log: $(tail -3 "$RUN/server.log" 2>/dev/null | tr '\n' ' ')"
    ;;
  stop)
    if _ours; then
      p=$(cat "$PIDF")
      kill "$p" 2>/dev/null
      # 정말 꺼질 때까지 (최대 5초) — 좀비(<defunct>)는 명령줄이 사라지므로 _ours 로 본다
      for _ in $(seq 1 50); do _ours || break; sleep 0.1; done
    fi
    rm -f "$PIDF" "$PORTF"
    echo "REVIEW-STOPPED"
    ;;
  status)
    if _alive; then _url ""; else echo "REVIEW-STOPPED"; fi
    ;;
  list|wait|snapshot)
    _need_screen "${1:-}"; py "$cmd" "$ROOT" "$@"
    ;;
  reply)
    _need_screen "${1:-}"; [ $# -ge 3 ] || die "reply <name> <n> <글>"; py reply "$ROOT" "$@"
    ;;
  resolve)
    _need_screen "${1:-}"; [ $# -ge 2 ] || die "resolve <name> <n>"; py resolve "$ROOT" "$@"
    ;;
  -h|--help|"")
    sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; [ -n "$cmd" ] && exit 0; exit 2
    ;;
  *) die "알 수 없는 명령 — $cmd" ;;
esac
