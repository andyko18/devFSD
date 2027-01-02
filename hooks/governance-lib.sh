#!/usr/bin/env bash
# specops-ko governance-capture 공용 함수 라이브러리
# source 로 로드하여 사용. 실행 파일 아님.
#
# Sourced library — strict mode 는 caller 에 위임 (set -u/-e 생략).
# Requires: jq 1.6+, bash 3.2+, coreutils (date, grep, sed, cut, mkdir).
_GOV_LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# 기록 루트 판정 공용 함수 (20261106-worktree-specops-root) — 로드 실패면 _gov_apply_record_root 가 종전 동작
. "$_GOV_LIB_DIR/../scripts/_internal/specops-root.sh" 2>/dev/null || true
# 기본 브랜치 이름 판정 (20261115) — 로드 실패면 _detect_base_branch 가 origin/HEAD·main·master 만 본다(종전 동작)
. "$_GOV_LIB_DIR/../scripts/_internal/base-branch.sh" 2>/dev/null || true
_VERIFICATION_STATE_SH="$_GOV_LIB_DIR/../scripts/_internal/verification-state.sh"
_RECORD_METRIC_SH="$_GOV_LIB_DIR/../scripts/_internal/record-metric.sh"
_CHECK_TASK_RECEIPT_SH="$_GOV_LIB_DIR/../scripts/_internal/check-task-receipt.sh"
_QUICK_SCOPE_SH="$_GOV_LIB_DIR/../scripts/_internal/quick-scope.sh"
_MERGE_COMMIT_SH="$_GOV_LIB_DIR/../scripts/_internal/merge-commit.sh"
# 파일 분류 단일 SoT (20260912-verify-stale-docs-scope) — 면제 판정과 무효화 판정이 같은 기준을 쓴다.
#   부재 시 fail-safe: 전건 비문서(코드) 취급 = 면제 축소·지문 확대. 무음으로 두지 않고 stderr 로 알린다
#   (v1.88.0 이 고친 "강제층이 조용히 사라지는 경로" 계열).
_FILE_CLASS_SH="$_GOV_LIB_DIR/../scripts/_internal/file-class.sh"
if [ -f "$_FILE_CLASS_SH" ]; then
  # shellcheck source=/dev/null
  . "$_FILE_CLASS_SH"
else
  echo "governance-lib: file-class.sh 로드 실패 — 전건 비문서(코드)로 판정한다" >&2
  fc::is_doc() { return 1; }
  fc::is_plugin_repo() { return 1; }
  FC_DOC_RE='$^'; FC_RUNTIME_RE='$^'
fi

# 논리 경로 기준 저장소 루트 (심링크 **미해석**) — transcript 의 file_path 는 셸의 논리 cwd 로
#   만들어지는데 `git rev-parse --show-toplevel` 은 물리 경로를 준다(macOS: /var → /private/var).
#   물리만 쓰면 저장소 **안** 편집이 "밖" 으로 오판돼 코드 편집을 세지 않는 fail-open 이 된다.
# ★ prefix 끝 슬래시를 먼저 떼야 한다 — `${PWD%/scripts/}` 는 매치하지 않아 PWD 가 그대로 남고,
#   서브디렉터리에서 훅이 돌 때 루트가 아니라 cwd 가 root 로 잡힌다(실측).
_fc_root_log() {
  local p
  p=$(git rev-parse --show-prefix 2>/dev/null) || return 0
  printf '%s' "${PWD%/${p%/}}"
}

# jq 용 파일 분류 정의 — 세 판정 경로(_verify_exec_evidence · _verify_stale_cause · _bg_pending_path)가
#   이 **한 문자열을 연접**해 쓴다. jq 는 bash 함수를 못 부르므로 정의를 각 프로그램에 복제했었는데,
#   20260912 Phase C 에서 처음 발견된 결함(C-1)이 곧바로 **3중 동기 수정**을 요구한 것이 복제 비용의 실증이다.
# ★ "경로 미상" 과 "저장소 밖" 은 **반대 답**이 필요하다 — 종전엔 둘 다 `$rel == ""` 하나로 합쳐져
#   후자의 답(세지 않음)을 앞에도 줬다:
#   - 경로 미상(file_path 부재·빈 문자열·notebook_path 만 있는 NotebookEdit) → **코드로 센다**(fail-safe).
#     실측(Phase C C-1): BASE 는 rc=1(코드)였는데 HEAD 가 rc=0 이 되어 **R-1 면제가 조용히 넓어졌다**.
#     verify 실행 → 노트북 수정 → 커밋이 차단 없이 통과하는 경로였다.
#   - 저장소 밖 절대경로 → 세지 않는다(AC-4). 이 답은 그대로 유지해야 한다.
_FC_JQ_DEF='
    def fc_is_code(p):
      (p // "") as $raw
      | if $raw == "" then true          # 경로 미상 → 코드로 센다(fail-safe)
        else
          ($raw | sub("^\\./"; "")) as $p0
          | (if ($p0 | startswith("/")) then
               (if ($root_phys != "" and ($p0 | startswith($root_phys + "/")))
                then ($p0 | ltrimstr($root_phys + "/"))
                elif ($root_log != "" and ($p0 | startswith($root_log + "/")))
                then ($p0 | ltrimstr($root_log + "/"))
                elif ($root_phys == "" and $root_log == "")
                then $p0                 # root 판정 불가 → 코드로 센다(fail-safe)
                else "" end)             # 저장소 밖 → 세지 않는다(AC-4)
             else $p0 end) as $rel
          | if $rel == "" then false
            elif ($plugin_repo and ($rel | test($runtime_re))) then true
            elif ($rel | test($doc_re)) then false
            else true end
        end;
'

: "${_SPECOPS_SCOPE_FILES:=}"
: "${_GOV_PRELUDE_HELD:=}"   # is_docs_only_change 가 세운다 — 문서뿐인 목록인데 커밋 앞 변조로 면제를 거뒀다
_VS_VERDICT_CACHE=""; _VS_VERDICT_CACHE_FID=""   # verdict 캐시 **무조건** 초기화 — env 선주입 무음 우회 차단(20261123: 한 줄 주석 안으로 들어가 꺼졌던 것을 되살림)

# 커밋 메시지에서 태스크 ID 추론 — `T12` 또는 `Task: T12`. 없으면 빈 문자열.
#   순서: 명령의 선언 → 메시지 파일(`-F <경로>` — _commit_msg_file_text)의 선언·산문 → 명령의 산문(파일 이름의 T# 에 속지 않게 마지막).
_infer_commit_task() {
  local cmd="${1:-}" hit body
  # ① 명시 선언 `Task: T#` 우선 — 산문보다 앞선다.
  #    구 구현은 `Task:...|T[0-9]+` 교대(alternation)를 한 번에 스캔해 **문서 순서상 먼저 나온
  #    쪽**을 집었다. 그래서 제목이 "출력층 (T1~T4 집약)" 이고 본문에 `Task: T4` 인 커밋이
  #    T1 으로 오인돼, 훅이 안내한 receipt 탈출구가 열리지 않았다
  #    (20260807 실사용 검증 — FID 20260807-specops-doctor 에서 실측).
  hit=$(printf '%s' "$cmd" | grep -oE 'Task:[[:space:]]*T[0-9]+' | head -1 | grep -oE 'T[0-9]+' | head -1)
  if [ -z "$hit" ]; then
    body=$(_commit_msg_file_text "$cmd")
    # 이 함수를 되부르지 않는다 — 본문에 `commit -F <자기 경로>` 가 적혀 있으면 끝없이 돈다
    hit=$(grep -oE 'Task:[[:space:]]*T[0-9]+' <<< "$body" | head -1 | grep -oE 'T[0-9]+')
    [ -n "$hit" ] || hit=$(grep -oE 'T[0-9]+' <<< "$body" | head -1)
  fi
  # ② 명시 선언이 없을 때만 산문 T# fallback (기존 동작 보존)
  [ -n "$hit" ] || hit=$(printf '%s' "$cmd" | grep -oE 'T[0-9]+' | head -1)
  printf '%s' "${hit:-}"
}

# 인라인 BYPASS 의 **사유 값**을 위치 무관하게 추출한다.
#   20260807 실사용 검증 4호: 3호 수정이 `${tool_cmd:0:200}` **앞부분 절단**이라,
#   앞에 `cd`·`echo` 같은 전처리가 붙으면 200자가 거기서 소진돼 **사유가 통째로 잘렸다**.
#   "사유는 명령 앞쪽에 온다"는 3호의 근거가 틀렸다 — compound·전처리가 붙으면 뒤로 밀린다.
#   따라서 자르지 말고 **추출**한다. 3형식(작은따옴표·큰따옴표·무따옴표) 전부 인정 —
#   형식 함정으로 정직하게 사유를 병기한 우회를 무기록 처리하면 안 된다(:136 false-deny 금지 정신).
#   개행은 공백으로 평탄화 — 사유는 계약상 한 줄이고, sed 가 줄 단위라 평탄화가 필요하다.
_extract_bypass_reason() {
  local c r
  c=$(printf '%s' "${1:-}" | tr '\n' ' ')
  r=$(printf '%s' "$c" | sed -n "s/.*SPECOPS_BYPASS_REASON='\([^']*\)'.*/\1/p" | head -1)
  [ -n "$r" ] || r=$(printf '%s' "$c" | sed -n 's/.*SPECOPS_BYPASS_REASON="\([^"]*\)".*/\1/p' | head -1)
  [ -n "$r" ] || r=$(printf '%s' "$c" | sed -n 's/.*SPECOPS_BYPASS_REASON=\([^[:space:]]*\).*/\1/p' | head -1)
  printf '%s' "$r"
}

# BYPASS 수율 계측 — 사유·명령 원문은 friction-log에 남기고, metrics에는 식별자만 기록한다.
# FID가 없거나 형식이 틀리면 no-op (비-specops·초기 세션에서 게이트를 막지 않음).
_record_bypass_metric() {
  local fid="${1:-}"
  [ -n "$fid" ] || return 0
  grep -qE '^[0-9]{8}-[a-z0-9-]+$' <<< "$fid" || return 0
  [ -f "$_RECORD_METRIC_SH" ] || return 0
  bash "$_RECORD_METRIC_SH" --fid "$fid" --phase governance-bypass --fallback true >/dev/null 2>&1 || true
}

detect_fid() {
  # U8: 다중 FID 환경에서 first-only 버그 회피
  #   1순위: <!-- active-fid: <FID> --> 마커 (사용자/도구가 명시적으로 active 표시)
  #   2순위: 첫 '## <FID>' 헤더 (기존 동작, 단일 FID 환경 fallback)
  local progress_file=".specops/session-progress.md"
  [ -f "$progress_file" ] || { echo ""; return 0; }
  # 1순위: active-fid 마커 (any line)
  local marker_fid
  marker_fid=$(grep -m1 -E '<!--[[:space:]]*active-fid:[[:space:]]*[0-9]{8}-[a-z0-9-]+[[:space:]]*-->' "$progress_file" \
    | sed -E 's/.*active-fid:[[:space:]]*([0-9]{8}-[a-z0-9-]+).*/\1/')
  if [ -n "$marker_fid" ]; then
    echo "$marker_fid"
    return 0
  fi
  # 2순위: 첫 ## 헤더 (single-FID fallback) — 단, **테스트 fixture FID 는 건너뛴다**.
  #
  # 왜 (20260829-fixture-fid-hijack): /e2e-test 는 session-progress 에 fixture 섹션을
  #   prepend 하므로, 한 번 돌리면 fixture 가 repo 의 활성 FID 가 되고 **이후 모든 커밋이
  #   fixture 의 verify 상태를 대신 answer** 하게 된다(R-1 ②앵커). 게다가 fixture 테스트는
  #   `.specops/<FID>/*.sh` 라 run-verification 실행 whitelist 밖이어서 구조적으로 PASS 를
  #   낼 수 없다 — 빠져나갈 정직 경로가 없어 BYPASS 밖에 안 남는다(실측 3회).
  #   테스트 픽스처가 repo 의 "현재 작업" 이 되는 것은 어느 각도로도 옳지 않다.
  #
  # 판별자가 마커 **파일**인 이유: 섹션 산문·헤더 포맷을 파싱하면 e2e 가 표기를 바꿀 때마다
  #   조용히 깨진다(이 repo 의 queue 라벨 드리프트와 동형). 파일 존재는 포맷 무관이고
  #   후보당 test 1회라 hot path 비용이 없다.
  #
  # ★ 1순위 active-fid 마커에는 적용하지 않는다: 사용자가 fixture 를 **명시적으로** 지목했다면
  #   그건 의도다(5원칙 4 주권). 제외는 "아무도 지목 안 했을 때의 추측"인 이 경로에만 건다.
  # ★ 전부 fixture 면 빈 값을 낸다 — 없는 FID 를 지어내지 않는다. 호출부는 이미 빈 fid 를
  #   "진행 기록 앵커 없음" 으로 안내한다(pretool _anchor_hint).
  local cand
  while IFS= read -r cand; do
    [ -n "$cand" ] || continue
    [ -f ".specops/$cand/.fixture" ] && continue
    printf '%s' "$cand"
    return 0
  done <<EOF
$(grep -E '^## [0-9]{8}-[a-z0-9-]+' "$progress_file" | sed -E 's/^## ([0-9]{8}-[a-z0-9-]+).*/\1/')
EOF
  echo ""
}

# F-1(5c): session-progress 의 FID 섹션에서 /verify PASS 가 최신 코드변경보다 뒤(위)면 0(verify유효), 아니면 1.
# 코드변경 = /implement(항상) | /receive-review + (fix [1-9]|수용). /specify·/plan·/tasks·/clarify·/analyze 제외(.md).
#
# 한계(20260626 분석, WON'T-FIX): session-progress 는 self-reported — verify 후 lifecycle 밖
#   수동 변경(Edit·핫픽스·직접 git add, /implement 줄 미기록)은 감지 못 함(false-allow). self-report
#   에게 un-self-reported 변경 탐지는 범주 오류 = honesty-failure / out-of-band 2차 방어 클래스.
#   1차 방어는 pretool is_docs_only_change(git-authoritative, verify shortcut 前 실행)가 담당.
#   설계안 A(tree해시 자가오염)·B(수동변경 transcript 無로 우회)·C(detect_fid 무력화 회귀) 전수 기각.
_verify_passed_in_progress() {
  local fid="$1"
  local progress=".specops/session-progress.md"
  [ -f "$progress" ] || return 1
  local section
  section=$(awk -v f="## $fid" '
    $0 ~ "^"f"( |$)" {insec=1; next}
    insec && /^## / {exit}
    insec {print}
  ' "$progress")
  [ -n "$section" ] || return 1
  # I-2: 행 선두 앵커(`^- YYYY-MM-DD HH:MM /command`) — memo 자유텍스트 명령 언급 무매칭 → false-block 차단.
  # YYYY-MM-DD HH:MM 전체 비교: 사전순 = 연대순, 날짜경계(23:59→00:00) 자동 처리.
  # sort -r|head-1 로 max 추출: 줄 순서(prepend 불변식)가 아닌 타임스탬프 값 기준 → writer 순서 오류 무관.
  # 동률(same-minute) → 작성 순서가 아니라 판정 SoT(verification-state current)로 가린다: 정확히 PASS 면 0, 그 밖·조회 실패는 2(20261025).
  #   affirmative-stale(implement 가 더 늦은 분)은 그대로 2 — evidence-stamp 구제 없음(T39b 불변식 보존).
  local vts cts
  vts=$(printf '%s\n' "$section" \
    | grep -E '^- [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} /verify PASS' \
    | grep -oE '^- [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}' \
    | sed 's/^- //' | sort -r | head -1)
  cts=$(printf '%s\n' "$section" \
    | grep -E '^- [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} (/implement|/receive-review.*(fix [1-9]|수용))' \
    | grep -oE '^- [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}' \
    | sed 's/^- //' | sort -r | head -1)
  [ -z "$vts" ] && return 1              # verify 없음
  [ -z "$cts" ] && return 0             # 코드변경 없음 → verify 유효
  [[ "$vts" > "$cts" ]] && return 0      # verify 가 더 늦은 분 → 유효
  [[ "$vts" < "$cts" ]] && return 2      # implement 가 더 늦은 분 → affirmative-stale
  # 동률: 구조화 기록이 없으면 SoT 가 지문 없이 evidence 스탬프만으로 PASS 를 낸다 → 닫힘
  #   경로는 verification-state.sh 의 저장 위치와 같아야 한다(_verify_evidence_stamp 와 같은 경로)
  [ -f ".specops/$fid/verification-state.json" ] || return 2
  _vs_verdict_cached "$fid" >/dev/null || return 2
  [ "${_VS_VERDICT_CACHE:-}" = "PASS" ] && return 0 || return 2
}

# evidence.md 의 run-verification PASS stamp (honest-scaffold — 실제 테스트 실행 증거).
# inconclusive(verify 줄 부재) 보조 면제용. affirmative-stale 에는 미적용(apply_lookback 분기).
_verify_evidence_stamp() {
  local fid="$1"
  local ev=".specops/$fid/evidence.md"
  local state=".specops/$fid/verification-state.json"
  if [ -f "$state" ] && [ -f "$_VERIFICATION_STATE_SH" ]; then
    local verdict                                    # FR-7 캐시 — 상세는 _vs_verdict_cached 참조
    _vs_verdict_cached "$fid" >/dev/null || return 1; verdict=${_VS_VERDICT_CACHE:-}
    [ "$verdict" = "PASS" ] && return 0 || return 1
  fi
  [ -f "$ev" ] || return 1
  grep -q '^RUN-VERIFICATION-RESULT: PASS' "$ev" && return 0 || return 1
}

# 실행 증거 판정 — transcript 의 tool_use(모델 작성 명령) ↔ tool_result(하네스 작성 출력)를
# tool_use_id 로 join 해, 검증 러너가 실제로 실행되어 PASS 를 냈는지 확인한다.
#
# 왜 둘 다 필요한가: command-only 검사는 `echo pytest` 로, result-only 검사는 `echo "VERIFY: PASS"` 로
#   뚫린다. 앵커된 러너 호출 + 그 호출의 하네스 출력을 함께 요구해야 위조 불가 바닥이 된다.
# 범위 경계(A-1, WON'T-FIX): `bash run-all.sh; echo "VERIFY: PASS"` 결합 날조는 미차단 —
#   F-3 wrapper-evasion 과 동일 클래스(의도적 날조). 본 게이트는 자기정직 스캐폴드이며
#   대상은 환각(검증했다 착각한 모델이 선의로 PASS 를 쓰는 것)이다.
# 반환: 0=실행증거 있음 / 1=없음 / 2=판정 불가(fail-open — 호출자가 기존 동작 유지)
#
# 판정 불가(2) 조건: transcript 부재 · jq 실패 · malformed JSONL(--slurpfile 전체 실패) ·
#   **tool_use 이벤트 0건**. 마지막 것이 핵심 — 이벤트가 0건이면 "검증을 안 했다"와 "transcript 를
#   제대로 못 읽었다"를 구별할 수 없다. fail-open 원칙상 판정 불가로 둔다 (C-3 설계 정정).
#
# ★ 신선도 게이트 (20260717-exec-evidence-staleness): 증거는 **마지막 실행증거 이후 코드 편집이
#   없을 때만** 유효하다. 종전엔 윈도우·스코프 없이 transcript 전체를 스캔해, 세션 초반 다른 FID 의
#   VERIFY: PASS 1회가 세션 끝까지 만능 면제표였다 (dogfood test1: FR-2 verify 가 FR-3 미검증
#   implement 커밋 8+개를 전부 열어 friction 무흔적 — 서브에이전트 훅도 main transcript 로 평가되므로
#   동일 적용). 코드 편집 = 비-.specops file_path 의 Edit/Write/NotebookEdit tool_use.
#   .specops/ 아티팩트 Write(evidence.md 마무리 등)는 정직한 verify 후 흐름이라 제외.
#   한계(F-1 동류 heuristic): Bash 경유 파일수정(sed -i·리다이렉트)은 미탐 — honest-mistake 의
#   지배 경로는 Edit/Write 이고, 의도적 우회는 F-3 wrapper 클래스로 수용.
# [실행 경로] 앵커와 러너 사이의 `KEY=VALUE ` 접두는 0개 이상 허용한다 (20260902-runner-anchor-env-prefix).
#   ※ 아래 `_extract_declared_cmds` 의 [선언 경로] 는 반대다 — 거기선 env 접두를 인식하지 않는다.
#   왜: `SPECOPS_SUITE_TIMEOUT=600 bash …` 는 이 repo 의 정상 관용구인데(136a763 이 도입),
#   앵커가 못 읽어 정직한 실행이 deny 됐다 — false-deny 는 BYPASS 관성을 만든다.
#   값은 `[^[:space:]]*` 라 리터럴 공백이 든 값(`FOO='a b'`)은 여전히 미인정이다(실측 0건).
#   반대로 값이 셸 메타문자(`;`·`|`·`$(..)`)를 삼키므로 `FOO=a;b <러너>` 도 인정된다 —
#   셸 의미로는 러너가 안 도는 형태지만, 안 돈 러너는 `VERIFY: PASS` 를 못 찍어 무해하다
#   (F-3 결합날조 클래스. Phase C 실측).
# ── 선언 test_command 추출 (FID 20260809-runner-anchor-downstream) ──
# 왜 필요한가: 실행-근거 앵커가 specops 자신의 러너 형태(run-verification·tests/run-all·
#   pytest·npm test·go/cargo test)를 전제해, downstream 이 테스트를 실제로 돌려도 게이트가
#   열리지 않는다. 실측: 외부 4개 프로젝트에서 BYPASS 77건, 실사용 러너 4종 전부 불인정
#   (bash scripts/tests/frontend.sh · npx vitest run · pnpm --filter … test · turbo run test).
# 왜 grep 인가: dag::get_task_test_command 는 python3+pyyaml 을 요구하는데 여기는 PreToolUse
#   훅 경로다(지연이 체감에 직결). test_command 는 중첩 없는 평면 스칼라라 grep 으로 족하다.
#   대가는 파서 두 벌 — propagation edge 로 잠근다.
# 왜 whitelist 인가: 선언값을 그대로 믿으면 임의 명령이 실행증거가 된다. record-task-receipt
#   가 쓰는 패턴을 **그대로** 재사용한다(두 벌 만들면 drift).
# 한계 (전부 **미탐 방향** — 막히면 사용자는 BYPASS 로 돌아갈 뿐이고 그건 현행이다):
#   - 쌍따옴표 값만 벗긴다. `test_command: 'x'` 는 따옴표가 남아 whitelist 를 못 통과한다.
#     templates/tasks.md 가 쌍따옴표를 쓰므로 실사용 영향 미관측.
#   - CRLF 개행 tasks.md 는 추출이 `[]` 가 된다(선언 경로 무음 비활성 — Phase C 프로브 P12).
#   - 매칭은 접두 비교라 `<러너> || true`·`<러너> 2>&1` 처럼 **임의 접미 wrapper** 를 허용한다.
#     F-3(의도 위조) 클래스로 수용 — 러너는 실제로 돌았고 결과 술어가 별도로 검사된다.
#   - `bash -c "<러너>"` 래핑은 인식하지 않는다(줄 첫 토큰이 다르다).
#   - `SPECOPS_X=1 <러너>` 같은 env 접두도 인식하지 않는다.
#   - 멀티라인 cmd 의 앞줄이 `cd <경로>`·`set -eu`·`export X=Y`·빈 줄이 아니면 인식하지
#     않는다. 따옴표 든 경로(`cd "/path with space"`)도 여기 걸린다 — 문자셋에 따옴표를
#     넣으면 `cd "` 한 줄이 "안전" 이 되어 게이트가 열리기 때문이다(T58 이 그 완화를 잠금).
_extract_declared_cmds() {
  local tasks="$1"
  [ -n "$tasks" ] && [ -r "$tasks" ] || { echo '[]'; return 0; }
  local pat='^(cd[[:blank:]]+[A-Za-z0-9_.][A-Za-z0-9_/.-]*[[:blank:]]+&&[[:blank:]]+)?((poetry|uv|pdm|rye)[[:blank:]]+run[[:blank:]]+)?(bash[[:blank:]]+(scripts|tests?)/[A-Za-z0-9_/.-]+\.sh([[:blank:]][A-Za-z0-9_/.=-]*)*|(python3?[[:blank:]]+-m[[:blank:]]+)?pytest([[:blank:]][A-Za-z0-9_/.=:-]*)*|(npm|pnpm|yarn)[[:blank:]]+((--dir|--filter|-C|workspace)[[:blank:]]+[A-Za-z0-9_.@][A-Za-z0-9_@/.-]*[[:blank:]]+)*(run[[:blank:]]+)?test(:[A-Za-z0-9._-]+)?([[:blank:]][A-Za-z0-9_/.=-]*)*|go[[:blank:]]+test([[:blank:]][A-Za-z0-9_/.=-]*)*|cargo[[:blank:]]+test([[:blank:]][A-Za-z0-9_/.=-]*)*|npx[[:blank:]]+[A-Za-z0-9_@][A-Za-z0-9_@/.-]*([[:blank:]][A-Za-z0-9_@/.=-]*)*|(pnpm|yarn)[[:blank:]]+exec[[:blank:]]+[A-Za-z0-9_@][A-Za-z0-9_@/.-]*([[:blank:]][A-Za-z0-9_@/.=-]*)*|(\./mvnw|mvn)([[:blank:]]+(-(pl|P|f|s)[[:blank:]]+[A-Za-z0-9_][A-Za-z0-9_/.,:-]*|-[A-Za-z0-9_.=:-]+))*[[:blank:]]+(test|verify)([[:blank:]]+-[A-Za-z0-9_/.=:#,-]+)*|(\./gradlew|gradle)([[:blank:]]+-[A-Za-z0-9_.=:-]+)*[[:blank:]]+(:?([A-Za-z0-9_-]+:)*)?(test|check)([[:blank:]]+(--tests[[:blank:]]+[A-Za-z0-9_.]+|-[A-Za-z0-9_/.=:-]+))*|dotnet[[:blank:]]+test([[:blank:]][A-Za-z0-9_/.=:-]*)*)$'
  local cmd out=""
  # ★ sed 는 **파이프 1회**만 돈다 — 종전 per-line fork 는 태스크 수에 선형이었다
  #   (실측: 30태스크 97ms · 100태스크 268ms). PreToolUse hot path 라 fork 를 O(1) 로 낮춘다.
  while IFS= read -r cmd; do
    [ -n "$cmd" ] || continue
    case "$cmd" in *..*) continue ;; esac
    [[ "$cmd" =~ $pat ]] || continue
    out="${out}${cmd}"$'\n'
  done <<EOF_TC
$(grep -E '^[[:blank:]]*test_command:' "$tasks" 2>/dev/null \
    | sed -E 's/^[[:blank:]]*test_command:[[:blank:]]*"?//; s/"[[:blank:]]*$//')
EOF_TC
  printf '%s' "$out" | jq -Rs 'split("\n") | map(select(length > 0)) | unique' 2>/dev/null || echo '[]'
}

# ── 러너 앵커 패턴 (단일 SoT — 20260907-false-deny-anchor-scope) ──────────────
# 왜 변수인가: 이 패턴은 _verify_exec_evidence(2곳 — $lasthit·$bghit) · _verify_stale_cause ·
#   _bg_pending_path **네 곳**에서 쓰인다. (줄번호로 적지 않는다 — 이 상수 블록을 넣는 것만으로
#   그 번호가 낡는다. 낡은 사본 참조가 바로 이 FID 가 고치는 결함이다.)
#   리터럴 4사본 시절 T25·T38 은 "넷이 서로 같음" 만 잠갔고 **넷이 함께 낡는 것**은 못 막았다 —
#   #22 가 앵커에 env 접두를, #26 이 whitelist 에 poetry/워크스페이스를 각각 넣고 서로 맞추지
#   않아 실제로 어긋났다. 변수화로 사본을 없애고, 계열 간 동치는 test-exec-evidence.sh T70 이 잠근다.
# 왜 --arg 인가: jq 프로그램 리터럴에 넣으면 jq 문자열 이스케이프가 한 겹 더 걸려
#   (`\\n`·`\\S`) 셸 변수와 형태가 달라진다. --arg 는 raw 전달이라 백슬래시 1개가 맞다.
#   ★ 이 한 겹 차이가 `test-run-all-verify-token.sh` T3 의 grep 패턴에도 걸린다 — 함께 갱신했다.
# 커버리지 계약: _extract_declared_cmds 의 whitelist(위 `local pat=`) 의 **비-bash 러너군**과
#   동치다 — "whitelist 허용 ∧ 앵커 불인정" 이 0건이어야 하고 T70 이 강제한다.
#   두 가지는 **동치가 아니며 의도적이다**:
#     · 역방향(앵커 인정 ∧ whitelist 차단)은 **FAIL 로 세지 않는다** — 넓어지는 쪽이라
#       "실행은 되는데 커밋이 막힌다" 를 만들지 않기 때문이다.
#       ★ 정정 2회(20260907): 이 자리에 **거짓 진술이 두 번 들어갔다**. 실측을 박아 둔다.
#         1차 오류 — `bash …/tests/run-all.sh` 를 역방향 사례로 적었다. whitelist 의
#           `bash (scripts|tests?)/….sh` 절이 그 명령을 허용하므로 실제는 `허용 ∧ 인정` 이다.
#         2차 오류 — 그것을 고치며 "역방향 사례는 하나도 없다" 고 적었다. 이것도 거짓이다.
#       **실측 역방향(Phase B 재현)**: `CI=true pytest -q` · `FOO=1 npx vitest run`
#         → `whitelist 차단 ∧ 앵커 인정`. whitelist 는 env 접두를 모르고(#26 은 poetry·
#         워크스페이스만 넓혔다), 앵커는 #22 로 env 접두를 인정한다. 두 계열이 **양방향으로**
#         어긋나 있으며, T70 이 한쪽만 검사하는 것은 그 방향만 사용자를 막기 때문이다.
#       교훈: 이 주석을 고치는 동안 같은 병을 두 번 저질렀다 — 커버리지 진술은 반드시
#         whitelist(`_extract_declared_cmds` 의 `local pat`) 와 `_RUNNER_ANCHOR_PAT` 양쪽에 넣어 보고 쓴다.
#     · bash 스크립트 일반(`bash tests/unit.sh` 류): whitelist 는 허용하나 앵커는 불인정.
#       T15 가 "tests/ 밖 run-all.sh 불인정"을 잠그고 있어 파일명 일반화는 위장 표면을 연다.
#       **미해결 결함으로 인지하고 별도 FID 로 미룬다** — T70 fixture 가 `#!skip` 으로 명시 제외한다.
# rtk 접두(20261113): 러너 앞의 `rtk` · `rtk proxy` 를 읽는다 — 출력 원문을 보려고 `rtk proxy bash …/tests/run-all.sh` 로
#   돌린 통과가 실행 증거로 안 쳐졌다. R-1·R-2 트리거는 이미 rtk 접두를 읽는다. 그 밖의 rtk 하위 명령(`rtk gain …`)은 불인정(T64s).
# 관련 스위트 러너(20261113): `tests/run-related.sh` 도 러너로 읽는다 — 러너가 변경이 닿는 스위트를 전부 덮었을 때만
#   `VERIFY: PASS` 를 내므로(판정기 related-suite-fresh.sh) 결과 술어는 그대로다. 앵커는 `tests/` 아래로 좁힌다(T64q6).
# 한계: `npx <bin>`·`(pnpm|yarn) exec <bin>` 은 임의 바이너리를 받는다(`npx cowsay VERIFY` 도 인정).
#   whitelist 와 동치라는 요구의 귀결이며, 되돌리려면 whitelist 도 함께 좁혀야 한다.
# 공백 든 러너 경로(20261221 · 결함함 50c45060): 데스크톱 앱 설치본은 `~/Library/Application Support/…` 아래라 러너를
#   따옴표로 감싸 부른다. 종전 `bash \S*` 는 공백에서 끊겨 정직한 실행을 인정하지 못했다. 경로 자리만 큰·작은따옴표 안
#   (닫는 따옴표 앞까지)과 역슬래시 공백을 받는다 — `bash` 가 명령 자리에 서야 하는 것은 그대로라 echo·주석 위장은 막힌다(T64w).
#   경로 낱말은 닫힌 따옴표 마디·역슬래시 공백·따옴표 밖 비공백 글자를 이어 붙인 것이다 — skill 본문이 쓰는 꼴
#   `bash "<플러그인 루트>"/scripts/_internal/run-verification.sh` 처럼 따옴표가 경로 중간에서 닫혀도 한 낱말로 읽는다
#   (v5.39.1 은 이 꼴을 못 받아 12월 하류에서 우회 변수 사용 2건 · 20261221). 낱말 밖 공백은 넘지 않는다(T64w2).
_RUNNER_ANCHOR_PAT='(^|[;&|(\n])[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*(rtk[[:space:]]+(proxy[[:space:]]+)?)?((poetry|uv|pdm|rye)[[:space:]]+run[[:space:]]+)?(bash[[:space:]]+("[^"]*"|'"'"'[^'"'"']*'"'"'|\\[[:space:]]|[^[:space:]"'"'"'])*("[^"]*|'"'"'[^'"'"']*)?(run-verification\.sh|tests/run-all\.sh|tests/run-related\.sh)|(python3?[[:space:]]+-m[[:space:]]+)?pytest|(npm|pnpm|yarn)[[:space:]]+((--dir|--filter|-C|workspace)[[:space:]]+[A-Za-z0-9_.@][A-Za-z0-9_@/.-]*[[:space:]]+)*(run[[:space:]]+)?test(:[A-Za-z0-9._-]+)?|go[[:space:]]+test|cargo[[:space:]]+test|npx[[:space:]]+[A-Za-z0-9_@][A-Za-z0-9_@/.-]*|(pnpm|yarn)[[:space:]]+exec[[:space:]]+[A-Za-z0-9_@][A-Za-z0-9_@/.-]*|(\./mvnw|mvn)([[:space:]]+[^[:space:];&|]+)*[[:space:]]+(test|verify)|(\./gradlew|gradle)([[:space:]]+[^[:space:];&|]+)*[[:space:]]+(:?([A-Za-z0-9_-]+:)*)?(test|check)|dotnet[[:space:]]+test)'
# 경로로 바로 실행한 러너(20261226): `bash` 를 앞에 붙이지 않은 `/…/run-verification.sh <FID>` 도 정직한 실행이다. 종전에는 못 알아봐
#   17분짜리 통과를 버리고 "그 뒤 코드가 수정됐다"는 틀린 사유로 막았다. 경로가 **명령 자리의 낱말 전체**일 때만 받는다 —
#   변수 대입(`P=/…/run-verification.sh` · 따옴표 든 값 포함)·인자(`cat …`)·배열(`F=(…)`)·줄 연속(`grep x \⏎ /…`)·다른 이름(`….sh.bak`)은 실행이 아니다(T64x·T64y).
#   검증 러너는 뒤에 FID(또는 배치 재검증 `--batch <폴더>`)가 와야 받는다 — `grep "a|b" "…/run-verification.sh" | head` 는 인용 속 `|` 뒤에서 따옴표 짝이 뒤집혀 명령 자리로
#   보인다(하류 명령 2.7만 개 대조에서 6개 적발). 같은 이유로 FID 가 없는 run-all·run-related 는 따옴표 없는 경로만 받는다.
_RUNNER_DIRECT_PAT='(^|[;&|]|(?<!=)\(|(?<!\\)\n)[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'"'"'[^'"'"']*'"'"'|\\[[:space:]]|[^[:space:]"'"'"'])*[[:space:]]+)*(rtk[[:space:]]+(proxy[[:space:]]+)?)?(("[^"]*"|'"'"'[^'"'"']*'"'"'|\\[[:space:]]|[^[:space:]"'"'"'`=;&|()<>#])*("[^"]*|'"'"'[^'"'"']*)?/run-verification\.sh["'"'"']?[[:space:]]+["'"'"']?([0-9]{8}-|--batch[[:space:]]|\$\{?(FID|fid)([^A-Za-z0-9_]|$))|(\\[[:space:]]|[^[:space:]"'"'"'`=;&|()<>#])*tests/run-(all|related)\.sh([[:space:];&|)]|$))'
_RUNNER_ANCHOR_PAT="${_RUNNER_ANCHOR_PAT}|${_RUNNER_DIRECT_PAT}"

# 실행 결과를 id 로 바로 찾는다(20270102) — 종전엔 러너 실행마다 결과 전부를 훑어, 긴 대화(러너 1,063건 · 결과 10,568건)에서
#   판정 한 번이 5초였다. 같은 id 가 둘이면 종전처럼 먼저 나온 것을 쓴다.
# shellcheck disable=SC2016  # jq 변수다
_RES_JQ_DEF='def res_index: reduce .[] as $r ({}; ($r.id | tostring) as $k | if has($k) then . else .[$k] = $r.out end);
'
# 읽을 수 없는 줄이 섞인 transcript (20261115) — 판정 본체(_verify_exec_evidence_raw)는 jq --slurpfile 이라 깨진 줄 하나에 통째로
#   실패해 rc 2(판정 불가 → 통과)였다. 기록 중이라 잘린 마지막 줄 하나로도 실행 증거 게이트가 흔적 없이 꺼졌다(재현 20261115).
#   rc 2 일 때만 한 번 더 본다(hot path 추가 비용 없음): 파일이 통째로는 안 읽히면 읽을 수 있는 줄만 추려 다시 판정하고
#   그 사실을 degraded 로 남긴다. 파일은 읽히는데 판정 불가(이벤트 0건 등)이거나 한 줄도 못 읽으면 종전대로 2 다.
_verify_exec_evidence() {
  local rc tmp
  set -- "$(_gov_slim "${1:-}")" "${2:-}"
  _verify_exec_evidence_raw "$@"; rc=$?
  [ "$rc" -eq 2 ] || return "$rc"
  [ -n "${1:-}" ] && [ -f "$1" ] && command -v jq >/dev/null 2>&1 || return 2
  jq -n 'reduce inputs as $x (0; . + 1)' "$1" >/dev/null 2>&1 && return 2
  tmp=$(mktemp "${TMPDIR:-/tmp}/specops.XXXXXX" 2>/dev/null) || return 2
  jq -c -R 'fromjson? // empty' "$1" > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 2; }
  _verify_exec_evidence_raw "$tmp" "${2:-}"; rc=$?
  rm -f "$tmp"
  _log_degraded "GOVERNANCE-DEGRADED" "transcript 에 읽을 수 없는 줄이 있어 건너뛰고 판정했다(rc=$rc)" 2>/dev/null || true
  return "$rc"
}

_verify_exec_evidence_raw() {
  local transcript="$1" fiddir="${2:-}"
  [ -n "$transcript" ] && [ -f "$transcript" ] || return 2
  # ★ 창 한정: tasks.md ∧ evidence.md 가 둘 다 있을 때만 선언 경로를 연다(post-verify 창).
  #   evidence.md 부재(implement 창)는 task receipt 소관이라 건드리지 않는다(Wave A).
  #   2번째 인자는 **선택적** — 기존 1-인자 호출자는 decl='[]' 라 판정이 완전히 불변이다.
  local decl='[]'
  if [ -n "$fiddir" ] && [ -f "$fiddir/tasks.md" ] && [ -f "$fiddir/evidence.md" ]; then
    decl=$(_extract_declared_cmds "$fiddir/tasks.md")
  fi
  local out uses hits
  out=$(jq -rn --slurpfile a "$transcript" --argjson decl "$decl" --arg anchor "$_RUNNER_ANCHOR_PAT" \
    --arg fid "${fiddir##*/}" \
    --arg doc_re "$FC_DOC_RE" --arg runtime_re "$FC_RUNTIME_RE" \
    --arg root_phys "$(git rev-parse --show-toplevel 2>/dev/null)" \
    --arg root_log "$(_fc_root_log)" \
    --argjson plugin_repo "$(fc::is_plugin_repo && echo true || echo false)" "$_FC_JQ_DEF$_RES_JQ_DEF"'
    # 이 러너 실행이 **이 FID** 의 것인가 (20261009). run-verification.sh 뒤에 FID 가 글자로 적혀 있는데 그 안에 이 FID 가
    #   없으면 다른 FID 를 검증한 것이다. 한 세션에서 FID 여럿을 다루면(batch) 앞 FID 의 PASS 가 뒤 FID 의 커밋을 열었다.
    #   FID 가 글자로 적히지 않은 명령(변수 `"$FID"` · run-all.sh)은 판단하지 않는다(거짓 차단 금지). 1-인자 호출($fid 빈 값)은 종전대로다.
    def fid_ok(c): ($fid == "")
      or ([ c | scan("run-verification\\.sh[\"\u0027]?[ \t]+[\"\u0027]?([0-9]{8}-[a-z0-9-]+)") | .[0] ] as $f
          | ($f | length) == 0 or ($f | index($fid)) != null);
    # 이 편집이 "코드 편집" 인가 — 판정·진단·안내 세 경로가 위 _FC_JQ_DEF 한 문자열을 공유한다(20260912).
    #   root 를 물리·논리 **양형**으로 받는다: macOS 는 /var → /private/var 심링크라
    #   show-toplevel(물리)과 셸 논리 경로가 갈리고, 물리만 쓰면 저장소 **안** 편집이
    #   "밖" 으로 오판돼 코드 편집을 세지 않는 fail-open 이 된다(실측).
    # ★ C-A: $all 은 **전체 tool_use** 를 센다 (name 무관). $uses(Bash 한정)로 세면
    #   Bash 가 없는 transcript(Edit-only·Skill-only = 위조 표현)가 0건이 되어 rc=2 fail-open 으로
    #   빠지고, 게이트가 지배 경로에서 no-op 이 된다. 이벤트 유무 판정과 러너 매칭은 다른 질문이다.
    ($a | map(select(.type=="assistant")
              | .message.content[]?
              | select(.type=="tool_use"))) as $tus
    | ($tus | length) as $all
    | ($a | map(select(.type=="user")
                | .message.content[]?
                | select(.type=="tool_result" and (.is_error != true))   # 에러 결과는 증거 불인정
                | {id: .tool_use_id,
                   out: (.content | if type=="string" then . else tostring end)}) | res_index) as $rix
    # 마지막 유효 실행증거의 전역 tool_use 인덱스 (없으면 -1)
    # 선행자 클래스의 \\n: Bash tool command 는 흔히 멀티라인이다(`cd <path>` 다음 줄에 러너).
    #   줄바꿈이 없으면 2번째 줄의 러너가 ^ 에도 [;&|(] 에도 안 걸려 **정직한 실행을 미인식→deny**
    #   하는 false-block 이 난다(실전 dogfooding 적발). 줄바꿈은 셸의 진짜 명령 구분자이므로
    #   `;`·`&`·`|` 와 동급으로 클래스에 든다 — 앵커 의미(줄 첫 토큰이 러너여야 함)는 그대로:
    #   `echo "ran pytest"`·`# bash run-verification.sh`(주석)는 여전히 불인정 (T12·T13 잠금).
    #   run-all.sh 인식 (20260716 false-block): self-maintenance 의 정식 러너는 전체 스위트
    #   run-all.sh 다 — 성공 시 스스로 `VERIFY: PASS` 토큰을 출력해 기존 토큰 계약으로 판정된다.
    #   앵커는 `tests/run-all\.sh` 로 좁힌다(downstream 의 무관한 ./run-all.sh 불인정 — T15 잠금).
    #   env 접두(`KEY=VAL `)는 0개 이상 허용 — 위조는 막힌다(`echo SPECOPS=1 bash …` 는
    #   `echo` 에 `=` 가 없어 반복군 0회 → 그 자리에서 bash 불일치. T62 가 잠근다).
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Bash")
         | {id: .id, cmd: (.input.command // "")}
         | select(.cmd | test($anchor))
         | select(fid_ok(.cmd))
         | . as $u
         | ($rix[$u.id | tostring] // "")
         | select(test("VERIFY: PASS") and (test("VERIFY: (PARTIAL|FAIL)") | not))
         | $i ] | max // -1) as $lasthit
    # ── 백그라운드 실행 증거 (20260807-bg-verify-evidence) — 기존 $lasthit 경로 무손상 ──
    # 백그라운드 Bash 는 tool_result 가 실행 출력이 아니라 스텁이다("Output is being written to: <경로>").
    # 실제 출력은 이후 별도 Read 의 결과에만 있으므로, **그 스텁이 발급한 경로와 정확히 일치하는**
    # Read 를 찾아 판정한다. 완화가 아니라 경로 추가다 — 백그라운드 Bash 도 러너 앵커를 먼저 통과해야 하고,
    # 경로 일치·출처 구속이 걸려 임의 파일 Read 로는 열리지 않는다.
    # ★ select 가드 필수: 없이 split 하면 미매칭 시 null|split 로 **jq 전체가 죽어** 셸의 `|| return 2`
    #   에 걸린다 → rc=2(fail-open) = 게이트 무음 해제. T21 이 이 회귀를 잠근다.
    # ★ Read 결과 술어는 Bash 결과와 **동일**해야 한다 — 기존 부정토큰 검사는 Bash 결과에만 걸려 있어
    #   자동 적용되지 않는다. 빼면 T10 이 잠근 위조 표면이 신규 경로에 무잠금 이식된다. T22 가 잠근다.
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Bash")
         | {id: .id, cmd: (.input.command // "")}
         | select(.cmd | test($anchor))
         | select(fid_ok(.cmd))
         | . as $u
         | ($rix[$u.id | tostring] // "")
         | select(test("Output is being written to: "))
         | (split("Output is being written to: ")[1] | split(" ")[0] | rtrimstr(".")) as $path
         | select($path | length > 0)
         | select([ range($i+1; $all) as $j
                    | $tus[$j]
                    | select(.name=="Read")
                    | select((.input.file_path // "") == $path)
                    | . as $r
                    | ($rix[$r.id | tostring] // "")
                    | select(test("VERIFY: PASS") and (test("VERIFY: (PARTIAL|FAIL)") | not))
                    | 1 ] | length > 0)
         | $i ] | max // -1) as $bghit
    # ── 선언 test_command 실행 증거 (20260809-runner-anchor-downstream) ──
    # 왜 별도 블록인가: 기존 앵커 정규식은 3곳에 텍스트 복제돼 있고 T25 가 그 동일성을
    #   잠근다. 그 select 안에 OR 를 넣으면 고유 패턴이 2종이 되어 T25 가 깨진다.
    #   별도 블록은 리터럴을 늘리지 않고, 후속에 bg 확장이 필요해질 때 지점도 명확하다.
    # 왜 고정문자열인가: 선언 48건이 정규식 메타문자를 포함한다 — test() 에 넣으면 `.` 가
    #   임의 문자로 확장돼 과대 매치한다(게이트 무력화 방향).
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Bash")
         | {id: .id, cmd: (.input.command // "")}
         # ★ heredoc 위장 차단: `cat <<DOC` 본문의 러너 줄이 줄시작 토큰으로 앵커를 통과한다.
         #   evidence.md 를 heredoc 으로 쓰는 것은 정직한 흐름이라, 막지 않으면 **문서 작성이
         #   게이트를 여는** false-open 이 된다. 기존 5종은 VERIFY: PASS 양성 요구라 무관했다.
         | select(.cmd | contains("<<") | not)
         | . as $u
         # ★ 매칭 줄이 **진짜 명령 시작**인지 본다 (Phase C Critical, 20260809).
         #   heredoc 가드만으로는 부족했다 — 따옴표 문자열 안의 실개행 줄이 선언 명령과
         #   같으면 실행 없이 열렸다(실측 재현):
         #     echo "노트\n<러너>\n끝" > notes.md      ← rc=0 이었음
         #     git commit -m "fix\n\n<러너> 로 검증함"  ← rc=0 이었음
         #     true \ + 개행 + <러너>                   ← rc=0 이었음 (인자 연속)
         #   ★ 이 판정은 인용 문법을 **흉내내지 않는다**. 두 번 시도했고 두 번 다 뚫렸다:
         #     1차 따옴표 개수 패리티 → `\"` 이스케이프가 짝수를 만들어 false-open
         #     2차 인용 상태기계     → ANSI-C `$\u0027..\u0027`·`$(..)` 중첩·백틱에서 false-open
         #   둘 다 주석에 "오산은 미탐 방향이라 안전" 이라 적었고 **둘 다 실측 반증됐다**.
         #   셸 인용은 정규 파싱이 불가하므로 아래처럼 **안전 접두 화이트리스트**로 뒤집는다.
         | ($u.cmd | split("\n")) as $lines
         | select([ range(0; ($lines | length)) as $k
             | ($lines[$k] | sub("^[ \t]+"; "")) as $L
             | select($decl | any(. as $d | $L == $d or ($L | startswith($d + " "))))
             # ★ 매칭 줄 **앞** 줄들을 안전 화이트리스트로 좁힌다 (Phase C 3회차 전환).
             #   종전엔 "문자열이 열렸나" 를 직접 판정했다 — 따옴표 패리티 → 인용 상태기계
             #   순으로 두 번 고쳤는데, 셸 인용은 정규 파싱이 불가해 라운드마다 새 우회가
             #   나왔다(이스케이프 \" → 혼합 인용 → ANSI-C → $(..) 중첩 → 백틱). 전부
             #   **false-open** 이었다. 쫓기를 그만두고 방향을 뒤집는다:
             #   앞 줄이 전부 `빈 줄`·`cd <경로>`·`set -eu`·`export X=Y` 일 때만 매칭 줄을
             #   명령 시작으로 인정한다. 그 밖(echo·git commit -m·치환·백틱·행연속·리다이렉션)은
             #   무엇이 들었든 skip 이라 **구성상 열 수 없다** — 인용 문법을 흉내내지 않는다.
             #   허용 문자셋에 따옴표·$·백틱·\ 를 넣지 않는 것이 이 가드의 본체다.
             #   대가는 미탐이다 — 앞줄에 echo 가 섞인 정직한 실행은 인식 못 한다. 그때
             #   사용자는 러너를 단독 실행하면 되고, 그건 현행 BYPASS 와 동등하다(T53).
             #   ★ 폐쇄의 범위는 **어휘적 열림**까지다. `export PATH=/tmp/evil` · `cd /가짜repo`
             #   처럼 **환경·경로를 바꿔 가짜 러너를 심는** 것은 화이트리스트를 통과한다 —
             #   F-3(의도 위조) 클래스로 설계상 수용된 범위이지 이 가드가 막는 대상이 아니다.
             #   (`_extract_declared_cmds` 헤더가 same-line env 접두를 "미인식" 이라 적은 것과 비대칭이다: 그건
             #   앵커가 줄 첫 토큰을 요구해서지 env 조작을 막아서가 아니다.)
             #   `set -euo pipefail`·`set -o pipefail` 은 `pipefail` 토큰 때문에 막힌다(미탐).
             #   후행 순수 옵션어 허용은 어휘 문자가 없어 안전하나, **인용값 허용**
             #   (`export FOO="bar baz"`)은 T58 이 잠근 `cd "` 구멍과 동형이라 금지다.
             | select($k == 0 or ([ $lines[0:$k][]
                 | select(test("^[ \t]*(cd[ \t]+[A-Za-z0-9_./~-]+|set[ \t]+-[a-zA-Z]+|export[ \t]+[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9_./:-]*)?[ \t]*$") | not)
               ] | length) == 0)
             | 1 ] | length > 0)
         # ★ 결과 존재 확인이 먼저다 — $res 는 is_error!=true 만 담으므로 에러 결과는
         #   조인에서 빠져 "" 가 되고, "" 엔 실패 토큰이 없어 성공으로 오판된다(T34 잠금).
         | $rix[$u.id | tostring]
         | select(. != null)
         # ★ 백그라운드 스텁 차단 — bg Bash 의 결과는 실행 출력이 아니라 스텁이다.
         #   막지 않으면 러너를 띄우고 **결과를 보지도 않은 채** 커밋이 열린다(T41).
         #   문자열은 아래 $bghit(및 _bg_pending_path)이 쓰는 것과 동일하다.
         | select(test("Output is being written to: ") | not)
         # downstream 러너는 VERIFY: PASS 를 찍지 않는다(`PASS 12/12`) — 그 토큰을 요구하면
         #   이 경로가 영영 안 열린다. 주 판정은 위 `$r | length > 0`(= is_error false =
         #   종료코드 0) 이고, 아래 실패 토큰 스캔은 **보조층**이다.
         # ★ 꼬리 3줄만 본다 — 전체를 스캔하면 규약 성공 요약 `PASS=N FAIL=0` 과 테스트
         #   설명 줄(`PASS T16 run-all 실패(FAIL 토큰)`)이 걸려 정직한 성공이 막힌다.
         #   그건 이 FID 가 고치려는 병의 재생산이다(실측).
         | (split("\n") | map(select(test("^[ \t]*$") | not)) | .[-3:] | join("\n"))
         # 0-카운트 중화가 스캔보다 **먼저**여야 한다 — 안 그러면 FAIL=0 이 실패로 읽힌다.
         | gsub("(?i)(fail(ure)?(ed)?s?|error(s)?)[ \t]*[=:][ \t]*0(?![0-9])"; "ZERO")
         | gsub("(?i)\\b(0|no)[ \t]+(fail(ure|ed)?s?|errors?)"; "ZERO")
         # 한국어도 중화한다 — 없으면 `실패: 0`·`오류 0건` 이 차단된다. 한국어 플러그인이
         #   한국어 러너 출력을 막는 것은 대상 집단 직격 false-block 이다.
         | gsub("(실패|오류|에러)[ \t]*[:=]?[ \t]*0[ \t]*건?(?![0-9])"; "ZERO")
         | gsub("0[ \t]*건?[ \t]*(실패|오류|에러)"; "ZERO")
         | select(test("VERIFY: (PARTIAL|FAIL)") | not)
         | select(test("(?i)(^|[^a-z])(fail(ure|ed)?s?|error)") | not)
         | select(test("실패|오류|에러") | not)
         | $i ] | max // -1) as $declhit
    # 마지막 코드 편집(비-.specops Edit/Write/NotebookEdit/MultiEdit)의 전역 인덱스 (없으면 -1)
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Edit" or .name=="Write" or .name=="NotebookEdit" or .name=="MultiEdit")
         | select(fc_is_code(.input.file_path // .input.notebook_path // ""))
         | $i ] | max // -1) as $lastedit
    # $bghit 은 **러너를 띄운 Bash 의 인덱스**다(Read 인덱스가 아님) — 실행 시작 시점이 더 보수적이라
    # "Bash 띄움 → 코드 수정 → Read" 를 stale 로 올바르게 판정한다(T20).
    | ([$lasthit, $bghit, $declhit] | max) as $besthit
    | (if $besthit >= 0 and $besthit > $lastedit then 1 else 0 end) as $h
    # 진단 전용 — 이 세션에 **다른 FID 를 글자로 적은** 러너 실행이 있었는가. 판정($h)에는 쓰지 않는다.
    | ([ $tus[] | select(.name=="Bash") | (.input.command // "") | select(test($anchor)) | select(fid_ok(.) | not) ] | length) as $other
    | "\($all) \($h) \(if $other > 0 then 1 else 0 end)"
  ' 2>/dev/null) || return 2
  [ -z "$out" ] && return 2
  uses=${out%% *}; hits=${out#* }; hits=${hits%% *}
  _EXEC_OTHER_FID=${out##* }   # apply_lookback_rule 이 같은 셸에서 읽는다(_exec_cause)
  [ "$uses" -eq 0 ] 2>/dev/null && return 2   # tool_use 이벤트 0건 → 판정 불가 (증거 없음이 아님)
  [ "$hits" -gt 0 ] 2>/dev/null && return 0
  return 1
}

# deny 사유 진단 (20260828-deny-cause-truth) — **판정에 관여하지 않는다**. deny 경로에서만 부른다.
#   stdout: `stale <마지막 편집 파일>`  (러너 PASS 증거는 있는데 그 뒤 코드를 고침)
#           빈 출력                      (그 외 — 증거 자체가 없음. 종전 문안 유지)
#
# 왜 필요한가 (실측): 러너를 정직하게 완주하고 그 뒤 파일을 고치면 stale 로 막힌다. 판정은 옳은데
#   문안이 "이 세션에 러너 실행 기록이 없습니다" 라고 **거짓 원인**을 말했다. 사용자는 방금 돌린
#   러너를 또 돌리거나(수분대 낭비) 게이트를 결함으로 의심한다 — 마찰로그 BYPASS 24건 중 15건이
#   "이 세션에서 verify PASS" 를 사유로 적었고, 4건은 "게이트 결함 의심" 이라고 명시했다.
#   틀린 deny 문안이 BYPASS 를 유도한 것은 두 번째다(v1.45.0 이 같은 이유로 문안을 교체했다).
#
# 왜 $lasthit 만 보는가: 전경 러너 경로가 지배적이고(이 함수가 다루는 실패 형태 자체가 그것),
#   $bghit·$declhit 블록까지 복제하면 리터럴이 늘어 T25(앵커 동일성 잠금)와 충돌한다.
#   그 경로는 진단이 빈 출력이 되어 **종전 문안으로 안전하게 떨어진다**(미탐 방향).
# ★ 별도 함수인 이유는 _bg_pending_path 와 같다 — _verify_exec_evidence 는 서브셸 안에서 돌아
#   변수 전파가 안 되고, 진단은 deny 경로에서만 필요해 jq 1회 추가 비용이 hot path 에 없다.
_verify_stale_cause() {  # $1=transcript → stdout "stale <파일>" 또는 빈 문자열
  set -- "$(_gov_slim "${1:-}")"
  [ -n "${1:-}" ] && [ -f "$1" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  jq -rn --slurpfile a "$1" --arg anchor "$_RUNNER_ANCHOR_PAT" \
    --arg doc_re "$FC_DOC_RE" --arg runtime_re "$FC_RUNTIME_RE" \
    --arg root_phys "$(git rev-parse --show-toplevel 2>/dev/null)" \
    --arg root_log "$(_fc_root_log)" \
    --argjson plugin_repo "$(fc::is_plugin_repo && echo true || echo false)" "$_FC_JQ_DEF$_RES_JQ_DEF"'
    # 진단은 판정과 **같은 기준**을 써야 한다 — 어긋나면 deny 문안이 거짓 원인을 말한다
    #   (gbrain 20260910-commit-scope-prelude: 틀린 원인 표시가 사용자를 오진으로 몬다).
    #   그래서 위 _FC_JQ_DEF 를 판정 경로와 **같은 문자열로** 연접해 쓴다.
    ($a | map(select(.type=="assistant") | .message.content[]? | select(.type=="tool_use"))) as $tus
    | ($tus | length) as $all
    | ($a | map(select(.type=="user") | .message.content[]?
                | select(.type=="tool_result" and (.is_error != true))
                | {id: .tool_use_id, out: (.content | if type=="string" then . else tostring end)}) | res_index) as $rix
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Bash")
         | {id: .id, cmd: (.input.command // "")}
         | select(.cmd | test($anchor))
         | . as $u
         | ($rix[$u.id | tostring] // "")
         | select(test("VERIFY: PASS") and (test("VERIFY: (PARTIAL|FAIL)") | not))
         | $i ] | max // -1) as $lasthit
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Edit" or .name=="Write" or .name=="NotebookEdit" or .name=="MultiEdit")
         | select(fc_is_code(.input.file_path // .input.notebook_path // ""))
         | {i: $i, f: (.input.file_path // .input.notebook_path // "?")} ]) as $edits
    | (($edits | map(.i) | max) // -1) as $lastedit
    | if $lasthit >= 0 and $lastedit >= $lasthit
      then "stale \(($edits | map(select(.i == $lastedit)) | .[0].f // "?"))"
      else "" end
  ' 2>/dev/null || true
}

# 백그라운드 러너 스텁은 있으나 출력 회수 Read 가 없는 경우의 경로를 반환 (없으면 빈 출력).
# deny 안내문이 "왜 막혔는지" 를 원인별로 구분하는 데 쓴다 — 구분이 없으면 사용자는 방금 러너를
# 돌리고도 "실행 기록이 없습니다" 를 보고 원인을 모른다(실측: 수분대 러너 재실행 낭비).
# ★ 별도 함수인 이유: _verify_exec_evidence 는 `res=$(apply_lookback_rule ...)` 서브셸 안에서
#   호출돼 그 안에서 설정한 변수가 부모로 전파되지 않는다(Phase B 적발). 안내문 생성은 deny
#   경로에서만 일어나므로 여기서 jq 를 1회 더 도는 비용은 hot path 에 영향이 없다.
_bg_pending_path() {  # $1=transcript → stdout 경로 (없으면 빈 문자열)
  set -- "$(_gov_slim "${1:-}")"
  [ -n "${1:-}" ] && [ -f "$1" ] || return 0
  jq -rn --slurpfile a "$1" --arg anchor "$_RUNNER_ANCHOR_PAT" \
    --arg doc_re "$FC_DOC_RE" --arg runtime_re "$FC_RUNTIME_RE" \
    --arg root_phys "$(git rev-parse --show-toplevel 2>/dev/null)" \
    --arg root_log "$(_fc_root_log)" \
    --argjson plugin_repo "$(fc::is_plugin_repo && echo true || echo false)" "$_FC_JQ_DEF$_RES_JQ_DEF"'
    # 안내도 판정과 같은 기준을 쓴다 — 어긋나면 "Read 하면 인정됩니다" 가 거짓이 되고
    #   안내 이행 후 동일 메시지 재차단 → BYPASS 스파이럴(dogfood #418→#421) 조건이 된다.
    #   그래서 위 _FC_JQ_DEF 를 판정 경로와 **같은 문자열로** 연접해 쓴다(사본 금지 — Phase C I-1).
    ($a | map(select(.type=="assistant") | .message.content[]? | select(.type=="tool_use"))) as $tus
    | ($tus | length) as $all
    | ($a | map(select(.type=="user") | .message.content[]?
                | select(.type=="tool_result" and (.is_error != true))
                | {id: .tool_use_id, out: (.content | if type=="string" then . else tostring end)}) | res_index) as $rix
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Bash")
         | {id: .id, cmd: (.input.command // "")}
         | select(.cmd | test($anchor))
         | . as $u
         | ($rix[$u.id | tostring] // "")
         | select(test("Output is being written to: "))
         | (split("Output is being written to: ")[1] | split(" ")[0] | rtrimstr(".")) as $path
         | select($path | length > 0)
         | select([ range($i+1; $all) as $j
                    | $tus[$j]
                    | select(.name=="Read")
                    | select((.input.file_path // "") == $path)
                    | 1 ] | length == 0)
         | {i: $i, p: $path} ] | last // null) as $pend
    # ★ staleness 정렬 (Phase C Important 1): 안내는 판정과 같은 기준을 써야 한다.
    #   bg 기동 이후 코드 편집이 있으면 안내대로 Read 해도 stale 로 재차단된다 —
    #   "Read 하면 인정됩니다" 가 거짓이 되고, 이 deny 메시지 자신이 경고하는
    #   "안내 이행 후 동일 메시지 재차단 → BYPASS 스파이럴"(dogfood #418→#421) 조건이 된다.
    | ([ range(0; $all) as $i
         | $tus[$i]
         | select(.name=="Edit" or .name=="Write" or .name=="NotebookEdit" or .name=="MultiEdit")
         | select(fc_is_code(.input.file_path // .input.notebook_path // ""))
         | $i ] | max // -1) as $lastedit
    | (if $pend != null and $pend.i > $lastedit then $pend.p else "" end)
  ' 2>/dev/null || true
}

# staged ∪ unstaged-tracked 합집합 변경이 전부 docs 확장자면 0(면제), 아니면 1(비면제).
# git diff HEAD = working tree vs HEAD = staged + unstaged tracked 전부 포함 (commit -a 우회 차단).
# base branch 자동감지 — main 우선, master 차선, 없으면 실패(안전측 차단).
# 파일 목록을 내는 git 호출은 `-c core.quotePath=false` 를 붙인다(20261115 실주행) — 기본값이면 비ASCII(한글) 경로가
#   "docs/\355…md" 로 따옴표 이스케이프돼 확장자 판정이 빗나가고, 한글 이름 문서만 바꾼 커밋·PR 이 "코드" 로 읽혀 막혔다.
_detect_base_branch() {
  # main·master·origin/main·origin/master 중 HEAD 에 가장 가까운(ref..HEAD 커밋 수 최소) ref — 동률이면 앞선 후보(로컬).
  #   로컬 main 만 보면, 로컬 main 이 원격보다 뒤처진 repo 에서 base...HEAD 가 원격에 쌓인 변경까지 PR 범위로 읽는다
  #   (문서뿐인 PR 이 코드 포함으로 판정돼 false-deny). risk-profile.sh rp::base_ref 와 같은 규칙이다.
  #   origin/HEAD 가 가리키는 브랜치(기본 브랜치가 develop·trunk 인 저장소)를 후보 앞에 둔다(20261115 — scripts/_internal/base-branch.sh 와 같은 순서).
  local b n best="" best_n="" _oh
  _oh=$(git symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null) || _oh=""
  _oh=${_oh#origin/}
  #   origin/HEAD 가 없으면(원격 없는 `git init` 저장소 · 20261115 실주행) 로컬 develop·dev·trunk·development 를 이름으로 본다.
  [ -n "$_oh" ] || ! declare -F specops_default_branch >/dev/null || _oh=$(specops_default_branch 2>/dev/null) || _oh=""
  case "$_oh" in main|master) _oh="" ;; esac
  for b in ${_oh:+"$_oh" "origin/$_oh"} main master origin/main origin/master; do
    git rev-parse --verify --quiet "$b^{commit}" >/dev/null 2>&1 || continue
    n=$(git rev-list --count "$b..HEAD" 2>/dev/null) || continue
    case "$n" in ''|*[!0-9]*) continue ;; esac
    if [ -z "$best" ] || [ "$n" -lt "$best_n" ]; then best=$b; best_n=$n; fi
  done
  [ -n "$best" ] || return 1
  printf '%s' "$best"
}

# 명령이 `gh pr create` 이고 같은 명령에 커밋·add 가 없다 → 0 (PR 범위 판정). 그 밖엔 1 (종전 경로).
#   커밋을 함께 하는 compound(`git commit … && gh pr create`)는 PR 범위가 아직 확정 전이라 종전 경로를 유지한다.
#   $1 은 호출부가 heredoc·인용 본문을 벗긴 tool_cmd_scan 이다(batch 게이트도 같은 값을 넘긴다). 무인자 = 1.
_cmd_is_pr_create_only() {
  local c="${1:-}"
  [ -n "$c" ] || return 1
  grep -Eq "$_PR_CREATE_RE" <<< "$c" || return 1
  grep -Eq 'git[[:space:]]+([^;&|]*[[:space:]])?(commit|add|stage)([[:space:]]|$)' <<< "$c" && return 1
  return 0
}

# 명령이 index 에 파일을 더하는 `git add`/`git stage` 를 포함하는가 → 0 (untracked 가 커밋에 실릴 수 있음).
_cmd_stages_untracked() {
  local c="${1:-}"
  [ -n "$c" ] || return 1
  grep -Eq 'git[[:space:]]+([^;&|]*[[:space:]])?(add|stage)([[:space:]]|$)' <<< "$c"
}

# 신규 repo(HEAD 없음) → --cached fallback. working tree·staged 빈(=PR 맥락, 커밋 완료) → base...HEAD PR-범위 diff.
# 빈 목록·git 실패·base 결정 불가 → 1 (fail-safe — 판정 불가 시 차단 보존). fail-open(hook 에러 allow)과 구분.
is_docs_only_change() {
  # --no-renames: rename 을 delete(old)+add(new) 2줄로 분해 → 코드파일 .md rename 위장
  #   (tool.sh→tool.md)이 원본 .sh 를 숨겨 docs-only 오인면제되던 표면 차단. 출력포맷(--name-only) 무변경.
  # $1(선택): 실행될 커밋 명령. **인자가 없으면 아래 분기가 통째로 비활성**이라 종전과 동일하게 동작한다
  #   — batch 게이트(pretool:112)·기존 T-docs.a~q 가 무수정인 이유다.
  # ★ 계측 전역 리셋 (Phase C Important, 20260813-friction-staged-record): 아래 이른 반환 경로
  #   (`[ -z "$files" ] && return 1`, 2곳)는 대입 **전에** 빠져나간다. 같은 훅 프로세스에서
  #   batch 게이트(pretool:113, 무인자)가 먼저 working-tree 목록으로 전역을 채운 뒤 본판정이
  #   이른 반환하면, deny 경로(pretool:236)가 **직전 호출의 목록**을 분류한다(실측: staged 빈
  #   상태인데 `code` 로 기록). 나아가 working-tree 가 all-docs 면 block 레코드에 `docs-only` 가
  #   출현해 AC-3 이 세운 "구조적 불가" 이상신호 축을 자기오염시킨다. 판정·종료코드와는 무관한
  #   계측 전용 결함이지만, 계측이 사실을 말하지 않으면 존재 이유가 없다(5원칙 1).
  _SPECOPS_SCOPE_FILES=""; _GOV_HELD_FILES=""
  # 명령이 다른 작업 트리로 옮겨 커밋하면 면제하지 않는다 (20261016-docs-exempt-moved-target — 함수 머리 참조)
  _gov_cmd_moves_elsewhere "${1:-}" && return 1
  # `gh pr create --head <다른 브랜치>` — PR 에 실리는 것은 HEAD 가 아니라 그 브랜치다 (20261226)
  _gov_pr_head_elsewhere "${1:-}" && return 1
  local files
  # PR 생성은 **이미 커밋된 base...HEAD** 가 판정 대상이다 — 작업트리는 PR 에 실리지 않는다.
  #   종전엔 아래 작업트리 분기를 타서, 추적 중인 .specops/session-progress.md 하나만 dirty 여도 all-docs 로
  #   보여 커밋된 미검증 코드 PR 이 면제됐다(posttool is_docs_only_audit_scope R-2 와 같은 범위로 정렬).
  #   base 미검출·범위 빔·git 실패는 종전 fail-safe 와 동일하게 1(비면제 → 이후 verify/fail-open 경로).
  if _cmd_is_pr_create_only "${1:-}"; then
    local pr_base
    pr_base=$(_detect_base_branch) || return 1
    files=$(git -c core.quotePath=false diff "$pr_base"...HEAD --name-only --no-renames 2>/dev/null)
    [ -z "$files" ] && return 1
    _SPECOPS_SCOPE_FILES="$files"
    _files_all_docs "$files"
    return $?
  fi
  # 커밋과 PR 생성을 한 명령에 묶으면(`git commit -am docs && gh pr create`) PR 에는 이미 커밋된 base...HEAD 도 실린다 (20261123).
  #   종전엔 아래 작업트리 목록만 봐서, 문서 커밋 하나를 앞에 붙이면 브랜치의 미검증 코드 커밋이 PR 로 나갔다(재현).
  #   이미 커밋된 범위가 문서뿐일 때만 아래 판정으로 간다. 기준 브랜치를 모르면 비면제(fail-safe).
  if [ -n "${1:-}" ] && grep -Eq "$_PR_CREATE_RE" <<< "$1"; then
    local pr_base pr_files
    pr_base=$(_detect_base_branch) || return 1
    pr_files=$(git -c core.quotePath=false diff "$pr_base"...HEAD --name-only --no-renames 2>/dev/null) || return 1
    if [ -n "$pr_files" ] && ! _files_all_docs "$pr_files"; then
      _SPECOPS_SCOPE_FILES="$pr_files"
      return 1
    fi
  fi
  if _commit_scope_is_staged "${1:-}"; then
    # 안전 형태 → staged 가 곧 커밋 범위다. 빈 staged 는 fail-safe(비면제) 로 떨어진다.
    files=$(git -c core.quotePath=false diff --cached --name-only --no-renames 2>/dev/null)
    [ -z "$files" ] && return 1
    # 계측용 노출 (20260813-friction-staged-record) — 호출자가 같은 목록으로 분류할 수 있게 한다.
    #   deny 경로에서 git diff 를 재실행하지 않기 위함이며, 판정 자체에는 쓰이지 않는다.
    #   set -u 안전: 파일 상단에서 `: "${_SPECOPS_SCOPE_FILES:=}"` 로 초기화한다.
    _SPECOPS_SCOPE_FILES="$files"
    _files_all_docs "$files"
    return $?
  fi
  # 같은 호출에서 커밋보다 먼저 파일·index 가 바뀔 수 있으면 아래 목록(훅 시점)을 믿지 않는다 (_gov_cmd_mutates_before_commit 머리 참조)
  local _held=0
  _gov_cmd_mutates_before_commit "${1:-}" && _held=1
  files=$(git -c core.quotePath=false diff HEAD --name-only --no-renames 2>/dev/null)
  [ -z "$files" ] && files=$(git -c core.quotePath=false diff --cached --name-only --no-renames 2>/dev/null)
  # `git add -A && git commit` 류 compound 는 untracked 신규 파일도 커밋에 싣는데 git diff HEAD 는 그걸 못 본다.
  #   add 가 든 명령에 한해 untracked(비-ignore)를 합쳐, 신규 코드가 문서 dirty 뒤에 숨어 면제되는 것을 막는다.
  #   `commit -am` 처럼 add 가 없으면 untracked 는 커밋에 실리지 않으므로 합치지 않는다(과잉 차단 방지).
  if _cmd_stages_untracked "${1:-}"; then
    local untracked
    untracked=$(git -c core.quotePath=false ls-files --others --exclude-standard 2>/dev/null)
    [ -n "$untracked" ] && files="${files:+$files$'\n'}$untracked"
  fi
  if [ -z "$files" ]; then
    local base
    base=$(_detect_base_branch) || return 1
    files=$(git -c core.quotePath=false diff "$base"...HEAD --name-only --no-renames 2>/dev/null)
  fi
  [ -z "$files" ] && return 1
  if [ "$_held" = 1 ]; then
    # 목록이 문서뿐이어도 면제하지 않는다. 실제 커밋 범위를 모르므로 계측 목록은 비워 둔다(block 기록에 docs-only 가 나오지 않게).
    if _files_all_docs "$files"; then _GOV_PRELUDE_HELD=1; else _GOV_HELD_FILES="$files"; fi   # 뒤의 것은 안내용이다(_gov_code_files_note)
    return 1
  fi
  # 계측용 노출 (20260813-friction-staged-record) — 위 staged 경로와 대칭.
  _SPECOPS_SCOPE_FILES="$files"
  _files_all_docs "$files"
}

# whitelist 매처 (is_docs_only_change ↔ is_docs_only_audit_scope 공유 — 면제 클래스 drift 방지)
# 빈 목록 = 1 (fail-safe — 판정 불가 시 비면제).

# 목록 **전체**가 문서인가 — 파일 1건 판정은 fc::is_doc 이 SoT 다(scripts/_internal/file-class.sh).
#   분류 규칙(플러그인 런타임 예외·screens/*.html·.specops/ 면제)과 그 근거는 전부 그 파일에 있다.
#   여기에 패턴을 **복제하지 않는다** — 두 벌이 되면 한쪽만 조여져 면제와 무효화가 어긋나고,
#   그게 20260912 에 문서 한 줄이 커밋을 막던 결함의 구조다(test-file-class.sh T1.d 가 복제를 잠근다).
_files_all_docs() {
  local files="$1" f plugin_rc=1
  [ -z "$files" ] && return 1
  fc::is_plugin_repo && plugin_rc=0   # 루프 **밖에서 1회만** — 훅은 hot path 다
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    fc::is_doc "$f" "$plugin_rc" || return 1
  done <<EOF
$files
EOF
  return 0
}

# 커밋 범위를 계측용으로 분류한다 (20260813-friction-staged-record).
#   stdout: docs-only | code | empty · 항상 rc=0 (판정 실패 개념이 없다 — 빈 목록도 유효한 답)
#
# 왜 필요한가: friction-log 가 "무엇을 커밋하려 했는가"를 남기지 않아, 마찰이 정탐인지
#   오탐인지 사후 산정이 불가능했다(선행 FID 20260813-r1-docs-only-scope 가 block 77건 중
#   결함 유래를 끝내 세지 못하고 "효과 미측정"으로 남긴 것이 실증).
#
# 왜 _files_all_docs 재사용인가: 분류가 **면제 클래스와 정의상 일치**해야 집계가 의미를 갖는다.
#   별도 규칙을 만들면 "면제됐는데 code 로 분류" 같은 모순이 생긴다. 매처 자체는 건드리지 않는다
#   (pretool↔posttool 공유 — #214→T8.e 회귀 위험).
_commit_scope_class() {
  local files rc1=0 rc2=0
  if [ "$#" -gt 0 ]; then
    files="$1"
  else
    files=$(git -c core.quotePath=false diff --cached --name-only --no-renames 2>/dev/null); rc1=$?
    if [ -z "$files" ]; then
      files=$(git -c core.quotePath=false diff HEAD --name-only --no-renames 2>/dev/null); rc2=$?
      # ★ 판정 불가(git 실패)와 빈 커밋범위를 구별한다 (AC-6·AC-4).
      #   둘 다 실패면 **아무것도 출력하지 않는다** → 호출부의 조건부 병합이 필드를 생략하고
      #   집계는 `판정불가` 로 센다. 여기서 'empty' 를 내면 AC-4 가 분리한 축이 다시 뭉개진다.
      [ "$rc1" -ne 0 ] && [ "$rc2" -ne 0 ] && return 0
    fi
  fi
  [ -z "$files" ] && { printf 'empty'; return 0; }
  if _files_all_docs "$files"; then printf 'docs-only'; else printf 'code'; fi
}

# 커밋 명령이 **staged 만** 커밋하는 안전 형태인지 판정한다 (20260813-r1-docs-only-scope).
#   0 = staged 로 스코프 축소 가능 / 1 = 보수(현행 working-tree) 스코프 유지.
#
# 왜 필요한가: is_docs_only_change 는 working tree 전체를 봐서, 문서만 staged 해 커밋해도
#   작업트리에 남은 코드 수정 때문에 차단됐다(실측 BYPASS 16건 중 13건이 "코드 변경 0").
#   종전 주석은 "pretool 은 액션 前이라 working-tree 가 곧 커밋 범위"라고 단정했으나 **틀렸다** —
#   staged 부분집합 커밋에서 working-tree ⊋ 커밋 범위다.
#
# 왜 화이트리스트인가: #255 가 "이름 나열"식 접근의 3회 반복 실패를 기록한다. 위험 형태를 나열하면
#   나열 밖이 뚫린다. 안전 형태만 통과시키면 나열 밖은 전부 **보수 쪽(false-block 방향)** 으로 넘어진다.
# C-1 (20260910): 커밋 명령 앞에 올 수 있는 **index 를 바꾸지 않는** 선행 줄인가.
#   0 = 안전(소비) · 1 = 아님(그 줄을 커밋 후보로 넘긴다 → 기존 C2 가 판정한다).
# 왜 "건너뛰기"가 아니라 "소비"인가: gbrain 20260813-r1-docs-only-scope 가 남긴 교훈 —
#   입력에서 정보를 버리면 검증도 함께 버려진다. 여기서는 **2형태만** 벗겨내고 나머지는
#   그대로 기존 파이프라인에 넘긴다. `cd` 뒤의 `git add -A` 가 커밋 후보가 되어 C2 에서
#   보수로 떨어지는 것이 이 구조의 요점이다(false-open 차단축).
# 순수 문자열 판정을 유지한다 — git·realpath 호출 0(사용자 결정 20260910: 심볼릭링크
#   구별 불가라는 비용을 감수하고 파일시스템 의존을 만들지 않는다).
_is_safe_prelude_line() {
  local l="$1" tok rest
  l=${l#"${l%%[![:space:]]*}"}; l=${l%"${l##*[![:space:]]}"}
  [ -n "$l" ] || return 1
  case "$l" in *'&&'*|*'||'*|*';'*|*'|'*|*'$('*|*'`'*) return 1 ;; esac
  tok=${l%%[[:space:]]*}; rest=${l#"$tok"}
  rest=${rest#"${rest%%[![:space:]]*}"}
  case "$tok" in
    cd)
      [ -n "$rest" ] || return 1                          # bare cd = HOME 이동
      # ★ 문자 화이트리스트 (plan-reviewer 1회차 Critical-1 실측): `_strip_quoted_strings` 는
      #   인용 **본문**만 지우고 껍데기(`""`·`''`)를 남긴다 — `cd "/tmp/other-repo"` 가
      #   `rest='""'` 가 되어 `/*` 매칭을 비껴가고 상대경로로 오인돼 **타 repo cd 가 열렸다**.
      #   `$HOME`·`$DIR`·`{a,b}`·`>x`·`cd a b`(공백) 도 같은 클래스다. 위험 문자를 나열하는
      #   대신 **허용 문자만** 통과시킨다(나열 밖은 전부 보수 — 이 파일의 화이트리스트 철학).
      #   ⚠️ 엄밀 ASCII 아님: bash 3.2 UTF-8 locale 에서 `[A-Za-z]` 가 `é` 류를 통과시킨다
      #   (실측). 셸 메타문자가 아니라 안전 영향은 없다.
      #   ★ `$PWD` 접두는 **벗겨낸 뒤** 나머지에만 적용한다 (2회차 Minor-1): repo 경로에
      #   한글·공백이 있으면 `cd "$PWD"` 자신이 막혀 그 사용자는 C-1 회수가 0 이 된다.
      case "$rest" in
        "$PWD")   return 0 ;;
        "$PWD"/*) rest=${rest#"$PWD"/} ;;
        /*)       return 1 ;;                              # 그 밖의 절대경로 = 타 repo
      esac
      case "$rest" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
      case "$rest" in -*|*'..'*) return 1 ;; esac           # cd - · 옵션 · 상위 탈출
      return 0
      ;;
    *=*)
      [ -z "$rest" ] || return 1                           # 동일 줄 env 접두(T-docs.ae 불변)
      case "${tok%%=*}" in ''|*[!A-Za-z0-9_]*) return 1 ;; esac
      case "${tok%%=*}" in [0-9]*) return 1 ;; esac
      # ★ 이름 나열 예외 2건 (사용자 결정 20260910, Phase C Important-3). 이 파일은 위험 이름을
      #   나열하지 않는 화이트리스트 철학이지만, `PATH`·`CDPATH` 두 이름만은 거부한다 — 둘은
      #   이 함수의 전제("index 를 바꾸지 않는 줄") 자체를 거짓으로 만든다:
      #   `PATH=/tmp/evil` 은 뒤에 올 줄의 `git` 이 **어느 바이너리**인지를, `CDPATH=/tmp` 는
      #   `cd sub` 가 **어느 디렉터리**로 가는지를 바꾼다. 즉 prelude 가 약속한 불변식(어느 git·어디서)을
      #   직접 깨부수는 유이한 이름이라 예외로 둔다(실측: 둘 다 이 줄 이전에는 안전 prelude 로 통과했다).
      #   나열을 넓히지 않는다: `HOME`·`GIT_*`·`LD_*` 등은 본 FID 범위 밖이며 여전히 안전으로
      #   통과한다 — **알려진 한계**다(spec §7 에는 아직 기재되지 않았다).
      case "${tok%%=*}" in PATH|CDPATH) return 1 ;; esac
      # 리다이렉션·이스케이프(Minor-4). ★ `*\\*` 는 **역슬래시 1개**를 잡는다 — 앞선
      #   `*'\\'*` 는 single-quote 안이라 역슬래시 **2개**만 매칭해 `VAR=a\b` 가 새어
      #   안전(rc=0)으로 판정됐다(실측 rc=0→1). shellcheck SC1003 도 함께 해소된다.
      case "$tok" in *'>'*|*'<'*|*\\*) return 1 ;; esac
      return 0
      ;;
  esac
  return 1
}

_commit_scope_is_staged() {
  local s first resid tok extra rest skip=0 _NL=$'\n' _pre=0 _line
  [ -n "${1:-}" ] || return 1
  # 스트리퍼 재사용 — heredoc 본문·인용 내용이 판정을 오염시키지 않도록 (pretool 과 동일 전처리).
  s=$(_strip_heredoc_bodies "$1")
  s=$(_strip_quoted_strings "$s")
  # C-1: 안전 prelude 줄을 최대 8줄까지 벗긴다. 9줄째면 보수(입력 크기 방어 — AC-9).
  while :; do
    case "$s" in *"$_NL"*) _line=${s%%"$_NL"*} ;; *) break ;; esac
    _is_safe_prelude_line "$_line" || break
    [ "$_pre" -ge 8 ] && return 1
    _pre=$((_pre+1))
    s=${s#*"$_NL"}
  done
  # C1(개행): **개행은 `;` 와 동등한 명령 분리자다.** 첫 줄만 남기고 잔여를 무검증 폐기하면
  #   C1(연산자)·C2(단일 커밋) 가 둘째 줄부터 적용되지 않는다 — `git commit -m 'docs'` ⏎ `git add -A`
  #   ⏎ `git commit -am 'code'` 가 축소 승인으로 뚫렸다(Phase B false-allow 실측, 구코드는 deny).
  #   그렇다고 멀티라인을 전부 거부할 수는 없다 — `-F - <<'EOF'` heredoc 이 이 repo 주력 커밋 형태다(AC-7).
  #   그래서 잔여 줄이 **heredoc 종결자로만 설명되는지**를 검사한다: 첫 줄에 `<<` 가 있고 잔여 줄이
  #   공백 또는 bare word(`[A-Za-z0-9_]+`) 단독이면 통과, 그 외는 전부 보수.
  #   왜 실제 delimiter 와 대조하지 않는가: `<<EOF`·`<<'EOF'`·`<<-EOF` 파싱 표면만 늘고 보안 이득이 없다 —
  #   아래 C2 가 **첫 명령이 곧 커밋**임을 이미 보장하므로, 뒤따르는 bare word 명령은 그 커밋의
  #   staged 범위를 바꿀 수 없다(인자 없는 한 단어라 `git add ...` 형태가 불가능).
  #   ★ ANSI-C 인용 정정(Phase C 실측): `-m $'a\nb'` 는 _strip_quoted_strings 가 bail(원본 반환)하지만
  #     그것만으로 보수가 되지는 않는다 — **실개행을 포함한 형태**만 위 멀티라인 검사에서 보수로 떨어지고,
  #     리터럴 `\n` 한 토큰은 아래 C3 의 skip 이 소비해 통과한다(rc=0). 통과해도 무해하다 — 메시지 값이라
  #     staged 범위를 바꾸지 못한다. 이 주석을 정정하는 이유: 본 함수가 존재하는 원인 자체가
  #     "working-tree 가 곧 커밋 범위" 라는 **틀린 주석**이었다. 검증 없는 안전 주장은 다음 결함의 씨앗이다.
  first=${s%%$'\n'*}
  if [ "$first" != "$s" ]; then
    resid=${s#*$'\n'}
    while IFS=$' \t' read -r tok extra; do
      [ -z "$tok" ] && continue                            # 공백 전용 줄(후행 개행 등)
      case "$first" in *'<<'*) ;; *) return 1 ;; esac      # heredoc 아닌 멀티라인 = 명령 분리
      [ -n "$extra" ] && return 1                          # 종결자 줄에 토큰이 더 있으면 명령
      case "$tok" in *[!A-Za-z0-9_]*) return 1 ;; esac      # bare word 아님
    done <<EOF
$resid
EOF
  fi
  s=$first           # 첫 줄만 — heredoc 종결자 줄(EOF) 은 위에서 검증 완료
  s=${s%%<<*}        # heredoc 리다이렉션 토큰 절단 (`-F - <<'EOF'` 의 뒷부분)
  # C1: compound — 파싱 시점 staged ≠ 커밋 시점 staged (`git add -A && git commit`)
  case "$s" in *'&&'*|*'||'*|*';'*|*'|'*) return 1 ;; esac
  # 경로로 부른 git(`/usr/bin/git commit`)은 맨 `git commit` 과 같은 형태다 (20261009) — 트리거가 이 표기를 인식하게 된 뒤
  #   여기서만 못 읽으면 문서만 staged 한 커밋이 표기 때문에 보수 판정(작업트리 전체)으로 막힌다. 경로 문자는 화이트리스트.
  tok=${s%%[[:space:]]*}
  case "$tok" in */git) case "$tok" in *[!A-Za-z0-9_./~-]*) ;; *) s="git${s#"$tok"}" ;; esac ;; esac
  # C2+C5: 반드시 `git commit` 으로 시작. env 접두·`git -c ... commit`·다중 명령이 한 번에 배제된다.
  case "$s" in
    'git commit') rest="" ;;
    'git commit '*) rest=${s#git commit } ;;
    *) return 1 ;;
  esac
  # C3+C4+C6: 화이트리스트 플래그만 허용. 값을 받는 플래그는 다음 토큰을 소비한다.
  #   비플래그 토큰(경로 인자)·화이트리스트 밖 `-` 토큰은 전부 보수 판정.
  #   ★ 명령치환은 skip 소비보다 먼저 거부한다 (Phase C Important-2). _strip_quoted_strings 는
  #     `$(`·백틱 포함 인용을 "실제 실행된다 → 판정 보존" 목적으로 **일부러 남기는데**(:654),
  #     `skip=1` 이 그 보존 토큰을 무검사로 삼키면 스트리퍼의 의도가 무력화된다. 실측상 뚫리던 것은
  #     `-m "$(ga)"` 류 **무인자 단일 토큰**뿐이지만(다중 토큰·분리자 포함은 이미 보수),
  #     치환은 커밋 **전에** 실행되므로 그 한 형태로도 "파싱 시점 staged ≠ 커밋 시점 staged" 가 성립한다.
  #     false-block 비용은 `-m "$(cat f)"` 단일 토큰 클래스뿐이라 사실상 0.
  for tok in $rest; do
    case "$tok" in *'$('*|*'`'*) return 1 ;; esac
    if [ "$skip" -eq 1 ]; then skip=0; continue; fi
    case "$tok" in
      -m|--message|-F|--file) skip=1 ;;
      --message=*|--file=*|-q|--quiet|--no-edit) ;;   # --no-edit 는 메시지만 정한다(합치기 커밋의 흔한 꼴)
      *) return 1 ;;
    esac
  done
  return 0
}

# posttool 감사 스코프 (20260718-posttool-audit-silence): 감사는 **방금 일어난 액션의 범위**를 본다 —
#   R-1(commit) = HEAD~1..HEAD(방금 커밋), R-2(pr create) = base...HEAD(PR 범위).
# 왜: working-tree 기준 is_docs_only_change 를 posttool 에 쓰면, 커밋 직후 잔여 dirty 가 거의 항상
#   tracked `.specops/session-progress.md` 뿐이라 .specops/* 면제(#214)에 걸려 **감사가 통째로 침묵**한다
#   (#214 이후 R-1 posttool warn 전 repo 0건의 실물 원인 — pretool block 만 남는 절반 가시성).
#   pretool 을 분리해 두는 이 근거(#214 침묵)는 그대로 유효하다 — 감사는 **이미 일어난** 액션의 범위를 본다.
#   다만 종전 주석이 덧붙인 "pretool 은 액션 前이라 working-tree 가 곧 커밋 범위" 라는 전제는 **틀렸다**:
#   staged 부분집합 커밋에서 working-tree ⊋ 커밋 범위다. pretool 쪽은 is_docs_only_change 가 커밋 명령을
#   받아 _commit_scope_is_staged 로 스코프를 좁혀 해결했다 (20260813-r1-docs-only-scope, 위 :458 참조).
# fail-safe: range diff 실패(최초 커밋 HEAD~1 부재·base 미검출) = 비면제(감사 실행 — 차단 아닌 기록이라
#   과잉 방향이 안전).
is_docs_only_audit_scope() {
  local rule_id="$1" files
  case "$rule_id" in
    R-1) files=$(git -c core.quotePath=false diff HEAD~1..HEAD --name-only --no-renames 2>/dev/null) || files="" ;;
    R-2) local base
         _gov_pr_head_elsewhere "${2:-}" && return 1   # 다른 브랜치의 PR — HEAD 범위로 면제하지 않는다
         base=$(_detect_base_branch) || return 1
         files=$(git -c core.quotePath=false diff "$base"...HEAD --name-only --no-renames 2>/dev/null) ;;
    *) return 1 ;;
  esac
  _files_all_docs "$files"
}

# 감사 스코프의 **커밋 범위 분류** (20260814-friction-scope-posttool).
#
# 왜 별도 함수인가: posttool 은 액션 **후** 발화하므로 `_commit_scope_class`(staged/HEAD 기준)를
#   쓰면 `git diff --cached` 가 비어 'empty' 로 오분류된다. 범위는 is_docs_only_audit_scope 와
#   **동일**해야 한다 — 분류가 면제 클래스와 정의상 일치해야 집계가 의미를 갖기 때문이다(:481 과 같은 이유).
#   is_docs_only_audit_scope 는 boolean 이라 파일 목록을 돌려주지 않아 여기서 다시 캡처한다.
#
# ★ 판정 불가(무출력) ↔ 'empty' 는 **다른 축**이다 (_commit_scope_class 와 동형):
#   전자는 git 판정 실패(HEAD~1 부재·base 미탐지·미지원 rule_id), 후자는 커밋 범위가 실제로 빔.
#   무출력이면 호출부의 조건부 병합이 scope_class 필드를 생략하고 집계가 `판정불가` 로 센다.
#
# ★ posttool 경로에서는 'docs-only' 가 **구조적으로 나오지 않는다** — posttool-governance.sh:78 이
#   is_docs_only_audit_scope 면제 시 기록 자체를 하지 않기 때문이다. 반환값에 'docs-only' 를 남겨 두는
#   것은 함수 계약의 대칭(직접 호출·향후 재사용)을 위해서이지 posttool 집계에 나타나기 때문이 아니다.
_audit_scope_class() {
  local rule_id="${1:-}" files
  case "$rule_id" in
    R-1) files=$(git -c core.quotePath=false diff HEAD~1..HEAD --name-only --no-renames 2>/dev/null) || return 0 ;;
    R-2) local base
         _gov_pr_head_elsewhere "${2:-}" && return 0   # 다른 브랜치의 PR — HEAD 범위로 분류하지 않는다
         base=$(_detect_base_branch) || return 0
         files=$(git -c core.quotePath=false diff "$base"...HEAD --name-only --no-renames 2>/dev/null) || return 0 ;;
    *)   return 0 ;;
  esac
  [ -z "$files" ] && { printf 'empty'; return 0; }
  if _files_all_docs "$files"; then printf 'docs-only'; else printf 'code'; fi
}

# heredoc **본문**을 트리거 검사 입력에서 제거한다 (20260713-heredoc-false-block).
#
# 왜: Bash tool 의 command 는 흔히 멀티라인이고 `grep -E` 는 **줄 단위**로 검사한다 → 문서·테스트에 쓴
#   heredoc 본문의 git 예시가 **실제 명령으로 오인**되어 정직한 작업이 차단됐다(false-block, 실전 적발).
#   주석(`#`)·echo 는 선행자 클래스에 없어 안 걸리는데 heredoc 본문만 걸렸다. false-block 은 BYPASS 남발을
#   유발해 게이트 신호 자체를 희석한다.
# 범위: **입력만 전처리**한다. 트리거 정규식(rules.jsonl · pretool 인라인)은 무변경 — 정규식을 손대면
#   evasion 방어(PR #84·#112)가 흔들린다.
#
# ★ 실행자 판정 (F-3 표면 불변의 핵심): 시작 줄이 셸 실행자(bash·sh·zsh·ksh·dash·eval·exec·source)면
#   본문은 **실제로 셸에 실행되므로 제외하지 않는다**(passthrough). cat·tee·python3 등은 데이터로 보고 제외한다.
#   python3 본문은 셸 명령이 아니다 — 그 안의 subprocess git 호출은 **이미 F-3 wrapper-class**(WON'T-FIX)라
#   제외해도 표면이 넓어지지 않는다. 실측: 이 repo 는 `cat <<` 117건 · `python3 <<` 8건 · `bash <<` **0건**.
# ★ fail-safe (fail-open 아님): 미종료 heredoc · 한 줄 다중 heredoc · delimiter 파싱 불가 · awk 실패 →
#   **원본 반환** = 현재 동작(차단 우세)으로 후퇴. 제거 로직의 버그가 **차단을 뚫는 방향으로 작용하면 안 된다**.
#   애매하면 strip 하지 않는다 (정당한 차단이 뚫리는 것 > false-block).
# 지원 문법: `<<EOF` · `<<'EOF'` · `<<"EOF"` · `<<-EOF`(탭 들여쓰기 종료자). herestring(`<<<`)은 본문이 없어 무시.
# 이식성: POSIX awk 만 사용 (GNU 확장 match() 3인자 금지 — macOS bash 3.2/BSD awk).
_strip_heredoc_bodies() {
  local cmd="$1" out
  # 빠른 경로 — heredoc 연산자가 없으면 **바이트 동일** 반환 (기존 트리거 동작 완전 보존)
  case "$cmd" in
    *'<<'*) ;;
    *) printf '%s' "$cmd"; return 0 ;;
  esac
  out=$(printf '%s\n' "$cmd" | awk '
    BEGIN { inb=0; keep=0; dash=0; delim=""; bail=0; no=0; SQ=sprintf("%c",39); DQ=sprintf("%c",34); BQ=sprintf("%c",96); BS=sprintf("%c",92); q=0; sp=0; cont=""
      # 본문이 **실행되는** 시작 줄인가 (20261118 — 독립 리뷰가 종전 판정을 피하는 12꼴을 재현했다: 경로로 부른 셸 `/bin/bash` ·
      #   붙여 쓴 `sh<<EOF` · 인용한 `"bash"` · 묶은 `(bash)`·`{ bash; }` · `. /dev/stdin` · 변수에 든 명령 `$SHELL`·`$S` ·
      #   줄 연속 뒤의 `<<EOF` · `cat <<EOF | /bin/sh`). 하나라도 맞으면 본문을 지우지 않는다(차단 우세).
      #   SHRE: 셸·실행 낱말 — 앞뒤가 낱말 글자(영숫자·`_`·`.`·`-`)가 아니면 된다. `s.sh`·`bash-guide.md`·`push` 는 낱말이 아니다.
      #     뒤에 `/` 가 오면 경로 마디다(`docs/bash/guide.md`) — 실행자가 아니다(20261123). `/bin/bash` 처럼 앞의 `/` 는 그대로 실행자다.
      #   DOTRE: 명령 자리의 `.`(source). VARRE: 명령 자리의 `$…`(무엇이 실행될지 알 수 없다 — `do`·`then` 뒤 포함).
      #   TRAILRE: `|`·`&&` 로 끝나는 줄 — 본문을 받는 명령이 종료자 뒤에 온다(`cat <<EOF |` ⏎ … ⏎ `sh`).
      SHRE="(^|[^A-Za-z0-9_.-])(bash|sh|zsh|ksh|dash|ash|csh|tcsh|fish|eval|exec|source|xargs)([^A-Za-z0-9_./-]|$)"
      DOTRE="(^|[;&|({" BQ "])[ \t]*[.][ \t]"
      VARRE="(^|[;&|({" BQ "]|(^|[ \t;&|({" BQ "])(do|then|else|time)[ \t])[ \t]*[" DQ SQ "]?[$]"
      TRAILRE="([|]|&&)[ \t]*$"
    }
    # 한 줄을 훑어 **인용·주석 밖의** heredoc 연산자 수를 돌려주고, 첫 연산자의 위치를 oppos 에 둔다 (20261118).
    #   왜: 종전에는 줄에 든 `<<` 글자를 전부 연산자로 셌다 — `echo "<<EOF"` 처럼 인용 안의 글자도 heredoc 시작으로 보아
    #   그 뒤 `EOF` 줄까지를 본문이라며 지웠고, 그 사이의 진짜 `git commit` 이 트리거 검사에서 사라졌다(독립 리뷰 재현 —
    #   코드가 바뀐 저장소에서도 검증 없이 커밋이 열렸다). 주석(`# <<EOF`)도 같다.
    #   인용 상태 q(0 바깥 · 1 작은따옴표 · 2 큰따옴표)는 줄을 넘어 이어진다(여러 줄 문자열). `$(`·`(`·백틱은 새 문맥을
    #   열어 그 안의 `<<` 는 연산자다 — `-m "$(cat <<EOF` 가 이 repo·Claude 의 주력 커밋 꼴이다.
    #   기울기: 헷갈리면 "인용 안"으로 본다 = 본문을 지우지 않는다 = 차단 우세. 이 훑기는 종전보다 지우는 경우를 줄이기만 한다
    #   (한 줄에 진짜 heredoc 하나와 인용 속 `<<` 가 같이 있던 꼴만 새로 지운다 — 종전엔 판정 포기였다).
    #   산술(`$((`·`((`)의 시프트 `<<` 와 파라미터 확장(`${x:-<<EOF}`) 안의 `<<` 는 연산자가 아니다 — 세지 않는다(독립 리뷰:
    #   인용 속 `<<` 와 한 줄에 두면 "연산자 1개"로 세어 본문을 지웠다). `)` 바로 뒤의 `#` 도 주석이다.
    #   알려진 한계: `case x in a)` 의 짝 없는 `)` 는 문맥을 일찍 닫는다 — 그 뒤는 "인용 안"쪽으로 어긋난다(차단 우세).
    #   실행자 판정(아래 keep)을 피해 가는 꼴(`/bin/bash <<EOF`·`sh<<EOF`·`cat <<EOF | sh`)은 이 훑기의 범위가 아니다(F-3 wrapper-class).
    function scan(line,    i, n, ch, nx, nops, j, c, top) {
      n = split(line, A, ""); i = 1; nops = 0; oppos = 0     # 글자 배열로 한 번 쪼갠다 — substr 를 글자마다 부르면 BSD awk 에서 긴 줄이 이차로 느려진다
      while (i <= n) {
        ch = A[i]; nx = (i < n ? A[i + 1] : ""); top = (sp > 0 ? kind[sp] : "")
        if (q == 1) { if (ch == SQ) q = 0; i++; continue }
        if (ch == BS) { i += 2; continue }
        if (ch == "$" && nx == "(") {
          if (i + 2 <= n && A[i + 2] == "(") { stack[++sp] = q; kind[sp] = "a"; q = 0; i += 3; continue }   # $(( 산술
          stack[++sp] = q; kind[sp] = "p"; q = 0; i += 2; continue
        }
        if (ch == "$" && nx == "{") { stack[++sp] = q; kind[sp] = "c"; q = 0; i += 2; continue }             # ${ 파라미터 확장
        if (ch == BQ) { if (top == "b") q = stack[sp--]; else { stack[++sp] = q; kind[sp] = "b"; q = 0 } i++; continue }
        if (q == 2) { if (ch == DQ) q = 0; i++; continue }
        if (top == "c" && ch == "}") { q = stack[sp--]; i++; continue }
        if (ch == "#" && top != "c" && top != "a" && (i == 1 || index(" \t;&|()", A[i - 1]) > 0)) break
        if (ch == SQ) {
          if (i > 1 && A[i - 1] == "$") {       # $ 작은따옴표(ANSI-C) — 안의 역슬래시 이스케이프를 알고 건너뛴다
            j = i + 1
            while (j <= n && A[j] != SQ) { if (A[j] == BS) j++; j++ }
            if (j > n) { bail = 1; return 0 }   # 줄 안에서 닫히지 않으면 판정 포기(원본)
            i = j + 1; continue
          }
          q = 1; i++; continue
        }
        if (ch == DQ) { q = 2; i++; continue }
        if (ch == "(") {
          if (nx == "(" && top != "a") { stack[++sp] = 0; kind[sp] = "a"; i += 2; continue }                 # (( 산술
          stack[++sp] = 0; kind[sp] = "p"; i++; continue
        }
        if (ch == ")") {
          if (top == "a" && nx == ")") { q = stack[sp--]; i += 2; continue }
          if (top == "p") q = stack[sp--]
          i++; continue
        }
        if (ch == "<" && nx == "<") {
          if (top == "a" || top == "c") { i += 2; continue }      # 산술의 시프트 · 파라미터 확장 안의 글자 — 연산자가 아니다
          if (i + 2 <= n && A[i + 2] == "<") { i += 3; continue } # herestring
          nops++; if (nops == 1) oppos = i
          j = i + 2; if (j <= n && A[j] == "-") j++
          while (j <= n && (A[j] == " " || A[j] == "\t")) j++
          c = (j <= n ? A[j] : "")
          if (c == SQ || c == DQ) { j++; while (j <= n && A[j] != c) j++; if (j > n) { bail = 1; return 0 } j++ }
          else { if (c == BS) j++; while (j <= n && A[j] ~ /[A-Za-z0-9_]/) j++ }
          i = j; continue
        }
        i++
      }
      return nops
    }
    { orig[NR]=$0
      if (bail) next
      if (inb) {                      # heredoc 본문 안
        t=$0
        if (dash) sub(/^\t+/,"",t)    # <<- 는 종료자의 선행 탭 허용
        if (t==delim) {               # 종료자 줄은 유지
          if (subst) for (k=1; k<=nb; k++) out[++no]=body[k]   # 명령 치환이 든 본문 → 통째로 되살린다(아래)
          inb=0; nb=0; out[++no]=$0; next
        }
        if (keep) { out[++no]=$0; next }   # 실행자 본문 = 실제 실행 → 유지
        # 따옴표 없는 구분자의 본문은 $(…)·백틱이 실행된다 (20261123) — 치환은 여러 줄에 걸칠 수 있으므로(`$(true` ⏎ `git commit …` ⏎ `)`)
        #   하나라도 보이면 본문 전체를 남긴다(차단 우세). 인용 구분자(<<\047EOF\047)의 본문은 데이터라 그대로 지운다.
        body[++nb]=$0
        if (!quoted && (index($0, "$(") || index($0, BQ))) subst=1
        next                          # 데이터 본문 → 제거(종료자에서 subst 면 되살림)
      }
      out[++no]=$0                    # 시작 줄은 항상 유지 (같은 줄의 `; git commit` 을 잡기 위해)
      ctx=(cont=="" ? $0 : cont " " $0)   # 줄 연속(끝의 역슬래시)으로 이어진 앞 줄까지 — `bash \` ⏎ `<<EOF`
      if (substr($0,length($0),1)==BS) cont=substr(ctx,1,length(ctx)-1); else cont=""
      nops=scan($0)                   # 인용·주석 밖의 연산자만 센다 — herestring(<<<)은 세지 않는다
      if (bail) next
      if (nops==0) next
      if (nops>1) { bail=1; next }    # 한 줄 다중 heredoc → 판정 포기(원본)
      probe=substr($0,oppos)          # 첫(유일한) 연산자부터 — 아래 구분자 파싱은 종전 그대로
      if (!match(probe,/<<-?[ \t]*/)) { bail=1; next }
      dash=(substr(probe,RSTART+2,1)=="-")
      rest=substr(probe,RSTART+RLENGTH)
      dq1=substr(rest,1,1)             # scan() 의 인용 상태 q 와 이름이 겹치지 않게
      if (dq1==SQ || dq1==DQ) {           # <<EOF 의 인용형: <<\047EOF\047 · <<"EOF"
        r2=substr(rest,2); p=index(r2,dq1)
        if (p<2) { bail=1; next }
        delim=substr(r2,1,p-1); after=substr(r2,p+1,1); quoted=1
      } else if (match(rest,/^[A-Za-z_][A-Za-z0-9_]*/)) {
        delim=substr(rest,RSTART,RLENGTH); after=substr(rest,RSTART+RLENGTH,1); quoted=0
      } else { bail=1; next }         # delimiter 파싱 불가 → 판정 포기(원본)
      # 구분자 낱말이 여기서 끝나야 한다 (20261123) — bash 는 `E"O"F`·`EOF"x"` 를 따옴표를 뗀 한 낱말로 읽는데
      #   위 파싱은 앞 조각만 잡아(`E`) 엉뚱한 줄을 종료자로 보고 그 뒤의 진짜 커밋을 본문으로 지웠다(재현). 모르면 판정 포기.
      if (after!="" && index(" \t;&|<>()", after)==0) { bail=1; next }
      # 실행자 판정 — 시작 줄(과 줄 연속으로 이어진 앞 줄)을 BEGIN 의 네 판정으로 본다.
      #   남는 표면: 본문을 파일로 쓴 뒤 그 파일을 실행하는 꼴(`cat > s.sh <<EOF` … `bash s.sh`)과 python 등 다른 언어 본문의
      #   subprocess 는 여기서 보지 않는다(F-3 wrapper-class — 파일·다른 언어를 거친 실행).
      keep=(ctx ~ SHRE || ctx ~ DOTRE || ctx ~ VARRE || $0 ~ TRAILRE) ? 1 : 0
      inb=1; nb=0; subst=0
    }
    END {
      if (bail || inb) { for(i=1;i<=NR;i++) print orig[i] }   # 미종료·판정 포기 → 원본 (fail-safe)
      else { for(i=1;i<=no;i++) print out[i] }
    }
  ' 2>/dev/null) || { printf '%s' "$cmd"; return 0; }   # awk 실패 → 원본 (fail-safe)
  [ -n "$out" ] || { printf '%s' "$cmd"; return 0; }    # 빈 출력(비정상) → 원본 (fail-safe)
  printf '%s' "$out"
}

# 인용 문자열 리터럴 본문을 트리거 검사 입력에서 제거한다 (20260717-quoted-falseblock).
#
# 왜: printf/echo 인자 등 **인용 문자열 안의 프로즈**("배포 후 (git commit 으로 기록)"·"build | git commit")에
#   든 셸 메타문자 선행자((·|)가 트리거와 오매칭 → 정직한 문서·코드 텍스트 작성이 차단됐다
#   (dogfood 20260717 test2 모델 backlog "R-1 블록주석 내부 오검출" — probe 로 실재 확정. heredoc 경로는
#   _strip_heredoc_bodies 가 이미 처리, 인라인 인용 인자가 잔여 표면이었다).
# 안전 불변식 (차단 우세 — heredoc strip 과 동일 철학):
#   - 싱글쿼트 본문: bash 가 절대 실행하지 않음 → 무조건 제거. eval/sh -c '...' wrapper 는 오늘도
#     트리거 미매칭(선행자 ' 는 클래스 밖 — F-3 WON'T-FIX 클래스)이라 제거해도 표면 불변.
#   - 더블쿼트 본문: $( ) 또는 백틱 포함 시 **실제 실행됨** → 그 문자열은 제거하지 않고 보존(deny 보존).
#   - 백슬래시: bash 인용 의미대로 처리(다음 1문자 verbatim — \" 가 인용 경계를 못 닫게). blanket-bail 로
#     하면 printf "%s\n" 류(실전 false-block 의 주 형태)가 전부 bail 돼 본 fix 가 무력화된다.
#   - bail(원본 반환): $'...' ANSI-C 인용 · 미종결 인용 · awk 실패 — 파싱 애매 시 현재
#     동작(차단 우세)으로 후퇴. 제거 로직 버그가 차단을 뚫는 방향으로 작용하면 안 된다.
# 이식성: POSIX awk (\x 이스케이프 금지 — SQ/DQ/BT 는 sprintf("%c",N), heredoc strip 선례).
_strip_quoted_strings() {
  local cmd="$1" out
  case "$cmd" in
    *"'"*|*'"'*) ;;
    *) printf '%s' "$cmd"; return 0 ;;   # 빠른 경로 — 인용 없음 = 바이트 동일
  esac
  out=$(printf '%s\n' "$cmd" | awk '
    BEGIN { SQ=sprintf("%c",39); DQ=sprintf("%c",34); BT=sprintf("%c",96); BS=sprintf("%c",92) }
    { lines[NR]=$0 }
    END {
      buf=""
      for(i=1;i<=NR;i++) buf = buf lines[i] (i<NR ? "\n" : "")
      if (index(buf, "$" SQ) > 0) { printf "%s", buf; exit }   # $\047...\047 ANSI-C → bail
      out=""; mode=0; dbuf=""; n=length(buf)
      for(i=1;i<=n;i++){
        ch=substr(buf,i,1)
        if(mode==0){
          if(ch==BS){ out=out ch; i++; if(i<=n) out=out substr(buf,i,1) }   # \x → 2문자 verbatim
          else if(ch=="#" && (i==1 || index(" \t\n;&|()", substr(buf,i-1,1))>0)){
            # 낱말 머리의 # = 주석 — 줄 끝까지 그대로 옮기고 그 안의 따옴표는 인용으로 세지 않는다 (20261114).
            #   종전엔 주석의 \047 가 인용을 열고 다른 주석의 \047 가 닫아, 사이의 실명령이 "인용 본문"으로 지워졌다
            #   (# don\047t … git commit … # it\047s → 트리거에서 사라짐). 주석 글자는 지우지 않는다 — 지우는 쪽은
            #   잘못 짚었을 때 실명령을 숨기지만, 남기는 쪽은 차단 우세다. 낱말 중간의 #(${x#y}·$#·a#b)는 주석이 아니다.
            while(i<=n && substr(buf,i,1)!="\n"){ out=out substr(buf,i,1); i++ }
            if(i<=n) out=out "\n"
          }
          else if(ch==SQ){mode=1; out=out ch}
          else if(ch==DQ){mode=2; dbuf=""; out=out ch}
          else out=out ch
        } else if(mode==1){                       # 싱글쿼트 본문 — 제거 (bash: 내부 이스케이프 없음)
          if(ch==SQ){mode=0; out=out ch}
        } else {                                  # 더블쿼트 본문
          if(ch==BS){ dbuf=dbuf ch; i++; if(i<=n) dbuf=dbuf substr(buf,i,1) }   # \" 경계 오닫힘 방지
          else if(ch==DQ){
            mode=0
            if(index(dbuf,"$(")>0 || index(dbuf,BT)>0) out=out dbuf   # 실행 가능 → 보존
            out=out ch
          } else dbuf=dbuf ch
        }
      }
      if(mode!=0){ printf "%s", buf; exit }       # 미종결 인용 → 원본 (fail-safe)
      printf "%s", out
    }
  ' 2>/dev/null) || { printf '%s' "$cmd"; return 0; }
  [ -n "$out" ] || { printf '%s' "$cmd"; return 0; }
  printf '%s' "$out"
}

# transcript JSONL 에서 최근 N 개 tool_use 이벤트를 추출
# 출력: JSONL, 각 줄 { "index": <0-based>, "tool_name": "...", "input": {...} }
#   index = 필터된 tool_use 이벤트 배열의 0-based 위치 (raw JSONL line 아님)
# NOTE: --slurp 로 JSONL 전체 메모리 로드. v0.1 transcript 크기 (≤1MB 가정) 에서 허용.
# 대형 세션은 `jq -cs '.[-N:]'` → head-cut 선처리 고려 (후속 과제).
# usage: read_recent_tool_events <transcript_path> <max_count>
read_recent_tool_events() {
  local transcript="$1"
  local max="${2:-20}"
  [ -f "$transcript" ] || return 0
  jq -c --slurp --argjson max "$max" '
    [ .[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | { tool_name: .name, input: .input } ]
    | to_entries
    | map({ index: .key, tool_name: .value.tool_name, input: .value.input })
    | .[-$max:][]?
  ' "$transcript"
}

# .specops 가 symlink 면 비정상(악성 repo clone 시 외부 dir 로 write-through path-escape) — 쓰기 거부.
# fail-safe: symlink 면 1(거부), 정상 dir·부재(곧 mkdir)면 0.
_specops_dir_safe() { [ ! -L ".specops" ]; }

# per-FID 디렉토리 symlink 거부 (빈 fid → 무검사 통과). detect_fid 1차 차단 위 defense-in-depth.
_specops_fid_dir_safe() { [ -z "${1:-}" ] || [ ! -L ".specops/$1" ]; }

# friction-log append. FID 우선 fallback 전역.
# usage: log_friction <fid_or_empty> <rule_id> <principle> <evidence_snippet> <transcript_offset> [scope_class]
#   6번째 인자는 **선택**이다 (20260813-friction-staged-record) — 기존 5-인자 호출부는 무수정으로
#   종전과 byte-identical 한 레코드를 낸다(빈 값이면 필드 자체를 생략, AC-6·AC-7).
log_friction() {
  local fid="$1" rule_id="$2" principle="$3" snippet="$4" offset="$5" scope_class="${6:-}"
  _specops_dir_safe || { echo "log_friction: .specops 가 symlink — 쓰기 거부(path-escape 차단)" >&2; return 1; }
  if [ -n "$fid" ] && ! grep -Eq '^[0-9]{8}-[a-z0-9-]+$' <<< "$fid"; then
    echo "log_friction: invalid fid format" >&2
    return 1
  fi
  _specops_fid_dir_safe "$fid" || { echo "log_friction: .specops/$fid 가 symlink — 거부" >&2; return 1; }
  local target
  if [ -n "$fid" ]; then
    mkdir -p ".specops/$fid"
    target=".specops/$fid/friction-log.jsonl"
  else
    mkdir -p ".specops"
    target=".specops/friction-log.jsonl"
  fi
  # 파일 symlink 가드: 디렉토리(_specops_fid_dir_safe)는 통과해도 friction-log.jsonl
  # *파일* 자체가 symlink 면 >> 가 따라가 외부 path 누출 — append 전 차단.
  [ ! -L "$target" ] || { echo "log_friction: $target 가 symlink — 거부" >&2; return 1; }
  local ts
  ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  local fid_json
  if [ -n "$fid" ]; then
    fid_json="\"$fid\""
  else
    fid_json="null"
  fi
  local safe_snippet
  safe_snippet=$(printf '%s' "$snippet" | cut -c1-200)
  # dedup: 같은 rule_id + evidence_snippet 조합이 이미 존재하면 skip (stop hook 중복 실행 방지)
  if [ -f "$target" ] && jq -e --arg r "$rule_id" --arg s "$safe_snippet" \
       'select(.rule_id == $r and .evidence_snippet == $s)' "$target" >/dev/null 2>&1; then
    return 0
  fi
  jq -nc \
    --arg ts "$ts" \
    --argjson fid "$fid_json" \
    --arg rule_id "$rule_id" \
    --argjson principle "$principle" \
    --arg snippet "$safe_snippet" \
    --argjson offset "$offset" \
    --arg sc "$scope_class" \
    '{ ts: $ts, fid: $fid, rule_id: $rule_id, principle: $principle, severity: "warn", evidence_snippet: $snippet, transcript_offset: $offset }
     + (if $sc == "" then {} else {scope_class:$sc} end)' \
    >> "$target"
}

# log_friction 의 severity 파라미터화 변형 (기존 log_friction 무변경 — append).
# usage: log_friction_sev <fid> <rule_id> <principle> <snippet> <offset> <severity> [scope_class]
#   7번째 인자는 **선택** (20260813-friction-staged-record) — 빈 값이면 필드를 생략한다(AC-6).
log_friction_sev() {
  local fid="$1" rule_id="$2" principle="$3" snippet="$4" offset="$5" severity="${6:-warn}" scope_class="${7:-}"
  _specops_dir_safe || { echo "log_friction_sev: .specops 가 symlink — 쓰기 거부(path-escape 차단)" >&2; return 1; }
  [ -n "$fid" ] || return 0
  if ! grep -Eq '^[0-9]{8}-[a-z0-9-]+$' <<< "$fid"; then
    echo "log_friction_sev: invalid fid format" >&2; return 1
  fi
  _specops_fid_dir_safe "$fid" || { echo "log_friction_sev: .specops/$fid 가 symlink — 거부" >&2; return 1; }
  local target=".specops/$fid/friction-log.jsonl"
  mkdir -p ".specops/$fid" 2>/dev/null || return 0
  # 파일 symlink 가드 (log_friction 과 대칭) — friction-log.jsonl 파일 symlink 추종 차단.
  [ ! -L "$target" ] || { echo "log_friction_sev: $target 가 symlink — 거부" >&2; return 1; }
  local ts; ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  local fid_json; fid_json=$(printf '%s' "$fid" | jq -R .)
  local safe_snippet; safe_snippet=$(printf '%s' "$snippet" | cut -c1-200)
  # dedup 비대칭(의도): block 항목끼리만 비교 — 기존 warn 줄(log_friction, severity 무시)과 공존 허용.
  # 정상 흐름(pretool deny → posttool 미실행 / bypass → block 미기록)에선 동일 snippet 에 둘이 안 생긴다.
  # 집계 로직이 severity 별 카운트 시 엣지에서 동일 snippet 이중계상 가능 — block 강제 기록 우선.
  if [ -f "$target" ] && jq -e --arg r "$rule_id" --arg s "$safe_snippet" \
       'select(.rule_id == $r and .evidence_snippet == $s and .severity == "block")' "$target" >/dev/null 2>&1; then
    return 0
  fi
  jq -nc --arg ts "$ts" --argjson fid "$fid_json" --arg rule_id "$rule_id" \
    --argjson principle "$principle" --arg snippet "$safe_snippet" \
    --argjson offset "$offset" --arg sev "$severity" --arg sc "$scope_class" \
    '{ ts:$ts, fid:$fid, rule_id:$rule_id, principle:$principle, severity:$sev,
       evidence_snippet:$snippet, transcript_offset:$offset }
     + (if $sc == "" then {} else {scope_class:$sc} end)' \
    >> "$target"
}

# rules.jsonl 에서 matcher + enabled:true 룰만 반환
# usage: load_rules <rules_path> <matcher>
load_rules() {
  local rules_path="$1" matcher="$2"
  [ -f "$rules_path" ] || return 0
  jq -c --arg m "$matcher" 'select(.enabled == true and .matcher == $m)' "$rules_path"
}

# lookback 룰 매처. trigger 일치 + negative_skill_pattern 이 직전 N 이벤트에 없으면 매칭.
# usage: apply_lookback_rule <rule_json> <transcript> <tool_name> <tool_command>
# 출력: 매칭 시 JSON { rule_id, evidence_snippet, offset }, 미매칭 시 빈 문자열
apply_lookback_rule() {
  local rule="$1" transcript="$2" tool_name="$3" tool_cmd="$4"
  local rule_id trigger_tool trigger_pattern lookback neg_pattern
  rule_id=$(echo "$rule" | jq -r '.id')
  trigger_tool=$(echo "$rule" | jq -r '.trigger_tool')
  [ "$tool_name" = "$trigger_tool" ] || return 0
  trigger_pattern=$(echo "$rule" | jq -r '.trigger_pattern')
  # heredoc 본문 제거 후 검사 (AC-7) — 정규식은 무변경, **입력만** 전처리한다.
  #   $tool_cmd 원본은 보존한다: 아래 evidence_snippet 은 모델이 실제로 낸 명령 전문을 남겨야 감사 가치가 있다.
  local _scan_cmd
  _scan_cmd=$(_trigger_scan_text "$(_strip_heredoc_bodies "$tool_cmd")")
  grep -Eq "$trigger_pattern" <<< "$_scan_cmd" || return 0
  lookback=$(echo "$rule" | jq -r '.negative_lookback // 20')
  neg_pattern=$(echo "$rule" | jq -r '.negative_skill_pattern')
  # ★ 실행-근거 gate (20260713-verify-exec-gate): transcript 를 읽을 수 있으면, 어느 자기보고 신호가
  #   발화하든 실제 실행 증거를 요구한다. 자기보고 3경로(session-progress /verify PASS · evidence stamp ·
  #   Skill 호출)는 전부 **모델이 쓰는 것**이라, 검증했다고 착각한 모델이 선의로 게이트를 연다.
  #   #138 staleness 와 직교: staleness 는 "verify 가 충분히 최신인가", 본 gate 는 "verify 가 실제로 돌았나".
  #   ★ emit 은 기존 경로로 흘려보낸다(early-return 금지) — offset 계산을 선점하면 T6.e/f 회귀.
  # ★ detect_fid 는 아래에서 최대 2회 더 쓰인다(R-1 receipt 창·자기보고 면제). 훅 경로라
  #   지연이 체감에 직결돼(NFR-3) **1회만 부르고 재사용**한다 — 20260809 리뷰 지적.
  local _exec_rc _efid
  transcript=$(_gov_slim "$transcript")   # 아래 판정·진단이 모두 이 파일을 읽는다(못 만들면 원본)
  _efid=$(detect_fid 2>/dev/null || echo "")
  _verify_exec_evidence "$transcript" "${_efid:+.specops/$_efid}"; _exec_rc=$?

  # ★ 이동한 커밋 (20261109-verify-moved-commit · 11회차 E-8): 명령이 다른 작업 트리로 옮겨 커밋하면(`cd W && git commit` 등)
  #   이 아래의 면제 근거 — receipt·검증 판정(STALE 대조)·진행 기록·Skill 호출 — 가 전부 **프로젝트 폴더의 기록**이다.
  #   그 기록은 옮겨 간 곳의 변경을 검증한 것이 아니라서, 메인이 PASS 면 검증 안 된 worktree 코드가 열렸다(7형태 재현).
  #   문서 면제를 거두는 판정기(_gov_cmd_moves_elsewhere — 확인 못 하는 위치는 옮긴 것으로 본다)를 그대로 쓴다:
  #   명령 글자로 "안전한 이동" 을 따로 가려내는 설계는 이 저장소가 두 번 샜다. 정직한 길은 셸을 그 폴더로 옮긴 뒤 맨 커밋이다.
  #   R-1 한정 — `gh pr create` 는 base...HEAD 를 보므로 별도 검토가 필요하다(이 변경의 범위 밖).
  if [ "$rule_id" = "R-1" ] && _gov_cmd_moves_elsewhere "$tool_cmd"; then
    _emit_violation "$rule_id" "$tool_cmd" \
      "$(_violation_offset "$transcript" "$trigger_tool" "$trigger_pattern")" \
      "moved" "$(_cause_anchor "$_efid")" "n/a"
    return 0
  fi

  # ★ R-1 implement 창: task receipt 필수 (Wave A — downstream-dogfood 병렬 wave BYPASS 관성 제거)
  #   tasks.md 존재 ∧ verify 미완료(_receipt_window_open) = implement 창.
  #   창 조건은 20260910 에 `evidence.md 부재` 에서 바뀌었다 — 그 파일은 /verify 전용이 아니라
  #   구현 중 태스크도 쓰므로, 먼저 쓴 태스크가 남은 태스크의 탈출구를 스스로 닫았다.
  #   FID 전체 VERIFY: PASS·실행증거 fallthrough 폐지는 그대로다(bffe021 의도 보존).
  #   유효 receipt(staged⊆outputs·tree 신선·test_command hash)만 면제. T# 없음·부재·무효 → deny.
  #   verify 유효 PASS 이후(창 닫힘)는 아래 자기보고/Skill lookback. R-2 는 receipt 로 열지 않는다.
  if [ "$rule_id" = "R-1" ]; then
    local _rfid _rtask _rrc
    _rfid="$_efid"          # 위에서 1회 구한 값 재사용 (detect_fid 중복 호출 제거)
    # ★ quick 구조(명세 없음 — 20261010-quick-fix-path)는 verify 상태와 무관하게 이 가지를 탄다. 창 조건만 보면
    #   quick FID 도 러너가 PASS 를 내는 순간 창이 닫혀, 범위·리뷰 판정(check-task-receipt 의 quick 절)이 불리지 않은 채
    #   아래 자기보고 면제로 열렸다(코드 리뷰 실측). 정식 FID(명세 있음)의 창 조건은 그대로다.
    if [ -n "$_rfid" ] && [ -f ".specops/$_rfid/tasks.md" ] && { _quick_structure "$_rfid" || _receipt_window_open "$_rfid"; }; then
      _rtask=$(_infer_commit_task "$tool_cmd")
      _rrc=2
      if [ -n "$_rtask" ] && [ -f "$_CHECK_TASK_RECEIPT_SH" ]; then
        # 커밋 뒤 감사(posttool)는 스테이징이 비어 있다 — 종전 그대로 물으면 정상 태스크 커밋마다 "무효" 가 되어 거짓 경고가 쌓였다
        #   (20270102 하류 실측). 방금 커밋된 파일로 묻는다. quick 구조는 _quick_commit_sealed 가 이미 본다.
        if [ "${_GOV_AFTER_COMMIT:-0}" = 1 ] && ! _quick_structure "$_rfid"; then
          bash "$_CHECK_TASK_RECEIPT_SH" "$_rfid" "$_rtask" --committed >/dev/null 2>&1
        else
          bash "$_CHECK_TASK_RECEIPT_SH" "$_rfid" "$_rtask" >/dev/null 2>&1
        fi
        _rrc=$?
      fi
      # quick 구조의 커밋은 스테이징된 것만 커밋하는 명령이어야 한다 — 판정기는 스테이징을 보는데 `-a`·경로 인자는
      #   그 밖의 변경을 함께 커밋한다(코드 리뷰 실측). 정식 FID 는 종전 그대로다(새 return 을 두지 않고 rc 로 흘린다).
      if [ "$_rrc" -eq 0 ] && _quick_structure "$_rfid"; then
        _commit_scope_is_staged "$tool_cmd" || _rrc=5
      fi
      if [ "$_rrc" -eq 0 ]; then
        return 0
      fi
      # 창은 열렸는데 receipt 가 없거나(T# 미기재·파일 부재) 무효다. rc 의미는 check-task-receipt.sh:
      #   2 = receipt 파일 부재(또는 인자 부적합) · 1 = 파일은 있으나 무효(verdict·staged·tree).
      #   초기값 _rrc=2 라 T# 미기재도 여기로 떨어진다 — 없는 receipt 를 "무효" 라 부르면
      #   pretool 이 "staged 를 확인하라" 고 오안내한다(축 B 가 다시 거짓말하는 경로).
      local _cr
      _cr=$(_receipt_cause "$_rrc" "$tool_cmd" "$_rtask" "$_rfid" 2>/dev/null) || _cr="open-missing"
      _emit_violation "$rule_id" "$tool_cmd" \
        "$(_violation_offset "$transcript" "$trigger_tool" "$trigger_pattern")" \
        "$(_exec_cause "$_exec_rc")" \
        "$(_cause_anchor "$_rfid")" "$_cr"
      return 0
    fi
  fi

  # ★ 검증 이후 코드 변경 (20261009): 판정 SoT(verification-state)가 STALE 이면 자기보고로 열지 않는다.
  #   무효화는 transcript 의 Edit/Write 이벤트로만 봤다($lastedit) — `sed -i`·`echo >`·포매터·코드 생성기·
  #   서브에이전트의 수정은 그 이벤트가 없어, SoT 가 STALE 이라 답하는데도 진행 기록 한 줄로 커밋이 열렸다.
  #   R-1 한정: R-2 는 커밋 범위를 보고, 그 커밋들은 이 줄을 지나야 만들어진다. 상태 기록이 없는 FID 는 종전대로다.
  if [ "$rule_id" = "R-1" ] && [ -n "$_efid" ]; then
    _vs_verdict_cached "$_efid" >/dev/null 2>&1 || true
    if [ "${_VS_VERDICT_CACHE_FID:-}" = "$_efid" ] && [ "${_VS_VERDICT_CACHE:-}" = "STALE" ] \
       && _vs_stale_blocks "$_efid" "$tool_cmd"; then
      _emit_violation "$rule_id" "$tool_cmd" \
        "$(_violation_offset "$transcript" "$trigger_tool" "$trigger_pattern")" \
        "vstale" "$(_cause_anchor "$_efid")" "closed-verified"
      return 0
    fi
  fi

  # rc=0(실행증거 있음)·rc=2(판정 불가 — fail-open) 일 때만 자기보고 면제를 인정한다.
  # F-1(5c): session-progress verify 우선 — transcript lookback false-block 회피
  if [ "$_exec_rc" -ne 1 ]; then
    local _fid
    _fid="$_efid"           # 위에서 1회 구한 값 재사용 (detect_fid 중복 호출 제거)
    if [ -n "$_fid" ]; then
      _verify_passed_in_progress "$_fid"; local _vp=$?
      if [ "$_vp" -eq 0 ]; then
        return 0   # 유효 → 면제
      fi
      if [ "$_vp" -eq 1 ] && _verify_evidence_stamp "$_fid"; then
        return 0   # inconclusive(verify 줄 부재) + evidence stamp → 면제
      fi
      # _vp=2 (affirmative-stale) → stamp 무시, 차단 진행 (T39/spec L21 보존)
    fi
  fi
  local found=""
  if [ "$_exec_rc" -ne 1 ]; then
    found=$(read_recent_tool_events "$transcript" "$lookback" \
      | jq -c --arg p "$neg_pattern" 'select(.tool_name == "Skill" and (.input.skill // "" | test($p)))' \
      | head -1)
  fi
  if [ -z "$found" ]; then
    # offset = triggering Bash tool_use 이벤트의 transcript 라인 번호 (0-based). _violation_offset 이
    #   두 emit 경로의 공통 구현이다 — PostToolUse 는 triggering 이벤트 직후 발화하므로 마지막 매칭.
    # receipt 축: R-2 는 그 경로 자체가 없다(n/a). R-1 도 **FID·tasks.md 가 없으면 n/a** 다 —
    #   창이 "닫힌" 게 아니라 애초에 receipt 경로가 성립하지 않는다. 여기서 closed-verified 를
    #   찍으면 "② 앵커가 없습니다" 와 "verify 가 이미 유효 PASS 이므로" 가 동시에 나온다(모순).
    #   closed-verified 는 창 판정이 실제로 닫힘을 돌려준 경우로 한정한다.
    local _cr2="n/a"
    if [ "$rule_id" = "R-1" ] && [ -n "$_efid" ] && [ -f ".specops/$_efid/tasks.md" ]; then
      _receipt_window_open "$_efid" || _cr2="closed-verified"
    fi
    _emit_violation "$rule_id" "$tool_cmd" \
      "$(_violation_offset "$transcript" "$trigger_tool" "$trigger_pattern")" \
      "$(_exec_cause "$_exec_rc")" \
      "$(_cause_anchor "$_efid")" "$_cr2"
  fi
}

# ── receipt 창 판정 (20260910-receipt-window-close) ──────────────────────────
# 창 = "verify 가 아직 유효 PASS 에 도달하지 않은 구간". 종전엔 `evidence.md 부재` 였는데,
#   그 파일은 /verify 전용이 아니다 — 구현 중 실험 태스크가 쓰면 남은 태스크의 receipt 경로가
#   스스로 닫혔다(20260910 실측: T4 가 14:39 작성 → T5·T6 커밋이 전 경로 폐쇄 → BYPASS 2건).
# STALE 을 창에서 **제외**한다: 17f8617(20260828)이 "verify PASS 후 코드 수정은 차단하고
#   그렇게 말한다" 를 계약으로 세웠고, 여기서 열면 receipt 가 그 계약의 우회로가 된다.
# 반환: 0=열림(NOT_RUN|PARTIAL|FAIL) · 1=닫힘(PASS|STALE|WAIVED·판정불가 — 보수)
# 부수효과: $_VS_VERDICT_CACHE(+_FID)를 채워 같은 호출의 _verify_evidence_stamp 가 재사용한다(FR-7).
#   NFR-6: verdict/tree_hash 판정을 여기 복제하지 않는다 — verification-state.sh 가 SoT.
# 배치 메모: 이 블록이 apply_lookback_rule **뒤**에 있는 것은 mutation-equivalent.conf 가 절대 줄번호 키였던 때의
#   제약이다. 20261010 부터 키가 함수+줄 원문이라 옮겨도 등가 제외가 어긋나지 않는다(위치는 그대로 뒀다).
_receipt_window_open() {
  local fid="$1" verdict
  [ -n "$fid" ] || return 1
  _vs_verdict_cached "$fid" >/dev/null || return 1; verdict=${_VS_VERDICT_CACHE:-}
  case "$verdict" in
    NOT_RUN|PARTIAL|FAIL) return 0 ;;
    *) return 1 ;;
  esac
}

# verify 판정 조회 1회 캐시 (FR-7). 훅 hot path 에서 vs::current 가 두 번 도는 것을 막는다 —
#   그 명령은 verdict=PASS 경로에서 write-tree 를 돌려 ~109 ms(실측), state 부재면 ~6.3 ms.
#   FID 를 함께 태그한다: 같은 프로세스에서 다른 FID 를 조회했을 때 잔여값이 새면 안 된다.
#   NFR-6: verdict/tree_hash/WAIVED 만료 규칙을 여기 복제하지 않는다 — verification-state.sh 가 SoT.
#   호출 실패·빈 출력은 rc=1 로 돌려보내 호출측이 보수(닫힘) 판정하게 한다.
_vs_verdict_cached() {
  local fid="$1" verdict
  [ -n "$fid" ] || return 1
  if [ -n "${_VS_VERDICT_CACHE:-}" ] && [ "${_VS_VERDICT_CACHE_FID:-}" = "$fid" ]; then
    printf '%s' "$_VS_VERDICT_CACHE"; return 0
  fi
  [ -f "$_VERIFICATION_STATE_SH" ] || return 1
  verdict=$(SPECOPS_ROOT=".specops" bash "$_VERIFICATION_STATE_SH" current "$fid" 2>/dev/null) || return 1
  [ -n "$verdict" ] || return 1
  _VS_VERDICT_CACHE="$verdict"; _VS_VERDICT_CACHE_FID="$fid"
  printf '%s' "$verdict"
}

# 위반 이벤트의 transcript 줄번호(0-based). 두 emit 경로가 같은 jq 를 복제하고 있었다 — 통일한다.
_violation_offset() {
  local transcript="$1" trigger_tool="$2" trigger_pattern="$3" offset
  offset=$(jq -n --arg t "$trigger_tool" --arg pat "$trigger_pattern" '
    [inputs] as $all
    | ([ $all | to_entries[]
         | select(.value.type == "assistant")
         | select([.value.message.content[]? | select(.type == "tool_use" and .name == $t and ((.input.command // "") | test($pat)))] | any)
         | .key ] | last) // ($all | length)
  ' "$transcript" 2>/dev/null)
  [ -z "$offset" ] && offset=0
  printf '%s' "$offset"
}

# ② 앵커 축 진단 — 판정과 같은 함수를 부른다(사본 0). 판정에 관여하지 않는다.
#   _verify_passed_in_progress: 0=유효 · 1=verify 줄 부재(inconclusive) · 2=affirmative-stale
_cause_anchor() {
  local fid="$1"
  [ -n "$fid" ] || { printf 'no-fid'; return 0; }
  _verify_passed_in_progress "$fid"
  case $? in
    0) printf 'ok' ;;
    2) printf 'stale' ;;
    *) if _verify_evidence_stamp "$fid"; then printf 'ok'; else printf 'missing'; fi ;;
  esac
}

# 위반 emit — 기존 3필드 + cause 진단 3축. cause 는 **진단 전용**이라 allow/deny 를 바꾸지 않는다.
#   exec 은 ok|missing 2값만 낸다: stale 승격은 pretool 이 이미 호출하는 _verify_stale_cause 로
#   병합한다(그 함수는 20,109줄 transcript 에서 391 ms — 여기서 또 부르면 전수 스캔이 2회다).
_emit_violation() {
  local rule_id="$1" snippet="$2" offset="$3" c_exec="$4" c_anchor="$5" c_receipt="$6"
  jq -nc --arg id "$rule_id" --arg snippet "$snippet" --argjson offset "$offset" \
    --arg ce "$c_exec" --arg ca "$c_anchor" --arg cr "$c_receipt" \
    '{ rule_id: $id, evidence_snippet: $snippet, offset: $offset,
       cause: { exec: $ce, anchor: $ca, receipt: $cr } }'
}

# R-3 매처 — Skill 호출 직전 N assistant 메시지에 선언 부재 확인 (AC-9, v0.4-pre W1 확장)
# usage: apply_skill_declaration_rule <transcript> <skill_full_name>
# 선언 = 영문 "[Using|Invoking|Calling|Switching to] <short|full>" 또는
#        한국어 "<short> (을|를|로|으로)? (사용|호출|진입|이동|넘어감|시작|진행|발동|들어감|넘어가|개시)"
# short = skill_full_name 에서 "devfsd:" 접두 제거
# v0.4-pre W1 변경 (마스터 plan §6 v0.4-pre):
# 1. 동사군 확장 (한국어 6 → 12, 영문 1 → 4)
# 2. lookback N=1 → N=3 assistant 메시지
# 3. user turn 첫 진입 예외 (직전 user 메시지에 /start 또는 트리거 키워드 있으면 면제)
# v0.4b W1 변경: full name (devfsd:<short>) 패턴 추가 (cvt+b64 7건 회귀 원인)
# v0.5 W1 변경: lifecycle chain auto-call exempt — 직전 tool_use가 Skill(devfsd:*)이면 면제
apply_skill_declaration_rule() {
  local transcript="$1" skill_full="$2"
  [ -f "$transcript" ] || return 0
  local short="${skill_full#devfsd:}"
  short="${short#specops-ko:}"   # 3.x 호환 — 4.0 에서 specops-ko 제거
  # full name = devfsd:<short>, short name = <short> — 둘 다 허용
  local name_re="((devfsd|specops-ko):)?${short}"   # 3.x 호환 — 4.0 에서 specops-ko 제거
  local decl_re="([Uu]sing[[:space:]]+${name_re}|[Ii]nvoking[[:space:]]+${name_re}|[Cc]alling[[:space:]]+${name_re}|[Ss]witching[[:space:]]+to[[:space:]]+${name_re}|${short}[[:space:]]*(을|를|로|으로)?[[:space:]]*(사용|호출|진입|이동|넘어감|시작|진행|발동|들어감|넘어가|개시))"
  # user turn 첫 진입 예외 트리거 (사용자 입력에 이 패턴이 있으면 첫 Skill 호출은 면제)
  local trigger_re='(/start|/quick|/free|만들[고어]|구현|추가|수정|fix|feature)'
  # perf: 단일 jq reduce 패스 — 줄단위 echo|jq fork ×4 루프 제거.
  # 상태: p1~p3(assistant text ring buffer, p1=최신), lu(마지막 user text),
  #       plc(직전 lifecycle skill — v0.5 chain 면제), matched/done/offset.
  # combined 구분자는 원 구현의 bash 리터럴 "\n"(역슬래시+n) 을 jq "\\n" 으로 보존.
  local res
  res=$(jq -nc --arg s "$skill_full" --arg decl "$decl_re" --arg trig "$trigger_re" '
    def utext: [.message.content // "" | if type == "string" then . else (.[]? | select(.type == "text") | .text) end] | first // "";
    def atext: [.message.content[]? | select(.type == "text") | .text] | join("\n");
    def has_target($s): [.message.content[]? | select(.type == "tool_use" and .name == "Skill" and .input.skill == $s)] | length > 0;
    def lc_skill: [.message.content[]? | select(.type == "tool_use" and .name == "Skill") | (.input.skill // "") | select(test("^(devfsd|specops-ko):"))] | first // "";
    [inputs] as $all
    | reduce range(0; $all | length) as $i (
        {p1: "", p2: "", p3: "", lu: "", plc: "", matched: false, done: false, offset: 0};
        if .done then .
        else $all[$i] as $e
        | if ($e.type // "") == "user" then
            .lu = ($e | utext)
          elif ($e.type // "") != "assistant" then
            .
          elif ($e | has_target($s)) then
            .offset = ($i + 1)
            | .done = true
            | .matched = (
                if .plc != "" then false
                elif ((.p1 + "\\n" + .p2 + "\\n" + .p3) | test($decl)) then false
                elif (.lu != "" and (.lu | test($trig))) then false
                else true
                end)
          else
            (($e | lc_skill) as $l | if $l != "" then .plc = $l else . end)
            | (($e | atext) as $t
               | if $t != "" then .p3 = .p2 | .p2 = .p1 | .p1 = $t else . end)
          end
        end)
    | { matched, offset }
  ' "$transcript" 2>/dev/null)
  local matched offset
  matched=$(printf '%s' "$res" | jq -r '.matched' 2>/dev/null)
  offset=$(printf '%s' "$res" | jq -r '.offset' 2>/dev/null)
  [ -z "$offset" ] && offset=0
  if [ "$matched" = "true" ]; then
    jq -nc --arg id "R-3" --arg snippet "Skill($skill_full) 호출 전 선언 부재" --argjson offset "$offset" \
      '{ rule_id: $id, evidence_snippet: $snippet, offset: $offset }'
  fi
}

# ── 대화 기록에서 R-4·R-5 판정에 쓰는 사실만 뽑는다 (20261231) ─────────────────────
# 종전에는 두 규칙이 답변마다 기록 전체를 2~4번 다시 읽었다 — 410MB 기록에서 11.5초, 더 크면 훅 제한 30초에 걸려 판정 없이 끊겼다.
#   이제 읽은 위치와 사실을 저장하고 다음에는 늘어난 부분만 읽는다. 기록은 뒤에 덧붙기만 한다는 성질에 기댄다.
# 저장: ${DEVFSD_HOME:-~/.claude/devfsd}/scan/<경로 지문>.json (0600 · 30일 지나면 지운다). 대화 본문은 넣지 않는다 —
#   위치·줄 수 · 처음 걸린 성공 주장 문구와 마지막 주장 줄 · 러너 실행 여부 · 고친 파일 경로와 첫 줄 · 결과를 기다리는 자문 호출 id.
#   SPECOPS_SCAN_MIN_BYTES(기본 2MB)보다 작은 기록은 저장하지 않고 매번 읽는다(수십 ms).
# 처음부터 다시 읽는 때: 파일이 줄었거나 바뀌었다(inode·읽은 위치 바로 앞 64바이트) · 규칙 정규식이 바뀌었다 · 저장본을 못 읽는다.
# 한 번에 SPECOPS_SCAN_CHUNK_BYTES(기본 200MB)씩 읽고 그때마다 저장한다 — 큰 기록의 첫 읽기가 제한 시간에 끊겨도 다음에 이어 간다.
# perl 이 없으면 저장 없이 전체를 1번 읽는다(종전보다 적게 읽고 판정은 같다).

# 기록을 [종류, …] 줄로 낸다: new/go(처음부터/이어서) · e(대화 줄) · bad(JSON 꼴이 아닌 줄) · end(위치·줄 수·…) · 그 뒤의 e 는 개행 없는 마지막 줄
_tf_stream() {  # <기록> <위치> <inode> <직전 64바이트 hex> <최대 바이트>
  if ! command -v perl >/dev/null 2>&1; then
    LC_ALL=C awk 'BEGIN { n = 0; print "[\"new\"]" }
      /^[[:space:]]*$/ { next }
      { print "[\"e\"," n "," $0 "]"; n++ }
      END { print "[\"end\",0," n ",0,\"\",true]" }' "$1"
    return
  fi
  perl -e '
    use strict; my ($f, $pos, $ino, $tail, $max) = @ARGV;
    open(my $h, "<:raw", $f) or exit 3;
    my @s = stat($h);
    my $near = sub { my $k = $_[0] < 64 ? $_[0] : 64; my $b = ""; seek($h, $_[0] - $k, 0); read($h, $b, $k); unpack("H*", $b) };
    my $go = $pos > 0 && $s[1] == $ino && $s[7] >= $pos && $near->($pos) eq $tail;
    $pos = 0 unless $go;
    print $go ? "[\"go\"]\n" : "[\"new\"]\n";
    seek($h, $pos, 0);
    my ($n, $from, $eof, $rest) = (0, $pos, 0, "");
    while ($pos - $from < $max) {
      my $l = <$h>;
      if (!defined $l) { $eof = 1; last }
      if (substr($l, -1) ne "\n") { $rest = $l; $eof = 1; last }
      $pos += length $l;
      next if $l =~ /\A\s*\z/;
      chomp $l; $l =~ s/\r\z//;
      if (substr($l, 0, 1) ne "{" || substr($l, -1) ne "}") { print "[\"bad\"]\n" }
      elsif (index($l, "\"message\"") >= 0) { print "[\"e\",$n,", $l, "]\n" }
      $n++;
    }
    print "[\"end\",$pos,$n,$s[1],\"", $near->($pos), "\",", ($eof ? "true" : "false"), "]\n";
    print "[\"e\",0,", $rest, "]\n" if substr($rest, 0, 1) eq "{" && substr($rest, -1) eq "}";
  ' "$@"
}

# 저장된 사실 + 새 줄 → {t:주장 후보 글}·{c:Bash 명령}·{s:저장할 사실}·{v:판정에 쓸 사실}. 첫 입력 줄은 ["st", <사실>].
#   정규식 대조는 여기서 하지 않는다 — grep 은 줄마다, jq test 는 줄바꿈을 넘어 보므로 결과가 달라진다(마지막 주장 줄만 종전대로 jq).
_tf_fold() {  # [tolerant] — tolerant 면 깨진 줄을 건너뛰고 bad 로 표시한다
  local flag=-cn src='inputs'
  [ "${1:-}" = tolerant ] && { flag=-Rcn; src='(inputs | (fromjson? // ["bad"]))'; }
  jq "$flag" '
    def blk: .message? | objects | .content | arrays | .[] | objects;
    def use($n): select(.type == "tool_use" and .name == $n);
    foreach ('"$src"', ["fin"]) as $e ({};
      if $e[0] == "st" then $e[1]
      elif $e[0] == "new" then {v: 1, a, r, n: 0, bad: false, blk: false, hit: false, first: "", last: null, run: false, edits: {}, adv: [], agt: [], crit: []}
      elif $e[0] == "bad" then .bad = true
      elif $e[0] == "end" then .pos = $e[1] | .n += $e[2] | .ino = $e[3] | .tail = $e[4] | .eof = $e[5] | .tail_n = 0
      elif $e[0] == "e" then
        (.n + $e[1]) as $i | $e[2] as $o
        | (if has("tail_n") then .tail_n = 1 else . end)
        | [$o | blk] as $b
        | if ($b | length) == 0 then . else
            .blk = true
            | (if $o.type == "assistant" then
                reduce ($b[] | select(.type == "tool_use" and (.name == "Edit" or .name == "MultiEdit")) | .input.file_path // empty | strings) as $p
                  (.; if .edits[$p] == null then .edits[$p] = $i else . end)
                | (.a // "") as $re
                | if $re != "" and (.run | not) and any($b[] | select(.type == "text") | .text | strings; test($re)) then .last = $i else . end
              else . end)
            | if .hit then . else
                .adv += [$b[] | select(.type == "server_tool_use" and .name == "advisor") | .id]
                | .agt += [$b[] | select(.type == "tool_use" and (.name == "Agent" or .name == "Task") and ((.input.subagent_type // "") | tostring | test("^(devfsd:)?fresh-advisor-ko$"))) | .id]
                | .crit += [$b[] | use("Bash") | select((.input.command // "") | tostring | test("critic-ask\\.sh")) | .id]
                | . as $s
                | if any($b[] | select(.is_error != true); .tool_use_id as $id
                      | (.type == "advisor_tool_result" and ($s.adv | index([$id]) != null))
                        or (.type == "tool_result" and ($s.agt | index([$id]) != null))
                        or (.type == "tool_result" and ($s.crit | index([$id]) != null)
                            and ((.content | tostring) | (test("CRITIC: (SKIP|FAIL)") and (test("CRITIC\\[") | not)) | not)))
                  then .hit = true | .adv = [] | .agt = [] | .crit = [] else . end
              end
          end
      else . end;
      if $e[0] == "e" and $e[2].type == "assistant" then
        (select((.a // "") != "" and .first == "") | $e[2] | blk | select(.type == "text") | {t: (.text // empty)}),
        (select((.r // "") != "" and (.run | not)) | $e[2] | blk | use("Bash") | {c: (.input.command // empty)})
      elif $e[0] == "end" then {s: del(.tail_n)}
      elif $e[0] == "fin" then {v: (.n += (.tail_n // 0))}
      else empty end)' 2>/dev/null
}

# usage: _transcript_facts <기록> [주장 정규식] [러너 정규식] → 사실 JSON 1줄. 정규식을 안 주면 저장본의 것을 그대로 쓴다.
_transcript_facts() {
  local tr="$1" are="${2:-}" rre="${3:-}" box file="" st="" out pos ino tail save facts first run
  local min="${SPECOPS_SCAN_MIN_BYTES:-2000000}" chunk="${SPECOPS_SCAN_CHUNK_BYTES:-200000000}"
  [ -f "$tr" ] || return 1
  if [ "$(wc -c < "$tr" | tr -d ' ')" -ge "$min" ] && command -v perl >/dev/null 2>&1; then
    box="${DEVFSD_HOME:-$HOME/.claude/devfsd}/scan"
    if [ ! -L "$box" ] && (umask 077 && mkdir -p "$box") 2>/dev/null; then
      file="$box/$(printf '%s' "$tr" | cksum | tr ' ' '-').json"
      if [ -f "$file" ] && [ ! -L "$file" ]; then
        st=$(jq -c --arg a "$are" --arg r "$rre" 'select(.v == 1 and ($a == "" or (.a == $a and .r == $r)))' "$file" 2>/dev/null)
      else
        find "$box" -name '*.json*' -type f -mtime +30 -exec rm -f {} + 2>/dev/null
      fi
    fi
  fi
  [ -n "$st" ] || st=$(jq -nc --arg a "$are" --arg r "$rre" '{a: $a, r: $r, pos: 0, ino: 0, tail: ""}')
  while :; do
    IFS=$'\t' read -r pos ino tail <<< "$(jq -r '[.pos, .ino, .tail] | @tsv' <<< "$st" 2>/dev/null)"
    out=$({ printf '["st",%s]\n' "$st"; _tf_stream "$tr" "${pos:-0}" "${ino:-0}" "${tail:-}" "$chunk"; } | _tf_fold)
    [[ "$out" == *'{"v":{'* ]] || out=$({ printf '["st",%s]\n' "$st"; _tf_stream "$tr" "${pos:-0}" "${ino:-0}" "${tail:-}" "$chunk"; } | _tf_fold tolerant)
    save=$(jq -c '.s // empty' <<< "$out" 2>/dev/null); facts=$(jq -c '.v // empty' <<< "$out" 2>/dev/null)
    [ -n "$save" ] && [ -n "$facts" ] || return 1
    are=$(jq -r '.a // ""' <<< "$save"); rre=$(jq -r '.r // ""' <<< "$save")
    first=""; run=false
    [ -z "$are" ] || first=$(jq -r '.t // empty' <<< "$out" | grep -Eo "$are" | head -1)
    if [ -n "$rre" ] && [ -n "$(jq -r '.c // empty' <<< "$out" | grep -Eo "$rre" | head -1)" ]; then run=true; fi
    local mark='(if .first == "" then .first = $f else . end) | .run = (.run or $x) | if .run then .last = null else . end'
    st=$(jq -c --arg f "$first" --argjson x "$run" "$mark" <<< "$save")
    if [ -n "$file" ] && [ -n "$st" ]; then
      (umask 077 && printf '%s\n' "$st" > "$file.$$" && mv -f "$file.$$" "$file") 2>/dev/null || rm -f "$file.$$" 2>/dev/null
    fi
    [ "$(jq -r '.eof' <<< "$st")" = true ] && break
  done
  jq -c --arg f "$first" --argjson x "$run" "$mark" <<< "$facts"
}

# ── 커밋·PR 판정이 읽을 추린 기록 (20270102) ─────────────────────────────────────
# 커밋·PR 마다 앞뒤 훅이 기록 전체를 2~4번 읽었다 — 638MB 기록에서 27초·13초, 하류에서 제한 30초에 걸려 감사가 끊겼다.
#   판정 식은 그대로 두고 **읽을 파일만** 줄인다: 도구 호출과 결과만 남긴 같은 꼴의 JSONL 을 만들고, 다음에는 늘어난 줄만 덧붙인다.
#   줄 수는 원본과 같다(상관없는 줄은 `{}` — 줄 번호가 근거로 남는다). 결과 글은 판정이 보는 것만 남긴다: 검증 판정 낱말 ·
#   백그라운드 출력 경로 · 마지막 3줄(실패 낱말이 없는 줄은 `·` 로 바꾼다 — 그런 줄은 판정을 바꾸지 못한다).
# 저장: 위와 같은 scan 폴더의 <경로 지문>.<inode>.<읽은 위치>.<위치 앞 64바이트 지문>.slim.jsonl (0600). 위치를 이름에 담아
#   내용과 위치가 한 번의 이름 바꾸기로 같이 바뀐다. 다른 훅이 읽는 중일 수 있어 옛 판은 10분 뒤에 지운다.
# ★ 못 만들면 **원본 경로**를 낸다 — 빈 경로나 없는 파일을 주면 판정 불가(rc 2)가 되어 커밋이 그냥 열린다.
#   끝줄이 아직 쓰이는 중이어도 원본을 읽는다. 작은 기록(SPECOPS_SCAN_MIN_BYTES 미만)·perl 없음도 원본이다.
_gov_slim() {  # <기록> → stdout 읽을 경로 (항상 rc 0)
  local tr="${1:-}" out=""
  case "$tr" in *.slim.jsonl) printf '%s' "$tr"; return 0 ;; esac
  if [ -f "$tr" ] && [ "$(wc -c < "$tr" | tr -d ' ')" -ge "${SPECOPS_SCAN_MIN_BYTES:-2000000}" ]; then
    out=$(_gov_slim_build "$tr" 2>/dev/null) || out=""
  fi
  if [ -n "$out" ] && [ -f "$out" ]; then printf '%s' "$out"; else printf '%s' "$tr"; fi
}

_gov_slim_build() {
  local tr="$1" box="${DEVFSD_HOME:-$HOME/.claude/devfsd}/scan" chunk="${SPECOPS_SCAN_CHUNK_BYTES:-200000000}"
  local key cur f rest pos ino sum tmp st new go eof
  command -v perl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 1
  umask 077
  [ ! -L "$box" ] && mkdir -p "$box" || return 1
  key="$box/$(printf '%s' "$tr" | cksum | tr ' ' '-')"
  while :; do
    cur=""; pos=0; ino=0; sum=-
    for f in "$key".*.slim.jsonl; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      rest="${f#"$key".}"; rest="${rest#*.}"; rest="${rest%%.*}"
      case "$rest" in ''|*[!0-9]*) continue ;; esac
      [ "$rest" -ge "$pos" ] && { cur="$f"; pos="$rest"; }
    done
    if [ -n "$cur" ]; then
      touch -c "$cur"
      rest="${cur#"$key".}"; ino="${rest%%.*}"; rest="${rest#*.*.}"; sum="${rest%%.*}"
    else
      find "$box" -name '*.slim.*' -type f -mtime +30 -exec rm -f {} + 2>/dev/null
    fi
    tmp="$key.$$.$RANDOM.slim.tmp"
    _gov_slim_lines "$tr" "$pos" "$ino" "$sum" "$chunk" "$tmp.st" | _gov_slim_fold > "$tmp"
    case "${PIPESTATUS[*]}" in "0 0") ;; *) rm -f "$tmp" "$tmp.st"; return 1 ;; esac
    st=$(cat "$tmp.st" 2>/dev/null); rm -f "$tmp.st"
    read -r go ino pos sum eof <<< "$st"
    [ -n "$eof" ] || { rm -f "$tmp"; return 1; }
    new="$key.$ino.$pos.$sum.slim.jsonl"
    if [ "$go" = go ] && [ "$new" = "$cur" ]; then
      rm -f "$tmp"
    else
      if [ "$go" = go ]; then
        { cat "$cur" "$tmp" > "$tmp.all" && mv -f "$tmp.all" "$tmp"; } || { rm -f "$tmp" "$tmp.all"; return 1; }
      elif [ -n "$cur" ]; then
        rm -f "$key".*.slim.jsonl   # 원본이 바뀌었다 — 옛 사본을 남기면 더 큰 위치라 계속 골라진다
      fi
      mv -f "$tmp" "$new" || { rm -f "$tmp"; return 1; }
      find "$box" -name "${key##*/}.*.slim.*" ! -name "${new##*/}" -type f -mmin +10 -exec rm -f {} + 2>/dev/null
    fi
    case "$eof" in
      more) ;;
      end) printf '%s' "$new"; return 0 ;;
      *) return 1 ;;   # 끝줄이 쓰이는 중 — 원본으로 판정한다
    esac
  done
}

# 새로 늘어난 줄을 낸다. 도구 호출·결과가 없는 줄은 `{}`, JSON 꼴이 아닌 줄은 깨진 줄로 둔다(판정기의 깨진 줄 처리로 간다).
#   <상태 파일> 에 `go|new <inode> <위치> <지문> end|more|partial` 1줄을 쓴다.
_gov_slim_lines() {  # <기록> <위치> <inode> <지문> <최대 바이트> <상태 파일>
  perl -MDigest::MD5=md5_hex -e '
    use strict; my ($f, $pos, $ino, $sum, $max, $st) = @ARGV;
    open(my $h, "<:raw", $f) or exit 3;
    my @s = stat($h);
    my $near = sub { my $k = $_[0] < 64 ? $_[0] : 64; my $b = ""; seek($h, $_[0] - $k, 0); read($h, $b, $k); md5_hex($b) };
    my $go = $pos > 0 && $s[1] == $ino && $s[7] >= $pos && $near->($pos) eq $sum;
    $pos = 0 unless $go;
    my ($from, $how) = ($pos, "more");
    seek($h, $pos, 0);
    while ($pos - $from < $max) {
      my $l = <$h>;
      if (!defined $l) { $how = "end"; last }
      if (substr($l, -1) ne "\n") { $how = $l =~ /\A\s*\z/ ? "end" : "partial"; last }
      $pos += length $l;
      next if $l =~ /\A\s*\z/;
      chomp $l; $l =~ s/\s+\z//; $l =~ s/\A\s+//;
      if (substr($l, 0, 1) ne "{" || substr($l, -1) ne "}") { print "{bad\n" }
      elsif (index($l, "\"tool_use\"") >= 0 || index($l, "\"tool_result\"") >= 0) { print $l, "\n" }
      else { print "{}\n" }
    }
    close(STDOUT) or exit 4;
    open(my $o, ">", $st) or exit 5;
    print $o join(" ", ($go ? "go" : "new"), $s[1], $pos, $near->($pos), $how), "\n";
    close($o) or exit 5;
  ' "$@"
}

_gov_slim_fold() {
  jq -Rr '
    def out: (.content | if type == "string" then . elif type == "array" then map(if (type == "object" and .type == "image") then {type} else . end) | tostring else tostring end);
    def brief: . as $t
      | [ (if test("VERIFY: PASS") then "VERIFY: PASS" else empty end),
          (if test("VERIFY: PARTIAL") then "VERIFY: PARTIAL" else empty end),
          (if test("VERIFY: FAIL") then "VERIFY: FAIL" else empty end),
          (if contains("Output is being written to: ") then "Output is being written to: " + (split("Output is being written to: ")[1] | split(" ")[0]) + " " else empty end),
          ($t | split("\n") | map(select(test("^[ \t]*$") | not)) | .[-3:][] | if test("(?i)fail|error|실패|오류|에러") then . else "·" end) ]
      | join("\n");
    def slim: {type, message: {content: [ .message.content[]? | objects
        | if .type == "tool_use" then {type, id, name, input: (.input | if type == "object" then {command, file_path, notebook_path, skill} | with_entries(select(.value != null)) else {} end)}
          elif .type == "tool_result" then {type, tool_use_id, is_error, content: (out | brief)}
          else empty end ]}};
    if . == "{}" or . == "{bad" then . else ((fromjson? | slim | tojson) // "{bad") end'
}

# R-4 매처 — transcript 에 assertion_pattern 존재 + test_runner_pattern 부재 → 매칭
# usage: apply_assertion_without_test_rule <rule_json> <transcript>
# 출력: 매칭 시 JSON { rule_id, evidence_snippet, offset }, 미매칭 시 빈 문자열
apply_assertion_without_test_rule() {
  local rule="$1" transcript="$2"
  [ -f "$transcript" ] || return 0
  local assertion_re test_runner_re
  assertion_re=$(echo "$rule" | jq -r '.assertion_pattern')
  test_runner_re=$(echo "$rule" | jq -r '.test_runner_pattern')
  local facts has_assertion
  facts=$(_transcript_facts "$transcript" "$assertion_re" "$test_runner_re") || return 0
  # assertion 있는가? (assistant text 전수 — 처음 걸린 문구)
  has_assertion=$(jq -r '.first' <<< "$facts")
  [ -n "$has_assertion" ] || return 0
  # test runner 실행 있는가? (Bash 명령 전수) — 없으면 가장 마지막 주장의 줄 번호(0-based)를 근거로 남긴다
  if [ "$(jq -r '.run' <<< "$facts")" != true ]; then
    jq -c --arg id "R-4" --arg snippet "성공 주장 '$has_assertion' + test runner 실행 부재" \
      '{ rule_id: $id, evidence_snippet: $snippet, offset: (if .bad then 0 else (.last // .n) end) }' <<< "$facts"
  fi
}

# advisor 실호출 증거 판정 (20260806) — R-5 자기보고 면제표 봉합
#
# advisor 는 **서버사이드 도구**라 transcript 에 일반 tool_use/tool_result 로 남지 않는다.
# 실측 기록 형태: assistant 메시지의 `server_tool_use`(name="advisor", id=srvtoolu_*) ↔
#   `advisor_tool_result`(tool_use_id 동일). 일반 tool_use 만 보던 코드로는 영원히 0건이라
#   이 형태를 직접 join 한다.
# 자문 담당(fresh-advisor-ko) dispatch 와 의견을 받은 critic-ask.sh 도 인정한다(advisor-ko 가 정한 대체 경로) —
#   이를 불인정하면 도구가 없는 세션의 정직한 기록이 위반으로 찍힌다.
# 반환: 0=실호출 증거 있음 / 1=없음 / 2=판정 불가(fail-open)
_advisor_exec_evidence() {
  local transcript="$1"
  [ -n "$transcript" ] && [ -f "$transcript" ] || return 2
  command -v jq >/dev/null 2>&1 || return 2
  # 자문 도구(advisor)·자문 담당 dispatch(fresh-advisor-ko)·의견을 받은 critic-ask 중 하나라도 결과가 돌아왔으면 증거다(_tf_fold).
  #   critic-ask 는 항상 exit 0 이라 의견을 못 받은 실행(SKIP·FAIL)은 결과 글로 가른다.
  #   이벤트 0건·깨진 줄 = "호출 안 했다"와 "transcript 를 못 읽었다"를 구별 불가 → 판정 불가
  local out
  out=$(_transcript_facts "$transcript" | jq -r 'if .bad or (.blk | not) then "UNKNOWN" elif .hit then "HIT" else "MISS" end' 2>/dev/null) || return 2
  case "$out" in
    HIT) return 0 ;;
    MISS) return 1 ;;
    *) return 2 ;;
  esac
}

# R-5 매처 — 세션 중 수정된 spec/plan/analysis md 의 자문 기록(옛 이름 Advisor 협의 기록) 섹션 검사
# usage: apply_advisor_section_rule <rule_json> <transcript>
# PASS 조건: (a) 섹션 내 "해당 없음"(정직 선언 — 원칙 5) 또는
#            (b) data row 1+ **이면서** transcript 에 자문 실호출 증거(_advisor_exec_evidence)
# 매칭 조건: target_files 중 하나라도 위 PASS 조건 미충족
# 자기보고 봉합(20260806): 종전엔 data row 존재만으로 통과해 모델이 표를 쓰면 스스로 면제됐다.
#   R-1/R-2 실행-근거 게이트와 동형으로 "협의했다" 주장에는 실호출 증거를 요구한다.
#   판정 불가(rc=2)는 fail-open — 기존 관대 동작 유지.
apply_advisor_section_rule() {
  local rule="$1" transcript="$2"
  [ -f "$transcript" ] || return 0
  local target_files section_re
  target_files=$(echo "$rule" | jq -r '.target_files[]')
  section_re=$(echo "$rule" | jq -r '.advisor_section_pattern')
  # 세션 중 Edit/MultiEdit 된 파일 경로 추출 (Write는 신규 생성 — Advisor 섹션 불필요)
  local facts modified_files
  facts=$(_transcript_facts "$transcript") || return 0
  modified_files=$(jq -r '.edits | keys[]' <<< "$facts" 2>/dev/null | sort -u)
  local match_result=""
  local fp bn is_target section_body data_rows has_hae
  # while-read — 공백 포함 경로 안전 (unquoted word-split 제거)
  while IFS= read -r fp; do
    [ -z "$fp" ] && continue
    bn="${fp##*/}"
    is_target=0
    while IFS= read -r t; do
      [ "$bn" = "$t" ] && is_target=1
    done <<EOF_T
$target_files
EOF_T
    [ "$is_target" -eq 1 ] || continue
    [ -f "$fp" ] || continue
    # 기본 경로(`/basic`) 작업의 문서는 건너뛴다 (20261129-false-warnings-basic-quick) — 그 갈래의 spec(templates/spec-basic.md)·
    #   결정만 적은 plan 에는 Advisor 협의 절이 없다. 종전에는 기본 경로 spec 을 한 번 고치면 세션이 끝날 때까지 "섹션 부재" 가
    #   났다(하류 실측: 28건). 승격된 작업(`/full`)은 풀 경로 규칙을 받는다. 판정은 fid-lane.sh 한 곳.
    if [ "$(SPECOPS_ROOT="$(dirname "$(dirname "$fp")")" bash "$(dirname "${BASH_SOURCE[0]}")/../scripts/_internal/fid-lane.sh" "$(basename "$(dirname "$fp")")" 2>/dev/null)" = basic ]; then
      continue
    fi
    # U1 R-5 trivial-skip: 동일 FID 의 spec.md §유형 라벨이 trivial 이면 본 파일 skip
    # specifying-ko 가 §1 개요에 자동 부여한 라벨 사용 (신규/유지보수/trivial).
    # spec.md 부재 시 보수적으로 기존 로직 진입 (false positive < silent pass).
    local _dir _spec _type_label
    _dir=$(dirname "$fp")
    _spec="$_dir/spec.md"
    if [ -f "$_spec" ]; then
      _type_label=$(grep -m1 '^\*\*§유형\*\*:' "$_spec" 2>/dev/null | sed 's/.*:[[:space:]]*//' | tr -d '[:space:]')
      if [ "$_type_label" = "trivial" ]; then
        continue
      fi
    fi
    # Advisor 섹션 본문 추출: section_re 이후 ~ 다음 ## 직전
    section_body=$(awk -v re="$section_re" '
      $0 ~ re { inside=1; next }
      inside && /^## / { exit }
      inside { print }
    ' "$fp")
    if [ -z "$section_body" ]; then
      match_result="섹션 부재: $fp"
      break
    fi
    # data row: | 로 시작, 헤더(`| 일시`)·구분선(`|---` 또는 `| --- |`) 제외
    data_rows=$(printf '%s\n' "$section_body" | grep -E '^\|' | grep -Ev '^\|[[:space:]]*-+' | grep -Ev '^\|[[:space:]]*일시[[:space:]]*\|' | wc -l | tr -d ' ')
    has_hae=$(printf '%s\n' "$section_body" | grep -c '해당 없음' | tr -d ' ')
    if [ "$data_rows" -eq 0 ] && [ "$has_hae" -eq 0 ]; then
      match_result="섹션 미충족: $fp"
      break
    fi
    # 협의를 **주장**하면(data row 1+, "해당 없음" 아님) 실호출 증거를 요구한다
    if [ "$data_rows" -gt 0 ] && [ "$has_hae" -eq 0 ]; then
      _advisor_exec_evidence "$transcript"
      case $? in
        1) match_result="자문 기록 있으나 실호출 증거 없음: $fp"; break ;;
        *) : ;;   # 0=증거 있음 · 2=판정 불가(fail-open)
      esac
    fi
  done <<EOF_M
$modified_files
EOF_M
  if [ -n "$match_result" ]; then
    # match_result 에 해당하는 파일 경로 추출 ("섹션 부재: <fp>" 또는 "섹션 미충족: <fp>")
    local matched_file=""
    if [[ "$match_result" == *": "* ]]; then
      matched_file="${match_result##*: }"
    fi
    # 첫 Edit/MultiEdit 이벤트 (target file 대상) 의 transcript 라인 번호 (0-based)
    # matched_file 비면 0, 매칭 파일은 있으나 이벤트 미발견이면 전체 라인 수.
    local offset=0
    if [ -n "$matched_file" ]; then
      offset=$(jq -r --arg p "$matched_file" 'if .bad then 0 else (.edits[$p] // .n) end' <<< "$facts" 2>/dev/null)
      [ -z "$offset" ] && offset=0
    fi
    jq -nc --arg id "R-5" --arg snippet "$match_result" --argjson offset "$offset" \
      '{ rule_id: $id, evidence_snippet: $snippet, offset: $offset }'
  fi
}

# R-6 매처 — transcript 에 verify skill + evidence.md Write 있고 gbrain-append 부재 시 매칭
# usage: apply_gbrain_absence_rule <rule_json> <transcript>
# 출력: 매칭 시 JSON { rule_id, evidence_snippet, offset, fid }, 미매칭 시 빈 문자열
# 매칭 알고리즘:
#   1. verify skill 호출 흔적 (전수 조사) 없으면 skip
#   2. 가장 최근 evidence.md Write 의 line 위치 추출 (last_evi_line). 없으면 skip
#   3. last_evi_line 이후 gbrain runner 호출 있는가? 있으면 PASS (skip)
#      — FR-6: multi-verify 환경에서도 가장 최근 evidence 이후만 본다
#   4. trivial-skip: evidence path 의 .specops/<FID>/spec.md 의 §유형 = trivial 이면 skip
#   5. FID 추출 + evidence_snippet 빌드 + JSON 반환
# 한계: trivial-skip(step 4) 의 spec.md lookup 은 transcript 에서 파생된 evidence path
#   (대개 상대경로 .specops/<FID>/evidence.md) 의 dirname 기준이라 **CWD 의존**이다.
#   훅이 plugin repo root 가 아닌 CWD 에서 실행되면 spec.md 를 못 찾아 trivial 판정이
#   누락(= 매칭 유지)될 수 있다. Stop 훅은 항상 repo root 에서 기동되므로 실사용엔 무해.
apply_gbrain_absence_rule() {
  local rule="$1" transcript="$2"
  [ -f "$transcript" ] || return 0
  local verify_skill_re evidence_path_re gbrain_runner_re
  verify_skill_re=$(echo "$rule" | jq -r '.verify_skill_pattern')
  evidence_path_re=$(echo "$rule" | jq -r '.evidence_path_pattern')
  gbrain_runner_re=$(echo "$rule" | jq -r '.gbrain_runner_pattern')

  # 1. verify skill 호출 흔적
  local has_verify
  has_verify=$(jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Skill") | .input.skill // empty' "$transcript" 2>/dev/null \
    | grep -E "$verify_skill_re" | head -1)
  [ -n "$has_verify" ] || return 0

  # 2.+3. 가장 최근 evidence.md Write/Edit/Bash-invocation 위치 + 그 이후 gbrain runner 존재 여부
  # Edit 도 포함 — Claude 가 run-verification.sh append 후 헤더/AC 매핑 추가할 때 Edit 사용 (외부 review 후속 fix)
  # Bash 분기 — dogfood 경로 (bash scripts/_internal/run-verification.sh <FID>) invocation 도 evidence 의도 인정
  # perf: 단일 jq 패스 — transcript 2회 완주 + 줄단위 fork 루프 제거.
  # same-turn Write+Bash 의 Bash-우선 순서 (T-R6.17) 는 라인 내 bsynth 우선 평가로 보존.
  local res
  res=$(jq -nc --arg evire "$evidence_path_re" --arg grun "$gbrain_runner_re" '
    def wpath: [.message.content[]? | select(.type == "tool_use" and (.name == "Write" or .name == "Edit")) | (.input.file_path // "") | select(test($evire))] | first // "";
    def bsynth: [.message.content[]? | select(.type == "tool_use" and .name == "Bash") | (.input.command // "")
                 | (capture("bash[[:space:]]+(?:.*/)?run-verification\\.sh[[:space:]]+(?<fid>[^[:space:]]+)")? // empty)
                 | ".specops/" + .fid + "/evidence.md"
                 | select(test($evire))] | first // "";
    def grunner: [.message.content[]? | select(.type == "tool_use" and (.name == "Bash" or .name == "Skill")) | (.input.command // .input.skill // "") | select(test($grun))] | length > 0;
    [inputs] as $all
    | ($all | to_entries | map(select(.value.type == "assistant"))) as $ents
    | ([ $ents[] | { i: .key, p: ((.value | bsynth) as $b | if $b != "" then $b else (.value | wpath) end) } | select(.p != "") ] | last) as $evi
    | if $evi == null then { evi: -1, path: "", gb: false }
      else { evi: $evi.i, path: $evi.p, gb: ([ $ents[] | select(.key > $evi.i) | select(.value | grunner) ] | length > 0) }
      end
  ' "$transcript" 2>/dev/null)
  local last_evi_line last_evi_path has_gbrain_after
  last_evi_line=$(printf '%s' "$res" | jq -r '.evi' 2>/dev/null)
  last_evi_path=$(printf '%s' "$res" | jq -r '.path' 2>/dev/null)
  has_gbrain_after=$(printf '%s' "$res" | jq -r '.gb' 2>/dev/null)
  if [ -z "$last_evi_line" ] || [ "$last_evi_line" -lt 0 ]; then
    return 0
  fi
  [ "$has_gbrain_after" = "true" ] && return 0  # PASS — gbrain 호출 있음

  # 4. trivial-skip — evidence path 의 spec.md §유형 = trivial 이면 skip
  local fid_dir spec_path type_label
  fid_dir=$(dirname "$last_evi_path")
  spec_path="$fid_dir/spec.md"
  if [ -f "$spec_path" ]; then
    type_label=$(grep -m1 '^\*\*§유형\*\*:' "$spec_path" 2>/dev/null | sed 's/.*:[[:space:]]*//' | tr -d '[:space:]')
    [ "$type_label" = "trivial" ] && return 0
  fi

  # 5. FID 추출 (.specops/<FID>/evidence.md 패턴)
  local fid
  fid=$(echo "$last_evi_path" | sed -E 's|.*\.specops/([^/]+)/evidence\.md$|\1|')

  local snippet="lifecycle 완주 후 gbrain-append 호출 부재 — 1줄 인사이트 작성 권장: bash \"$_GOV_LIB_DIR/../scripts/gbrain-append.sh\" '<insight>' --fid $fid"
  jq -nc --arg id "R-6" --arg snippet "$snippet" --argjson offset "$last_evi_line" --arg fid "$fid" \
    '{ rule_id: $id, evidence_snippet: $snippet, offset: $offset, fid: $fid }'
}

# ── R-1 receipt 원인 진단 (20261001-task-id-guard) — 진단 전용, deny/허용 판정 불변 ──
# ★ 이 헬퍼들이 **파일 끝**에 있는 것은 mutation-equivalent.conf 가 이 파일을 절대 줄번호로 핀하던 때의 제약이다
#   (앞쪽에 줄을 넣으면 핀이 밀려 등가변이 제외가 무음으로 엉뚱한 가드에 붙었다). 20261010 부터 키가 함수+줄 원문이라
#   그 제약은 없다. 함수는 source 시 정의만 되고 런타임에 호출되므로 정의 위치는 동작과 무관하다.

# 커밋 명령에서 `Task:` 뒤 선언 토큰 전체 — `_infer_commit_task` 는 T숫자 로 자르므로(T1a→T1)
#   잘리기 전 원문을 본다. 마침표는 토큰에서 제외(`T12.`). 없으면 빈 문자열. 진단 전용.
#   한계: 첫 `Task:` 토큰만 집는다(두 번 선언하면 첫 값 기준 — 진단 전용이라 피해는 문안에 한정).
_declared_task_token() {
  { printf '%s\n' "${1:-}"; _commit_msg_file_text "${1:-}"; } | grep -oE 'Task:[[:space:]]*[A-Za-z0-9_-]+' | head -1 | sed -E 's/^Task:[[:space:]]*//'
}
# 커밋 메시지를 파일로 넘긴 명령(`git commit -F <경로>` · `--file=<경로>`)의 그 파일 내용. 없거나 못 읽으면 빈 출력.
#   왜 (20261228 하류 실측): 파일에 `Task: T8` 이 있는데 명령 글자만 봐서, 유효한 영수증이 있는 커밋을 "번호를 넣으라" 며 막았다.
#   얻는 것은 **어느 영수증을 볼지**뿐이다 — 통과 여부는 check-task-receipt.sh 가 정하므로 파일 내용이 게이트를 열지 못한다.
#   글자 그대로 적힌 경로의 일반 파일만 읽는다(변수·치환·`~`·표준 입력 `-` 은 읽지 않는다) · 앞 64KB · `commit` 뒤에 있는 것만.
#   한계: 상대 경로는 훅이 도는 폴더 기준이다 — 셸이 다른 폴더면 못 찾아 종전처럼 번호 없음이 된다.
_commit_msg_file_text() {
  local cmd="${1:-}" p
  case "$cmd" in *commit*F*|*commit*--file*) ;; *) return 0 ;; esac
  p=$(grep -oE "(^|[[:space:]])(-[A-Za-z]*F[[:space:]]*|--file(=|[[:space:]]+))('[^']+'|\"[^\"\$\`\\]+\"|[^][:space:]'\"\$\`\\;&|<>()*?~[]+)" <<< "${cmd#*commit}" | head -1 \
    | sed -E "s/^[[:space:]]*(-[A-Za-z]*F[[:space:]]*|--file(=|[[:space:]]+))//; s/^['\"]//; s/['\"]\$//")
  [ -n "$p" ] && [ -f "$p" ] && [ -r "$p" ] || return 0
  head -c 65536 "$p" 2>/dev/null | tr -d '\000'
}
# tasks.md 에 해당 task id 줄이 있는가 — 0=있음 · 1=id 줄은 있으나 이 id 없음 · 2=판정불가(파일 부재/읽기 불가/id 줄 0건)
#   id 는 `_infer_commit_task` 반환값(T숫자)만 들어오므로 정규식에 안전하다. YAML 파서 대신 grep —
#   훅 hot path 라 python 기동을 피한다. 따옴표·인라인 주석 변형을 허용한다.
_tasks_has_id() {
  local f="${1:-}" id="${2:-}"
  [ -r "$f" ] && [ -n "$id" ] || return 2
  grep -qE '^[[:space:]]*-[[:space:]]+id:' "$f" 2>/dev/null || return 2
  grep -qE "^[[:space:]]*-[[:space:]]+id:[[:space:]]*[\"']?${id}[\"']?[[:space:]]*(#.*)?\$" "$f" 2>/dev/null && return 0
  return 1
}
# R-1 receipt 분기의 원인 코드 — $1=_rrc $2=tool_cmd $3=_rtask $4=_rfid.
#   stdout 으로 open-invalid | open-id-mismatch | open-missing 중 정확히 하나를 낸다.
#   receipt rc=1(무효)은 open-invalid 우선. 그 밖의 실패·판정불가는 전부 종전 open-missing.
_receipt_cause() {
  local rrc="${1:-2}" cmd="${2:-}" rtask="${3:-}" rfid="${4:-}" decl hid_rc=0
  # quick 경로(명세 없는 FID)의 영수증 검사 결과 — 영수증 자체는 유효한데 범위·리뷰가 걸렸다 (20261010-quick-fix-path).
  #   "무효" 로 뭉개면 "staged 를 확인하라" 는 거짓 안내가 나간다.
  case "$rrc" in
    3) printf 'quick-over'; return 0 ;;
    4) printf 'quick-noreview'; return 0 ;;
    5) printf 'quick-unstaged'; return 0 ;;
  esac
  if [ "$rrc" -eq 1 ] 2>/dev/null; then
    printf 'open-invalid'; return 0
  fi
  decl=$(_declared_task_token "$cmd" 2>/dev/null || true)
  if [ -n "$decl" ] && [ "$decl" != "$rtask" ]; then
    printf 'open-id-mismatch'; return 0
  fi
  if [ -n "$rtask" ]; then
    _tasks_has_id ".specops/$rfid/tasks.md" "$rtask" || hid_rc=$?
    if [ "$hid_rc" -eq 1 ]; then
      printf 'open-id-mismatch'; return 0
    fi
  fi
  printf 'open-missing'
}
# quick 구조 — 명세(spec.md)가 없는 FID. tasks.md 존재를 이미 확인한 자리(R-1 영수증 가지)에서만 부른다.
_quick_structure() { [ ! -f ".specops/${1:-}/spec.md" ]; }
# posttool R-1 감사: 방금 커밋이 quick 경로의 봉인 그대로인가 (20261207 — 실주행에서 /quick-fix 커밋마다 "verify 부재" 거짓 경고).
#   quick 경로는 검증 대신 영수증·리뷰·범위로 연다(release-ready 도 quick 의 verify 를 N/A 로 본다). 커밋 뒤라 스테이징이 비므로
#   영수증 검사기의 --committed 모드로 "HEAD 파일 ⊆ outputs ∧ 작업 트리 지문 = 봉인 때" 를 묻는다. 정식·기본 경로는 건드리지 않는다.
_quick_commit_sealed() {  # <fid> <커밋 명령>
  local fid="${1:-}" task
  [ -n "$fid" ] && [ -f ".specops/$fid/tasks.md" ] && _quick_structure "$fid" || return 1
  task=$(_infer_commit_task "${2:-}"); [ -n "$task" ] || return 1
  [ -f "$_CHECK_TASK_RECEIPT_SH" ] || return 1
  bash "$_CHECK_TASK_RECEIPT_SH" "$fid" "$task" --committed >/dev/null 2>&1
}
# 합치기 커밋 (20261228) — 판정은 merge-commit.sh 한 곳이다. 스테이징된 것만 커밋하는 맨 명령일 때만 연다
#   (판정이 보는 것은 지금의 인덱스다 — `-a`·compound 는 그 밖의 것을 싣는다).
#   이동과 "커밋보다 먼저 바뀌나" 는 **원문**으로 본다 — 인용을 벗기면 따옴표 속 경로·메시지 치환 안의 명령이 안 보인다.
_gov_merge_commit_open() {  # <커밋 명령(인용을 벗긴 것)> <원문>
  local c="${1:-}" re q='""'
  # `-m "$(cat <<'EOF' … EOF)"` 는 메시지일 뿐이다 — 본문이 지워진 이 꼴만 빈 메시지로 읽는다. 다른 치환은 그대로 거부된다
  #   (본문에 치환이 있으면 _strip_heredoc_bodies 가 본문을 남겨 이 꼴이 되지 않는다).
  re=$'"\\$\\(cat[ ]+<<[\'"]?([A-Za-z_][A-Za-z0-9_]*)[\'"]?\n([A-Za-z_][A-Za-z0-9_]*)\n[ ]*\\)"'
  if [[ $c =~ $re ]] && [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[2]}" ]; then c=${c/"${BASH_REMATCH[0]}"/$q}; fi
  _commit_scope_is_staged "$c" || return 1
  if _gov_cmd_moves_elsewhere "${2:-}" || _gov_cmd_mutates_before_commit "${2:-}"; then return 1; fi
  bash "$_MERGE_COMMIT_SH" check >/dev/null 2>&1
}
# 막힌 커밋이 합치기 커밋이면 그 길만 안내한다 — FID 전체 검증 안내는 태스크가 남은 FID 에서 닫힌 길이다.
#   합치는 중이 아니면 빈 출력(rc 1).
_gov_merge_hint() {
  local files rc
  files=$(bash "$_MERGE_COMMIT_SH" check 2>/dev/null); rc=$?
  case "$rc" in
    0) printf '%s' "이 합치기는 열려 있습니다. 다만 명령에 다른 것이 섞여(파이프·&&·-a·경로 인자 등) 무엇이 커밋될지 확인할 수 없습니다.
   git commit -m \"…\" (또는 git commit --no-edit) 만 따로 실행하세요." ;;
    1) printf '%s' "합치기 커밋입니다. 합치면서 직접 고친 코드가 있어, 합친 상태에서 전체 테스트를 통과해야 열립니다:
$(printf '%s\n' "$files" | head -5 | sed 's/^/   · /')
$([ "$(printf '%s\n' "$files" | grep -c .)" -le 5 ] || printf '   · 그 밖에 %s개\n' "$(($(printf '%s\n' "$files" | grep -c .) - 5))")
▶ 충돌을 모두 풀고 git add 한 뒤:
   bash '${_MERGE_COMMIT_SH}' verify
   MERGE-VERIFY: PASS 가 나오면 git commit -m \"…\" (또는 --no-edit) 만 따로 실행하세요. 테스트가 길면 백그라운드로 돌립니다. 남은 태스크나 FID 전체 검증은 필요 없습니다." ;;
    *) return 1 ;;
  esac
}
# pretool deny 안내의 receipt 원인 문안 — $1=cause 코드 $2=tool_cmd. 알 수 없는 cause(n/a 등)는 빈 출력.
#   pretool 의 `*)` case 한 줄이 부른다 — 문안 본체를 여기(파일 끝)에 두어 pretool·lib 의 줄번호 핀을 보존한다.
#   ★ 실제로 일어난 일만 말한다(거짓 원인 → 재시도 낭비·BYPASS): 절단은 선언이 해석 id 로 **시작**할 때만이다.
#     `Task: fix …` + 산문 `(T1)` 처럼 해석 id 가 산문 fallback 에서 왔으면 절단이 아니다.
_receipt_hint_extra() {
  local cause="${1:-}" cmd="${2:-}" hfid="${3:-}" decl infer why
  # quick 경로 — 판정기에게 어느 기준에 걸렸는지 다시 묻는다(거부 경로에서만 1회 더 돈다). $3=FID.
  case "$cause" in
    quick-unstaged)
      printf '%s' "
▶ quick 커밋 범위 — 이 명령이 스테이징된 것만 커밋하는지 확인할 수 없습니다(\`-a\`·\`--all\`·경로 인자·다른 명령과 묶음·명령 치환).
   quick 경로의 범위·리뷰 판정은 스테이징된 변경을 봅니다. 커밋할 파일만 git add 한 뒤(별도 호출)
   \`git commit -m …\` 만 따로 실행하세요. 여러 줄 메시지는 \`git commit -F - <<'EOF'\` 형태로 씁니다
   (메시지를 명령 치환으로 넣는 \`-m \"\$(cat <<'EOF' …)\"\` 형태는 막힙니다)."
      return 0 ;;
    quick-over|quick-noreview)
      infer=$(_infer_commit_task "$cmd" 2>/dev/null || true)
      why=$(bash "$_QUICK_SCOPE_SH" "$hfid" "${infer:-T1}" --explain 2>/dev/null | head -1)
      case "$cause:$why" in
        quick-over:"판정 불가"*)
          # 판정기가 판정하지 못했다(막는 쪽) — 범위를 넘었다고 말하지 않고 /maintain 으로 보내지 않는다
          printf '%s' "
▶ quick 판정 불가 — ${why#판정 불가 — }.
   범위를 넘은 것이 아니라 판정 자체를 하지 못했습니다 — 판정할 수 없으면 막습니다.
   위 원인을 고친 뒤 영수증을 다시 남기고(quick-fix.sh seal) 커밋하세요." ;;
        quick-over:*)
          printf '%s' "
▶ quick 범위 초과 — ${why:-사유 조회 실패}.
   이 FID 는 명세 없이 태스크 문서만 있는 quick 경로입니다. quick 은 작고(구현 파일 수·변경 줄 수 상한 — 테스트·문서 제외)
   고위험 신호(인증·마이그레이션·스키마·공개 API·결제·개인정보·배포·인프라·파일 삭제·화면/인터페이스 문서)가 없는 수정만 받습니다.
   이 수정은 /maintain <설명> 으로 진행하세요 — 고친 내용은 작업 트리에 그대로 남습니다." ;;
        *)
          printf '%s' "
▶ quick 리뷰 미충족 — ${why:-사유 조회 실패}.
   code-reviewer-ko 를 'quick 경로: yes' 로 1회 호출해 통과 판정을 받으세요(보고서: .specops/${hfid:-<FID>}/reviews/${infer:-T1}-C-report.md).
   리뷰 뒤에 코드를 다시 고쳤으면 리뷰도 다시 받아야 합니다. 그다음 영수증을 다시 남기고(quick-fix.sh seal) 커밋하세요." ;;
      esac
      return 0 ;;
  esac
  [ "$cause" = "open-id-mismatch" ] || return 0
  decl=$(_declared_task_token "$cmd" 2>/dev/null || true)
  infer=$(_infer_commit_task "$cmd" 2>/dev/null || true)
  if [ -n "$decl" ] && [ -z "$infer" ]; then
    # (a0) 선언은 있는데 T숫자 로 해석되지 않았다(예: task-3) — 절단이 아니라 미해석이다.
    printf '%s' "
▶ receipt 경로가 열리지 않는 원인: 커밋 메시지의 Task: ${decl} 가 task id 로 해석되지 않았습니다.
   task id 는 숫자 전용(T1~Tn)입니다 — tasks.md 의 id 를 확인하고 커밋 메시지를 그 숫자 id 로 맞추세요(예: Task: T1)."
  elif [ -n "$decl" ] && [ "$decl" != "$infer" ]; then
    case "$decl" in
      "$infer"*)
        # (a) 선언 토큰이 해석 과정에서 잘렸다(T1a → T1) — 절단을 원인으로 말한다.
        printf '%s' "
▶ receipt 경로가 열리지 않는 원인: 커밋 메시지의 task id 가 tasks.md 의 id 와 일치하지 않습니다.
   커밋 메시지 선언: Task: ${decl}  →  훅이 해석한 id: ${infer}
   task id 는 숫자 전용(T1~Tn)입니다 — T1a 같은 접미사는 T1 로 잘려 존재하지 않는 receipt 를 찾습니다.
   tasks.md 의 id 를 확인하고 커밋 메시지를 그 숫자 id 로 맞추세요(예: Task: T1).
   tasks.md 에 접미사 id 가 있으면 T숫자로 재명명한 뒤 emit-context 를 재실행하세요." ;;
      *)
        # (a1) 선언이 T숫자 형식이 아니고, 해석 id 는 본문 산문에서 왔다 — 절단은 일어나지 않았다.
        printf '%s' "
▶ receipt 경로가 열리지 않는 원인: 커밋 메시지의 Task: ${decl} 는 task id 형식(T숫자)이 아니며, 훅은 본문의 다른 id(${infer})로 해석했습니다.
   선언과 해석이 다르면 receipt 를 신뢰할 수 없습니다 — Task: 줄을 tasks.md 의 숫자 id 로 쓰세요(예: Task: T1, task id 는 숫자 전용 T1~Tn)." ;;
    esac
  elif [ -n "$decl" ]; then
    # (b) 선언=해석인데 tasks.md 에 그 id 가 없다 — 절단은 일어나지 않았다.
    printf '%s' "
▶ receipt 경로가 열리지 않는 원인: tasks.md 에 해당 task id(${infer})가 없습니다.
   커밋 메시지의 Task: 값이 tasks.md 의 id 와 정확히 일치해야 receipt 를 찾을 수 있습니다.
   tasks.md 의 id 목록을 확인하고 커밋 메시지를 그 id 로 맞추세요(task id 는 숫자 전용 T1~Tn)."
  else
    # (b') 선언 없음 — 훅이 본문 산문에서 id 를 집었다. 존재하지 않는 Task: 줄을 언급하지 않는다.
    printf '%s' "
▶ receipt 경로가 열리지 않는 원인: tasks.md 에 해당 task id(${infer:-(없음)})가 없습니다.
   커밋 메시지에 Task: 선언이 없어 훅은 본문의 산문 id(${infer:-(없음)})를 task id 로 집었습니다.
   tasks.md 의 숫자 id 를 확인하고 커밋 메시지에 그 id 를 Task: T숫자 형식으로 명시하세요(예: Task: T1)."
  fi
}

# ── BYPASS 사유 분류 (면제 남용 축소 1 — 기록만, 판정 불변) ──────────────────
# 왜: 자유서술 사유만 쌓이면 "우회 횟수"만 남는 무정보 감사가 된다(20260716 지적).
#   분류는 판정을 바꾸지 않는다 — deny/allow 조건은 그대로, friction-log snippet 선두에
#   cat=<분류> 를 붙여 gbrain-friction 집계 축을 만든다. 미분류는 unclassified 로 둔다
#   (형식 함정 false-deny 금지 — 분류 실패가 우회를 막지 않는다).
# 카테고리: [implement-commit] 태스크 중간 커밋 · [session-boundary] 세션 경계 재검증 ·
#   [stale-reverify] stale 후 재실행 회피 · [tool-limit] 도구·훅 한계 · [urgent] 긴급 hotfix ·
#   그 외 unclassified. 대괄호 없이 써도 키워드로 추정한다(추정 실패=unclassified).
_bypass_category() {  # <reason> → 분류 토큰
  local r="${1:-}" low
  low=$(printf '%s' "$r" | tr '[:upper:]' '[:lower:]')
  # 명시 태그([분류])는 키워드 추정보다 우선한다 — 추정 키워드(session·implement 등)가 태그를 가로채지 않게 선검사.
  case "$low" in
    *"[implement-commit]"*) echo "implement-commit"; return 0 ;;
    *"[session-boundary]"*) echo "session-boundary"; return 0 ;;
    *"[stale-reverify]"*) echo "stale-reverify"; return 0 ;;
    *"[tool-limit]"*) echo "tool-limit"; return 0 ;;
    *"[urgent]"*) echo "urgent"; return 0 ;;
  esac
  case "$low" in
    *"[implement-commit]"*|*"중간 커밋"*|*"태스크"*"커밋"*|*"implement"*|*"receipt"*) echo "implement-commit" ;;
    *"[session-boundary]"*|*"세션"*|*"session"*) echo "session-boundary" ;;
    *"[stale-reverify]"*|*"stale"*|*"스태일"*) echo "stale-reverify" ;;
    *"[tool-limit]"*|*"도구 한계"*|*"훅 한계"*|*"jq"*|*"판정 불가"*) echo "tool-limit" ;;
    *"[urgent]"*|*"긴급"*|*"hotfix"*|*"핫픽스"*) echo "urgent" ;;
    *) echo "unclassified" ;;
  esac
}

# ── fail-open degraded 기록 (면제 남용 축소 3 — 기록만, allow 불변) ───────────
# 왜: 판정 불가(jq·rules·trigger 로드 실패 등)가 무음으로 allow 되면 "보호 중" 착각을
#   만든다. allow 는 유지하고(차단은 verify 누락 판정 시에만 — fail-open 계약) repo 레벨
#   friction-log(.specops/friction-log.jsonl, fid 없음)에 degraded 1줄을 남긴다.
#   .specops 부재면 기록 자체가 월권이므로 스킵한다. 모든 실패는 || true 로 삼킨다.
_log_degraded() {  # <rule_id> <snippet> → 0 항상(기록 실패해도 호출자 흐름 불변)
  local rid="${1:-GOVERNANCE-DEGRADED}" snip="${2:-}"
  [ -d ".specops" ] || return 0
  declare -F log_friction >/dev/null 2>&1 || return 0
  log_friction "" "$rid" 1 "$snip" 0 2>/dev/null || true
  return 0
}

# ── "이 명령은 PR 생성인가" 의 단일 표기 (20261009) ───────────────────────────
# R-2 트리거가 `gh pr -R o/r create`·`gh -R o/r pr create` 를 인식하게 된 뒤에도, 그 뒤에 서는 세 판정
#   (PR 범위로 볼 것인가 `_cmd_is_pr_create_only` · batch 게이트 · release-ready 게이트)은 저마다 `gh pr create` 를
#   글자 그대로 찾았다 — 인식은 되는데 PR 범위가 아니라 작업트리로 판정돼, 문서 하나만 dirty 면 커밋된 미검증 코드의
#   PR 이 면제됐다. 세 곳이 이 한 정규식을 쓴다(명령 위치 앵커 없음 — 트리거가 이미 걸러 준 입력을 받는다).
_PR_CREATE_FLAG='((-R|--repo)[[:space:]]+[^[:space:]]+[[:space:]]+|--repo=[^[:space:]]+[[:space:]]+)*'
_PR_CREATE_RE="gh[[:space:]]+${_PR_CREATE_FLAG}pr[[:space:]]+${_PR_CREATE_FLAG}(create|new)([^[:alnum:]_-]|\$)"

# ── 줄 연속 잇기 (20261009) ───────────────────────────────────────────────────
# `git \` + 개행 + `commit` 은 한 명령인데 트리거 grep 은 줄 단위라 둘로 보고 놓쳤다. 역슬래시-개행을 공백으로 바꾼다.
#   인용 문자열 안의 역슬래시-개행도 함께 바뀌지만 그 본문은 뒤이은 _strip_quoted_strings 가 지운다.
#   빠른 경로 — 해당 표기가 없으면 바이트 동일 반환.
_join_line_continuations() {
  local nl=$'\n'
  case "$1" in *\\"$nl"*) printf '%s' "${1//\\$nl/ }" ;; *) printf '%s' "$1" ;; esac
}

# ── 꺼진 차단 훅의 흔적 (20261009) ────────────────────────────────────────────
# 인라인 우회는 사유를 요구하고 기록되는데, `.specops/config.yaml` 한 줄로 끄는 길은 아무 기록도 남기지 않았다.
#   그 파일은 모델도 쓸 수 있고 문서 면제 클래스다. 끄는 것은 막지 않는다(사용자 주권) — 꺼진 채 커밋·PR 이
#   나갔다는 사실만 repo 레벨 friction-log 에 남긴다. 커밋·PR 이 아닌 명령과 `.specops/` 없는 저장소에는 남기지 않는다.
#   stdin: PreToolUse JSON · $1 = 플러그인 루트. 모든 실패는 무음(호출자는 어차피 allow 한다).
_note_governance_disabled() {
  local root="${1:-}" input cmd re
  command -v jq >/dev/null 2>&1 || return 0
  input=$(cat 2>/dev/null) || return 0
  if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "${CLAUDE_PROJECT_DIR:-}" ]; then cd "$CLAUDE_PROJECT_DIR" 2>/dev/null || return 0; fi
  [ "$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null)" = "Bash" ] || return 0
  cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
  ! declare -F specops_top_enter >/dev/null || specops_top_enter || true
  re=$(jq -rs '[.[]|select(.id=="R-1" or .id=="R-2")|.trigger_pattern|select(.!=null)]|join("|")' "$root/hooks/rules.jsonl" 2>/dev/null)
  [ -n "$cmd" ] && [ -n "$re" ] || return 0
  grep -Eq "$re" <<< "$(_trigger_scan_text "$(_strip_heredoc_bodies "$cmd")")" || return 0
  # `.specops/` 없는 저장소에는 남기지 않는다 — 그 판정은 _log_degraded 가 한다(관할 한정).
  #   차단 훅은 설정 파일로만 꺼진다 — 프로파일 환경변수(strict·standard·minimal)는 셋 다 이 훅을 켠 채 둔다.
  _log_degraded "GOVERNANCE-DISABLED" "pretool-governance 가 꺼진 상태에서 실행(.specops/config.yaml 의 hooks 설정): ${cmd:0:100}"
}

# ── 트리거 판정용 문자열 (20261009) ───────────────────────────────────────────
# 줄 연속을 이은 문자열과 **잇지 않은 원문**을 둘 다 낸다 — grep 은 어느 쪽에 걸려도 트리거다.
#   이은 것만 보면 종전에 막히던 실커밋이 열린다: 주석 줄 끝의 `\` 와 `\\`(이스케이프된 역슬래시)는 줄을 잇지 않아
#   다음 줄의 `git commit` 이 실제로 실행되는데, 이으면 앞 줄 뒤에 붙어 명령 자리를 잃는다. 셸 문법(주석·이스케이프·인용)을
#   흉내내 구분하지 않고 양쪽을 본다 — 새 전처리는 인식을 넓히기만 한다(차단 우세).
#   $1 = heredoc 본문을 벗긴 명령. 줄 연속이 없으면 한 번만 낸다.
_trigger_scan_text() {
  local j; j=$(_join_line_continuations "$1")
  _strip_quoted_strings "$j"
  [ "$j" = "$1" ] || { printf '\n'; _strip_quoted_strings "$1"; }
}

# ── 실행 증거 축의 진단값 (20261009) ──────────────────────────────────────────
# ok | missing | otherfid — **진단 전용**이라 allow/deny 를 바꾸지 않는다. otherfid 는 "러너가 돌긴 했는데 다른 FID 를
#   검증했다" 다: 그때 "이 세션에 러너 실행 기록이 없습니다" 라고 말하면 거짓 원인이다(방금 돌린 러너를 또 돌리게 한다).
_exec_cause() {
  [ "${1:-1}" -eq 1 ] 2>/dev/null || { printf 'ok'; return 0; }
  [ "${_EXEC_OTHER_FID:-0}" = "1" ] && printf 'otherfid' || printf 'missing'
}

# ── STALE 인데도 R-1 을 막지 않는 세 경우 (20261009 · ①' 20261113) ──────────────────────────
# rc 0 = 막는다 · rc 1 = 막지 않는다(종전 판정 경로로 흘려보낸다 — 실행 증거·앵커는 그대로 요구된다).
#   ① 전체 스위트가 **지금 이 트리**에서 통과했다. run-all.sh 는 `VERIFY: PASS` 를 내는 정식 러너인데 판정 상태를
#      갱신하지 않는다 — 통과 마커(.full-suite-pass)의 지문이 현재 비문서 트리와 같으면 그 변경은 검증된 것이다.
#      마커가 있을 때만 잰다: 지문 계산이 한 번 더 든다(추적 파일이 수천 개면 초 단위 — 마커 없는 하류 저장소에서 헛돈다).
#   ①' 관련 스위트가 **지금 이 트리**에서 변경이 닿는 스위트를 전부 덮어 통과했다(20261113-commit-gate-related-evidence).
#      판정은 related-suite-fresh.sh 한 곳(rc 0 = FRESH)이 한다 — 통과 기록(.related-suite-pass)이 있을 때만 부른다
#      (스위트 고르기 실측: 이 트리 변경 21파일에 10초 · 2026-11-13 · 머신 부하에 따라 더 길다. 훅은 커밋마다 돌지만
#      이 비용은 통과 기록이 있고 판정이 STALE 인 커밋마다 1회다). 판정기 실패·부재(rc≠0)는 막는 쪽으로 흐른다.
#   ② 달라진 것이 **이 커밋에 실리지 않는 파일**뿐이다 — 추적하지 않는 파일(로그·캐시·.DS_Store)이 생기거나 바뀌었다.
#      **커밋만 실행하는 명령일 때만** 적용한다. 훅이 보는 것은 명령 실행 전의 인덱스라, 같은 명령이 커밋 전에 다른 일을
#      하면(`git add`·`xargs git add`·`find -exec`·`sh -c`·`git config core.hooksPath`·`git diff --output=` …) 그 사이
#      인덱스·작업트리가 바뀔 수 있다. 무엇이 안전한지 명령 글자로 가려내려 하지 않는다 — 두 번 시도했고 두 번 다
#      새는 표기가 나왔다(낱말 찾기 → 메시지의 `add` 에 걸림 · 하위명령 목록 → 감싼 git 과 쓰기 옵션을 놓침).
#      문서 전용 커밋의 범위 판정이 쓰는 `_commit_scope_is_staged`(안전 prelude 뒤의 `git commit [-m|-F|-q]` 한 줄 —
#      compound·경로 인자·명령 치환·모르는 옵션은 전부 거부)를 그대로 쓴다. `-a` 만 더 받는다: 추적 파일의 작업트리
#      내용은 추적 지문이 이미 본다.
#   어느 쪽도 확인되지 않으면 막는다.
_vs_stale_blocks() {
  local fid="$1" cmd="${2:-}" dir="${_VERIFICATION_STATE_SH%/*}" top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
  [ -n "$top" ] && [ -f "$top/.specops/.full-suite-pass" ] && bash "$dir/full-suite-fresh.sh" >/dev/null 2>&1 && return 1
  [ -n "$top" ] && [ -f "$top/.specops/.related-suite-pass" ] && bash "$dir/related-suite-fresh.sh" >/dev/null 2>&1 && return 1
  # `-a`·`--all`·`-am` 을 벗긴 뒤 묻는다(인용 안의 글자도 함께 바뀌지만 판정기는 인용 내용을 보지 않는다).
  cmd=$(printf '%s' "$cmd" | sed -E 's/(^|[[:space:]])(-a|--all)([[:space:]]|$)/\1\3/g; s/(^|[[:space:]])-am([[:space:]])/\1-m\2/g')
  _commit_scope_is_staged "$cmd" || return 0
  [ "$(SPECOPS_ROOT=".specops" bash "$_VERIFICATION_STATE_SH" stale-scope "$fid" 2>/dev/null)" = "untracked-only" ] && return 1
  return 0
}

# ── 판정 git 대상 (20261016-hook-worktree-target) ─────────────────────────────
# 훅은 프로젝트 폴더(CLAUDE_PROJECT_DIR)로 이동해 .specops·관할·FID 를 읽는다. 그런데 세션 셸이 같은 저장소의
#   다른 작업 트리(.worktrees/<FID>)에 있으면 커밋·PR 의 대상은 그 worktree 다 — 메인 트리의 staged·지문으로
#   판정하면 유효 receipt 가 "무효" 로 막힌다(하류 실기록: 우회 51건).
# 왜 cd 가 아니라 env 인가: worktree 에는 .specops 가 없을 수 있다(gitignore). 판정 위치를 옮기면 관할 밖 allow 가
#   된다(실측). 그래서 .specops 는 프로젝트 폴더에 두고 git 조회만 GIT_DIR·GIT_WORK_TREE 로 돌린다 — export 는
#   훅 프로세스와 그 자식 판정 스크립트 안에서만 산다.
# stdout: 대상이 바뀔 때만 2줄(작업 트리 최상위 · 절대 git 디렉터리). 판정 불가는 무출력(종전 판정).
_gov_git_target() {
  local cwd="${1:-}" proj="${2:-$PWD}" ctop ptop ccd pcd gd
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}" ] || return 0
  [ -n "$cwd" ] && [ -d "$cwd" ] || return 0
  [ "$cwd" = "$proj" ] && return 0
  ctop=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || return 0
  ptop=$(git -C "$proj" rev-parse --show-toplevel 2>/dev/null) || return 0
  [ -n "$ctop" ] && [ -n "$ptop" ] && [ "$ctop" != "$ptop" ] || return 0
  ccd=$(cd "$ctop" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 0
  pcd=$(cd "$ptop" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 0
  [ -n "$ccd" ] && [ "$ccd" = "$pcd" ] || return 0
  gd=$(git -C "$ctop" rev-parse --absolute-git-dir 2>/dev/null) || return 0
  [ -n "$gd" ] || return 0
  printf '%s\n%s\n' "$ctop" "$gd"
}

# 명령이 스스로 git 대상을 옮기면(cd·pushd·popd·-C·--git-dir·--work-tree·GIT_DIR=·GIT_WORK_TREE=) 셸 위치로
#   판정 대상을 바꾸지 않는다 — 셸이 worktree 인데 `cd <메인> && git commit` 이면 실제 커밋은 메인에서 일어난다.
#   worktree 기준으로 보면 검증 안 된 메인 커밋이 열린다(외부 critic 지적 — 이 변경이 새로 만들 구멍). 그 경우는
#   종전 판정(프로젝트 폴더)이다. `make -C` 같은 무관한 -C 도 걸리지만 종전 판정으로 떨어질 뿐이다(안전 쪽).
#   $1 = 인용·heredoc 을 벗긴 명령. rc 0 = 옮긴다.
_gov_cmd_moves_git() {
  grep -Eq '(^|[;&|({`[:space:]])(cd|pushd|popd)([[:space:];&|)]|$)|(^|[[:space:]])(-C|--git-dir|--work-tree)([[:space:]=]|$)|(^|[;&|({`[:space:]])GIT_(DIR|WORK_TREE)=' <<< "${1:-}"
}

# 호출자 셸에서 직접 부른다(서브셸이면 export 가 사라진다). $1 = 훅 입력의 cwd.
_gov_apply_git_target() {
  local t
  t=$(_gov_git_target "${1:-}" "$PWD")
  [ -n "$t" ] || return 0
  _GOV_TARGET_WT=${t%%$'\n'*}
  GIT_WORK_TREE=$_GOV_TARGET_WT
  GIT_DIR=${t#*$'\n'}
  export GIT_DIR GIT_WORK_TREE
}

# 옮길 작업 트리의 브랜치가 feat/batch-… 이고 현재 루트(PWD)에 그 이름의 ACTIVE 마커가 있는가 (20261106-hook-root-batch-freecomment)
#   배치 게이트(_batch_pr_gate·release-ready)가 PWD 상대로 마커를 읽고 `feat/$(basename 마커 디렉터리)` 로 브랜치와 대조한다 —
#   루트를 옮기면 프로젝트 폴더의 마커가 안 보여 게이트가 조용히 꺼졌다(v3.1.13). 판별은 _batch_pr_gate 와 같은 루프다 —
#   마커 디렉터리 이름이 이미 batch-… 이므로 접두를 더 붙이지 않고, queue.md 가 없으면 게이트가 꺼진 상태라 가드도 작용하지 않는다.
#   $1 = 작업 트리 최상위. rc 0 = 있음.
_gov_batch_marker_here() {
  local br m d
  br=$(git -C "${1:-}" symbolic-ref --short HEAD 2>/dev/null) || return 1
  for m in "$PWD"/.specops/batch-*/ACTIVE; do
    [ -f "$m" ] || continue
    d=$(dirname "$m")
    [ "$br" = "feat/$(basename "$d")" ] && [ -f "$d/queue.md" ] && return 0
  done
  return 1
}

# 셸이 자기 기록을 가진 다른 작업 트리면 판정·기록 루트를 그쪽으로 (20261106-worktree-specops-root)
#   기록 스크립트(specops-root.sh)는 자기 기록 worktree 에 쓴다 — 훅이 프로젝트 폴더를 읽으면 다른 FID 로 판정했다
#   (데스크톱 worktree 세션 실측: 커밋 우회 21건). 자기 기록이 없으면(없음·빈 폴더·추적 사본·링크) 종전 판정이고,
#   자기 기록인지는 `_sr_wt_owns_record`(그 FID 폴더에 git 추적 안 된 파일이 있음) 하나로 본다 — 기록 스크립트와 같은 기준이다.
#   종전엔 session-progress.md 가 git 추적이면 여기서 멈췄는데, /init-project 기본 구조가 그 파일을 추적하므로 하류 worktree 는
#   검증을 통과하고도 늘 프로젝트 폴더의 다른 FID 로 막혔다(20261228 하류 실측). 추적 사본뿐인 worktree 는 이 기준이 거른다.
#   프로젝트 폴더가 관할 밖이면 옮기지 않는다 — 판정을 옮겨 관할을 넓히거나 "없음 → allow" 구멍을 만들지 않는다.
#   배치 마커가 현재 루트에 있으면 옮기지 않는다(_gov_batch_marker_here) — 배치 게이트가 프로젝트 폴더의 마커를 읽는다.
#   호출자 셸에서 직접 부른다(cd 가 살아야 한다). $1 = 작업 트리 최상위(기본 _GOV_TARGET_WT). 항상 rc 0.
_gov_apply_record_root() {
  local wt="${1:-${_GOV_TARGET_WT:-}}" fid
  _GOV_RECORD_ROOT_HELD=   # 배치 가드가 실제로 막았을 때만 batch (안내가 실제 이유를 말하도록)
  [ -d "$PWD/.specops" ] && [ ! -L "$PWD/.specops" ] || return 0
  [ -n "$wt" ] && [ -d "$wt/.specops" ] && [ ! -L "$wt/.specops" ] || return 0
  ! [ "$wt/.specops" -ef "$PWD/.specops" ] || return 0
  declare -F _sr_wt_owns_record >/dev/null 2>&1 || return 0
  fid=$(cd "$wt" 2>/dev/null && detect_fid 2>/dev/null) || return 0
  [ -n "$fid" ] || return 0
  _sr_wt_owns_record "$fid" "$wt" || return 0
  _gov_batch_marker_here "$wt" && { _GOV_RECORD_ROOT_HELD=batch; return 0; }   # 배치 마커가 현재 루트에 있으면 옮기지 않는다 — 종전 판정(v3.1.12)
  cd "$wt" 2>/dev/null || return 0
  _GOV_RECORD_ROOT=$wt
}

# deny 사유 끝에 붙인다 — 막혔을 때 어디를 봤는지 알아야 우회로 가지 않는다. 대상이 그대로면 빈 값.
#   $1 = 플러그인 루트 · $2 = FID(빈 값 가능).
_gov_target_note() {
  local root="${1:-}" fid="${2:-}"
  [ -n "${_GOV_TARGET_WT:-}" ] || return 0
  printf '\n\n판정 기준 worktree: %s (기록·관할은 %s/.specops)' "$_GOV_TARGET_WT" "$PWD"
  # 위 안내의 조회 명령(verification-state.sh current 등)을 worktree 셸에서 그대로 돌리면 이 판정과 다른 값을 본다
  #   (plan-reviewer 1회차 실측: worktree 에서 NOT_RUN · 메인에서 STALE · 훅은 PASS). 같은 값을 보는 형태를 적는다.
  printf '\n   이 판정과 같은 값으로 조회하려면: cd %q && GIT_DIR=%q GIT_WORK_TREE=%q bash %q current %s' \
    "$PWD" "${GIT_DIR:-}" "$_GOV_TARGET_WT" "$root/scripts/_internal/verification-state.sh" "${fid:-<FID>}"
  if [ -d "$_GOV_TARGET_WT/.specops" ] && ! [ "$_GOV_TARGET_WT/.specops" -ef "$PWD/.specops" ]; then
    if [ "${_GOV_RECORD_ROOT_HELD:-}" = batch ]; then
      printf '\n⚠️ 프로젝트 폴더에 이 브랜치의 배치 마커가 있어 worktree 기록으로 옮기지 않고 프로젝트 폴더 기록으로 판정했습니다.'
    else
      printf '\n⚠️ worktree 에 .specops 가 있지만 이 FID 의 자기 기록이 없어(없음·빈 폴더·링크·추적 사본) 프로젝트 폴더 기록으로 판정했습니다.'
    fi
  fi
}

# ── 이동한 커밋의 문서 면제 (20261016-docs-exempt-moved-target) ──────────────────
# 명령이 git 위치를 옮겼는데 그곳이 프로젝트(현재 폴더)와 같은 작업 트리라고 확인되지 않으면 rc 0.
#   문서 전용 면제는 현재 폴더의 변경을 본다 — 명령이 다른 worktree 로 옮겨 커밋하면 그 커밋은 면제 판정이 보지
#   않은 범위다(메인이 문서만 바뀐 상태면 다른 worktree 의 코드가 검증 없이 면제됐다 — 재현 4형태).
#   같은 작업 트리(cd 프로젝트 자신·하위 폴더)는 종전 면제를 유지한다(실측 면제 6건이 이 꼴).
#   확인하지 못하는 위치는 옮긴 것으로 본다 — 인용으로 감싼 경로(호출부가 본문을 지워 빈 따옴표만 남는다)·
#   $변수·`·~·cd -·popd·인자 없는 cd·없는 폴더. _is_safe_prelude_line 은 바꾸지 않는다(문자열 판정 — 20260910):
#   이 함수는 면제를 거두는 쪽으로만 쓰인다.
#   상대 경로는 **셸 위치**(훅이 입력 cwd 로 채우는 _GOV_INPUT_CWD — 없으면 현재 폴더) 기준으로 푼다: 셸이
#   worktree 면 `cd src` 는 그 worktree 의 src 다(plan-reviewer 1회차 실측 — 프로젝트 기준으로 풀면 면제가 남았다).
#   --work-tree·GIT_WORK_TREE 만 주고 git 디렉터리를 주지 않으면 git 은 셸 위치의 저장소(index)로 커밋하므로 그것도 본다.
#   이동이 둘 이상인데 그중 상대 경로가 있으면 확인 불가로 본다 — 홉을 이어 풀지 않기 때문이다(외부 critic 지적:
#   `cd .worktrees && cd x` 를 홉마다 따로 풀면 "같은 트리" 로 잘못 답할 수 있다).
#   $1 = 명령. 인용·heredoc 본문은 여기서 벗긴다 — 호출부마다 전처리가 달라도(scope-explain 은 원문을 넘긴다) 커밋
#   메시지 속 `cd x` 가 이동으로 읽히지 않고, 인용으로 감싼 경로는 빈 따옴표가 되어 확인 불가로 떨어진다.
_gov_cmd_moves_elsewhere() {
  local c base="${_GOV_INPUT_CWD:-$PWD}" top gd kind tok list wtx=0 gdt=0 n=0 rel=0
  c=$(_strip_heredoc_bodies "${1:-}")
  # 따옴표로 감싼 **문자 그대로의 절대 경로**(`cd "/a/b"`·`cd '/a/b'`·`-C "/a/b"`)는 벗기기 전에 풀어 읽는다 (20261204) —
  #   벗기면 빈 따옴표만 남아 "확인 불가 = 옮김" 이 되어, 같은 트리로 가는 `cd "<프로젝트 경로>" && git commit` 이 문서 면제를 잃었다.
  #   `$`·백틱·`~`·공백·역슬래시가 든 경로는 풀지 않는다(변수·치환은 확인 불가 그대로) — 풀어도 아래 같은 트리 검사를 지난다.
  c=$(printf '%s' "$c" | sed -E \
    -e 's/(^|[;&|({`[:space:]])(cd|pushd|-C)[[:space:]]+"(\/[^"$`~[:space:]\\]*)"/\1\2 \3/g' \
    -e $'s/(^|[;&|({`[:space:]])(cd|pushd|-C)[[:space:]]+\'(\\/[^\'$`~[:space:]\\\\]*)\'/\\1\\2 \\3/g')
  c=$(_strip_quoted_strings "$c")
  # git 이 아닌 명령의 `-C`(`grep -C 2`·`tar -C dir`)는 git 의 작업 폴더 옵션이 아니다 — git 낱말이 없는 조각에서는 지운다 (20261204).
  #   git 낱말이 있는 조각의 `-C` 는 종전대로 이동으로 본다(`git grep -C 2` 같은 드문 꼴도 안전한 쪽 = 옮김으로 남는다).
  c=$(printf '%s\n' "$c" | tr ';&|' '\n\n\n' | while IFS= read -r _s; do
        if [[ "$_s" == *git* ]]; then printf '%s\n' "$_s"; else printf '%s\n' "${_s//-C /-X }"; fi
      done)
  _gov_cmd_moves_git "$c" || return 1
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 0
  gd=$(git rev-parse --absolute-git-dir 2>/dev/null) || return 0
  grep -Eq '(^|[;&|({`[:space:]])popd([[:space:];&|)]|$)|(^|[;&|({`[:space:]])(cd|pushd)[[:space:]]*($|[;&|)])' <<< "$c" && return 0
  list=$(grep -oE '(^|[;&|({`[:space:]])(cd|pushd)[[:space:]]+[^;&|[:space:]]*|(^|[[:space:]])-C[[:space:]]+[^;&|[:space:]]*|--work-tree(=|[[:space:]]+)[^;&|[:space:]]*|--git-dir(=|[[:space:]]+)[^;&|[:space:]]*|GIT_WORK_TREE=[^;&|[:space:]]*|GIT_DIR=[^;&|[:space:]]*' <<< "$c" \
    | sed -E 's/^[;&|({`[:space:]]+//; s/^(cd|pushd|-C)[[:space:]]+/wt /; s/^--work-tree(=|[[:space:]]+)/wx /; s/^GIT_WORK_TREE=/wx /; s/^--git-dir(=|[[:space:]]+)/gd /; s/^GIT_DIR=/gd /')
  [ -n "$list" ] || return 0
  n=$(printf '%s\n' "$list" | grep -c .)
  rel=$(printf '%s\n' "$list" | awk '$2 !~ /^\// { r = 1 } END { print r + 0 }')
  [ "$n" -gt 1 ] && [ "$rel" = 1 ] && return 0
  while read -r kind tok; do
    [ -n "$kind" ] || continue
    case "$tok" in ''|-|*'$'*|*'`'*|'~'*|*\"*|*\'*) return 0 ;; esac
    case "$tok" in /*) ;; *) [ -d "$base" ] || return 0; tok="$base/$tok" ;; esac
    if [ "$kind" = gd ]; then
      gdt=1
      [ "$(git --git-dir="$tok" rev-parse --absolute-git-dir 2>/dev/null)" = "$gd" ] || return 0
    else
      [ "$kind" = wx ] && wtx=1
      [ -d "$tok" ] || return 0
      [ "$(git -C "$tok" rev-parse --show-toplevel 2>/dev/null)" = "$top" ] || return 0
    fi
  done <<< "$list"
  if [ "$wtx" = 1 ] && [ "$gdt" = 0 ]; then
    [ -d "$base" ] && [ "$(git -C "$base" rev-parse --absolute-git-dir 2>/dev/null)" = "$gd" ] || return 0
  fi
  return 1
}

# ── 같은 호출 안에서 커밋 앞에 선 변조 (20261117 · 12회차 평가 재현) ──────────────────
# 문서 전용 면제는 **훅이 도는 시점**의 변경 목록을 본다. 같은 호출에서 커밋보다 먼저 파일·index 를 바꾸는 명령이 돌면
#   그 변경은 목록에 없다 — README 만 dirty 인 상태에서 `echo x > evil.sh && git add evil.sh && git commit` 이
#   실행 증거 없이 열렸다(`sed -i … && git commit -am` · `git checkout br -- f` · `git mv README.md r.sh` 도 같다).
#   명령을 조각(`&&`·`||`·`;`·`|`·`&`·개행)으로 나눠 **끝까지** 훑는다. rc 0 = 목록을 믿을 수 없다:
#     · 믿는 조각이 아닌 것이 지나간 뒤에 커밋 조각이 온다 — 첫 커밋 뒤의 둘째 커밋도 같다(독립 리뷰 H1)
#     · 커밋 조각이 커밋 전에 다른 것을 돌린다 — 명령 치환(`$(cat <<'EOF'` 로 **줄이 끝나는** 한 꼴만 두고, 그 뒤는
#       종결자 낱말과 닫는 `)"` 만 허용 — H2) · `-c user.*`·`commit.gpgsign` 밖의 git 설정(`core.fsmonitor`·`core.hooksPath` — H4) ·
#       작성자·시각·로케일 밖의 env 접두(`GIT_CONFIG_*`·`GIT_EXTERNAL_DIFF`)
#     · 알아보지 못한 꼴의 커밋(제어문 안 · `timeout N`) — 어느 조각이 커밋인지 모르면 앞뒤를 가를 수 없다
#   믿는 조각: `git add`·`git stage`(싣는 대상은 작업트리 변경 + untracked 로 이미 목록에 있다 — ignore 를 뚫는 `-f`,
#   모드를 바꾸는 `--chmod` 는 뺀다) · 쓰지 않는 git(status·diff·log·show·branch·rev-parse·remote·ls-files·fetch —
#   파일을 쓰는 `--output`, 외부 명령을 부르는 `--ext-diff` 는 뺀다 — H3) · 새 브랜치만 만드는 `git checkout -b <이름>`·
#   `git switch -c <이름>` · `cd`·`pushd`(위치는 _gov_cmd_moves_elsewhere 가 본다) · `true`·`:`·`pwd`·`ls` ·
#   리다이렉션 없는 `echo`·`printf`. env 접두가 붙은 조각은 믿지 않는다(`GIT_EXTERNAL_DIFF=… git diff`).
#   rc 1 = 변조 없음(또는 명령 없음). 이 함수는 면제를 **거두는 쪽으로만** 쓰인다 — 틀려도 검증을 요구할 뿐이다.
#   알려진 한계: 인용 안의 `<<` 를 heredoc 으로 읽는 스트리퍼를 속이는 꼴(H5)은 여기서 못 본다 — 트리거 판정과 같은 뿌리다.
#   조각마다 프로세스를 띄우지 않는다(`[[ =~ ]]` — 훅은 hot path).
_gov_cmd_mutates_before_commit() {
  local c seg body tok names gopts skip _NL=$'\n' mutated=0 seen=0 insub=0
  local re_env='^([A-Za-z_][A-Za-z0-9_]*)=[^[:space:]]*[[:space:]]+(.*)$'
  local re_wrap='^([A-Za-z0-9_.~/-]*/)?(rtk|proxy|command|builtin|exec|nohup)[[:space:]]+(.*)$'
  local re_commit='^([A-Za-z0-9_.~/-]*/)?git(([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+|[[:space:]]+--?[A-Za-z][^[:space:]]*)*)[[:space:]]+commit([[:space:]].*)?$'
  local re_anycommit='(^|[^[:alnum:]_])git[[:space:]]+([^[:space:]]+[[:space:]]+)*commit([[:space:]]|$)'
  local re_git='^([A-Za-z0-9_.~/-]*/)?git([[:space:]]+--no-pager)?[[:space:]]+(.*)$'
  local re_gitsafe='^(add|stage|status|diff|log|show|branch|rev-parse|remote|ls-files|fetch)([[:space:]].*)?$'
  local re_newbranch='^(checkout[[:space:]]+-b|switch[[:space:]]+-c)[[:space:]]+[A-Za-z0-9_./-]+$'
  local re_gitwrite='(^|[[:space:]])(--output|--ext-diff|--chmod|--force)([=[:space:]]|$)'
  local re_addforce='^(add|stage)[[:space:]](.*[[:space:]])?-[A-Za-z]*f'
  local re_plain='^((cd|pushd|ls|echo|printf)([[:space:]].*)?|true|:|pwd)$'
  local re_names='^(GIT_(AUTHOR|COMMITTER)_(NAME|EMAIL|DATE)|SPECOPS_[A-Z_]+|TZ|LANG|LC_[A-Z]+)$'
  local re_cfg='^(user\.(name|email)|commit\.gpgsign)='
  local re_cat='^(.*)\$\(cat[[:space:]]+<<-?[[:space:]]*["'"'"']?[A-Za-z_][A-Za-z0-9_]*["'"'"']?$'
  local re_word='^[A-Za-z_][A-Za-z0-9_]*$'
  local re_close='^\)["'"'"']?$'
  local re_trim='^[[:space:]({]*(.*[^[:space:]}])[[:space:]}]*$'
  c=$(_strip_quoted_strings "$(_strip_heredoc_bodies "${1:-}")")
  [ -n "$c" ] || return 1
  c=${c//\\$_NL/ }
  # fd 복제·/dev/null 로 버리는 리다이렉션은 파일을 만들지 않는다 — 조각 판정 전에 지우고, 분리자를 개행으로 바꾼다
  c=$(sed -E 's/[0-9]*>&[0-9-]+//g; s/&>[[:space:]]*\/dev\/null//g; s/[0-9]*>>?[[:space:]]*\/dev\/null//g; s/&&|\|\||[;|&]/\'"$_NL"'/g' <<< "$c")
  while IFS= read -r seg; do
    [[ $seg =~ $re_trim ]] || continue      # 앞의 공백·`(`·`{` 와 뒤의 공백·`}` 를 뗀다 — 빈 조각은 건너뛴다
    seg=${BASH_REMATCH[1]}
    if [ "$insub" = 1 ]; then   # `$(cat <<'EOF'` 안 — 종결자 낱말과 닫는 괄호만
      [[ $seg =~ $re_word ]] && continue
      [[ $seg =~ $re_close ]] && { insub=0; continue; }
      return 0
    fi
    body=$seg; names=""
    while :; do
      if [[ $body =~ $re_env ]]; then names="$names ${BASH_REMATCH[1]}"; body=${BASH_REMATCH[2]}
      elif [[ $body =~ $re_wrap ]]; then body=${BASH_REMATCH[3]}
      else break; fi
    done
    if [[ $body =~ $re_commit ]]; then
      gopts=${BASH_REMATCH[2]}
      [ "$mutated" = 1 ] && return 0
      seen=1; skip=""
      for tok in $names; do [[ $tok =~ $re_names ]] || return 0; done
      for tok in $gopts; do
        case "$skip" in
          c) skip=""; [[ $tok =~ $re_cfg ]] || return 0; continue ;;
          C) skip=""; continue ;;
        esac
        case "$tok" in -c) skip=c ;; -C) skip=C ;; --no-pager) ;; *) return 0 ;; esac
      done
      case "$seg" in
        *'$('*|*'`'*|*'<('*|*'>('*)
          [[ $seg =~ $re_cat ]] || return 0
          case "${BASH_REMATCH[1]}" in *'$('*|*'`'*|*'<('*|*'>('*) return 0 ;; esac
          insub=1 ;;
      esac
      continue
    fi
    # 커밋이 아닌 조각 — 믿는 조각이 아니면 변조로 센다. 알아보지 못한 꼴의 커밋이면 가를 수 없다
    if [ -z "$names" ]; then
      case "$seg" in *'>'*|*'<('*|*'$('*|*'`'*) ;; *)
        if [[ $body =~ $re_git ]]; then
          tok=${BASH_REMATCH[3]}
          if [[ $tok =~ $re_newbranch ]]; then continue; fi
          if [[ $tok =~ $re_gitsafe ]] && ! [[ $tok =~ $re_gitwrite ]] && ! [[ $tok =~ $re_addforce ]]; then continue; fi
        elif [[ $body =~ $re_plain ]]; then continue
        fi ;;
      esac
    fi
    [[ $seg =~ $re_anycommit ]] && return 0
    mutated=1
  done <<EOF
$c
EOF
  [ "$insub" = 1 ] && return 0
  [ "$seen" = 0 ] && [ "$mutated" = 1 ] && return 0
  return 1
}

# deny 사유에 붙인다 — 면제를 거둔 이유를 모르면 우회로 간다. 옮기지 않았거나 같은 작업 트리면 빈 값.
_gov_moved_note() {
  _gov_cmd_moves_elsewhere "${1:-}" || return 0
  printf '\n\n※ 명령이 다른 작업 트리로 옮겨 문서 면제를 적용하지 않았습니다 — 옮긴 곳의 변경은 이 판정이 보지 않으므로 문서만 바꾼 커밋이어도 면제하지 않습니다. 그 폴더로 셸을 옮긴 뒤 맨 `git commit` 을 쓰면 그곳 기준으로 판정됩니다.'
}

# deny 사유에 붙인다 — 커밋 앞 조각 때문에 문서 면제를 거뒀으면 그 이유와 푸는 법을 알린다.
#   변경 목록이 문서뿐이라 면제될 뻔한 경우에만이다(is_docs_only_change 가 _GOV_PRELUDE_HELD 를 세운다) — 코드가 dirty 라
#   어차피 면제가 아닌 커밋에 붙이면 엉뚱한 안내가 된다(독립 리뷰 재현: `npm test && git commit -am x`).
_gov_prelude_note() {
  [ "${_GOV_PRELUDE_HELD:-}" = 1 ] || return 0
  printf '\n\n※ 같은 호출에서 커밋보다 먼저 파일을 만들거나 고칠 수 있는 명령이 돌아 문서 면제를 적용하지 않았습니다 — 그 변경은 이 판정이 보지 못합니다. 문서만 바꾼 커밋이면 그 명령을 먼저 따로 실행하고 `git add` 와 `git commit` 만 다시 내세요(한 호출에 커밋은 한 번).'
}

# deny 사유에 붙인다 — **어느 파일 때문인지** (20261224). 하류 실측: 22개 중 잠금 파일 1개가 코드라 막혔는데 안내에 이름이 없어,
#   모델이 "문서 커밋도 막힌다" 로 읽고 그 뒤 문서뿐인 커밋까지 막히기 전에 우회했다.
#   목록은 방금 면제 판정(is_docs_only_change)이 본 것을 그대로 쓴다 — 다시 구하면 판정과 안내가 갈라진다. 못 봤으면 빈 값.
#   $1 = 규칙(R-1|R-2) · $2 = 인용을 걷어 낸 명령.
_gov_code_files_note() {
  local files="${_SPECOPS_SCOPE_FILES:-${_GOV_HELD_FILES:-}}" f plugin_rc=1 total=0 code=0 shown="" staged
  [ -n "$files" ] || return 0
  fc::is_plugin_repo && plugin_rc=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    total=$((total+1))
    fc::is_doc "$f" "$plugin_rc" && continue
    code=$((code+1))
    [ "$code" -le 5 ] && shown="$shown"$'\n'"   · ${f:0:160}"
  done <<< "$files"
  [ "$code" -gt 0 ] || return 0
  [ "$code" -gt 5 ] && shown="$shown"$'\n'"   · 그 밖에 $((code-5))개"
  printf '\n\n▶ 코드로 본 파일 %d개 (이 판정이 본 변경 %d개 중):%s' "$code" "$total" "$shown"
  # 나눠 커밋하는 안내는 커밋만일 때 — PR 은 이미 커밋된 범위라 나눌 것이 없다
  [ "${1:-}" = "R-1" ] && ! grep -Eq "$_PR_CREATE_RE" <<< "${2:-}" || return 0
  staged=$(git -c core.quotePath=false diff --cached --name-only --no-renames 2>/dev/null)
  if [ -n "$staged" ] && _files_all_docs "$staged"; then
    printf '\n   스테이징한 파일은 모두 문서입니다 — `git commit -m "…"` 만 따로 실행하면(-a·다른 명령과 묶기 없이) 우회 없이 통과합니다.'
  elif [ "$code" -lt "$total" ]; then
    printf '\n   나머지는 문서입니다 — 문서만 스테이징하고 `git commit -m "…"` 만 따로 실행하면 우회 없이 통과합니다.'
  fi
}

# 이 우회가 **없어도 통과했을** 것인가 → 0 (20261224). 한 번 막힌 뒤로 막히지도 않을 커밋까지 미리 우회하는 습관을 드러낸다.
#   기록과 안내에만 쓴다 — 판정은 바꾸지 않는다. 확실할 때만 0 이다: 문서 면제에 들거나, 커밋이고 실행 증거가 있으며 R-1 위반이 없을 때.
#   판정 불가(fail-open)로 열렸을 것은 세지 않는다. PR 은 문서 면제만 본다(뒤에 RELEASE_READY 게이트가 더 있다).
#   $1 = 걷어 낸 명령 · $2 = 명령 원문 · $3 = transcript · $4 = rules.jsonl.
_gov_bypass_unneeded() {
  local plain rule efid
  plain=$(sed -E 's/(SPECOPS_GOVERNANCE_BYPASS|SPECOPS_BYPASS_(REASON|BY))=[^[:space:]]*[[:space:]]+//g' <<< "$1")
  is_docs_only_change "$plain" && return 0
  grep -Eq "$_PR_CREATE_RE" <<< "$1" && return 1
  [ -f "${3:-}" ] && [ -f "${4:-}" ] || return 1
  efid=$(detect_fid 2>/dev/null || echo "")
  _verify_exec_evidence "$3" "${efid:+.specops/$efid}" || return 1
  rule=$(jq -c 'select(.id == "R-1" and .enabled == true)' "$4" 2>/dev/null)
  [ -n "$rule" ] || return 1
  [ -z "$(apply_lookback_rule "$rule" "$3" Bash "$2" 2>/dev/null)" ]
}

# receipt 무효의 실제 사유 1~2줄 (20261222 하류 실측) — deny 안내(pretool open-invalid)에서만 부른다.
#   판정기(check-task-receipt.sh)는 무엇이 틀렸는지 stderr 로 정확히 아는데, 안내는 "outputs 안인지, 코드가 바뀌지 않았는지
#   확인하세요" 만 말해 모델이 플러그인 내부 스크립트를 열어 원인을 찾았다(실측: 커밋 차단 4회 · T8 은 outputs 누락이었다).
#   거부 경로에서만 판정기를 1회 더 돌린다. 사유를 못 얻으면 종전 일반 문안이다(진단 실패가 안내를 비우지 않는다).
_receipt_invalid_reason() {
  local cmd="${1:-}" rfid="${2:-}" rtask why generic
  generic="   staged 파일이 해당 task 의 outputs 안에 있는지, receipt 기록 이후 코드가 바뀌지 않았는지 확인하세요."
  rtask=$(_infer_commit_task "$cmd" 2>/dev/null) || rtask=""
  if [ -z "$rfid" ] || [ -z "$rtask" ] || [ ! -f "$_CHECK_TASK_RECEIPT_SH" ]; then
    printf '%s' "$generic"; return 0
  fi
  why=$(bash "$_CHECK_TASK_RECEIPT_SH" "$rfid" "$rtask" 2>&1 >/dev/null | grep -m1 '^check-task-receipt: ' | sed 's/^check-task-receipt: //')
  case "$why" in
    "staged outside outputs: "*)
      printf '   %s 의 영수증: 스테이징된 %s 이(가) 이 태스크 outputs 밖입니다 — tasks.md 의 outputs 에 넣고 영수증을 다시 남기거나, 스테이징에서 빼세요.' \
        "$rtask" "${why#staged outside outputs: }" ;;
    "tree stale"*)
      printf '   %s 의 영수증: 영수증을 남긴 뒤 이 태스크 outputs 의 코드가 바뀌었습니다 — 테스트를 다시 돌려 영수증을 새로 남기세요.' "$rtask" ;;
    "test_command drift")
      printf '   %s 의 영수증: 영수증 뒤 tasks.md 의 test_command 가 바뀌었습니다 — 영수증을 다시 남기세요.' "$rtask" ;;
    "staged empty")
      printf '   %s 의 영수증: 스테이징된 파일이 없습니다 — git add 를 먼저 따로 실행하세요.' "$rtask" ;;
    "")
      printf '%s' "$generic" ;;
    *)
      printf '   %s 의 영수증: %s' "$rtask" "$why" ;;
  esac
}

# ── `gh pr create --head <브랜치>` 가 지금 브랜치가 아닌가 (20261226) ─────────────
# 왜: 문서 면제는 base...HEAD 를 보는데 PR 에 실리는 것은 --head 가 가리키는 브랜치다. 문서만 바꾼 브랜치에 서서
#   `--head <미검증 코드 브랜치>` 를 주면 검사와 감사 기록을 모두 빠져나갔다(재현).
# $1 = 인용을 걷은 명령. 따옴표 안의 값은 원문(_GOV_RAW_CMD)에서 읽는다. `소유자:브랜치` 는 브랜치만 본다.
# → 0 = 다른 브랜치이거나 값을 읽을 수 없다(변수·치환·분리된 HEAD) · 1 = --head 가 없거나 지금 브랜치다.
# 한계: 면제만 거둔다 — 이 작업 트리의 검증 증거로 다른 브랜치의 PR 이 열리는 것은 그대로다.
_gov_pr_head_elsewhere() {
  local scan="${1:-}" raw="${_GOV_RAW_CMD:-${1:-}}" cur now='@CURRENT@' c seg v vals
  local flag='(--head[=[:space:]]|-[A-Za-z]*H)'
  grep -Eq "$_PR_CREATE_RE" <<< "$scan" || return 1
  for c in '$(git branch --show-current)' '$(git rev-parse --abbrev-ref HEAD)' '$(git symbolic-ref --short HEAD)' \
           '`git branch --show-current`' '`git rev-parse --abbrev-ref HEAD`' '`git symbolic-ref --short HEAD`'; do
    scan=${scan//"$c"/$now}; raw=${raw//"$c"/$now}
  done
  seg=$(printf '%s\n' "$scan" | sed -E 's/([<>])[&|]/\1/g; s/&>/>/g' | tr ';&|' '\n\n\n' | grep -E "$_PR_CREATE_RE")
  grep -Eq "(^|[[:space:]])$flag" <<< "$seg" || return 1
  vals=$(grep -oE "(^|[[:space:]])${flag}[=[:space:]]*[^[:space:]]*" <<< "$seg" | sed -E "s/^[[:space:]]*${flag}[=[:space:]]*//; s/[)<>\`].*//")   # 묶음 괄호·붙여 쓴 출력 돌리기는 값이 아니다
  if grep -Eq "^(''|\"\")\$" <<< "$vals"; then
    vals=$(printf '%s\n' "$vals" | grep -Ev "^(''|\"\")\$"
      grep -oE "(^|[[:space:]])${flag}[=[:space:]]*(\"[^\"]*\"|'[^']*')" <<< "$raw" | sed -E "s/^[[:space:]]*${flag}[=[:space:]]*//")
  fi
  cur=$(git symbolic-ref --short -q HEAD 2>/dev/null) || return 0
  [ -n "$vals" ] || return 0
  while IFS= read -r v; do
    v=${v#[\"\']}; v=${v%[\"\']}; v=${v#*:}
    [ "$v" = "$cur" ] || [ "$v" = "$now" ] || return 0
  done <<< "$vals"
  return 1
}

# ── 커밋 검사를 끈 것이 이 세션의 모델인가 (20261226) ─────────────────────────
# 왜: `.specops/config.yaml` 로 검사를 끄는 것은 사용자의 기능인데, 그 파일은 모델도 쓸 수 있어 막힌 뒤 스스로 끄고 커밋할 수 있었다.
#   사용자가 끈 것(편집기·이전 세션)은 그대로 듣고, 이 세션 기록에 모델이 그 파일을 고친 흔적이 있을 때만 이 세션에 적용하지 않는다.
# $1 = 훅 입력 JSON → 0 = 모델이 고쳤다 · 1 = 흔적 없음·판정 불가(종전대로 끈 설정을 듣는다).
# 한계: 서브에이전트가 고친 것·스크립트 파일 안에서 고친 것은 이 기록에 없다. 읽기만 한 명령은 세지 않는다.
_gov_off_by_model() {
  local tr
  tr=$(jq -r '.transcript_path // empty' <<< "${1:-}" 2>/dev/null)
  [ -n "$tr" ] && [ -f "$tr" ] || return 1
  grep -E 'config\.ya?ml' "$tr" 2>/dev/null | jq -Rn '
    def cfg: "config\\.ya?ml\\\\?[\"\u0027]?";
    # 명령 구분자를 만나기 전까지의 인자 한 글자 — 따옴표 안의 | ; & 는 구분자가 아니다(sed 의 s|a|b|)
    def arg: "([^;|&\"\u0027]|\"[^\"]*\"|\u0027[^\u0027]*\u0027)";
    def wrote:
      if .name == "Bash" then (.input.command // "") as $c
        # 고친 대상이 그 파일이어야 한다 — 밖으로 복사·출력한 것은 읽기다. `cd .specops` 뒤에는 폴더 없이 적는다.
        | (if ($c | test("(^|[\\s;&|(])cd\\s[^;|&]*\\.specops")) then cfg else "\\.specops/" + cfg end) as $t
        | ($c | contains(".specops")) and (
            ($c | test(">[|&]?\\s*[\"\u0027]?[^\\s;|&<>]*" + $t))
            or ($c | test("(^|[\\s;&|(])tee\\s[^;|&]*" + $t))
            or ($c | test("(^|[\\s;&|(])(sed|perl)\\s(" + arg + "*\\s)?-[a-zA-Z]*i" + arg + "*" + $t))
            or ($c | test("(^|[\\s;&|(])(cp|mv|install|ln)\\s[^;|&]*\\s[^\\s;|&]*" + $t + "\\s*($|[;|&\\n])"))
            or (($c | test("python|ruby|node")) and ($c | test("write_text|writeFile|File\\.write|open\\([^)]*,\\s*\\\\?[\"\u0027][wa]"))))
      else (.input.file_path // "") as $f
        | ($f | test("(^|/)\\.specops/config\\.ya?ml$")) and (
            (.name == "Write" and ((.input.content // "") | test("pretool-governance|enforce_all_disabled|profile")))
            or ((.name == "Edit" or .name == "MultiEdit") and ([.input.new_string, (.input.edits[]?.new_string)] | map(. // "") | join("\n") | test("pretool-governance|enabled|enforce_all_disabled|profile"))))
      end;
    [inputs | fromjson? | select(.type == "assistant") | .message.content[]? | select(type == "object" and .type == "tool_use") | select(wrote)]
    | if length > 0 then empty else error("none") end
  ' >/dev/null 2>&1
}
