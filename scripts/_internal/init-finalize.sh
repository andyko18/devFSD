#!/usr/bin/env bash
# init-finalize.sh — /init-project Phase 11 종결 커밋 (FID 20260810-init-commit-teeth)
# Usage: bash scripts/_internal/init-finalize.sh [--preview]
# Exit: 0 = 커밋 성공 또는 커밋 대상 없음(no-op) · 1 = 커밋 실패
#   --preview (20261203): 승인 게이트용. 종결이 말할 "미룬 결정"·"미확정 마커" 수를 **같은 셈법으로** 미리 낸다 —
#     커밋·진행 기록·표지 내리기·안내문 지우기·기록 회수는 하지 않는다(산출물 stage 만 한다 — Phase 10 과 같은 범위).
#     왜: 게이트 요약을 모델이 직접 세어 종결과 달랐다(실주행: 미룬 결정 5개 대 4개 · 마커 78건 대 83건).
#
# 왜 스크립트인가: 종전엔 commands/init-project.md 산문이 `git add <보강·골격 파일들>` 로
#   **목록을 모델에게 재구성시켰다**. bash 는 정본 배열을 이미 소유하므로 소유권을 되돌린다.
#   실측(attendance 20260810): 산문 스텝이 실행되지 않아 커밋 0건 · 18파일 staged 방치.
set -u
_PREVIEW=0; [ "${1:-}" = "--preview" ] && _PREVIEW=1
set --      # 아래 source 가 이 스크립트의 인자를 물려받지 않게 한다

_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 정본 배열 재사용 — 목록을 두 벌 만들지 않는다(drift 방지)
# shellcheck disable=SC1091
source "$_DIR/init-project.sh"

git rev-parse --git-dir >/dev/null 2>&1 || { echo "init-finalize: git repo 아님" >&2; exit 1; }

# repo 루트로 이동 — 아래 경로가 **전부 상대경로**라 하위 디렉토리에서 실행하면
#   재-add 루프가 통째로 no-op 이 되고(파일이 안 보임) 기존 staged 만 커밋된 채
#   rc=0 "커밋 완료" 가 나온다 = AC-2 가 조용히 무력화되는 **거짓 성공**(Phase C 실측:
#   `cd sub && bash init-finalize.sh` → committed=0 dirty=1 rc=0).
#   session-progress-append.sh 도 TARGET=".specops/session-progress.md" 상대경로라
#   subdir 에서는 `sub/.specops/` 를 새로 파므로, cd 는 append 호출보다 **앞**에 있어야 한다.
# 왜 변수를 거치나: `cd ""` 는 bash 에서 rc=0 이라 조용히 subdir 에 머문다 — 빈 값을 먼저 막는다.
_root="$(git rev-parse --show-toplevel 2>/dev/null)"
[ -n "$_root" ] || { echo "init-finalize: repo 루트 확인 실패" >&2; exit 1; }
cd "$_root" || { echo "init-finalize: repo 루트 이동 실패 ($_root)" >&2; exit 1; }

# ── 설계 완료 표지 검증 (20261113) — stage 보다 앞: 내린 표지가 같은 커밋에 들어가야 한다 ──
# 왜: `init 설계 완료`(화면 목록의 목적 칸)와 `<!-- specops:init-designed: M1 -->`(api-spec·data-model 머리)는
#   /start-all Phase 2.5 가 그 화면·인터페이스의 설계·리뷰를 **건너뛰게** 하는 표지인데, 모델이 직접 쓴다.
#   리뷰 없이 달리면 설계 리뷰가 통째로 사라진다. 그래서 **이번 커밋이 새로 다는 표지**만 리뷰 보고서
#   (.specops/.init-design/design-review.md — 저장 훅이 리뷰어 출력에서 옮긴다)와 대조한다:
#   보고서 없음·판정 줄 없음·SKIP → 전부 내린다 · FAIL → Critical·Important 이슈 줄이 가리키는 것만 내린다 · PASS → 그대로.
#   HEAD 에 이미 있는 표지는 건드리지 않는다 — 앞선 부트스트랩이 승인받은 것이고, 리뷰 보고서는 커밋되지 않는 로컬 파일이다.
#   한계: 보고서 파일의 출처(훅이 썼는가)는 여기서 증명하지 못한다.
_ov=".specops/memory/screens-overview.md"
_rv=".specops/.init-design/design-review.md"
_designed_in() {   # stdin = screens-overview.md 내용 → 설계 완료 표지가 붙은 화면 이름(check-screens-overview.sh `designed` 와 같은 규칙)
  awk '
    /^<!-- screens-table:start -->/ { inside=1; next }
    /^<!-- screens-table:end -->/   { inside=0; next }
    inside && /^\|/ {
      split($0, f, "|")
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", f[2]); gsub(/^[[:space:]]+|[[:space:]]+$/, "", f[4])
      if (f[2] != "name" && f[2] != "" && index(f[4], "init 설계 완료") == 1) print f[2]
    }'
}
_new_marks=""; _new_if=""
if [ -f "$_ov" ]; then
  _old=$(git show "HEAD:$_ov" 2>/dev/null | _designed_in)
  while IFS= read -r _s; do
    [ -n "$_s" ] || continue
    printf '%s\n' "$_old" | grep -qxF -- "$_s" || _new_marks="${_new_marks}${_s}
"
  done <<EOF
$(_designed_in < "$_ov")
EOF
fi
for _f in .specops/memory/api-spec.md .specops/memory/data-model.md; do
  [ -f "$_f" ] && grep -q '^<!-- specops:init-designed: ' "$_f" || continue
  git show "HEAD:$_f" 2>/dev/null | grep -q '^<!-- specops:init-designed: ' && continue
  _new_if="${_new_if}${_f}
"
done
_demoted=""; _rv_state=""
[ "$_PREVIEW" = "1" ] && { _new_marks=""; _new_if=""; }     # 미리보기는 표지를 내리지 않는다
if [ -n "$_new_marks$_new_if" ]; then
  _verdict=""
  [ -f "$_rv" ] && [ ! -L "$_rv" ] && _verdict=$(grep -m1 -E '^DESIGN-REVIEW-RESULT: (PASS|FAIL|SKIP)[[:space:]]*$' "$_rv" 2>/dev/null | awk '{ print $2 }')
  case "$_verdict" in
    PASS) _rv_state="PASS" ;;
    FAIL) _rv_state="리뷰 FAIL — 이슈가 걸린 것" ;;
    SKIP) _rv_state="리뷰 SKIP" ;;
    *)    _rv_state="리뷰 보고서 없음 — $_rv" ;;
  esac
  if [ "$_verdict" != "PASS" ]; then
    _issues=""
    [ "$_verdict" = "FAIL" ] && _issues=$(grep -E '^[[:space:]]*-[[:space:]]*\[(Critical|Important)\]' "$_rv" 2>/dev/null || true)
    while IFS= read -r _s; do
      [ -n "$_s" ] || continue
      # FAIL 이면 이슈 줄이 그 화면을 가리킬 때만 내린다(이름은 영숫자·-·_ 라 정규식 메타가 없다)
      if [ "$_verdict" = "FAIL" ] && ! printf '%s\n' "$_issues" | grep -qE "(^|[^A-Za-z0-9_-])${_s}([^A-Za-z0-9_-]|\$)"; then continue; fi
      N="$_s" awk '
        /^<!-- screens-table:start -->/ { inside=1 } /^<!-- screens-table:end -->/ { inside=0 }
        inside && /^\|/ {
          split($0, f, "|"); n = f[2]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", n)
          if (n == ENVIRON["N"]) sub(/init 설계 완료/, "init 보강")
        }
        { print }' "$_ov" > "$_ov.tmp" && mv "$_ov.tmp" "$_ov" && _demoted="${_demoted}${_demoted:+ }${_s}"
    done <<EOF
$_new_marks
EOF
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      if [ "$_verdict" = "FAIL" ] && ! printf '%s\n' "$_issues" | grep -qE 'api-spec|data-model'; then continue; fi
      grep -v '^<!-- specops:init-designed: ' "$_f" > "$_f.tmp" && mv "$_f.tmp" "$_f" && _demoted="${_demoted}${_demoted:+ }${_f##*/}"
    done <<EOF
$_new_if
EOF
  fi
fi

# ── 승인 대기 → 일괄 승인 (20261224) — stage 보다 앞: 바꾼 원장이 같은 커밋에 들어가야 한다 ──
# 왜: 원장은 게이트 미리보기 **전에** 써야 하는데(그 뒤에 쓰면 사용자가 본 수와 갈린다), 그때는 아직 승인 전이다.
#   그래서 모델은 `(승인 대기)` 로 적고, 승인 기록(`--mark approved`)이 있을 때 여기서만 `(일괄 승인)` 으로 바꾼다.
#   마지막 미리보기보다 오래된 승인은 치지 않는다 — 문서를 고쳐 다시 보인 뒤의 승인이 아니다.
#   커밋까지 가지 못하면(미채움 차단·커밋 실패) 원장과 인덱스를 되돌린다.
#   한계: 승인 기록은 모델이 남긴다 — 사용자가 실제로 승인했는지는 여기서 증명하지 못한다.
_dl=".specops/memory/decisions.md"
_led_bak=".specops/.init-ledger-bak"
_ledger_restore() {
  [ -f "$_led_bak" ] || return 0
  cat "$_led_bak" > "$_dl" && git add -- "$_dl" 2>/dev/null
  rm -f "$_led_bak"
}
_approved_now() {
  local at
  at=$(sed -n 's/.* at=\([0-9]*\).*/\1/p' .specops/.init-preview 2>/dev/null | head -1)
  awk -F'\t' -v at="${at:-0}" '$2 == "approved" && $1 + 0 >= at + 0 { ok = 1 } END { exit !ok }' "$INIT_TIMING_FILE" 2>/dev/null
}
_approved=0; _approved_now && _approved=1
if [ "$_PREVIEW" = "0" ] && [ -f "$_dl" ] && [ ! -L "$_dl" ] && grep -qE '^\|.*init Phase11 가정 \(승인 대기\)' "$_dl" \
   && ! grep -qxF -- "$_dl" "$INIT_HOLD_FILE" 2>/dev/null && [ "$_approved" = "1" ]; then
  if cp "$_dl" "$_led_bak" 2>/dev/null; then
    trap _ledger_restore EXIT
    sed '/^|/s/init Phase11 가정 (승인 대기)/init Phase11 가정 (일괄 승인)/g' "$_led_bak" > "$_dl"
  fi
fi

# 재-add — Phase 10 과 같은 범위(lib.sh `_init_stage_own`): enrich 가 고친 산출물을 다시 stage 한다.
#   범위 밖(미리 stage 돼 있던 무관한 파일 · 화면 목록에 없는 screens/ 파일)과 보류 기록(.init-hold)의
#   파일은 건드리지 않는다 — 아래 커밋도 경로를 지정하므로 인덱스의 나머지는 그대로 남는다.
_init_stage_own

# 판정 실패(rc≠0)를 "대상 없음"으로 읽지 않는다 — git 오류가 no-op 성공으로 둔갑하면 산출물이 staged 로
#   남은 채 "종결됐다"고 보고하게 된다(독립 리뷰 재현).
if ! _own=$(_init_staged_own); then
  echo "init-finalize: staged 산출물을 판정하지 못했습니다 (git diff 실패) — 커밋하지 않았습니다" >&2
  exit 1
fi
if [ -z "$_own" ]; then
  [ "$_PREVIEW" = "1" ] && { echo "init-finalize(미리보기): 커밋 대상 없음 — 이미 종결됐거나 변경이 없습니다"; exit 0; }
  # 쓴 파일의 기록은 여기서도 닫는다 — 커밋할 것이 없으면 이번 부트스트랩의 산출물은 이미 커밋돼 있다
  #   (손으로 커밋한 경우 포함). 남겨 두면 다음 실행이 그 경로의 사용자 수정분을 init 의 것으로 본다.
  #   보류 기록(.init-hold)은 남긴다 — 보류된 파일이 아직 미커밋이면 다음 호출이 쓸어 담지 않아야 한다.
  rm -f "$INIT_WRITTEN_FILE" 2>/dev/null
  echo "init-finalize: 커밋 대상 없음 — 이미 종결됐거나 변경이 없습니다 (no-op)"
  exit 0
fi

# ── 보강 누락 차단 (20261113) — 이번 부트스트랩이 쓴 문서에 한한다 ──
# 왜: 미채움은 제목과 출력으로 알리기만 했다. Phase 11(보강)을 통째로 건너뛰어도 골격·예시가 기준 문서로 커밋됐다.
#   막는 범위는 좁다 — **이번 부트스트랩이 쓴 파일**(.init-written · 아직 HEAD 에 없는 것)에서
#   ① 예시 블록(`specops:example`)이 남았거나 ② 깊게 보강하는 문서에 원시 자리표시자가 남았을 때만이다.
#   init 이 쓰지 않은 문서(기존 문서 · 소급 보강 --enrich · 손으로 커밋한 뒤)는 종전대로 알리기만 한다:
#   성숙한 문서의 `<cmd>` 같은 표기를 스캐너가 자리표시자로 세기 때문이다. 얕게 두는 문서(헌법·CLAUDE·README)의
#   자리표시자도 막지 않는다. 골격만 커밋하려면 SPECOPS_INIT_ALLOW_UNFILLED=1.
_is_deep() {
  case "$1" in
    PRD.md|DESIGN.md|.specops/memory/requirements.md|.specops/memory/api-spec.md|.specops/memory/data-model.md) return 0 ;;
    .specops/memory/frontend-architecture.md|.specops/memory/backend-architecture.md|.specops/memory/process-design.md) return 0 ;;
    # 테스트 전략·전체 구조(20261113 승격) — 하류가 읽는다(planning·tdd·테스트 전문가·코드 리뷰어 · specifying).
    #   얕게 두던 때 실주행에서 test-strategy 의 자리표시자 21건이 그대로 커밋됐다. 모르는 값은 미확정 마커로 적는다.
    .specops/memory/test-strategy.md|.specops/memory/architecture.md) return 0 ;;
  esac
  return 1
}
if [ "$_PREVIEW" = "0" ] && [ "${SPECOPS_INIT_ALLOW_UNFILLED:-0}" != "1" ] && [ -f "$_DIR/scan-enrich-placeholders.sh" ]; then
  _blk=""
  while IFS= read -r _p; do
    case "$_p" in *.md) ;; *) continue ;; esac
    [ -f "$_p" ] && _init_written_fresh "$_p" || continue
    _sc=$(bash "$_DIR/scan-enrich-placeholders.sh" "$_p" 2>/dev/null); _sc_rc=$?
    [ "$_sc_rc" = "1" ] || continue
    _e=$(printf '%s\n' "$_sc" | grep -c '\[example-block\]' || true)
    _h=0; _is_deep "$_p" && _h=$(printf '%s\n' "$_sc" | grep -v '\[example-block\]' | grep -c . || true)
    [ "${_e:-0}" -gt 0 ] || [ "${_h:-0}" -gt 0 ] || continue
    _blk="${_blk}  - ${_p}:"
    [ "${_h:-0}" -gt 0 ] && _blk="${_blk} 자리표시자 ${_h}건"
    [ "${_e:-0}" -gt 0 ] && _blk="${_blk} 예시 블록 ${_e}건"
    _blk="${_blk}
"
    # 막은 줄을 3개까지 보여 준다(파일:줄:내용 — 160자에서 자름). 건수만 말하면 어느 꺾쇠인지 찾느라 턴을 썼다(실주행 r4 s1·s2·s6)
    [ "${_h:-0}" -gt 0 ] && _blk="${_blk}$(printf '%s\n' "$_sc" | grep -v '\[example-block\]' | head -3 | LC_ALL=C cut -c1-160 | sed 's/^/      /')
"
  done <<EOF
$_own
EOF
  if [ -n "$_blk" ]; then
    echo "init-finalize: 보강이 끝나지 않았습니다 — 커밋하지 않았습니다 (산출물은 staged 그대로)" >&2
    printf '%s' "$_blk" >&2
    echo "  줄 단위 목록: bash \"\${CLAUDE_PLUGIN_ROOT}\"/scripts/_internal/scan-enrich-placeholders.sh <파일>" >&2
    echo "  Phase 11 보강으로 실제 값·\`가정:\`·미확정 마커 중 하나로 채우고 예시 블록은 마커째 지운 뒤 다시 실행하세요." >&2
    echo "  골격 그대로 커밋할지는 사용자가 정한다 — 사용자가 그렇게 말했을 때만: SPECOPS_INIT_ALLOW_UNFILLED=1 bash \"\${CLAUDE_PLUGIN_ROOT}\"/scripts/_internal/init-finalize.sh" >&2
    exit 1
  fi
fi

# 진행 기록 — 미호출 검출의 근거(검출형). /init-project 는 FID 가 없으므로
#   규약 형식(YYYYMMDD-kebab-slug)을 만족하는 고정 slug 를 쓴다.
#   .specops/<FID>/ 디렉토리는 만들지 않는다 → /doctor orphan_fid 미발화.
# 왜 커밋 **앞**인가: 기록이 같은 커밋에 들어가야 종결 직후 tree 가 clean 하다
#   (spec §3). 커밋 뒤에 남기면 downstream 의 .specops/.gitignore 는 FID 디렉토리만
#   ignore 하므로(phases-artifacts.sh:190~194) session-progress.md 가 미커밋 수정분으로 남는다.
# 왜 가드 **뒤**인가: 커밋 대상이 없으면(no-op) 기록도 남기지 않는다 — 없는 종결을
#   기록하면 검출형 근거가 오염된다.
# 메모에 SHA·파일수를 넣지 않는 이유: 커밋 전이라 SHA 가 아직 없고, 파일수는 이 기록
#   파일 자신을 add 한 뒤에야 확정된다(아래 n) — 미리 센 값은 출력 (${n}파일) 과 어긋난다.
# FR 을 분해했으면 시드 안내문을 지운다 (20261203) — 부트스트랩이 FR 표 위에 적는 "아래 FR-1~3 은 … 세부 FR 로 분해하세요" 는
#   분해 전의 할 일이다. 실주행 6건 중 5건에서 FR-4+ 를 붙인 뒤에도 남아, 끝난 일을 하라고 읽혔다.
#   부트스트랩이 쓴 문장 그대로일 때만, 문장의 그 부분만 지운다(seed-fr 줄과 시드 행은 그대로 — check-fr-table 이 읽는다).
_rqs=".specops/memory/requirements.md"; _seed_note=' > 아래 FR-1~3 은 PRD 마일스톤 시드 — 세부 FR 로 분해하세요.'
if [ "$_PREVIEW" = "0" ] && [ -n "$(git diff --cached --name-only -- "$_rqs" 2>/dev/null)" ] && grep -qF -- "$_seed_note" "$_rqs" 2>/dev/null \
   && [ "$(grep -cE '^\| *FR-[0-9]+ *\|' "$_rqs" 2>/dev/null || true)" -gt 3 ]; then
  N="$_seed_note" awk '{ n = ENVIRON["N"]; i = index($0, n); if (i > 0) $0 = substr($0, 1, i - 1) substr($0, i + length(n)); print }' \
    "$_rqs" > "$_rqs.tmp" && mv "$_rqs.tmp" "$_rqs" && git add -- "$_rqs"
fi

_fid="$(date +%Y%m%d)-init-project"
# 호출 **전** stale .bak 제거 — 실패 경로의 복원 소스 출처를 증명 가능하게 만든다.
#   append:108 의 cp 는 best-effort(`|| true`)라 **실패할 수 있고**, 그때 남아 있던 이전
#   세션의 .bak 은 우리 스냅샷이 아니다(F12). 미리 지워 두면 "복원 시점에 .bak 이 있다"
#   = "이번 실행의 cp 가 성공했다" 가 성립한다.
#   지워도 안전한 근거는 아래 성공 경로 주석과 같다 — 이 파일은 추적되지 않고, 내용은
#   커밋된 session-progress.md(=더 강한 복원원) 로 이미 대체 가능하다.
#   rm 자체가 실패할 수도 있으므로(예: .specops 가 읽기전용 — F13) 이것만으로는 부족하다.
if [ "$_PREVIEW" = "0" ]; then
rm -f .specops/session-progress.md.bak 2>/dev/null || true
bash "$_DIR/../session-progress-append.sh" "$_fid" /init-project 완료 \
  "부트스트랩 종결 커밋" "부트스트랩" >/dev/null 2>&1 || true
# 기록 실패가 커밋을 막지 않는다(|| true) — 커밋이 본질이고 기록은 보조다.
[ -f .specops/session-progress.md ] && git add .specops/session-progress.md
fi

# 커밋 경로 = init 범위 안에서 staged 인 것(진행 기록 포함). 건수도 여기서 센다 — 인덱스 전체가 아니다.
cpaths=()
while IFS= read -r _p; do [ -n "$_p" ] && cpaths+=("$_p"); done <<EOF
$(_init_staged_own)
EOF
n=${#cpaths[@]}

# 남은 미채움을 센다 — 제목이 보강 여부를 지어내지 않게 한다.
#   종전엔 보강(Phase 11)을 건너뛰고 종결해도 제목이 "부트스트랩+enrich" 였다(20261009 재현: 미채움 152건 ·
#   예시 블록 2건이 그대로 커밋). 막지는 않는다: 얕게 두는 문서(헌법·테스트 전략 등)의 자리표시자는 계약상 남을 수
#   있고, 스캐너는 성숙한 문서의 `<cmd>` 같은 표기도 세므로 건수는 "0 이어야 한다"가 아니라 **보이게 하는 값**이다.
#   session-progress.md 는 세지 않는다 — 형식 안내 줄(`<YYYY-MM-DD HH:MM> <command> …`)이 자리표시자로 읽힌다.
_md=()
for _p in "${cpaths[@]}"; do
  case "$_p" in
    .specops/session-progress.md) ;;
    *.md) [ -f "$_p" ] && _md+=("$_p") ;;
  esac
done
# 스캔 결과는 셋 중 하나다: clean(0건) · found(건수 있음) · unknown(스캔하지 못함 — 문서 없음·스캐너 부재·오류).
#   unknown 을 0건으로 읽으면 고치려던 거짓 제목("+enrich")이 그대로 나온다(독립 리뷰 재현) — 주장하지 않는다.
_scan=""; _scan_state="unknown"
if [ ${#_md[@]} -gt 0 ] && [ -f "$_DIR/scan-enrich-placeholders.sh" ]; then
  _scan=$(bash "$_DIR/scan-enrich-placeholders.sh" "${_md[@]}" 2>/dev/null); _scan_rc=$?
  case "$_scan_rc" in
    0) _scan_state="clean" ;;
    1) _scan_state="found" ;;
  esac
fi
_n_ex=0; _n_ph=0
if [ "$_scan_state" = "found" ]; then
  _n_ex=$(printf '%s\n' "$_scan" | grep -c '\[example-block\]' || true)
  _n_ph=$(printf '%s\n' "$_scan" | grep -v '\[example-block\]' | grep -c . || true)
fi
# 미확정 마커(`<미확정 — 근거 필요>`)를 센다 — 보강 계약상 허용이라 위 스캔·차단을 통과하므로 따로 보이게 한다(20261113).
#   실주행: 깊게 보강한 문서에 84건이 남았는데 제목은 얕게 두는 문서의 자리표시자 37건만 말했다. 막지 않는다 —
#   근거 없는 값을 지어내는 것보다 모른다고 적는 쪽이 계약이다. 줄이 아니라 마커 수를 센다(한 줄에 여럿이 있다).
_n_un=0; _un_by=""
for _p in ${_md[@]+"${_md[@]}"}; do
  _c=$(grep -o '미확정 — 근거 필요' "$_p" 2>/dev/null | grep -c . || true)
  [ "${_c:-0}" -gt 0 ] || continue
  _n_un=$((_n_un + _c))
  _un_by="${_un_by}${_c} ${_p}
"
done
# 사용자가 미룬 결정을 센다 (20261203) — 답변 파일의 `later`·`나중에` 키 + 인터뷰의 "나중에" 답(`.specops/.init-deferred`, 한 줄 한 주제).
#   실주행: 종결이 "미확정 72건" 만 말해 사용자가 정할 것이 72개처럼 읽혔다 — 실제로 미룬 결정은 6개였고 나머지는 딸린 칸이다.
#   마커를 결정별로 나누지는 않는다(어느 칸이 어느 결정에 딸렸는지 문서에 적혀 있지 않다). 결정 수를 먼저 말할 뿐이다.
_df_list=$(
  {
    [ -f .specops/.init-answers ] && awk '
      /^[[:space:]]*#/ || !/=/ { next }
      { k = $0; sub(/=.*/, "", k); v = $0; sub(/^[^=]*=/, "", v)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", k); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
        if (k == "" || seen[k]++) next
        # 헌법 원칙을 미뤘다(`principles=skip`) — 이것도 사용자가 미룬 결정이다. 게이트는 세고 종결은 안 세어 수가 달랐다.
        if (k == "principles") { if (v == "skip") print "헌법 원칙"; next }
        if (v !~ /^(later|LATER|Later|나중에)$/) next
        if (k == "auth") k = "인증"; else if (k == "deploy") k = "배포"; else if (k == "api") k = "API 정의 방식"
        else if (k == "db" || k == "db.engine") k = "데이터 저장소"
        print k }' .specops/.init-answers 2>/dev/null
    [ -f .specops/.init-deferred ] && tr -d '\000-\010\013-\037' < .specops/.init-deferred 2>/dev/null \
      | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
      | LC_ALL=C awk '{   # 40자에서 자른다 — 글자 단위(UTF-8 이음 바이트 0x80~0xBF 는 세지 않는다). `cut -c` 는 로캘이 C 면 바이트로 잘라 한글이 깨졌다
          n = 0; o = ""
          for (i = 1; i <= length($0); i++) {
            c = substr($0, i, 1)
            if (c < "\200" || c >= "\300") { n++; if (n > 40) { o = o "…"; break } }
            o = o c
          }
          print o }'
  } | sed -E 's/^헌법 원칙.*$/헌법 원칙/' | awk 'NF && !s[$0]++' || true  # 「헌법 원칙」과 「헌법 원칙 5개」는 한 주제다 — 합치지 않으면 미리보기가 9개로 셌다(r4 s1)
)
_n_df=$(printf '%s\n' "$_df_list" | grep -c . || true)
# 미룬 결정·미확정 마커를 알리는 두 줄 — 종결과 미리보기가 같은 함수로 낸다(수가 갈리지 않게). $1 = 줄 머리.
#   미룬 결정을 먼저 말한다(이름 8개까지) — 사용자가 정할 것은 마커 수가 아니라 결정 수다. 마커는 많은 순 문서 5개.
_print_open() {
  local head="$1" _dn _ub _uh
  if [ "${_n_df:-0}" -gt 0 ]; then
    _dn=$(printf '%s\n' "$_df_list" | head -8 | awk '{ printf "%s%s", (NR > 1 ? " · " : ""), $0 }')
    [ "$_n_df" -gt 8 ] && _dn="${_dn} 외 $((_n_df - 8))개"
    echo "${head}: 미룬 결정 ${_n_df}개 — ${_dn} (정하면 딸린 칸을 함께 채웁니다 · /init-project --enrich)"
  fi
  if [ "$_n_un" -gt 0 ]; then
    _ub=$(printf '%s' "$_un_by" | sort -rn | head -5 | awk '{ c = $1; $1 = ""; sub(/^ /, ""); printf "%s%s %s", (NR > 1 ? " · " : ""), $0, c }')
    _uh=""; [ "${_n_df:-0}" -gt 0 ] && _uh="(미룬 결정에 딸린 칸 포함)"
    echo "${head}: 미확정 마커 ${_n_un}건${_uh} — ${_ub} (근거가 생기면 채웁니다 · /init-project --enrich)"
  fi
  return 0
}
# 가정의 출처 (20261224) — PRD 다이제스트에 가정이 있는데 결정 원장에 가정 출처 행이 하나도 없으면 알린다. 막지 않는다.
#   하류 실측: AI 가 정한 가정 66행이 사용자 입력 단계(`init Phase0`)로 적혀, 뒤 단계가 사용자가 정한 값으로 읽었다.
_print_src() {
  local dl=".specops/memory/decisions.md" na
  printf '%s\n' ${cpaths[@]+"${cpaths[@]}"} | grep -qxF -- "$dl" && [ -f PRD.md ] || return 0
  na=$(awk '/^## .*보강 가정 다이제스트/ { f = 1; next } f && /^## / { exit }
            f && /^[[:space:]]*(\|[[:space:]]*[A-Z]?[0-9]+|[0-9]+[.)][[:space:]]|-[[:space:]])/ { n++ } END { print n + 0 }' PRD.md)
  [ "${na:-0}" -gt 0 ] || return 0
  grep -qE '^\|.*\|[[:space:]]*init Phase11 (가정|게이트)' "$dl" && return 0
  echo "$1: ⚠️ 가정 ${na}건이 있는데 결정 원장(${dl})에 가정 출처 행이 없습니다 — AI 가 정한 값이 사용자 결정처럼 읽힙니다. 가정에서 온 행의 출처를 \`init Phase11 가정 (승인 대기)\` 로 적으세요."
}
# 승인 화면 규칙을 승인 직전에 낸다 (20261224) — 대화가 압축되면 명령 문서의 뒷부분이 잘리는데 미리보기는 그때도 돌았다.
#   실사용 1건: 규칙이 잘린 뒤 승인 화면에 가정 20건(★ 11) 중 6줄만 번호 없이 나왔다. 전문은 명령 문서가 정본이다.
_print_gate() {
  local h="init-finalize(미리보기)" na ns cmd
  read -r na ns <<EOF
$(awk '/^## .*보강 가정 다이제스트/ { f = 1; next } f && /^## / { exit }
       f && /^[[:space:]]*(\|[[:space:]]*[A-Z]?[0-9]+|[0-9]+[.)][[:space:]]|-[[:space:]])/ { n++; if (index($0, "★")) s++ }
       END { print n + 0, s + 0 }' PRD.md 2>/dev/null || echo 0 0)
EOF
  cmd="$(cd "$_DIR/../.." && pwd)/commands/init-project.md"
  [ "${na:-0}" -eq 0 ] || echo "$h: 가정 ${na}건(★ ${ns}건) — PRD.md 「§보강 가정 다이제스트」"
  echo "$h: [모델용] 승인 화면에 싣는다 — ① M1 설계 결과와 설계 리뷰 판정·남은 이슈 ② 통합 뷰 경로 ③ 가정 전건을 원래 번호로(★·미룬 결정에 걸린 것·업무 규칙의 빈틈·숫자 한도는 한 줄씩 · 관용 구성만 영역별로 묶고 접힌 건수를 적는다) ④ 위의 미룬 결정·미확정 줄 그대로. 문서를 고치면 미리보기부터 다시. 사용자가 승인한 뒤에만 --mark approved 다음 종결."
  echo "$h: [모델용] 규칙 전문 「단일 승인 게이트」: ${cmd} — 이 대화가 압축됐으면 Read 로 다시 읽는다"
}
if [ "$_PREVIEW" = "1" ]; then
  _print_open "init-finalize(미리보기)"
  _print_src "init-finalize(미리보기)"
  [ "${_n_df:-0}" -gt 0 ] || [ "$_n_un" -gt 0 ] || echo "init-finalize(미리보기): 미룬 결정 0개 · 미확정 마커 0건"
  # 헌법 — 원칙 이름이 자리표시자면 미작성, 이름은 있는데 규칙·근거 칸이 자리표시자면 그 건수(게이트가 사용자에게 보여야 한다)
  _csp=".specops/memory/constitution.md"
  if [ -f "$_csp" ]; then
    if grep -qE '^### 원칙 [0-9]+: *<' "$_csp" 2>/dev/null; then
      echo "init-finalize(미리보기): 헌법 원칙: 미작성 (원칙 이름이 자리표시자)"
    else
      _ck=$(grep -cE '^\*\*(규칙|근거)\*\*: *<[^미]' "$_csp" 2>/dev/null || true)
      [ "${_ck:-0}" -gt 0 ] && echo "init-finalize(미리보기): 헌법 원칙: 규칙·근거 자리표시자 ${_ck}건 — 사용자에게 받아 채우거나 미확정 마커로 적는다"
    fi
  fi
  _print_gate
  echo "init-finalize(미리보기): 커밋하지 않았습니다 — 이 수는 지금 문서 기준입니다(승인 뒤 문서를 고치면 달라집니다)"
  # 게이트가 사용자에게 보인 수를 적어 둔다 — 종결이 이 수와 대조한다(`.init-*` 는 `.specops/.gitignore` 로 무시된다)
  printf 'df=%s un=%s at=%s\n' "${_n_df:-0}" "${_n_un:-0}" "$(date +%s)" > .specops/.init-preview 2>/dev/null || true
  exit 0
fi
_un_sfx=""
[ "${_n_df:-0}" -gt 0 ] && _un_sfx=" · 미룬 결정 ${_n_df}개"
[ "$_n_un" -gt 0 ] && _un_sfx="${_un_sfx} · 미확정 ${_n_un}건"
case "$_scan_state" in
  clean) _title="chore(init): /init-project 부트스트랩+enrich (파일 ${n}개${_un_sfx})" ;;
  found)
    _left=""
    [ "${_n_ph:-0}" -gt 0 ] && _left="미채움 ${_n_ph}건"
    [ "${_n_ex:-0}" -gt 0 ] && _left="${_left}${_left:+ · }예시 블록 ${_n_ex}건"
    _title="chore(init): /init-project 부트스트랩 (파일 ${n}개 · ${_left:-미채움 있음}${_un_sfx})" ;;
  *) _title="chore(init): /init-project 부트스트랩 (파일 ${n}개${_un_sfx})" ;;
esac
if ! out=$(git commit -q -m "$_title" -- "${cpaths[@]}" 2>&1); then
  # 기록 되돌리기 — FR-5/AC-5 는 기록을 **커밋 성공**에 조건부로 둔다(spec.md:62 "성공 시",
  #   acceptance-criteria.md:71 Given). 실패했는데 "완료" 가 남으면 검출형 근거 자체가
  #   거짓이 되고, 재시도는 분(分)이 바뀌면 append 멱등키(%H:%M)를 벗어나 줄이 하나 더 는다.
  #   session-progress-append.sh:108 이 prepend 직전 남긴 .bak 이 정확히 append 이전 상태다.
  #   git reset 은 쓰지 않는다 — 다른 산출물의 staged 보존이 계약이므로, 복원본을 재-add 해
  #   인덱스에서도 거짓 줄을 지운다.
  #   ★ 출처 2중 확인 후에만 복원한다. append 는 총체적으로 실패해도 마지막 echo 때문에
  #     rc=0 으로 끝나므로(실측) 종료코드는 근거가 못 된다. 그래서 ①위에서 stale .bak 을
  #     미리 지웠고(존재 = 이번 실행의 cp 성공), ②우리 기록이 파일에 **실재**하는지 본다.
  #     둘 중 하나만으로는 못 막는다: ① 은 rm 이 실패하는 읽기전용 .specops 에서 뚫리고(F13),
  #     ② 는 백업 cp 만 실패한 경우에 뚫린다(F12 — 기록은 남았으니 grep 은 통과한다).
  #     검증 실패 시엔 복원하지 않는다 — 남의 스냅샷으로 워킹트리·인덱스를 덮는 것이
  #     거짓 기록 한 줄보다 크게 나쁘다(그 경우 append 가 실패했으니 거짓 줄도 없다).
  if [ -f .specops/session-progress.md.bak ] &&
     grep -q '/init-project 완료' .specops/session-progress.md 2>/dev/null; then
    cp .specops/session-progress.md.bak .specops/session-progress.md 2>/dev/null &&
      git add .specops/session-progress.md 2>/dev/null || true
  fi
  echo "init-finalize: git commit 실패" >&2
  [ -n "$out" ] && echo "  사유: $out" >&2
  echo "  산출물은 staged 로 보존됩니다 — 손실 없음" >&2
  echo "  재시도: bash \"\${CLAUDE_PLUGIN_ROOT}\"/scripts/_internal/init-finalize.sh" >&2
  exit 1
fi

# 자기 잔여물 회수 — 커밋 **성공** 이후에만. spec §3 기대결과는 "커밋 1건 + git status clean"
#   인데, 위 append 가 남긴 .bak(session-progress-append.sh:108, prepend 직전 1세대 백업)이
#   downstream 에 `?? .specops/session-progress.md.bak` 로 남아 그 절반을 깼다(Phase B 실측).
#   downstream .specops/.gitignore 는 FID 디렉토리 패턴만 만들므로(phases-artifacts.sh:190~194)
#   이 파일은 걸러지지 않는다. init 종결 경로에서 append 를 부르는 건 이 스크립트뿐이니
#   회수도 여기가 한다 — append 의 백업 계약(AC-1~3)은 건드리지 않는다.
# 왜 무조건인가(호출 전 존재 여부를 따지지 않는 이유): append:108 의 cp 는 **무조건 덮어쓰기**라
#   이 지점의 .bak 내용물은 언제나 우리가 만든 직전 스냅샷이다. 남의 데이터는 이미 append 가
#   지웠으므로 "호출 전에 있었으면 보존" 가드는 데이터가 아니라 **파일명만** 지키면서,
#   정작 F8 실패→재시도(위 안내문) 경로에서 .bak 이 살아남은 채 재시도가 성공하면
#   같은 위반을 그대로 재현한다.
# 안전 근거: 이 .bak 은 어디서도 추적되지 않고(git ls-files 0건) 커밋 성공 시점엔 그 내용이
#   이미 커밋에 들어가 있다 — ensure-session-progress 의 .bak 복원(AC-3)보다 git 이 강한 복원원이다.
# 실패 경로는 위 if 블록 안에서 .bak 을 복원 소스로 쓰고 끝나므로 이 줄에 닿지 않는다.
if [ -f .specops/session-progress.md.bak ]; then
  rm -f .specops/session-progress.md.bak
fi

rm -f "$_led_bak"   # 커밋됐다 — 되돌리지 않는다
sha=$(git rev-parse --short HEAD)
echo "init-finalize: 커밋 완료 ${sha} (${n}파일)"

# 내린 설계 완료 표지를 알린다 — 조용히 내리면 사용자는 /start-all 이 왜 다시 설계하는지 모른다.
[ -n "$_demoted" ] && echo "init-finalize: 설계 완료 표지를 내렸습니다(${_rv_state}) — ${_demoted}. 이 화면·인터페이스는 /start-all Phase 2.5 가 다시 설계·리뷰합니다."

# 결정 원장에 템플릿의 예시 행이 남았으면 알린다 — 꺾쇠가 없어 미채움 스캔에 잡히지 않고, 예시 주제(`UI 유무`)가
#   실제 결정처럼 읽힌다(실주행 20261203). 막지 않는다.
if printf '%s\n' "${cpaths[@]}" | grep -qxF -- "$_dl" && grep -qE '^\| *D-[0-9]+ *\| *\(예시\)' "$_dl" 2>/dev/null; then
  echo "init-finalize: 결정 원장(${_dl})에 예시 행이 남아 있습니다 — 실제 결정을 적었으면 예시 행을 지우세요."
fi

# FR 이 마일스톤 시드 3행 그대로면 알린다 — 시드는 실제 문구라 미채움 스캔에 잡히지 않고, 그대로 두면 batch 에
#   마일스톤 3개가 FR 3개로 들어간다(M1 분해 누락). 막지 않는다: 마일스톤이 곧 FR 인 작은 프로젝트가 있다.
_rq=".specops/memory/requirements.md"
if printf '%s\n' "${cpaths[@]}" | grep -qxF -- "$_rq" && grep -q '^<!-- seed-fr: FR-1,FR-2,FR-3 -->' "$_rq" 2>/dev/null \
   && [ "$(grep -cE '^\| *FR-[0-9]+ *\|' "$_rq" 2>/dev/null || true)" = "3" ]; then
  echo "init-finalize: 요구사항이 마일스톤 시드 3행(FR-1~3) 그대로입니다 — 첫 마일스톤(M1)의 FR 분해가 빠졌을 수 있습니다 (보강: /init-project --enrich)"
fi

# 단계별 소요 — 표시(`init-project.sh --mark`)가 있을 때만. 값은 앞 표시부터 그 표시까지 걸린 시간이다.
_tm=$(_init_timing_summary 2>/dev/null || true)
[ -n "$_tm" ] && echo "init-finalize: 단계별 소요 — $_tm"

# 미룬 결정·미확정 마커를 알린다 — 사용자가 어디를 더 정해야 하는지 본다(위 _print_open).
_print_open "init-finalize"
_print_src "init-finalize"
# 승인 기록 없이 종결했다 — 막지 않는다(무인 실행은 승인이 없다). 표시 기록이 아예 없는 단독 호출은 조용하다.
if [ "$_approved" = "0" ] && [ -f "$INIT_TIMING_FILE" ]; then
  echo "init-finalize: ⚠️ 마지막 미리보기 뒤의 승인 기록(--mark approved)이 없이 커밋했습니다 — 무인 실행이 아니면 사용자가 승인했는지 확인하세요."
fi
_n_wait=$(grep -cE '^\|.*init Phase11 가정 \(승인 대기\)' "$_dl" 2>/dev/null || true)
[ "${_n_wait:-0}" -eq 0 ] || echo "init-finalize: ⚠️ 결정 원장에 「승인 대기」 가정 ${_n_wait}건이 그대로입니다 — 마지막 미리보기 뒤의 승인 기록(--mark approved)이 없습니다. 사용자가 승인했는지 확인하세요."

# 덮어쓴 기존 문서의 원본(20261224) — 지우지 않고 위치만 알린다. 사용자가 확인한 뒤 직접 지운다.
_bk=$(find .specops/.init-backup -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1)
[ -z "$_bk" ] || echo "init-finalize: 덮어쓴 기존 문서의 원본이 ${_bk} 에 있습니다 (커밋하지 않았습니다 — 필요 없으면 직접 지우세요)"

# 게이트가 보인 수(--preview)와 다르면 알린다 (20261204) — 실주행에서 승인 뒤 문서를 고쳐 마커가 84건에서 82건으로,
#   미리보기가 `y` 뒤에 돌아 미룬 결정이 8개에서 9개로 달라졌다. 사용자가 승인한 수와 커밋한 수가 같아야 한다.
if [ -f .specops/.init-preview ]; then
  _pv_df=$(sed -n 's/^df=\([0-9]*\).*/\1/p' .specops/.init-preview 2>/dev/null | head -1)
  _pv_un=$(sed -n 's/.*un=\([0-9]*\).*/\1/p' .specops/.init-preview 2>/dev/null | head -1)
  if [ -n "$_pv_df" ] && [ -n "$_pv_un" ] && { [ "$_pv_df" != "${_n_df:-0}" ] || [ "$_pv_un" != "$_n_un" ]; }; then
    echo "init-finalize: ⚠️ 게이트에서 본 수와 다릅니다 — 미룬 결정 ${_pv_df}→${_n_df:-0}개 · 미확정 마커 ${_pv_un}→${_n_un}건. 승인 뒤 문서를 고쳤거나 미룬 결정이 바뀐 것입니다 — 사용자에게 이 차이를 알린다"
  fi
  rm -f .specops/.init-preview
elif [ -f "$_rv" ]; then
  # 미리보기 없이 종결 (20261204) — 설계 리뷰까지 돈 실제 게이트 흐름인데 `--preview` 기록이 없으면 승인한 수와 커밋한 수를 대조할 수 없다.
  #   막지 않고 알린다. 리뷰 보고서가 없는 흐름(스크립트 단독 호출)에서는 조용하다.
  echo "init-finalize: ℹ️ 게이트용 미리보기(--preview) 기록이 없습니다 — 승인 때 본 미룬 결정·미확정 마커 수와 이번 커밋의 수를 대조하지 못했습니다."
fi

# 리뷰 뒤에 고친 설계 문서 (20261204) — 설계 리뷰 보고서보다 새로 고쳐진 api-spec·data-model·screens 는 리뷰가 보지 못한 상태다.
#   리뷰 후 Important 를 고치는 것은 정상이라 막지 않고 알린다(고친 파생 표기가 리뷰 밖에서 어긋나는 일을 사용자가 보게).
if [ -f "$_rv" ] && [ ! -L "$_rv" ]; then
  _after=""
  for _f in .specops/memory/api-spec.md .specops/memory/data-model.md "$_ov" .specops/memory/screens/*.md; do
    [ -f "$_f" ] && [ "$_f" -nt "$_rv" ] && _after="${_after}${_after:+ }${_f##*/}"
  done
  [ -z "$_after" ] || echo "init-finalize: ℹ️ 설계 리뷰 뒤에 고쳐진 문서: ${_after} — 리뷰가 보지 못한 상태입니다(고친 값의 파생 표기를 한 번 대조하세요)."
fi

# 헌법 원칙이 비어 있으면 알린다 — `principles=skip` 은 정당한 답이라 막지 않지만, 빈 헌법이 조용히 굳으면
#   구조 규칙 검사·태스크 맥락이 읽을 원칙이 없다(실기록: 자리표시자인 채 FID 60개 진행).
_cs=".specops/memory/constitution.md"
if printf '%s\n' "${cpaths[@]}" | grep -qxF -- "$_cs" && grep -qE '^### 원칙 [0-9]+: *<' "$_cs" 2>/dev/null; then
  echo "init-finalize: 헌법 원칙이 정해지지 않았습니다 — $_cs 의 원칙 이름이 자리표시자입니다. 원칙 5개를 정해 주면 constitution.md 와 CLAUDE.md 원칙 줄을 채웁니다."
fi

# 남은 미채움을 문서별로 알린다(많은 순 5개). 보강을 건너뛴 종결이 조용히 지나가지 않게 한다.
if [ "${_n_ph:-0}" -gt 0 ]; then
  _by=$(printf '%s\n' "$_scan" | grep -v '\[example-block\]' | grep . | cut -d: -f1 | sort | uniq -c | sort -rn | head -5 \
        | awk '{ n = $1; $1 = ""; sub(/^ /, ""); printf "%s%s %s", (NR > 1 ? " · " : ""), $0, n }')
  echo "init-finalize: 미채움 자리표시자 ${_n_ph}건이 남아 있습니다 — ${_by} (보강: /init-project --enrich)"
fi
if [ "${_n_ex:-0}" -gt 0 ]; then
  echo "init-finalize: 예시 블록 ${_n_ex}건이 남아 있습니다(api-spec·data-model·architecture 의 샘플) — Phase 11 보강이 수행되지 않았을 수 있습니다"
fi

if [ "$_scan_state" = "unknown" ] && [ ${#_md[@]} -gt 0 ]; then
  echo "init-finalize: 미채움 스캔을 하지 못했습니다(스캐너 부재·오류) — 보강 여부를 제목에 적지 않았습니다"
fi

# 커밋에 넣지 않은 것을 알린다 — 조용히 빼면 "왜 안 들어갔나"를 사용자가 뒤늦게 찾는다.
_brief() {   # 줄단위 목록 → 앞 5개 + "외 N개"
  local list="$1" total
  total=$(printf '%s\n' "$list" | grep -c . || true)
  printf '%s' "$(printf '%s\n' "$list" | head -5 | tr '\n' ' ')"
  [ "${total:-0}" -gt 5 ] && printf '외 %s개' "$((total - 5))"
  return 0
}
if [ -f "$INIT_HOLD_FILE" ]; then
  _held=$(grep . "$INIT_HOLD_FILE" 2>/dev/null || true)
  [ -n "$_held" ] && echo "init-finalize: init 이 쓰지 않은 기존 파일의 미커밋 내용은 커밋에 넣지 않았습니다(확인 후 직접 커밋): $(_brief "$_held")"
  rm -f "$INIT_HOLD_FILE"
fi
# 이번 부트스트랩이 쓴 파일의 기록도 닫는다 — 종결됐으니 다음 실행은 새 부트스트랩이다.
rm -f "$INIT_WRITTEN_FILE" "$INIT_TIMING_FILE" .specops/.init-answers .specops/.init-deferred 2>/dev/null
_rest=$(git diff -z --cached --name-only 2>/dev/null | tr '\0' '\n' || true)
[ -n "$_rest" ] && echo "init-finalize: init 과 무관한 staged 파일은 커밋하지 않고 그대로 두었습니다: $(_brief "$_rest")"
# 화면 파일 형식(.md·.html)만 알린다 — 기존 앱의 screens/ 소스(.tsx 등)는 애초에 init 의 대상이 아니다.
_scr=$(git -c core.quotePath=false status --porcelain -uall -- 'screens/*.md' 'screens/*.html' 2>/dev/null | sed 's/^...//' || true)
[ -n "$_scr" ] && echo "init-finalize: screens/ 의 다음 파일은 화면 목록(screens-overview.md)에 없거나 보류돼 커밋하지 않았습니다: $(_brief "$_scr")"
exit 0
