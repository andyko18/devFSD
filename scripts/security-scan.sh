#!/usr/bin/env bash
# SAST 래퍼 — semgrep + gitleaks, graceful skip (critic-ask.sh 패턴)
set -u
# ── 대상 인자 (FID 20261003-ops-debt) ──
# 0개 = "." · 1개 이상 = 전부 스캔(변경 파일 목록을 인자로 줄 수 있다). 문자열 완전 일치 중복은 첫 위치만.
# 존재하지 않는 인자(빈 문자열·공백/개행으로 이은 목록 문자열 포함)는 침묵 통과가 아니라 사용 오류(rc 2) —
#   스캔 전에 판정하므로 부분 스캔이 없다. 종전엔 첫 인자만 스캔하고 나머지를 침묵 무시했다(둘째 인자의 secret 을 놓침).
[ "$#" -gt 0 ] || set -- .
TARGETS=(); nt=0
for _a in "$@"; do
  _dup=0; _i=0
  while [ "$_i" -lt "$nt" ]; do [ "${TARGETS[$_i]}" = "$_a" ] && { _dup=1; break; }; _i=$((_i+1)); done
  [ "$_dup" = 1 ] || { TARGETS[nt]="$_a"; nt=$((nt+1)); }
done
for _t in "${TARGETS[@]}"; do
  [ -e "$_t" ] || { echo "SECURITY: 대상 없음 — ${_t} (파일 여러 개는 별도 인자로 넘기세요)" >&2; exit 2; }
done
# 한계: (1) 인자 `""`(빈 문자열)은 종전에 `.` 로 대체돼 repo 전체를 스캔했지만 이제 사용 오류(rc 2)다 — 빈 변수가 조용히 전체 스캔으로
#   번지는 것도 같은 부류의 침묵이다. (2) `git diff --name-only` 목록을 넘길 때 삭제된 파일이 섞이면 존재 검증이 rc 2 로 거절하니
#   `--diff-filter=d` 로 거른다. (3) gitleaks 는 인자별 호출이라 총 시간이 호출당 상한(SPECOPS_SAST_TIMEOUT) x 인자 수까지 늘 수 있다.
# 외부 스캐너 건수 집계용 숫자 가드 — 빈 출력·비숫자가 `crit + ` 산술 구문 오류로 새지 않게 한다.
_num() { local v="${1%%$'\n'*}"; case "$v" in ''|*[!0-9]*) v=0;; esac; printf '%s' "$v"; }
crit=0; high=0; med=0; ran=0
# ── 걸린 위치 (20270102) ──
# 종전엔 건수만 나와 어느 파일 몇째 줄인지 AI 가 따로 찾거나 사용자에게 물었다(하류 실측). 위치와 룰 이름만 모은다 —
#   걸린 글은 내지 않는다(비밀 키가 기록에 남는다). 한 줄 = 심각도 TAB 경로 TAB 줄 TAB 룰. SELF = 자체 검사 · HITS = 외부 스캐너.
SELF=""; HITS=""
_TAB=$'\t'; _NL=$'\n'
_self_hit() {  # <심각도> <파일> <룰 이름> <정규식> → 걸린 줄을 SELF 에 넣는다 · rc 0 = 걸림
  local ln
  ln=$(grep -nE "$4" "$2" 2>/dev/null | cut -d: -f1)
  case "$ln" in ''|*[!0-9"$_NL"]*) grep -Eq "$4" "$2" 2>/dev/null || return 1; ln='?' ;; esac   # 이진 파일은 줄 번호가 없다
  while IFS= read -r ln; do SELF="$SELF$1$_TAB$2$_TAB$ln$_TAB$3$_NL"; done <<< "$ln"
  return 0
}
# 위치 목록을 내고, 외부 스캐너가 같은 파일·같은 줄을 같거나 높은 심각도로 이미 센 자체 검사 건을 건수에서 뺀다.
#   자체 검사는 파일·룰마다 1건으로 센다 — 그 1건은 걸린 줄이 **전부** 외부에서도 잡혔을 때만 뺀다(하나라도 남으면 센다).
#   경로를 맞추지 못하면 둘 다 센다. 그래서 걸린 것이 0건으로 바뀌는 일은 없다.
_report_hits() {
  local res
  res=$(printf '%s\036%s' "$HITS" "$SELF" | awk -F'\t' -v max="${SPECOPS_SAST_LIST_MAX:-50}" '
    function norm(p) { gsub(/\/+/, "/", p); while (sub(/^\.\//, "", p)) {} ; gsub(/\/\.\//, "/", p); return p }
    function rank(s) { return s == "CRIT" ? 2 : 1 }
    BEGIN { self = 0 }
    { i = index($0, "\036"); if (i) { self = 1; $0 = substr($0, i + 1) } }
    NF < 4 { next }
    { p = norm($2); k = p SUBSEP $3 }
    !self { if (rank($1) > ext[k]) ext[k] = rank($1); list[++n] = $1 "\t" p ":" $3 "\t" $4; next }
    { g = $1 SUBSEP p SUBSEP $4; if (!(g in seen)) { seen[g] = 1; gs[++m] = g; sev[g] = $1 }
      if ($3 != "?" && ext[k] >= rank($1)) next
      left[g]++; list[++n] = $1 "\t" p ":" $3 "\t" $4 }
    END { c = 0; h = 0
      for (i = 1; i <= m; i++) if (!left[gs[i]]) { if (sev[gs[i]] == "CRIT") c++; else h++ }
      print c, h
      for (pass = 2; pass >= 1; pass--) for (i = 1; i <= n; i++) { split(list[i], a, "\t")
        if (rank(a[1]) != pass) continue
        if (++shown > max) continue
        printf "  - %s %s (%s)\n", (pass == 2 ? "Critical" : "High"), a[2], a[3] }
      if (shown > max) printf "  - 외 %d건\n", shown - max }' 2>/dev/null) || return 0
  local first="${res%%"$_NL"*}"
  crit=$((crit - $(_num "${first%% *}"))); high=$((high - $(_num "${first##* }")))
  case "$res" in *"$_NL"*) printf '%s\n' "${res#*"$_NL"}" ;; esac
}

# ── 외부 스캐너 상한·차단 스위치 (FID 20260828-sast-timeout) ──
# SPECOPS_SAST_TIMEOUT : 외부 스캐너 1개당 초 상한 (기본 180 · 0 = 무제한, 종전 동작)
# SPECOPS_SAST_EXTERNAL: 0 이면 외부 스캐너를 아예 안 부른다 (오프라인·테스트용)
# 왜 기본값이 180 인가: 외부 스캐너 1개의 최악 소요를 끊는 안전망이다. 로컬 룰셋 + version-check
#   차단 배선에서 semgrep 은 이 상한에 닿지 않는다 — 상한은 gitleaks 와 향후 추가 스캐너를 위해 남긴다.
# 종전 근거(레지스트리 왕복 99초)는 배선 교체로 소멸했다. 그 99초의 실체는 룰 수신이 아니라
#   semgrep.dev version-check 였다 — 같은 대상(1파일)·같은 스크립트 전체 소요가
#   **배선 전 98.1s / 배선 후 1.8s** 다(약 54배, 이 FID 실측). 배선이 SEMGREP_ENABLE_VERSION_CHECK=0
#   을 넘겨 그 왕복을 없앤다.
SAST_TIMEOUT="${SPECOPS_SAST_TIMEOUT:-180}"
SAST_EXTERNAL="${SPECOPS_SAST_EXTERNAL:-1}"
_sast_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_internal/run-bounded.sh"
if [ -f "$_sast_lib" ]; then
  # shellcheck source=/dev/null
  . "$_sast_lib"
else
  # 헬퍼 부재 = 상한 없음. 조용히 무제한이 되지 않도록 fallback 을 명시 정의한다.
  bounded_run() { shift; "$@"; }
  bounded_timed_out() { return 1; }
fi
sast_timeout_note=""
ruleset_note=""

# ── self-check 1단계 (설치 0, 항상 실행) — secret 전 파일·위험함수/SQL 비-bash·비-문서 ──
# 언어 판별: .sh/.bash 확장자 또는 bash shebang → bash (위험함수 룰 제외, secret 만)
_is_bash() { case "$1" in *.sh|*.bash) return 0;; esac; head -1 "$1" 2>/dev/null | grep -q '^#!.*\(bash\|sh\)' && return 0; return 1; }
# 문서 확장자 — 실행되지 않는 산문이라 아래 위험함수·SQL 룰을 걸지 않는다(서술문 속 `eval(` 낱말이 high 가 되던 오탐, 파일 인자일 때만).
#   .json 도 같다 — 실행되지 않는 데이터다. llm-eval 의 evals.json 은 한 줄 수천 자짜리 문자열에 Python 계획 문안을 담아
#   `execute(` … 산문 `+` … `params` 가 한 줄에 놓이면 SQL 룰이 high 를 냈다(FID 20261021-api-designer-agent 에서 분류).
#   정규식 창을 좁히는 대신 확장자로 뺀 것은 코드 파일의 탐지를 그대로 두기 위해서다(긴 SQL 문자열 줄이 창 밖으로 빠진다).
#   package.json scripts 는 셸 명령이고 셸(.sh)도 이 룰 밖이다.
#   secret 룰은 문서에도 건다(붙여 넣은 키). 목록은 이 함수 한 곳에만 둔다. 대소문자 무시는 대괄호 패턴 — bash 3.2(macOS 기본)에 ${v,,} 가 없고,
#   tr 같은 외부 프로세스는 디렉토리 스캔이 비-bash 파일마다 이 함수를 평가하므로 파일 수만큼 포크가 늘어난다(2000개 .py 실측 +29%).
_is_doc() { case "$1" in *.[Mm][Dd]|*.[Mm][Aa][Rr][Kk][Dd][Oo][Ww][Nn]|*.[Tt][Xx][Tt]|*.[Rr][Ss][Tt]|*.[Aa][Dd][Oo][Cc]|*.[Jj][Ss][Oo][Nn]) return 0;; esac; return 1; }
# 로컬 semgrep 룰이 없는 코드 언어 — 스캔 대상에 섞이면 receipt 옆에 적는다(FID 20261210-semgrep-langs).
#   왜: receipt 는 "semgrep 이 완주했다" 일 뿐 "그 언어를 룰로 봤다" 가 아니다. 종전엔 bash 룰 하나로 하류 Python·TS 까지
#   완주 표기를 받아, 그 코드가 정규식 self-check 만 받은 사실이 보이지 않았다.
#   목록은 흔한 소스 확장자에서 룰 있는 언어(py·js·ts·sh)를 뺀 것이다 — 새 언어 룰을 넣으면 여기서 뺀다.
GAP_EXTS="go rb java php rs kt kts swift cs c cc cpp cxx h hpp scala dart lua ex exs pl"
gap_langs=""
_note_lang() {
  local l="${1##*.}"
  [ "$l" != "$1" ] || return 0
  case " $GAP_EXTS " in *" $l "*) ;; *) return 0;; esac
  case " $gap_langs " in *" $l "*) ;; *) gap_langs="${gap_langs:+$gap_langs }$l";; esac
}
_selfcheck_file() {
  local f="$1"
  # secret (전 파일) → crit
  _self_hit CRIT "$f" "비밀 값 형태" 'AKIA[0-9A-Z]{16}|ghp_[0-9A-Za-z]{36}|sk-[0-9A-Za-z]{20,}|-----BEGIN[^-]*PRIVATE KEY|(password|api_key|secret)[[:space:]]*=[[:space:]]*["'"'"'][^"'"'"']{6,}' && crit=$((crit+1))
  # 위험함수·SQL (비-bash·비-문서 만) → high
  if ! _is_bash "$f" && ! _is_doc "$f"; then
    _self_hit HIGH "$f" "위험한 함수" '\beval\(|(^|[^.[:alnum:]_])exec\(|child_process\.exec\(|os\.system|subprocess[^)]*shell[[:space:]]*=[[:space:]]*True|dangerouslySetInnerHTML|\.innerHTML[[:space:]]*=' && high=$((high+1))
    _self_hit HIGH "$f" "SQL 문자열 조립" '(query|execute).*\+.*(req\.|request\.|params)|f["'"'"'][^"'"'"']*SELECT[^"'"'"']*\{' && high=$((high+1))
  fi
}
ran=1
for _t in "${TARGETS[@]}"; do
  if [ -f "$_t" ]; then _selfcheck_file "$_t"; _note_lang "$_t"
  else
    # 디렉토리: 텍스트 파일 순회 (.git·node_modules·.specops 제외)
    # */tests/* 제외 (C-1) — 보안 테스트 fixture 가 의도적 가짜 secret 보유 → 자기 오탐 방지
    while IFS= read -r f; do _selfcheck_file "$f"; done < <(find "$_t" -type f \( -name '*.py' -o -name '*.js' -o -name '*.ts' -o -name '*.tsx' -o -name '*.jsx' -o -name '*.sh' -o -name '*.bash' -o -name '*.go' -o -name '*.rb' -o -name '*.java' -o -name '*.php' \) -not -path '*/.git/*' -not -path '*/node_modules/*' -not -path '*/.specops/*' -not -path '*/tests/*' 2>/dev/null)
    # 룰 없는 언어 표기용 — self-check 대상(위 find)은 넓히지 않고 확장자만 모은다(같은 제외 경로)
    _gx=(); for _e in $GAP_EXTS; do _gx+=(-o -name "*.$_e"); done
    while IFS= read -r f; do _note_lang "$f"; done < <(find "$_t" -type f \( -false "${_gx[@]}" \) -not -path '*/.git/*' -not -path '*/node_modules/*' -not -path '*/.specops/*' -not -path '*/tests/*' 2>/dev/null)
  fi
done

# jq 부재 가드 (code-reviewer I-2) — 외부 스캐너 결과는 jq 없으면 집계 불가라 SKIP 하되,
# self-check(grep, jq 무관) 결과는 보존: early-exit 0 으로 self-check crit 폐기하지 않음.
ext_skip=0
if { command -v semgrep >/dev/null 2>&1 || command -v gitleaks >/dev/null 2>&1; } && ! command -v jq >/dev/null 2>&1; then
  echo "SECURITY: 외부 스캐너 jq 미설치 — self-check 결과로만 판정 (외부 집계 skip)" >&2
  ext_skip=1
fi
[ "$SAST_EXTERNAL" = 0 ] && ext_skip=1
# semgrep (변경 코드 SAST) — 로컬 룰셋 3개: bash(플러그인 자기 코드) · python · js-ts(하류 코드, FID 20261210-semgrep-langs).
#   셋 다 직접 쓴 오프라인 룰이다(레지스트리 룰은 네트워크·라이선스상 번들 불가 — #58 이 레지스트리 배선을 걷어냈다).
_sg_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_internal/semgrep-rules"
SEMGREP_CONFIGS=(); _sg_missing=0
for _rf in bash-injection.yml python-sast.yml js-ts-sast.yml; do
  [ -f "$_sg_dir/$_rf" ] || _sg_missing=1
  SEMGREP_CONFIGS+=(--config "$_sg_dir/$_rf")
done
if [ "$ext_skip" = 0 ] && command -v semgrep >/dev/null 2>&1; then
  ran=1
  if [ "$_sg_missing" = 1 ]; then
    # 룰셋 부재를 분기 조건으로 처리하면 semgrep 층이 조용히 사라진다 — gitleaks 가 설치된
    #   환경에서는 ran=1 이라 SECURITY: SKIP 도 안 나오고 crit=0 이 깨끗하게 통과한다(무음 통과).
    sast_timeout_note="${sast_timeout_note} semgrep(룰셋 부재)"
    j='{}'
  else
    j=$(bounded_run "$SAST_TIMEOUT" env SEMGREP_ENABLE_VERSION_CHECK=0 \
          semgrep "${SEMGREP_CONFIGS[@]}" --json --quiet -- "${TARGETS[@]}" 2>/dev/null); src=$?
    # 한 경로가 semgrep 을 실패시키면(예: 심볼릭 링크 인자 rc=2) 나머지 경로의 탐지까지 사라진다 — 경로별로 다시 돌려 성한 경로의
    #   결과를 살린다. 실패한 경로가 하나라도 있으면 아래 강등 표기가 남고 룰셋 receipt 는 붙지 않는다(부분 스캔을 완전 스캔으로 오인 방지).
    _sg_partial=0
    if [ "$src" -gt 1 ] && [ "$nt" -gt 1 ] && ! bounded_timed_out "$src" && command -v jq >/dev/null 2>&1; then
      _sg_partial=1; j='{"results":[]}'; src_fail=0; _i=0
      while [ "$_i" -lt "$nt" ]; do
        _j1=$(bounded_run "$SAST_TIMEOUT" env SEMGREP_ENABLE_VERSION_CHECK=0 \
              semgrep "${SEMGREP_CONFIGS[@]}" --json --quiet -- "${TARGETS[$_i]}" 2>/dev/null); _rc1=$?
        if [ "$_rc1" -gt 1 ]; then [ "$src_fail" -gt 1 ] || src_fail=$_rc1
        else j=$(printf '%s\n%s' "$j" "$_j1" | jq -s '{results: (map(.results // []) | add)}' 2>/dev/null || printf '%s' "$j"); fi
        _i=$((_i+1))
      done
      src=$src_fail   # 0 = 전부 성공(receipt 허용) · 2 = 일부 실패(강등 표기)
    fi
    if bounded_timed_out "$src"; then
      sast_timeout_note="${sast_timeout_note} semgrep(시간초과)"
      j='{}'
    elif [ "$src" -gt 1 ]; then
      # 하드 실패(rc≥2 = semgrep 에러: 네트워크 두절·설정 거부·인증 요구)도 표기한다.
      #   왜: 실패하면 j 가 비고 crit 이 0 인 채로 "SECURITY: crit=0" 이 나간다 — 스캔을 안 한 것과
      #   통과한 것이 구분되지 않는 **무음 통과**다. 시간초과와 같은 축으로 강등 표기한다.
      #   rc=1 은 제외 — semgrep 은 findings 존재를 1 로 낼 수 있어 정상 결과다.
      sast_timeout_note="${sast_timeout_note} semgrep(실행실패 rc=$src)"
      [ "$_sg_partial" = 1 ] || j='{}'
    else
      # 실행 receipt — 스캔이 실제로 끝난 뒤에만 룰셋을 표기한다.
      #   분기 진입 시점에 표기하면 rc=2·시간초과에도 표기가 남아 "룰셋이 보이면 돌았다"가 거짓이 된다.
      ruleset_note=" (룰셋: 로컬 bash-injection·python·js-ts)"
    fi
  fi
  [ -n "$j" ] || j='{}'
  if command -v jq >/dev/null 2>&1; then
    crit=$((crit + $(_num "$(printf '%s' "$j" | jq '[.results[]?|select(.extra.severity=="ERROR")]|length' 2>/dev/null)")))
    high=$((high + $(_num "$(printf '%s' "$j" | jq '[.results[]?|select(.extra.severity=="WARNING")]|length' 2>/dev/null)")))
    HITS="$HITS$(printf '%s' "$j" | jq -r '.results[]? | select(.extra.severity=="ERROR" or .extra.severity=="WARNING")
      | [(if .extra.severity=="ERROR" then "CRIT" else "HIGH" end), .path, (.start.line // "?"), ((.check_id // "semgrep") | split(".") | last)] | @tsv' 2>/dev/null)$_NL"
  fi
fi
gl_excluded=0   # 디렉터리 대상에서 뺀 `.specops/` 아래 secret 건수 — 출력에 적는다(조용히 빼지 않는다)
# gitleaks (secret) — --no-git: 작업트리 파일시스템 스캔(git 히스토리 아님, code-reviewer I-1).
#   tmp 리포트는 mktemp + trap 정리(고정 /tmp 경로 race·심볼릭링크 회피, code-reviewer I-2).
if [ "$ext_skip" = 0 ] && command -v gitleaks >/dev/null 2>&1; then
  ran=1
  glrep=$(mktemp "${TMPDIR:-/tmp}/specops-gl.XXXXXX") || glrep=""
  if [ -n "$glrep" ]; then
    trap 'rm -f "$glrep"' EXIT
    # gitleaks --source 는 경로 하나만 받는다 — 인자별로 부르고 건수를 합산한다(강등 표기는 1회만).
    for _t in "${TARGETS[@]}"; do
      : > "$glrep"   # 이전 인자의 리포트가 남아 이중 계상되지 않게 비운다
      bounded_run "$SAST_TIMEOUT" gitleaks detect --source "$_t" --no-git --no-banner --exit-code 0 --report-format json --report-path "$glrep" >/dev/null 2>&1
      glrc=$?
      # gitleaks 는 --exit-code 0 이라 정상 경로 rc 가 항상 0 — 0 이 아니면 시간초과이거나 실행 실패다.
      case "$sast_timeout_note" in
        *gitleaks\(*) ;;
        *)
          if bounded_timed_out "$glrc"; then
            sast_timeout_note="${sast_timeout_note} gitleaks(시간초과)"
          elif [ "$glrc" -ne 0 ]; then
            sast_timeout_note="${sast_timeout_note} gitleaks(실행실패 rc=$glrc)"
          fi ;;
      esac
      if [ -f "$glrep" ] && command -v jq >/dev/null 2>&1; then
        if [ -d "$_t" ]; then
          # 디렉터리 대상은 그 아래 `.specops/` 를 세지 않는다(20261113) — lifecycle 기록에는 의도적 가짜 키(마스킹 테스트의 수용 기준·마찰 로그)가
          #   있고, 위 self-check 도 그 폴더를 뺀다. 대상 기준 상대 경로로 본다: `.specops` 안의 폴더·파일을 직접 지정한 스캔은 그대로 센다.
          #   gitleaks 는 File 을 정리된 경로로 낸다(`./x`·`x/`·`x//`·`x/.` → `x/…` · 대상 `.` → 접두 없음 — 8.30.1 실측). 대상 표기를 같은 꼴로
          #   정리해 접두를 벗기고, **벗기지 못하면 빼지 않고 센다**(`a/../b` 같은 표기 — 모르면 세는 쪽이다. 벗기지 못한 채 `.specops` 글자만 보면
          #   `./.specops/<FID>` 를 직접 지정한 스캔이 0건으로 통과한다 — 코드 리뷰 실측).
          _tn="$_t"
          while :; do case "$_tn" in ./*) _tn="${_tn#./}" ;; */.) _tn="${_tn%/.}" ;; ?*/) _tn="${_tn%/}" ;; *//*) _tn="${_tn//\/\//\/}" ;; *) break ;; esac; done
          [ -n "$_tn" ] || _tn=.
          _gl=$(jq -r --arg t "$_tn" 'def rel: if $t == "." then . elif startswith($t + "/") then .[(($t | length) + 1):] else null end;
            def in_specops: startswith(".specops/") or contains("/.specops/");
            [.[] | ((.File // "") | rel) as $r | if $r != null and ($r | in_specops) then "x" else "c" end]
            | "\(map(select(. == "c")) | length) \(map(select(. == "x")) | length)"' "$glrep" 2>/dev/null) || _gl=""
          crit=$((crit + $(_num "${_gl%% *}")))  # secret = Critical
          HITS="$HITS$(jq -r --arg t "$_tn" 'def rel: if $t == "." then . elif startswith($t + "/") then .[(($t | length) + 1):] else null end;
            .[] | ((.File // "") | rel) as $r | select(($r != null and ($r | (startswith(".specops/") or contains("/.specops/")))) | not)
            | ["CRIT", .File, (.StartLine // "?"), (.RuleID // "gitleaks")] | @tsv' "$glrep" 2>/dev/null)$_NL"
          gl_excluded=$((gl_excluded + $(_num "${_gl##* }")))
        else
          crit=$((crit + $(_num "$(jq 'length' "$glrep" 2>/dev/null)")))  # secret = Critical
          HITS="$HITS$(jq -r '.[] | ["CRIT", (.File // "?"), (.StartLine // "?"), (.RuleID // "gitleaks")] | @tsv' "$glrep" 2>/dev/null)$_NL"
        fi
      fi
    done
  fi
fi
if [ "$ran" = 0 ]; then
  echo "SECURITY: SKIP (semgrep·gitleaks 미설치 — graceful skip)"
  exit 0
fi
# 외부 SAST 미실행 표기 — self-check 만 ran=1 일 때 crit=0 을 full SAST 통과로 오인 방지 (M6)
# 강등 사유 3종을 **전부** 표기한다 (20260828-sast-timeout 이 시간초과를 추가):
#   상한만 걸고 표기를 빠뜨리면 무한 정지가 "조용한 crit=0 통과" 로 바뀐다 — 정지보다 나쁘다.
ext_note=""
if [ -n "$sast_timeout_note" ]; then
  ext_note=" (외부 SAST 미반영 —${sast_timeout_note}, 상한 ${SAST_TIMEOUT}s)"
elif [ "$SAST_EXTERNAL" = 0 ]; then
  ext_note=" (self-check only — 외부 스캐너 비활성 SPECOPS_SAST_EXTERNAL=0)"
elif ! { command -v semgrep >/dev/null 2>&1 || command -v gitleaks >/dev/null 2>&1; }; then
  ext_note=" (self-check only — semgrep·gitleaks 미설치)"
fi
# 뺀 것은 뺐다고 적는다 — 하류 저장소는 `.specops/` 를 커밋하므로 그 안의 진짜 secret 도 이 제외에 걸린다. 건수를 보고 직접 지정해 확인할 수 있게 한다.
excl_note=""
[ "$gl_excluded" -gt 0 ] && excl_note=" (.specops 제외 ${gl_excluded}건 — 그 폴더를 직접 지정하면 집계)"
# 룰 없는 언어 표기 — semgrep 이 완주한(receipt 가 붙은) 경우에만. 완주하지 못했으면 ext_note 가 이미 강등을 말한다.
gap_note=""
[ -n "$ruleset_note" ] && [ -n "$gap_langs" ] && gap_note=" (semgrep 룰 없는 언어: ${gap_langs// /·})"
_report_hits   # 판정 줄 앞에 낸다 — 판정 줄이 늘 마지막이다
echo "SECURITY: crit=$crit high=$high med=$med$ruleset_note$gap_note$ext_note$excl_note"
{ [ "$crit" -gt 0 ] || [ "$high" -gt 0 ]; } && exit 1 || exit 0
