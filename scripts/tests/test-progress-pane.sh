#!/usr/bin/env bash
# 진행 기록(자료 수집) mod 배선·동작 (FID 20261030-progress-pane-mod · 진행 패널 화면은 20261120 에 걷어냈다)
#   --part=self   : 이 스위트의 SKIP 경로 (claude CLI 없으면 PP-7 을 SKIP 하고 PASS 로 끝나는지)
#   --part=mod    : STAGE_NAMES 의 skill 실재(+변이) · mod 소스 단독 엔진 검사(임시 조립본)
#   --part=wiring : hooks.json modules·plugin.json types 배선 · classic 8종(Interrupt 포함)·명령 경로 보존 · 변이 4건 · .claude-plugin/types/ 무시 · 엔진 검사(실 배선 사본)
#   --part=docs   : README 안내 · CHANGELOG ### Added (버전 절 무관 — 릴리즈가 [Unreleased] 를 [X.Y.Z] 로 바꿔도 통과)
#   인자 없음(all) : self + mod(엔진 제외) + wiring + docs — run-all 이 이것을 돈다.
#   엔진 검사(PP-7)는 claude CLI 가 있고 `plugin test` 를 알 때만 임시 사본에서 돈다(실 트리에 쓰지 않는다). 없으면 SKIP.
#   끄려면 PROGRESS_PANE_CLAUDE_BIN=/nonexistent. 실패는 FAIL — mod 표면 변경을 알아채기 위함.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
SELF="$PLUGIN/scripts/tests/test-progress-pane.sh"
PART=all
for a in "$@"; do case "$a" in --part=*) PART=${a#--part=} ;; esac; done
CLAUDE_BIN=${PROGRESS_PANE_CLAUDE_BIN:-claude}
CLASSIC="Interrupt,Notification,PostToolUse,PreToolUse,SessionStart,Stop,StopFailure,SubagentStop"
EVENTS="session.start command.run tool.call session.append ui.render"
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
ng() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
want() { [ "$PART" = all ] || [ "$PART" = "$1" ]; }
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

# 배선 판정 — 인자: 플러그인 루트. 0 = modules 첫 항목 파일과 plugin.json types 파일이 루트 기준으로 있다
wiring_ok() {
  local root=$1 mod types
  mod=$(jq -r '.modules[0] // empty' "$root/hooks/hooks.json" 2>/dev/null)
  [ -n "$mod" ] && [ -f "$root/hooks/${mod#./}" ] || return 1
  types=$(jq -r '.types // empty' "$root/.claude-plugin/plugin.json" 2>/dev/null)
  [ -n "$types" ] && [ -f "$root/${types#./}" ] || return 1   # 루트 기준만 — 엔진 사본(.claude-plugin/types/)은 인정하지 않는다
}

# STAGE_NAMES 키 목록 — 인자: tsx 파일
stage_keys() {
  sed -n '/^const STAGE_NAMES/,/^}/p' "$1" | grep -oE "^  '?[a-z-]+'?:" | tr -d "': "
}

# 엔진 검사 — 인자: 조립된 플러그인 폴더, 라벨. CLI 없으면 SKIP
engine_check() {
  local pp=$1 label=$2 mods out n_pass n_fail expected ev
  if ! command -v "$CLAUDE_BIN" >/dev/null 2>&1 || ! "$CLAUDE_BIN" plugin test --help >/dev/null 2>&1; then
    # CI 는 CLI 를 설치하고 PP_REQUIRE_ENGINE=1 로 돈다 — 그때 SKIP 은 PASS 가 아니라 실패다(11회차: TS 훅 테스트 244건이
    #   CI 에서 SKIP 인데 PASS 로 집계됐다). 로컬 기본(미설정)은 종전대로 SKIP.
    if [ "${PP_REQUIRE_ENGINE:-}" = 1 ]; then
      ng "PP-7 ($label) claude CLI 없음·plugin test 미지원 — PP_REQUIRE_ENGINE=1 이라 SKIP 하지 않는다"
      return 0
    fi
    echo "SKIP PP-7 ($label) claude CLI 없음·plugin test 미지원 — validate·test 생략"
    return 0
  fi
  if out=$("$CLAUDE_BIN" plugin validate "$pp" 2>&1); then
    local miss=""
    mods=register.tsx   # progress-pane.tsx 는 이제 register.tsx 가 부르는 하위 모듈 — modules[0] 은 register.tsx
    echo "$out" | grep -q "$mods" || miss="$miss $mods"
    for ev in $EVENTS; do echo "$out" | grep -q "$ev" || miss="$miss $ev"; done
    if [ "$label" = wiring ]; then   # 실 배선: 관제판·계기판의 등록 이벤트는 validate 출력에 있고, 걷어낸 진행 패널(화면·명령)의 것은 없다
      for ev in 'requestId=devfsd-console' 'command.run{command=devfsd}' 'command.run{command=devfsd-gauge}'; do
        echo "$out" | grep -qF "$ev" || miss="$miss $ev"
      done
      for ev in 'requestId=devfsd-progress' 'command.run{command=devfsd-progress}'; do
        echo "$out" | grep -qF "$ev" && miss="$miss 걷어낸_${ev}_가_남아있다"
      done
    fi
    [ -z "$miss" ] && ok "PP-7a ($label) validate · 모듈·이벤트 5종 · 진행 패널 없음" || ng "PP-7a ($label) validate 출력 이상:$miss"
  else
    echo "$out" | tail -10; ng "PP-7a ($label) validate 실패"
  fi
  out=$("$CLAUDE_BIN" plugin test "$pp" 2>&1); local rc=$?
  n_pass=$(echo "$out" | sed -nE 's/^ *([0-9]+) pass$/\1/p' | tail -1)
  n_fail=$(echo "$out" | sed -nE 's/^ *([0-9]+) fail$/\1/p' | tail -1)
  expected=$(echo "$out" | sed -nE 's/^Ran ([0-9]+) tests.*/\1/p' | tail -1)   # 도우미가 test() 를 감싸 grep -c 와 어긋난다 — 엔진이 보고한 실행 수
  if [ "$rc" -eq 0 ] && [ "${n_fail:-x}" = 0 ] && [ "${n_pass:-0}" -eq "${expected:--1}" ]; then
    ok "PP-7b ($label) test ${n_pass}/${expected} pass"
  else
    echo "$out" | tail -15; ng "PP-7b ($label) test rc=$rc pass=${n_pass:-?}/${expected} fail=${n_fail:-?}"
    _engine_fail_detail "$out" "$label"
  fi
}

# PP-7b 실패의 원인을 남긴다 (20261207) — run-all 은 실패한 스위트의 `^FAIL` 줄 5개만 보여 주고 출력을 지운다.
#   릴리즈 사전 검증에서 361/369 로 한 번 떨어졌는데 어느 테스트인지 남지 않았고, 부하·동시 실행으로도 재현되지 않았다.
#   그래서 엔진의 `(fail) <이름>` 줄과 다음 줄(원인)을 `FAIL-DETAIL` 로 올리고(집계에는 넣지 않는다 — 판정은 위 ng 1건),
#   전체 출력은 작업 트리 밖 임시 폴더에 남긴다(작업 트리에 쓰지 않는다 — 스위트 격리 규약).
_engine_fail_detail() {  # <엔진 출력> <label>
  local log="${TMPDIR:-/tmp}"; log="${log%/}/devfsd-pp7b-$2-last-failure.log"
  printf '%s\n' "$1" > "$log" 2>/dev/null && echo "FAIL-DETAIL PP-7b ($2) 엔진 전체 출력: $log"   # run-all 은 5줄만 보이므로 경로를 먼저
  printf '%s\n' "$1" | awk -v l="$2" '/^\(fail\) /{n=substr($0,8); getline d; sub(/^[[:space:]]+/,"",d); printf "FAIL-DETAIL PP-7b (%s) %s — %s\n", l, n, substr(d,1,160)}' | head -6
}

# ── self: SKIP 경로 자기 검사 ─────────────────────────────────────────
if want self && [ -z "${PP_INNER:-}" ]; then
  out=$(env -u PP_REQUIRE_ENGINE PP_INNER=1 PROGRESS_PANE_CLAUDE_BIN=/nonexistent/claude bash "$SELF" --part=engine 2>&1); rc=$?
  [ "$rc" -eq 0 ] && echo "$out" | grep -q '^SKIP PP-7' && ok "PP-9 CLI 없으면 SKIP·PASS" || { echo "$out" | tail -5; ng "PP-9 CLI 없으면 SKIP·PASS (rc=$rc)"; }
  out=$(PP_REQUIRE_ENGINE=1 PP_INNER=1 PROGRESS_PANE_CLAUDE_BIN=/nonexistent/claude bash "$SELF" --part=engine 2>&1); rc=$?
  [ "$rc" -ne 0 ] && ! echo "$out" | grep -q '^SKIP PP-7' && ok "PP-9b PP_REQUIRE_ENGINE=1 이면 CLI 없을 때 SKIP 이 아니라 실패" || { echo "$out" | tail -5; ng "PP-9b PP_REQUIRE_ENGINE=1 인데 SKIP·PASS (rc=$rc)"; }
  # PP-9c 엔진 테스트가 실패하면 실패한 테스트 이름·원인·전체 출력 경로가 FAIL 줄로 올라온다 (가짜 CLI — 엔진 출력 형식 `(fail) <이름>` + 다음 줄 원인)
  fake="$WORK/fake-claude"; ftmp="$WORK/fake-tmp"; mkdir -p "$ftmp"
  printf '%s\n' '#!/usr/bin/env bash' \
    'case "$1 $2" in "plugin validate") echo ok ;; "plugin test") [ "${3:-}" = --help ] && exit 0' \
    '  printf "(pass) a [1ms]\n(fail) gauge keeps the lane [2ms]\n  Expected 3 but got 4\n\n 1 pass\n 1 fail\nRan 2 tests across 1 files.\n"; exit 1 ;; esac' > "$fake"
  chmod +x "$fake"
  out=$(TMPDIR="$ftmp" PP_INNER=1 PROGRESS_PANE_CLAUDE_BIN="$fake" bash "$SELF" --part=engine 2>&1); rc=$?
  { [ "$rc" -ne 0 ] && echo "$out" | grep -q '^FAIL PP-7b (mod) test rc=1 pass=1/2 fail=1' \
    && echo "$out" | grep -qF 'FAIL-DETAIL PP-7b (mod) gauge keeps the lane [2ms] — Expected 3 but got 4' \
    && echo "$out" | grep -qF "FAIL-DETAIL PP-7b (mod) 엔진 전체 출력: $ftmp/devfsd-pp7b-mod-last-failure.log" \
    && grep -qF '(fail) gauge keeps the lane' "$ftmp/devfsd-pp7b-mod-last-failure.log"; } \
    && ok "PP-9c 엔진 실패 시 실패 테스트 이름·원인·전체 출력 경로를 FAIL 줄로 남긴다" \
    || { echo "$out" | tail -8; ng "PP-9c 엔진 실패 상세 누락 (rc=$rc)"; }
  # FAIL-DETAIL 은 집계에 넣지 않는다 — 판정은 PP-7b 1건이다
  echo "$out" | tail -1 | grep -qE 'FAIL=2$' && ok "PP-9d FAIL-DETAIL 은 실패 수에 들지 않는다(PP-7a·PP-7b 2건)" || ng "PP-9d 실패 수: $(echo "$out" | tail -1)"
fi

# ── engine: mod 소스 단독 조립본 엔진 검사 (self 가 CLI 없이 부른다) ──────
if [ "$PART" = engine ] || [ "$PART" = mod ]; then
  pp="$WORK/mod"; mkdir -p "$pp/.claude-plugin" "$pp/hooks" "$pp/types"
  jq '. + {types: "./types/index.d.ts"}' "$PLUGIN/.claude-plugin/plugin.json" > "$pp/.claude-plugin/plugin.json"
  echo '{ "modules": ["./register.tsx"] }' > "$pp/hooks/hooks.json"
  if [ "$PART" = engine ] && ! command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
    engine_check "$pp" mod
  elif cp "$PLUGIN"/hooks/{register.tsx,console.tsx,core.ts,ci-watch.ts,rail.tsx,elapsed.tsx,console.test.ts,progress-pane.tsx,progress-pane.test.tsx,gauge.tsx,gauge-dial.ts,gauge-road.ts,gauge-reality.ts,gauge-sky.ts,gauge-scenes.ts,gauge-cluster.ts,gauge-help.ts,gauge.test.tsx,freework-ledger.ts,defect-watch.ts} "$pp/hooks/" 2>/dev/null && cp "$PLUGIN/types/index.d.ts" "$pp/types/" 2>/dev/null; then
    engine_check "$pp" mod
  else
    ng "PP-7 (mod) 소스 파일 없음 — hooks/progress-pane*.tsx · types/index.d.ts"
  fi
fi

# ── mod: 일괄 진행 수 (scripts/_internal/batch-progress.sh — 관제판의 `일괄 n/m`) ────────────
if want mod; then
  BPG="$PLUGIN/scripts/_internal/batch-progress.sh"; bq="$WORK/bq"; BF=20261114-fr-a
  _q() {  # <FR-7 의 FR-ID 칸> <FR-7 의 FID 칸> <FR-7 의 Status 칸> [<머리줄·행 끝에 붙일 칸>]
    rm -rf "$bq"; mkdir -p "$bq/.specops/batch-20261114-0900"; : > "$bq/.specops/batch-20261114-0900/ACTIVE"
    { printf '# 큐\n\n| FR-ID | FID | FR 설명(1줄) | Status |%s\n|---|---|---|---|\n' "${4:+ 비고 |}"
      printf '| FR-1 | — | 공통 | SKIP |%s\n' "${4:+ x |}"
      printf '|%s|%s| 가 |%s|%s\n' "$1" "$2" "$3" "${4:+ x |}"
      printf '| FR-8 | 20261114-fr-b | 나 | PLAN_DONE |%s\n' "${4:+ x |}"
      printf '| FR-9 | TBD | 다 | PENDING |%s\n' "${4:+ x |}"; } > "$bq/.specops/batch-20261114-0900/queue.md"
  }
  _bpg() { ( cd "$bq" && bash "$BPG" "${1:-$BF}" 2>&1 ); }
  _q " FR-7 " " $BF " " IMPL_DONE ";            [ "$(_bpg)" = "batch-20261114-0900 1 3" ] && ok "BP-1 일괄 진행 수 — 끝난 1 / 전체 3 (SKIP 제외)" || ng "BP-1 [$(_bpg)]"
  _q " FR-7 " " $BF " " **IMPL_DONE** ";        [ "$(_bpg)" = "batch-20261114-0900 1 3" ] && ok "BP-2 ★ 굵게 쓴 Status 도 끝난 것으로 센다(정규 파서)" || ng "BP-2 [$(_bpg)]"
  _q " **FR-7** " " $BF " " IMPL_DONE ";        [ "$(_bpg)" = "batch-20261114-0900 1 3" ] && ok "BP-3 ★ 굵게 쓴 FR-ID 행도 전체에 든다" || ng "BP-3 [$(_bpg)]"
  _q " FR-7 " " $BF " " IMPL_DONE " extra;      [ "$(_bpg)" = "batch-20261114-0900 1 3" ] && ok "BP-4 ★ Status 뒤에 칸이 더 있어도 Status 칸을 읽는다" || ng "BP-4 [$(_bpg)]"
  _q " FR-7 " " $BF " " MERGED ";               [ "$(_bpg)" = "batch-20261114-0900 1 3" ] && ok "BP-5 MERGED 도 끝난 것" || ng "BP-5 [$(_bpg)]"
  _q "FR-7" "$BF" "PLAN_DONE";                  [ "$(_bpg)" = "batch-20261114-0900 0 3" ] && ok "BP-6 ★ 칸에 공백이 없어도 FID 를 찾는다 · PLAN_DONE 은 끝난 것이 아니다" || ng "BP-6 [$(_bpg)]"
  _q " FR-7 " " $BF " " IMPL_DONE ";            [ -z "$(_bpg 20261114-fr-zzz)" ] && ok "BP-7 큐에 없는 FID → 출력 없음" || ng "BP-7 [$(_bpg 20261114-fr-zzz)]"
  rm -f "$bq/.specops/batch-20261114-0900/ACTIVE"; [ "$(_bpg)" = "ENDED batch-20261114-0900" ] && ok "BP-8 ★ 끝난 묶음(ACTIVE 없음)의 끝난 FR → ENDED" || ng "BP-8 [$(_bpg)]"
  _q " FR-7 " " $BF " " PLAN_DONE "; rm -f "$bq/.specops/batch-20261114-0900/ACTIVE"; [ -z "$(_bpg)" ] && ok "BP-8b ★ 끝난 묶음이라도 끝나지 않은 FR → 출력 없음" || ng "BP-8b [$(_bpg)]"
  [ -z "$(_bpg 'x; rm -rf /')" ] && ok "BP-9 FID 형식이 아니면 아무것도 하지 않는다" || ng "BP-9"
fi

# ── mod: STAGE_NAMES ↔ skills ────────────────────────────────────────
if want mod; then
  src="$PLUGIN/hooks/progress-pane.tsx"
  if [ -f "$src" ]; then
    keys=$(stage_keys "$src"); n=$(printf '%s\n' $keys | grep -c .)
    miss=""; for k in $keys; do [ -d "$PLUGIN/skills/$k-ko" ] || miss="$miss $k"; done
    [ "$n" -ge 15 ] && [ -z "$miss" ] && ok "PP-8 STAGE_NAMES ${n}건 skill 실재" || ng "PP-8 STAGE_NAMES ${n}건 부재:$miss"
    sed 's/^const STAGE_NAMES/const STAGE_NAMEZ/' "$src" > "$WORK/mut.tsx"
    n2=$(printf '%s\n' $(stage_keys "$WORK/mut.tsx") | grep -c .)
    [ "$n2" -lt 15 ] && ok "PP-8m 이름 변이 → 파싱 ${n2}건으로 검출" || ng "PP-8m 이름 변이 미검출"
  else
    ng "PP-8 hooks/progress-pane.tsx 없음"
  fi
fi

# ── PP-S1: STAT_SCRIPT 실제 실행 ─────────────────────────────────────
if want mod; then
  # PP-S1: STAT_SCRIPT 실제 실행 — 최댓값·부분 부재·전부 부재 (GNU/BSD 는 CI 두 러너가 각각 태운다)
  SCRIPT=$(sed -n "s/^export const STAT_SCRIPT = '\(.*\)'\$/\1/p" "$PLUGIN/hooks/core.ts")
  tmp=$(mktemp -d)
  TZ=UTC touch -t 202601010000.00 "$tmp/a"; TZ=UTC touch -t 202601020000.00 "$tmp/b"
  want_ts=$(TZ=UTC date -u -j -f '%Y%m%d%H%M%S' 20260102000000 +%s 2>/dev/null || date -u -d '2026-01-02 00:00:00' +%s)
  [ -n "$SCRIPT" ] && [ "$(bash -c "$SCRIPT" _ "$tmp/a" "$tmp/b" | sort -n | tail -1)" = "$want_ts $tmp/b" ] && ok "PP-S1a stat 최댓값과 경로" || ng "PP-S1a stat 최댓값과 경로"
  [ -n "$SCRIPT" ] && [ -n "$(bash -c "$SCRIPT" _ "$tmp/a" "$tmp/none")" ] && ok "PP-S1b 일부 부재여도 유효 값" || ng "PP-S1b 일부 부재"
  [ -n "$SCRIPT" ] && [ -z "$(bash -c "$SCRIPT" _ "$tmp/none1" "$tmp/none2")" ] && ok "PP-S1c 전부 부재면 빈 출력" || ng "PP-S1c 전부 부재"
  [ -n "$SCRIPT" ] && bash -c "$SCRIPT" _ "$tmp/a" "$tmp/none" >/dev/null 2>&1; rc=$?
  [ -n "$SCRIPT" ] && [ "$rc" = 0 ] && ok "PP-S1d 마지막 인자가 부재여도 종료 코드 0" || ng "PP-S1d 종료 코드 (rc=$rc)"
  rm -rf "$tmp"
fi

# ── wiring ───────────────────────────────────────────────────────────
if want wiring; then
  HJ="$PLUGIN/hooks/hooks.json"; PJ="$PLUGIN/.claude-plugin/plugin.json"
  wiring_ok "$PLUGIN" && ok "PP-1 modules·types 파일 존재" || ng "PP-1 modules·types 파일 존재"
  ev=$(jq -r '.hooks | keys | join(",")' "$HJ" 2>/dev/null)
  [ "$ev" = "$CLASSIC" ] && ok "PP-2 classic 8종 보존" || ng "PP-2 classic 8종 보존 ($ev)"
  miss=""
  for f in $(jq -r '.hooks[][].hooks[].command' "$HJ" | grep -oE '\$\{CLAUDE_PLUGIN_ROOT\}/[A-Za-z0-9_./-]+' | sed 's#^${CLAUDE_PLUGIN_ROOT}/##' | sort -u); do
    [ -f "$PLUGIN/$f" ] || miss="$miss $f"
  done
  [ -z "$miss" ] && ok "PP-2c classic 명령 경로 실재" || ng "PP-2c classic 명령 경로 부재:$miss"
  # 변이 4건 — 사본에서 하나씩 깨고 wiring_ok 가 떨어지는지
  m="$WORK/mut"; mkdir -p "$m/hooks" "$m/.claude-plugin" "$m/types"
  cp "$PLUGIN/hooks/register.tsx" "$m/hooks/" 2>/dev/null; cp "$PLUGIN/types/index.d.ts" "$m/types/" 2>/dev/null
  mutate() {   # 인자: 라벨, hooks.json jq, plugin.json jq
    jq "$2" "$HJ" > "$m/hooks/hooks.json"; jq "$3" "$PJ" > "$m/.claude-plugin/plugin.json"
    wiring_ok "$m" && ng "PP-3 $1 미검출" || ok "PP-3 $1 검출"
  }
  mutate "modules 오타" '.modules = ["./no-such.tsx"]' '.'
  mutate "modules 빈 배열" '.modules = []' '.'
  mutate "types 파일 없음" '.' '.types = "./types/none.d.ts"'
  mutate "types 키 삭제" '.' 'del(.types)'
  (cd "$PLUGIN" && git check-ignore -q .claude-plugin/types/x) && ok "PP-4 .claude-plugin/types/ 무시" || ng "PP-4 .claude-plugin/types/ 무시"
  pp="$WORK/wired"; mkdir -p "$pp/.claude-plugin"
  cp "$PJ" "$pp/.claude-plugin/"; cp -R "$PLUGIN/hooks" "$pp/"; cp -R "$PLUGIN/types" "$pp/" 2>/dev/null
  engine_check "$pp" wiring
  # ── 보존 잠금 (FID 20261105-console-baseline T4) ──
  # PP-L1: 셸 훅 등록 전체 등가 — modules 를 뺀 나머지가 이식 전 hooks.json 의 리터럴과 같다(키·matcher·command·async 값까지)
#   20261206: 훅마다 timeout(초)을 명시했다 — 기본 600초 대신 실측 최대치의 15배 이상 여유
  EXPECTED_SHELL_HOOKS=$(cat <<'LITERAL'
{
  "hooks": {
    "Interrupt": [
      {
        "hooks": [
          {
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ],
        "matcher": "session|system"
      }
    ],
    "Notification": [
      {
        "hooks": [
          {
            "async": true,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ],
        "matcher": "idle_prompt"
      },
      {
        "hooks": [
          {
            "async": true,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ],
        "matcher": "permission_prompt"
      }
    ],
    "PostToolUse": [
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/posttool-governance.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "Bash|Skill"
      }
    ],
    "PreToolUse": [
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/pretool-governance.sh\"",
            "timeout": 60,
            "type": "command"
          }
        ],
        "matcher": "Bash"
      },
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/save-review-report.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "SubagentHandback"
      },
      {
        "hooks": [
          {
            "async": true,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ],
        "matcher": "AskUserQuestion"
      }
    ],
    "SessionStart": [
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "startup|clear|compact"
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/ensure-session-progress.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "*"
      },
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/stop-governance.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "*"
      },
      {
        "hooks": [
          {
            "async": true,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ],
        "matcher": "*"
      }
    ],
    "StopFailure": [
      {
        "hooks": [
          {
            "async": true,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/notify.sh\"",
            "timeout": 10,
            "type": "command"
          }
        ]
      }
    ],
    "SubagentStop": [
      {
        "hooks": [
          {
            "async": false,
            "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/save-review-report.sh\"",
            "timeout": 30,
            "type": "command"
          }
        ],
        "matcher": "devfsd:spec-reviewer-ko|devfsd:code-reviewer-ko|specops-ko:spec-reviewer-ko|specops-ko:code-reviewer-ko|devfsd:design-reviewer-ko"
      }
    ]
  }
}
LITERAL
)
  [ "$(jq -S 'del(.modules)' "$HJ" 2>/dev/null)" = "$EXPECTED_SHELL_HOOKS" ] && ok "PP-L1 셸 훅 등록 전체 등가(값까지)" || ng "PP-L1 셸 훅 등록이 보존 리터럴과 다르다"
  [ "$(jq -c '.modules' "$HJ" 2>/dev/null)" = '["./register.tsx"]' ] && ok "PP-L2 modules == [./register.tsx]" || ng "PP-L2 modules 가 [./register.tsx] 가 아니다"
  # PP-L3: 출처 고지
  { [ -s "$PLUGIN/NOTICE" ] && grep -qF 'Stephen Casella' "$PLUGIN/NOTICE" && grep -qF 'MIT' "$PLUGIN/NOTICE"; } && ok "PP-L3 NOTICE 존재·Stephen Casella·MIT" || ng "PP-L3 NOTICE 없음 또는 Stephen Casella/MIT 누락"
  { [ -s "$PLUGIN/LICENSE-flightdeck" ] && grep -qF 'Stephen Casella' "$PLUGIN/LICENSE-flightdeck" && grep -qF 'MIT' "$PLUGIN/LICENSE-flightdeck"; } && ok "PP-L4 LICENSE-flightdeck 존재·Stephen Casella·MIT" || ng "PP-L4 LICENSE-flightdeck 없음/빈 파일 또는 Stephen Casella/MIT 누락"
  # PP-L5: 이식 파일 5개 첫 3줄 머리말 (register.tsx 는 devFSD 작성이라 제외)
  for f in console.tsx core.ts rail.tsx elapsed.tsx console.test.ts; do
    head -3 "$PLUGIN/hooks/$f" 2>/dev/null | grep -qF 'Ported from Claude Flightdeck' && ok "PP-L5 $f 머리말" || ng "PP-L5 $f 머리말(Ported from Claude Flightdeck) 없음"
  done
  # PP-L6: 격리 5곳 — validate 의 'without .catch' 이름 집합이 정확히 범위 밖 둘 (CLI 없으면 SKIP)
  if command -v "$CLAUDE_BIN" >/dev/null 2>&1 && "$CLAUDE_BIN" plugin test --help >/dev/null 2>&1; then
    names=$("$CLAUDE_BIN" plugin validate "$pp" 2>&1 | sed -n 's/.*gating hook without \.catch: //p' | sort | tr '\n' ' ')
    [ "$names" = "agent.offer session.compact " ] && ok "PP-L6 without .catch 이름 집합 == {agent.offer, session.compact}" || ng "PP-L6 without .catch 이름 집합이 다르다: ${names:-없음}"
  else
    echo "SKIP PP-L6 claude CLI 없음·plugin test 미지원 — validate 이름 집합 생략"
  fi
fi

# ── docs ─────────────────────────────────────────────────────────────
if want docs; then
  R="$PLUGIN/README.md"; miss=""
  gone=""
  for s in '2.1.309' '/devfsd-gauge' '관제판' '계기판'; do grep -qF "$s" "$R" || miss="$miss [$s]"; done
  for s in '/devfsd-progress' '진행 패널' 'devFSD 진행'; do grep -qF "$s" "$R" && gone="$gone [$s]"; done   # 걷어낸 화면·명령을 가리키는 낡은 문장
  [ -z "$miss" ] && [ -z "$gone" ] && ok "PP-5 README 안내(계기판·관제판 있음 · 진행 패널 없음)" || ng "PP-5 README 안내 누락:${miss:- 없음} · 남은 낡은 문장:${gone:- 없음}"
  # PP-6: 어느 버전 절이든 그 절의 ### Added 하위에 '- 진행 패널' 항목이 있다.
  added_has() { awk '/^## \[/{s="";next} /^### /{s=$0;next} s=="### Added"' "$1" | grep -q '^- 진행 패널'; }
  added_has "$PLUGIN/docs/CHANGELOG-v2-v4.md" && ok "PP-6 CHANGELOG(보관) ### Added (버전 절 무관)" || ng "PP-6 CHANGELOG(보관) ### Added (버전 절 무관)"
  # PP-6m: Added 가 아닌 절에 있으면 떨어진다 — 사본의 ### Added 를 ### Changed 로
  sed 's/^### Added$/### Changed/' "$PLUGIN/docs/CHANGELOG-v2-v4.md" > "$WORK/changelog-mut.md"
  added_has "$WORK/changelog-mut.md" && ng "PP-6m Added 밖 변이 미검출" || ok "PP-6m Added 밖 변이 검출"
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
