#!/usr/bin/env bash
# specops-ko notify — 데스크톱 알림.
#   Notification(idle_prompt·permission_prompt) — 입력·권한 대기 (주로 터미널이 보낸다)
#   Stop — 응답이 끝났다: 답변 대기 · 완료(PR) · 작업 멈춤. 1분 넘게 걸린 응답만 (20261210)
#   StopFailure — 오류로 멈췄다. 길이와 무관하게 울린다
#   PreToolUse(AskUserQuestion) — 질문 카드를 띄우기 직전. 1분 넘게 걸린 응답만
#   Interrupt(source session·system, Claude Code 2.1.335+) — 사람이 아닌 쪽(다른 세션·훅·권한 검사·서비스)이 턴을 끊었다.
#     길이와 무관하게 울린다. 사람이 끊은 것(source user)은 이미 자리에 있으니 울리지 않는다. Stop 은 끊김에 발화하지 않는다(20261211).
#   계기(20261210): 데스크톱 앱은 idle_prompt 를 거의 보내지 않아 /start·/start-all 이 멈춰도 알림이 없었다.
# stdin: Claude Code 훅 입력 JSON. 부수효과: 알림 발사. 항상 exit 0.
# DRYRUN: SPECOPS_NOTIFY_DRYRUN=1 → 발사 대신 "<title>\t<msg>" stdout (테스트용).
# 테스트 손잡이: SPECOPS_NOTIFY_NOW(지금 epoch 초) · SPECOPS_NOTIFY_STATE_DIR(중복 방지 표식 폴더) · SPECOPS_NOTIFY_MIN_SEC(기본 60).
set -uo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
plugin_root=$(dirname "$script_dir")

# on/off 토글 (기본 on — config 부재 시 활성)
bash "$plugin_root/scripts/_internal/is-hook-enabled.sh" notify >/dev/null 2>&1 || exit 0

command -v jq >/dev/null 2>&1 || exit 0

input=$(cat 2>/dev/null || true)
field() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null || true; }
event=$(field '.hook_event_name')
matcher=$(field '.notification_type // .matcher')
cwd=$(field '.cwd')
sid=$(field '.session_id' | tr -cd 'A-Za-z0-9_-')
min_sec=${SPECOPS_NOTIFY_MIN_SEC:-60}
now=${SPECOPS_NOTIFY_NOW:-$(date +%s)}
stamp_dir=${SPECOPS_NOTIFY_STATE_DIR:-${TMPDIR:-/tmp}}
stamp=""
[ -n "$sid" ] && stamp="$stamp_dir/devfsd-notify-$sid"

# 판정 폴더 — 셸이 하위 폴더로 옮겨 있어도 세션의 프로젝트 폴더로 본다(계기판과 같은 기준).
root="$cwd"
if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "${CLAUDE_PROJECT_DIR}/.specops" ]; then
  root="$CLAUDE_PROJECT_DIR"
fi

# 이번 응답이 걸린 초 — 마지막으로 사람이 보낸 글(도구 결과·메타 제외)부터 지금까지. 모르면 빈 값.
turn_seconds() {
  local tr
  tr=$(field '.transcript_path')
  [ -n "$tr" ] && [ -f "$tr" ] || return 0
  local started
  started=$(tail -n 3000 "$tr" 2>/dev/null | jq -rs '
    [ .[] | select(.type == "user" and (.isMeta | not) and (.isSidechain | not))
          | select((.message.content | type) == "string"
                   or ((.message.content | type) == "array" and any(.message.content[]; .type == "text")))
          | .timestamp ] | last // empty
    | sub("\\.[0-9]+"; "") | fromdateiso8601' 2>/dev/null)
  [ -n "$started" ] && echo $(( now - started ))
}

# 마지막 응답 글 — 입력에 없으면 대화 기록에서 읽는다.
last_text() {
  local t
  t=$(field '.last_assistant_message')
  if [ -z "$t" ]; then
    local tr
    tr=$(field '.transcript_path')
    [ -n "$tr" ] && [ -f "$tr" ] && t=$(tail -n 400 "$tr" 2>/dev/null | jq -rs '
      [ .[] | select(.type == "assistant") | .message.content
            | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join("\n")) end
            | select(. != "") ] | last // empty' 2>/dev/null)
  fi
  printf '%s' "$t"
}

is_long_turn() {
  local s
  s=$(turn_seconds)
  # 걸린 시간을 모르면 울린다 — 알림을 놓치는 쪽이 한 번 더 울리는 쪽보다 나쁘다.
  [ -z "$s" ] || [ "$s" -ge "$min_sec" ]
}

label=""; with_step=1; extra=""
case "$event" in
  Stop|StopFailure|PreToolUse|Interrupt)
    # 응답 끝 알림은 관할 저장소에서만 — 다른 저장소의 평범한 대화마다 울리지 않게.
    [ -n "$root" ] && [ -d "$root/.specops" ] || exit 0
    case "$event" in
      StopFailure)
        label="멈춤(오류)" ;;
      Interrupt)
        # matcher 가 session|system 만 넘기지만, matcher 가 빠져도 사람의 멈춤은 울리지 않게 여기서도 거른다.
        case "$(field '.source')" in
          session) label="멈춤(다른 세션)" ;;
          system)
            case "$(field '.reason')" in
              permission_denied) label="멈춤(권한 거부)" ;;
              *)                 label="멈춤(시스템)" ;;
            esac ;;
          *) exit 0 ;;
        esac ;;
      PreToolUse)
        [ "$(field '.tool_name')" = "AskUserQuestion" ] || exit 0
        is_long_turn || exit 0
        label="질문 대기" ;;
      Stop)
        [ "$(field '.stop_hook_active')" = "true" ] && exit 0
        is_long_turn || exit 0
        text=$(last_text)
        pr=$(printf '%s' "$text" | grep -oE '/pull/[0-9]+' | tail -1 | grep -oE '[0-9]+')
        last_line=$(printf '%s' "$text" | awk 'NF { l = $0 } END { print l }' | sed 's/[[:space:]]*$//')
        if [ -n "$pr" ]; then
          label="완료"; extra=" · PR #$pr"; with_step=0
        else
          case "$last_line" in
            *'?'|*'？') label="답변 대기" ;;
            *)          label="작업 멈춤" ;;
          esac
        fi ;;
    esac
    [ -n "$stamp" ] && { mkdir -p "$stamp_dir" 2>/dev/null; printf '%s\n' "$now" > "$stamp" 2>/dev/null; } ;;
  *)
    # 방금 멈춤 알림을 보낸 세션이면 같은 멈춤을 두 번 알리지 않는다(idle_prompt 는 약 60초 뒤에 온다).
    if [ -n "$stamp" ] && [ -f "$stamp" ]; then
      last=$(cat "$stamp" 2>/dev/null)
      case "$last" in ''|*[!0-9]*) ;; *) [ $(( now - last )) -lt 300 ] && exit 0 ;; esac
    fi
    case "$matcher" in
      permission_prompt) label="권한 대기"; with_step=0 ;;
      *)                 label="입력 대기" ;;
    esac ;;
esac

# session-progress 최신 FID·단계 → suffix (판정 폴더 없으면 생략 — pwd fallback 금지, C-1)
suffix=""
if [ -n "$root" ] && [ -f "$root/.specops/session-progress.md" ]; then
  parsed=$(awk '
    /^## [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[a-z0-9-]+/ { if(seen)exit; seen=1; line=$2; next }
    seen && /^- / { print line "\t" $4; exit }
  ' "$root/.specops/session-progress.md" 2>/dev/null)
  if [ -n "$parsed" ]; then
    fid=$(printf '%s' "$parsed" | cut -f1)
    step=$(printf '%s' "$parsed" | cut -f2)
    if [ "$with_step" = "1" ] && [ -n "$step" ]; then
      suffix=" · $fid $step"
    else
      suffix=" · $fid"
    fi
  fi
fi

msg="$label$extra$suffix"
title="devFSD"

if [ "${SPECOPS_NOTIFY_DRYRUN:-0}" = "1" ]; then
  printf '%s\t%s\n' "$title" "$msg"
  exit 0
fi

if command -v osascript >/dev/null 2>&1; then
  # AppleScript 문자열 escape (백슬래시·따옴표) — msg/title 깨짐 방지
  msg_esc=$(printf '%s' "$msg" | sed 's/\\/\\\\/g; s/"/\\"/g')
  title_esc=$(printf '%s' "$title" | sed 's/\\/\\\\/g; s/"/\\"/g')
  osascript -e "display notification \"$msg_esc\" with title \"$title_esc\"" >/dev/null 2>&1 || true
elif command -v notify-send >/dev/null 2>&1; then
  notify-send "$title" "$msg" >/dev/null 2>&1 || true
fi
exit 0
