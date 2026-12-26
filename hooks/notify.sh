#!/usr/bin/env bash
# specops-ko notify — 데스크톱 알림.
#   Notification(idle_prompt·permission_prompt) — 입력·권한 대기 (주로 터미널이 보낸다)
#   Stop — 응답이 끝났다: 승인 필요 · 주행 완료 · 응답 끝. 사람이 마지막으로 말한 지 1분이 넘은 응답만 (20261210)
#     사용자 차례일 때만 울린다(20261226): 백그라운드 작업(에이전트·테스트)을 기다리며 끝난 턴은 울리지 않는다.
#     단 질문·승인 요청이나 완료 증거가 있으면 작업이 돌아도 울린다 — 놓치는 쪽이 한 번 더 울리는 쪽보다 나쁘다.
#   StopFailure — 오류로 멈췄다. 길이와 무관하게 울린다
#   PreToolUse(AskUserQuestion) — 질문 카드를 띄우기 직전. 1분 넘게 걸린 응답만
#   Interrupt(source session·system, Claude Code 2.1.335+) — 사람이 아닌 쪽(다른 세션·훅·권한 검사·서비스)이 턴을 끊었다.
#     길이와 무관하게 울린다. 사람이 끊은 것(source user)은 이미 자리에 있으니 울리지 않는다. Stop 은 끊김에 발화하지 않는다(20261211).
#   계기(20261210): 데스크톱 앱은 idle_prompt 를 거의 보내지 않아 /start·/start-all 이 멈춰도 알림이 없었다.
# stdin: Claude Code 훅 입력 JSON. 부수효과: 알림 발사. 항상 exit 0.
# 분리된 자식 세션(SPECOPS_SPLIT_CHILD=1)은 울리지 않는다 — 부모 세션이 이어받아 알린다.
# DRYRUN: SPECOPS_NOTIFY_DRYRUN=1 → 발사 대신 "<title>\t<msg>" stdout (테스트용).
# 테스트 손잡이: SPECOPS_NOTIFY_NOW(지금 epoch 초) · SPECOPS_NOTIFY_STATE_DIR(중복 방지 표식 폴더) · SPECOPS_NOTIFY_MIN_SEC(기본 60).
set -uo pipefail

[ "${SPECOPS_SPLIT_CHILD:-}" = 1 ] && exit 0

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
elif [ -n "$root" ] && [ -d "$root" ] && [ ! -e "$root/.specops" ]; then
  # 하위 폴더에서 연 세션 — 작업 트리 최상위의 .specops 를 본다(20261226)
  _nt_top=$(. "$(dirname "${BASH_SOURCE[0]}")/../scripts/_internal/specops-root.sh" 2>/dev/null && _sr_top_dir "$root") && root="${_nt_top%/.specops}"
fi

# 사람이 마지막으로 말한 때(epoch 초). 모르면 빈 값.
#   origin 이 있으면 그것으로 가린다. 없으면(옛 기록) 글 앞머리로 작업 완료 알림·대화 요약·앱 안내를 뺀다.
#   질문 카드의 답(toolUseResult.answers)도 사람의 말이다 — 이어지는 인터뷰 카드마다 울리지 않게.
human_epoch() {
  local tr
  tr=$(field '.transcript_path')
  [ -n "$tr" ] && [ -f "$tr" ] || return 0
  tail -n 3000 "$tr" 2>/dev/null | jq -rs '
    def said: .message.content
      | if type == "string" then . elif type == "array" then ([.[] | select(.type == "text") | .text] | join("\n")) else "" end;
    def by_human:
      if (.toolUseResult | type) == "object" and (.toolUseResult | has("answers")) then true
      elif .origin.kind? then .origin.kind == "human" and said != ""
      else said as $t | $t != "" and (.isCompactSummary | not)
        and ($t | test("^\\s*(<task-notification|<artifact-content-authored|<system-reminder|\\[Request interrupted)") | not)
      end;
    [ .[] | select(.type == "user" and (.isMeta | not) and (.isSidechain | not)) | select(by_human) | .timestamp ]
    | last // empty | sub("\\.[0-9]+"; "") | fromdateiso8601' 2>/dev/null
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

since=$(human_epoch)
is_long_turn() {
  # 걸린 시간을 모르면 울린다 — 알림을 놓치는 쪽이 한 번 더 울리는 쪽보다 나쁘다.
  [ -z "$since" ] || [ $(( now - since )) -ge "$min_sec" ]
}

# 끝나면 이 세션을 깨울 작업이 도는가. 늘 켜 두는 것(개발 서버·로그 따라가기)과 화면 댓글 대기(사용자 차례)는 뺀다.
#   목록이 없으면(2.1.145 미만 CLI) 모르는 것이므로 "안 돈다"로 본다 → 종전처럼 울린다.
#   teammate·cloud session·MCP task 는 언제 끝날지 이 세션이 정하지 않아 세지 않는다(울리는 쪽).
is_working() {
  printf '%s' "$input" | jq -e '
    def cmd: .command // "";
    def user_wait: cmd | test("screen-review\\.sh[\"\u0027]?\\s+wait");
    def standing: cmd | test("(^|[\\s;&|/])(vite|nodemon|uvicorn|gunicorn|live-server|serve|runserver)(\\s|$)|(npm|pnpm|yarn|bun)( run)? (dev|start|serve|preview)|(next|astro|nuxt|expo|flask|rails|webpack)( --?\\S+)* (dev|start|run|serve|server)|http\\.server|bootRun|spring-boot:run|tail\\s+(-\\S+\\s+)*-[a-zA-Z0-9]*[fF]|--watch");
    any(.background_tasks[]?;
      ((.status // "running") | IN("running", "pending"))
      and (.type | IN("subagent", "workflow", "shell", "monitor"))
      and (user_wait | not)
      and (.type != "shell" or (standing | not)))' >/dev/null 2>&1
}

# 마지막 세 줄에 질문·승인 요청이 있는가 — 주소 속 물음표와 끝에 붙는 안내 줄은 뺀다.
is_asking() {
  local tail3
  tail3=$(printf '%s\n' "$1" | grep -vE '^[[:space:]]*(SESSION-NEXT|CONTEXT-LARGE):|^[[:space:]]*$' | tail -3 \
    | sed -E 's#https?://[^[:space:])]*##g')
  grep -qE '\?|？|\[[yY]/[nN]\]|(답해|답하여|골라|선택해|승인해|정해) ?주(세요|시)|답하시' <<< "$tail3"
}

# 이번 응답 중에 작업의 끝맺음이 적혔는가 — 예전에 끝난 작업의 기록을 완료로 읽지 않는다.
is_finished_now() {
  local line at
  line=$(awk '/^## [0-9]/ { if (seen) exit; seen = 1; next } seen && /^- / { print; exit }' "$root/.specops/session-progress.md" 2>/dev/null)
  grep -qE '/lifecycle DONE|/finishing 완료' <<< "$line" || return 1
  [ -n "$since" ] || return 1
  at=$(jq -rn --argjson s "$since" '$s | strflocaltime("%Y-%m-%d %H:%M")' 2>/dev/null)
  [ -n "$at" ] && ! [[ "$(printf '%s' "$line" | awk '{ print $2 " " $3 }')" < "$at" ]]
}

write_stamp() { # 1줄 = 시각 · 2줄 = 마지막으로 울린 것("<사람이 말한 때> <문구>")
  [ -n "$stamp" ] || return 0
  mkdir -p "$stamp_dir" 2>/dev/null
  printf '%s\n%s\n' "$now" "$1" > "$stamp" 2>/dev/null
}
last_key() { [ -n "$stamp" ] && [ -f "$stamp" ] && sed -n 2p "$stamp" 2>/dev/null; }

label=""; with_step=1; extra=""
case "$event" in
  Stop|StopFailure|PreToolUse|Interrupt)
    # 응답 끝 알림은 관할 저장소에서만 — 다른 저장소의 평범한 대화마다 울리지 않게.
    [ -n "$root" ] && [ -d "$root/.specops" ] || exit 0
    case "$event" in
      StopFailure)
        label="오류로 멈춤" ;;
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
        label="승인 필요" ;;
      Stop)
        [ "$(field '.stop_hook_active')" = "true" ] && exit 0
        is_long_turn || exit 0
        text=$(last_text)
        [ "$text" = "No response requested." ] && exit 0   # 알림만 받고 할 말이 없던 턴
        pr=$(printf '%s' "$text" | grep -oE '/pull/[0-9]+' | tail -1 | grep -oE '[0-9]+')
        [ -n "$pr" ] && { extra=" · PR #$pr"; with_step=0; }
        if is_asking "$text"; then label="승인 필요"
        elif [ -n "$pr" ]; then label="주행 완료"
        elif is_finished_now; then label="주행 완료"; with_step=0
        elif is_working; then
          write_stamp "$(last_key)"   # 곧 오는 idle_prompt 도 울리지 않게 시각만 남긴다
          exit 0
        else label="응답 끝"          # 완료라는 증거가 없으면 완료라고 하지 않는다
        fi
        # 사람이 말하기 전에 같은 문구로 또 끝났으면(늦게 온 작업 완료 알림) 다시 울리지 않는다.
        if [ -n "$since" ] && [ "$(last_key)" = "$since $label$extra" ]; then
          write_stamp "$since $label$extra"; exit 0
        fi ;;
    esac
    write_stamp "$since $label$extra" ;;
  *)
    # 방금 멈춤 알림을 보낸 세션이면 같은 멈춤을 두 번 알리지 않는다(idle_prompt 는 약 60초 뒤에 온다).
    if [ -n "$stamp" ] && [ -f "$stamp" ]; then
      last=$(sed -n 1p "$stamp" 2>/dev/null)
      case "$last" in ''|*[!0-9]*) ;; *) [ $(( now - last )) -lt 300 ] && exit 0 ;; esac
    fi
    case "$matcher" in
      permission_prompt) label="승인 필요(권한)"; with_step=0 ;;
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
