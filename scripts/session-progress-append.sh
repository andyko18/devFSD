#!/usr/bin/env bash
# session-progress.md FID 섹션 자동 append helper (v0.4-pre P1 신설)
# Usage: scripts/session-progress-append.sh <FID> <command> <status> [memo] [feature-name]
# - FID:     20260426-epoch-iso-cli 형식
# - command: /specify, /clarify, /plan, /tasks, /implement, /verify, /request-review, /receive-review 등
# - status:  완료 | 진행 | BLOCK | DONE | PASS | FAIL 등
# - memo:    선택 — 산출 파일·결과 요약 (예: "spec.md, AC.md")
# - feature-name: 선택 — FID 섹션 생성 시 헤더에 추가 (예: "한국어 URL Slug 변환 CLI")
#
# 동작:
#   1. .specops/session-progress.md 부재 시 templates에서 자동 생성 (ensure-session-progress.sh 호출)
#   2. FID 섹션 (## <FID>) 없으면 파일 상단 (## <FID-1> 자리) 에 신규 섹션 prepend
#   3. 있으면 해당 섹션 첫 줄에 "- <ts> <command> <status> (<memo>)" prepend
#
# 멱등 안전:
#   - 같은 (FID, command, status, memo) 한 줄이 이미 섹션 첫 줄이면 중복 추가 안 함
#
# 참조: templates/session-progress.md (포맷 정의), 마스터 plan v0.4-pre P1

set -u

if [ "$#" -lt 3 ]; then
  cat <<EOF >&2
usage: $0 <FID> <command> <status> [memo] [feature-name]
  FID 형식: YYYYMMDD-kebab-slug (예: 20260426-epoch-iso-cli)
  command:  /specify, /clarify, /plan, /tasks, /implement, /verify 등
  status:   완료 | 진행 | BLOCK | DONE | PASS | FAIL
  memo:     선택, 산출 파일·결과 요약
  feature-name: 선택, FID 섹션 헤더 부속 (신규 섹션 생성 시만)
EOF
  exit 2
fi

# worktree 에서 불려도 메인 worktree 의 .specops 에 쓴다 (20261016-hook-worktree-target — specops-root.sh 머리 참조)
#   자기 경로는 이동 전에 절대경로로 잡는다(상대경로 호출이면 이동 뒤 뜻이 바뀐다).
_SPA_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$_SPA_DIR/_internal/specops-root.sh" 2>/dev/null && { specops_root_enter "${1:-}" || specops_open_enter || true; }

# .specops 가 symlink 면 거부 — 악성 repo clone 시 외부 dir write-through(path-escape) 차단
if [ -L ".specops" ]; then
  echo "ERROR: .specops 가 symlink — 쓰기 거부(path-escape 차단)" >&2
  exit 1
fi

FID=$1
COMMAND=$2
STATUS=$3
MEMO=${4:-}
FEATURE=${5:-}

# FID 포맷 검증
if ! printf '%s' "$FID" | grep -Eq '^[0-9]{8}-[a-z0-9-]+$'; then
  echo "error: invalid FID format '$FID' (expected YYYYMMDD-kebab-slug)" >&2
  exit 1
fi

TARGET=".specops/session-progress.md"

# 기록 쓰기 실패 — 오류 1줄과 rc 1 (20261024-flaky-suites-spa-false-ok). 종전에는 `awk > tmp && mv` 가 실패해도
#   뒤의 echo 가 "appended"/"created" 를 내고 rc 0 이라 호출자가 기록 누락을 몰랐다.
_write_fail() { [ -z "${TMP:-}" ] || rm -f "$TMP"; echo "error: session-progress 기록 실패 ($TARGET) — 쓰기 권한·디스크를 확인하세요" >&2; exit 1; }

# ── active-fid 마커 upsert (FID 20260809-active-fid-marker-producer) ──
# 왜 필요한가: hooks/governance-lib.sh 의 detect_fid() 가 이 마커를 **1순위**로 읽는데
#   (주석의 U8 — 다중 FID 환경 first-only 회피) 갱신하는 층이 **0곳**이었다. 소비자만
#   있고 생산자가 없어 한 번 기록된 값이 영원히 고착된다. 실사용 관측(20260809):
#   R-1 게이트가 직전 FID 의 verify 증거를 요구해 `git commit` 이 2회 막혔고 사람이
#   수동 sed 로 풀었다.
# 왜 2순위로 못 때우나: 섹션은 **prepend** 되므로 첫 h2 헤더는 "가장 최근 **생성**된
#   FID" 이지 활성 FID 가 아니다 — 재개 시 둘이 갈린다(마커가 도입된 이유가 그것).
# 왜 replace 단독이 아닌가: 마커가 **없는** 파일(신규 프로젝트·구 파일)에서 치환은
#   조용히 no-op 이 된다. 삽입 경로가 없으면 그 파일은 영원히 2순위에 머문다.
# 왜 sed -i 가 아닌가: GNU/BSD 인자 분기(`sed -i ''`)를 피해 awk + mv 로 통일한다.
# 실패해도 스크립트를 죽이지 않는다 — 섹션 기록이 1차 목적이고 이미 끝난 뒤 호출된다.
_upsert_active_fid() {
  local fid="$1" target="$2" tmp
  # ★ 테스트 fixture 는 활성 FID 로 승격하지 않는다 (20260829-fixture-fid-hijack).
  #   /e2e-test 는 12스텝 내내 이 스크립트를 부르므로 마커가 fixture 로 덮이고, 그 뒤
  #   **모든 커밋이 fixture 의 verify 상태를 대신 answer** 해야 한다(R-1 ②앵커). 게다가
  #   fixture 테스트는 `.specops/<FID>/*.sh` 라 run-verification 실행 whitelist 밖이어서
  #   구조적으로 PASS 를 낼 수 없다 — 정직한 탈출구가 없어 BYPASS 만 남는다(실측 3회).
  #   섹션 기록 자체는 그대로 남긴다(증거 보존) — 막는 것은 **활성 지목**뿐이다.
  #   사람이 마커를 손으로 써서 fixture 를 지목하는 것은 여전히 존중된다(소비자 1순위 불변).
  if [ -f ".specops/$fid/.fixture" ]; then
    return 0
  fi
  tmp=$(mktemp "${TMPDIR:-/tmp}/specops.XXXXXX") || { echo "warn: active-fid 마커 갱신 skip (mktemp 실패)" >&2; return 0; }
  # ★ 생산자 앵커는 소비자와 **대칭**이어야 한다 — detect_fid 의 grep 은 무앵커(행 내
  #   아무 위치)라, 생산자만 `^<!--` 로 조이면 **선행 공백이 붙은 마커**(수동 편집 흔적:
  #   이 결함의 기원이 바로 수동 sed 다)를 못 보고 아래에 새 마커를 추가한다. 그러면
  #   소비자의 `grep -m1` 이 위쪽 stale 을 먼저 집어 **재실행해도 자기치유되지 않는다**
  #   (Phase C 프로브 P2 실증: 두 번 돌려도 detect_fid=20260101-stale 고착).
  #   또 이미 오염된 파일의 **후속 중복 마커는 청소**한다 — 하나만 남기는 것이 계약이다.
  if FID="$fid" awk '
    BEGIN { done = 0 }
    /^[[:space:]]*<!--[[:space:]]*active-fid:/ {
      if (!done) { printf "<!-- active-fid: %s -->\n", ENVIRON["FID"]; done = 1 }
      next
    }
    !done && /^#/ {
      printf "<!-- active-fid: %s -->\n\n", ENVIRON["FID"]; done = 1; print; next
    }
    { print }
    END { if (!done) printf "<!-- active-fid: %s -->\n", ENVIRON["FID"] }
  ' "$target" > "$tmp" 2>/dev/null; then
    mv "$tmp" "$target"
  else
    # 무음 실패는 마커 고착 재발을 흔적 없이 숨긴다 — 1줄이라도 남긴다(원칙 5).
    rm -f "$tmp"
    echo "warn: active-fid 마커 갱신 skip (섹션 기록은 완료)" >&2
  fi
  return 0
}

# ── /freework 는 활성 FID 를 바꾸지 않는다 (20261114-freework-active-fid) ──
# 사고: 자유작업 기록(`/freework 완료`)이 섹션을 만들거나 줄을 붙일 때마다 그 FID 가 활성이 됐다 — 머지된 옛 FID 에 붙이면 이후 커밋이
#   그 FID 의 검증 기록을 요구했다(R-1 ②앵커). 자유작업은 "현재 작업"을 지목하는 행위가 아니라 기록이다.
# 마커가 **없는** 파일에서는 새 섹션이 맨 위에 붙어 첫 h2 헤더(= detect_fid 2순위)가 바뀐다 — 기록 전에 지금의 활성(첫 헤더)을 마커로 못박는다.
#   소비자(hooks/governance-lib.sh detect_fid)와 **대칭**이어야 한다: 마커 인정 정규식이 같고(FID 없는 깨진 마커는 마커가 아니다),
#   2순위의 첫 헤더는 fixture FID(`.specops/<FID>/.fixture`)를 건너뛰고 고른다 — 안 건너뛰면 fixture 가 첫 헤더일 때 못박기가 실패하고
#   새 섹션이 맨 위에 붙어 활성이 바뀐다(이번 변경이 막으려던 사고 그대로).
_freework_pin() {
  [ "$COMMAND" = "/freework" ] || return 0
  [ -f "$TARGET" ] || return 0
  grep -qE '<!--[[:space:]]*active-fid:[[:space:]]*[0-9]{8}-[a-z0-9-]+[[:space:]]*-->' "$TARGET" && return 0
  local cand prior=""
  while IFS= read -r cand; do
    [ -n "$cand" ] || continue
    [ -f ".specops/$cand/.fixture" ] && continue
    prior="$cand"; break
  done <<EOF
$(grep -E '^## [0-9]{8}-[a-z0-9-]+' "$TARGET" | sed -E 's/^## ([0-9]{8}-[a-z0-9-]+).*/\1/')
EOF
  [ -n "$prior" ] && [ "$prior" != "$FID" ] && _upsert_active_fid "$prior" "$TARGET"
  return 0
}
# 마커 갱신 — /freework 는 건너뛴다
_mark_active() { [ "$COMMAND" = "/freework" ] || _upsert_active_fid "$FID" "$TARGET"; }

# 검증 통과 → 이 FID 가 완성한 FR 을 요구사항 표에 적는다 (20261226 — fr-done.sh). 모든 경로가 여기를 지난다.
#   적을 것이 있을 때만 `FR-DONE:` 줄이 나온다. 실패해도 진행 기록은 그대로다.
_record_fr() {
  if [ "$COMMAND" = "/verify" ] && [ "$STATUS" = "PASS" ]; then
    # 기록이 메인 worktree 로 옮겨졌어도 표가 추적 파일이면 작업 중인 worktree 의 것을 고친다 — 메인의 표를 고치면 PR 에서 빠지고 메인만 더러워진다.
    local req=".specops/memory/requirements.md"
    [ -z "${_SR_CWD:-}" ] || [ ! -f "${GIT_WORK_TREE:-/nonexistent}/$req" ] || req="$GIT_WORK_TREE/$req"
    FR_DONE_REQ="$req" SPECOPS_ROOT=".specops" bash "$_SPA_DIR/_internal/fr-done.sh" record "$FID" 2>/dev/null || true
  fi
}

# 파일 부재 시 ensure-session-progress.sh 호출하여 생성
if [ ! -f "$TARGET" ]; then
  script_dir=$_SPA_DIR
  plugin_root=$(dirname "$script_dir")
  # 진행 기록 쓰기는 lifecycle 의 명시적 행위라 관할을 여는 쪽이다 — 디렉토리는 여기서 만든다.
  #   (ensure-session-progress 는 Stop 훅으로도 돌아 `.specops/` 부재 시 아무것도 만들지 않는다.)
  [ -L ".specops" ] || mkdir -p ".specops" 2>/dev/null || true
  # 관할을 처음 연 저장소면 `.specops/.gitignore` 도 만든다(20261223) — 모든 경로가 여기를 처음 지난다. 실패해도 기록은 계속한다.
  # shellcheck source=/dev/null
  if . "$_SPA_DIR/_internal/specops-gitignore.sh" 2>/dev/null; then _specops_gitignore_if_new || true; fi
  # 훅의 킬스위치(설정·프로파일)는 Stop 훅의 자동 생성을 끄는 것이다 — 여기는 명시적 기록이라 그와 무관하게 만든다.
  SPECOPS_ENSURE_EXPLICIT=1 bash "$plugin_root/hooks/ensure-session-progress.sh" >/dev/null 2>&1
  if [ ! -f "$TARGET" ]; then
    echo "error: failed to create $TARGET" >&2
    exit 1
  fi
fi

# 동시 쓰기 잠금 (20261115) — 아래는 읽기 → awk → 임시 파일 → mv 라, 병렬 호출이 서로의 줄을 덮어썼다(12건 중 2~5건만 남음).
#   잠금 = 주인의 pid 를 가리키는 심볼릭 링크(20261116). `ln -s` 는 원자적이고 이미 있으면 실패하며, 만들어지는 순간부터
#   주인이 읽힌다(폴더를 만들고 pid 를 적는 방식은 그 사이에 "주인 없는 잠금" 으로 보이는 틈이 있었다).
#   약 5초(50ms × 100) 기다려도 남아 있으면 주인이 살아 있는지 본다 — 죽었을 때만 걷어 낸다. 살아 있어도 하드 상한
#   (약 60초)을 넘기면 걷어 낸다(영구 정지 금지 — 멈춘 주인·pid 재사용). 걷어 낸 쪽도 **다시 잡아야** 쓴다.
#   걷어 내기는 전용 뮤텍스(`.reap`) 안에서 주인을 다시 읽어 판정 때와 같을 때만 한다 — 뮤텍스가 없으면 한 대기자가
#   새로 잡은 잠금을 다른 대기자가 낡은 판정으로 지운다(리뷰 재현: 병렬 30건 중 27~29건).
#   종전(20261115)에는 5초가 지나면 주인을 보지 않고 걷어 낸 뒤 잡았는지 확인 없이 진행했다(CI 에서 12건 중 10건).
_spa_lock="$TARGET.lock"; _spa_reap="$TARGET.lock.reap"; _spa_i=0; _spa_total=0; _spa_held=0
_spa_miss=0; _spa_seen=""; _spa_reaping=0
_spa_max="${SPECOPS_SPA_LOCK_TRIES:-100}"; _spa_hard="${SPECOPS_SPA_LOCK_HARD_TRIES:-1200}"
_spa_owner() { readlink "$_spa_lock" 2>/dev/null || true; }
#   kill -0 은 남의 프로세스에 EPERM 을 낸다(살아 있는데 실패) — ps 로 한 번 더 본다.
_spa_alive() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$1" 2>/dev/null || ps -p "$1" >/dev/null 2>&1
}
#   $1 = 판정 때 읽은 주인. 뮤텍스 안에서 주인이 그대로일 때만 지운다. 죽은 프로세스가 남긴 뮤텍스(1분 넘음)는 치운다.
_spa_reap_lock() {
  #   주인이 비어 읽혔으면 그 사이 잠금이 풀린 것이다 — 걷어 낼 것이 없다. 여기서 지우면 "빈 값 = 빈 값" 확인과
  #   rm 사이에 새로 잡은 주인의 잠금이 지워진다(부하 아래 병렬 30건 중 29건).
  [ -n "$1" ] || return 0
  if ! mkdir "$_spa_reap" 2>/dev/null; then
    [ -n "$(find "$_spa_reap" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$_spa_reap" 2>/dev/null
    return 0
  fi
  _spa_reaping=1
  [ "$(_spa_owner)" = "$1" ] && rm -f "$_spa_lock" 2>/dev/null
  rmdir "$_spa_reap" 2>/dev/null || true
  _spa_reaping=0
}
#   끝날 때(신호 포함) — 잡고 있던 뮤텍스와 **자기** 잠금만 지운다(하드 상한으로 빼앗긴 뒤 끝나는 프로세스가
#   새 주인의 잠금을 지우지 않게). 뮤텍스가 남으면 걷어 내기가 최대 1분 멈춘다.
_spa_cleanup() {
  [ "$_spa_reaping" = 1 ] && rmdir "$_spa_reap" 2>/dev/null
  [ "$_spa_held" = 1 ] && [ "$(_spa_owner)" = "$$" ] && rm -f "$_spa_lock" 2>/dev/null
  return 0
}
trap _spa_cleanup EXIT
while :; do
  if ln -sn "$$" "$_spa_lock" 2>/dev/null; then _spa_held=1; break; fi
  if [ ! -L "$_spa_lock" ]; then
    #   잠금이 없는데 못 만들었다. 폴더에 쓸 수 없으면(읽기 전용 등) 기다려도 소용없다 — 잠금 없이 쓴다.
    #   쓸 수 있는 폴더면 방금 주인이 놓은 것이다 — 다시 잡는다(여기서 포기하면 다음 주인과 겹쳐 쓴다).
    #   그래도 1초(20회) 내리 "없는데 못 만든다" 면 이유를 알 수 없는 실패다 — 잠금 없이 쓴다(영구 정지 금지).
    _spa_miss=$((_spa_miss + 1))
    if [ ! -w "$(dirname "$_spa_lock")" ] || [ "$_spa_miss" -ge 20 ]; then break; fi
    sleep 0.05
    continue
  fi
  _spa_miss=0
  _spa_i=$((_spa_i + 1)); _spa_total=$((_spa_total + 1))
  [ "$_spa_total" -ge $((_spa_hard * 3)) ] && break   # 걷어 내기조차 안 되는 곳 — 잠금 없이 쓴다(영구 정지 금지)
  if [ "$_spa_i" -ge "$_spa_max" ]; then
    _spa_i=0
    _spa_pid=$(_spa_owner)
    #   하드 상한은 주인별이다 — 주인이 바뀌었으면(줄이 줄고 있다) 다시 센다. 누적으로 세면 상한을 넘긴 대기자들이
    #   서로 새로 잡은 잠금을 연달아 걷어 낸다(리뷰 재현: 40건 중 29~35건).
    if [ "$_spa_pid" != "$_spa_seen" ]; then _spa_seen="$_spa_pid"; _spa_total=0; fi
    if [ "$_spa_total" -ge "$_spa_hard" ] || ! _spa_alive "$_spa_pid"; then _spa_reap_lock "$_spa_pid"; fi
  fi
  sleep 0.05
done

_freework_pin

# 이중화 — prepend 직전 현 상태를 .bak 1세대로 백업 (best-effort, 실패해도 prepend 계속 — AC-2)
[ -f "$TARGET" ] && cp "$TARGET" "$TARGET.bak" 2>/dev/null || true

TS=$(date +"%Y-%m-%d %H:%M")
LINE="- $TS $COMMAND $STATUS"
if [ -n "$MEMO" ]; then
  LINE="$LINE ($MEMO)"
fi

# FID 섹션 존재 여부 확인
# 섹션 판정은 헤더 줄 정확 일치(아래 awk 와 같은 규칙) — 부분 일치는 접두가 겹치는 FID(`-x` vs `-x-y`)·메모 안 `## FID` 에서
#   기존 섹션 경로로 잘못 들어가 한 줄도 쓰지 않고 appended · rc 0 을 냈다(20261024-flaky-suites-spa-false-ok · C 리뷰)
if FID="$FID" awk '$0 == "## " ENVIRON["FID"] || index($0, "## " ENVIRON["FID"] " ") == 1 { f = 1; exit } END { exit !f }' "$TARGET"; then
  # 섹션 존재 — 섹션 직후 첫 빈 줄 다음에 LINE prepend (멱등 체크 후)
  # 멱등 — 섹션 전체 스캔 (AC-5): FID 섹션 내 동일 line 존재 시 추가 skip
  already=$(LINE="$LINE" FID="$FID" awk '
    /^## / { in_s = ($0 == "## " ENVIRON["FID"] || index($0, "## " ENVIRON["FID"] " ") == 1) ? 1 : 0 }
    in_s && $0 == ENVIRON["LINE"] { found = 1 }
    END { print (found ? "1" : "0") }
  ' "$TARGET")
  if [ "$already" = "1" ]; then
    echo "already present (idempotent): $FID"
    _record_fr
    exit 0
  fi
  # awk로 처리: ## <FID> 이후 첫 빈 줄 만나면 LINE 추가, 그 다음 기존 줄들
  TMP=$(mktemp "${TMPDIR:-/tmp}/specops.XXXXXX") || _write_fail
  LINE="$LINE" FID="$FID" awk '
    BEGIN { added = 0; in_section = 0 }
    /^## / {
      if (in_section && !added) { print ENVIRON["LINE"]; added = 1 }
      if ($0 == "## " ENVIRON["FID"] || index($0, "## " ENVIRON["FID"] " ") == 1) {
        in_section = 1
        print
        next
      } else {
        in_section = 0
      }
    }
    in_section && !added && /^- / {
      if ($0 != ENVIRON["LINE"]) { print ENVIRON["LINE"] }
      added = 1
      print
      next
    }
    { print }
    END {
      if (in_section && !added) print ENVIRON["LINE"]
    }
  ' "$TARGET" > "$TMP" && mv -f "$TMP" "$TARGET" 2>/dev/null || _write_fail
  _mark_active
  echo "appended to existing section: $FID"
  _record_fr
else
  # 섹션 없음 — 파일 상단 (구분선 --- 다음 첫 ## 자리) 에 신규 섹션 prepend · `---` 가 없으면 파일 끝에 붙인다
  HEADER="## $FID"
  if [ -n "$FEATURE" ]; then
    HEADER="$HEADER · $FEATURE"
  fi
  TMP=$(mktemp "${TMPDIR:-/tmp}/specops.XXXXXX") || _write_fail
  HEADER="$HEADER" LINE="$LINE" awk '
    BEGIN { added = 0 }
    /^---$/ && !added {
      print
      print ""
      print ENVIRON["HEADER"]
      print ""
      print ENVIRON["LINE"]
      print ""
      added = 1
      next
    }
    { print }
    # 구분선(---)이 없는 파일 — 종전에는 섹션이 조용히 버려졌다. 파일 끝에 붙인다
    END { if (!added) { print ""; print ENVIRON["HEADER"]; print ""; print ENVIRON["LINE"] } }
  ' "$TARGET" > "$TMP" && mv -f "$TMP" "$TARGET" 2>/dev/null || _write_fail
  _mark_active
  echo "created new section: $HEADER"
  _record_fr
fi
