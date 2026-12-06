#!/usr/bin/env bash
# test-run-lib.sh — /test 실행기(scripts/test-run.sh)의 판정 부품 (20261206 · source 전용)
#
# 왜 따로 두나: 명령 찾기·바뀐 파일 대응·실패 분류는 실행 흐름과 따로 검사하고 따로 고친다.
#   실행기 본문은 순서만 갖고, "무엇을 같은 것으로 치는가"는 여기 한 곳에 둔다.
#
# 제공 함수:
#   tr_whitelist_pat               — 실행 허용 패턴 (run-verification.sh 의 _WHITELIST_PAT 를 읽는다 · 사본을 두지 않는다)
#   tr_cfg <파일> <키>              — config.yaml `test:` 블록의 값 (스칼라 1개 또는 `- ` 목록, 줄마다 하나)
#   tr_all_commands <config>       — 전체 범위 명령: config `test.commands`·`test.command` → detect-stack 의 test.command
#   tr_fid_tasks <tasks.md>        — `<id>\t<test_command>\t<AC,AC>` 줄 (YAML DAG · 파싱 못 하면 extract-test-commands 로 AC 없이)
#   tr_ac_ids <acceptance-criteria.md> — AC 번호를 처음 나온 순서대로
#   tr_changed_files               — 기준 브랜치 대비 + 작업 트리 + 추적 안 하는 파일 (.specops·문서 제외)
#   tr_changed_commands <전체명령파일> <파일>... — 바뀐 파일에 닿는 테스트 명령. 못 대면 `FALLBACK <사유>` + rc 1
#   tr_no_tests <로그>              — 테스트가 0건 실행됐다는 표지가 있으면 rc 0
#   tr_env_reason <로그> <rc>       — 환경 원인이면 사유 1줄 출력 + rc 0
#   tr_excerpt <로그>               — 실패 발췌(실패 줄 15줄 + 끝 20줄) · VERIFY: 줄은 무력화
#   tr_exec <명령> <로그> <상한초>   — 셸 없이 실행(`cd <하위> && ` 접두 지원) · rc 그대로
#
# 판정 원칙: 판정하지 못한 것은 PASS 로 적지 않는다(e2e-run·ui-probe 와 같은 규칙). 환경 원인·0건 실행·
#   허용 밖 명령·시간 초과는 전부 "건너뜀/환경" 이고 통과가 아니다.

# 실행 허용 패턴 — 검증 러너와 같은 경계(권한 경계를 둘로 만들지 않는다)
tr_whitelist_pat() {
  grep -m1 '^_WHITELIST_PAT=' "${TR_PLUGIN:?}/scripts/_internal/run-verification.sh" 2>/dev/null \
    | sed -E "s/^_WHITELIST_PAT='(.*)'\$/\1/"
}

# config.yaml 의 `test:` 블록에서 한 단계 키를 읽는다. 스칼라면 그 값 1줄, 목록이면 항목마다 1줄
tr_cfg() {
  [ -r "$1" ] || return 0
  awk -v key="$2" '
    function clean(v) { sub(/[[:space:]]+#.*$/, "", v); sub(/[[:space:]]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); return v }
    /^test:[[:space:]]*(#.*)?$/ { inb = 1; next }
    inb && /^[^[:space:]#]/ { inb = 0; inl = 0 }
    !inb { next }
    inl && /^[[:space:]]+-[[:space:]]+/ { v = $0; sub(/^[[:space:]]+-[[:space:]]+/, "", v); v = clean(v); if (v != "") print v; next }
    inl && /^[[:space:]]+[A-Za-z_]+:/ { inl = 0 }
    match($0, "^[[:space:]]+" key ":[[:space:]]*") {
      v = clean(substr($0, RLENGTH + 1))
      if (v == "") inl = 1; else { print v; exit }
    }' "$1"
}

# 전체 범위 명령. 같은 명령은 한 번만
tr_all_commands() {
  local cfg="$1" out
  out=$(tr_cfg "$cfg" commands; tr_cfg "$cfg" command)
  if [ -z "$out" ] && [ -f "${TR_PLUGIN:?}/scripts/_internal/detect-stack.sh" ]; then
    out=$(bash "$TR_PLUGIN/scripts/_internal/detect-stack.sh" . 2>/dev/null | awk -F'\t' '$1 ~ /^test\.command=/ { sub(/^test\.command=/, "", $1); print $1 }')
  fi
  [ -n "$out" ] && printf '%s\n' "$out" | awk 'NF && !seen[$0]++'
  return 0
}

# FID 의 태스크별 명령과 AC. YAML 을 못 읽으면 명령만(태스크 `-`, AC 빈칸)
tr_fid_tasks() {
  local md="$1" yaml out=""
  # shellcheck source=/dev/null
  . "$TR_PLUGIN/scripts/dag/parse-dag.sh" 2>/dev/null || true
  if command -v dag::extract_yaml >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    yaml=$(dag::extract_yaml "$md" 2>/dev/null)
    out=$(YAML_IN="$yaml" python3 - 2>/dev/null <<'PYEOF'
import os, sys
sys.path[:] = [p for p in sys.path if p not in ("", ".")]
import yaml
data = yaml.safe_load(os.environ.get("YAML_IN", "")) or {}
for t in data.get("tasks", []) or []:
    cmd = str(t.get("test_command") or "").strip()
    if not cmd:
        continue
    ac = t.get("ac") or []
    if isinstance(ac, str):
        ac = [ac]
    print("%s\t%s\t%s" % (t.get("id", "-"), cmd.replace("\t", " "), ",".join(str(a) for a in ac)))
PYEOF
)
  fi
  if [ -z "$out" ]; then
    out=$(bash "$TR_PLUGIN/scripts/_internal/extract-test-commands.sh" "$md" 2>/dev/null | awk 'NF { printf "-\t%s\t\n", $0 }')
  fi
  [ -n "$out" ] && printf '%s\n' "$out"
  return 0
}

tr_ac_ids() {
  [ -f "$1" ] || return 0
  grep -oE 'AC-([A-Z]+-)?[0-9]+' "$1" | awk '!seen[$0]++'
}

# 기준 브랜치(origin 의 기본 브랜치) 대비 커밋된 변경 + 작업 트리 변경 + 추적 안 하는 파일
tr_changed_files() {
  local ref base=""
  ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || ref=origin/main
  base=$(git merge-base HEAD "$ref" 2>/dev/null) || base=""
  {
    [ -n "$base" ] && git diff --name-only "$base" HEAD
    git diff --name-only HEAD
    git ls-files -o --exclude-standard
  } 2>/dev/null | grep -vE '^\.specops/|^docs/|\.md$' | awk 'NF && !seen[$0]++'
}

_tr_is_js()   { case "$1" in *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.vue|*.svelte) return 0 ;; esac; return 1; }
_tr_is_jstest() { printf '%s' "$1" | grep -qE '(^|/)__tests__/|\.(test|spec)\.(c|m)?[jt]sx?$'; }
_tr_stem()    { local b="${1##*/}"; b="${b%.*}"; printf '%s' "${b%.test}"; }

# 가장 가까운 package.json 이 있는 폴더 (저장소 뿌리는 `.`)
_tr_pkgdir() {
  local d; d=$(dirname "$1")
  while [ "$d" != "." ] && [ "$d" != "/" ]; do
    [ -f "$d/package.json" ] && { printf '%s' "$d"; return 0; }
    d=$(dirname "$d")
  done
  [ -f package.json ] && { printf '.'; return 0; }
  return 1
}

_tr_js_runner() {
  local pj="$1/package.json"
  if grep -qE '"vitest"[[:space:]]*:' "$pj" 2>/dev/null || grep -qE '"test"[[:space:]]*:[[:space:]]*"[^"]*vitest' "$pj" 2>/dev/null; then echo vitest
  elif grep -qE '"jest"[[:space:]]*:' "$pj" 2>/dev/null || grep -qE '"test"[[:space:]]*:[[:space:]]*"[^"]*jest' "$pj" 2>/dev/null; then echo jest
  else echo npm; fi
}

# 파일 하나 → `<종류>\t<폴더>\t<인자>` 줄들. 못 대면 rc 1
_tr_map_one() {
  local f="$1" stem pd rel hits
  case "$f" in *..*) return 1 ;; esac
  # 실행 허용 패턴의 인자 글자 집합 안에서만 대응한다(`@` 없음 · `-` 로 시작 금지 — 옵션으로 읽히지 않게).
  #   밖이면 대응을 포기해 전체로 대체한다 — 만든 명령이 허용 밖으로 막혀 아무것도 안 도는 일이 없게
  printf '%s' "$f" | grep -qE '^[A-Za-z0-9_][A-Za-z0-9_./-]*$' || return 1
  case "$f" in
    *.go)
      local d; d=$(dirname "$f"); [ "$d" = "." ] && d="." || d="./$d"
      printf 'go\t.\t%s\n' "$d"; return 0 ;;
    *.py)
      stem=$(basename "$f" .py)
      if printf '%s' "$stem" | grep -qE '^test_|_test$'; then printf 'py\t.\t%s\n' "$f"; return 0; fi
      hits=$(git ls-files 2>/dev/null | grep -E "(^|/)(test_${stem}|${stem}_test)\.py\$")
      [ -n "$hits" ] || return 1
      printf '%s\n' "$hits" | awk '{ printf "py\t.\t%s\n", $0 }'; return 0 ;;
  esac
  _tr_is_js "$f" || return 1
  pd=$(_tr_pkgdir "$f") || return 1
  if [ "$pd" = "." ]; then rel="$f"; else rel="${f#"$pd"/}"; fi
  case "$(_tr_js_runner "$pd")" in
    vitest) printf 'vitest\t%s\t%s\n' "$pd" "$rel"; return 0 ;;
    jest)   printf 'jest\t%s\t%s\n' "$pd" "$rel"; return 0 ;;
  esac
  if _tr_is_jstest "$f"; then printf 'npm\t%s\t%s\n' "$pd" "$rel"; return 0; fi
  stem=$(_tr_stem "$f")
  hits=$(git ls-files -co --exclude-standard -- "$pd" 2>/dev/null | grep -E "(^|/)${stem}\.(test|spec)\.(c|m)?[jt]sx?\$")
  [ -n "$hits" ] || return 1
  printf '%s\n' "$hits" | while IFS= read -r h; do
    if [ "$pd" = "." ]; then printf 'npm\t.\t%s\n' "$h"; else printf 'npm\t%s\t%s\n' "$pd" "${h#"$pd"/}"; fi
  done
}

# 바뀐 파일 → 명령. 하나라도 못 대면 전체로 대체(닿는 테스트를 빠뜨리는 쪽으로 틀리지 않는다)
tr_changed_commands() {
  local allf="$1"; shift
  local f rows="" row pyprefix
  for f in "$@"; do
    row=$(_tr_map_one "$f") || { echo "FALLBACK $f 에 닿는 테스트를 정할 수 없다"; return 1; }
    rows="${rows}${row}"$'\n'
  done
  [ -n "$rows" ] || { echo "FALLBACK 대응할 파일이 없다"; return 1; }
  pyprefix=$(grep -m1 -oE '^((poetry|uv|pdm|rye) run )?(python3? -m )?pytest' "$allf" 2>/dev/null) || pyprefix=pytest
  printf '%s' "$rows" | awk -F'\t' -v py="$pyprefix" '
    NF == 3 && !seen[$0]++ { key = $1 "\t" $2; if (!(key in args)) order[++n] = key; args[key] = args[key] " " $3 }
    END {
      for (i = 1; i <= n; i++) {
        split(order[i], k, "\t"); pre = (k[2] == ".") ? "" : "cd " k[2] " && "
        if (k[1] == "go") c = "go test" args[order[i]]
        else if (k[1] == "py") c = py args[order[i]]
        else if (k[1] == "vitest") c = "npx vitest related --run" args[order[i]]
        else if (k[1] == "jest") c = "npx jest --findRelatedTests" args[order[i]]
        else c = "npm test" args[order[i]]
        print pre c
      }
    }'
}

tr_no_tests() {
  grep -qiE '^# tests 0$|no tests ran|no tests found|collected 0 items|^Ran 0 tests|^[[:space:]]*0 passing|No test files found|testsuites[^>]*tests="0"' "$1" 2>/dev/null
}

_tr_has_failures() {
  grep -qE 'AssertionError|^not ok |[1-9][0-9]* failing|[1-9][0-9]* failed|^FAIL |FAILED|✗|✕|^# fail [1-9]' "$1" 2>/dev/null
}

tr_env_reason() {
  local log="$1" rc="$2" hit
  case "$rc" in
    126) echo "실행 권한 없음 (rc 126)"; return 0 ;;
    127) echo "명령을 찾지 못함 (rc 127)"; return 0 ;;
  esac
  # 테스트가 실제로 실패한 흔적이 있으면 환경 표지가 같이 있어도 실패다(목 서버 로그의 ECONNREFUSED 등)
  _tr_has_failures "$log" && return 1
  hit=$(grep -m1 -oiE 'command not found|Missing script: "?test|Cannot connect to the Docker daemon|ECONNREFUSED|EADDRINUSE|ENOSPC|Could not resolve host|getaddrinfo ENOTFOUND|JAVA_HOME is not set|Unable to locate a Java Runtime|No module named .?pytest|Executable doesn.?t exist' "$log" 2>/dev/null) || return 1
  echo "환경 표지: $hit"
}

# 실패 발췌. 프로젝트 출력 안의 `VERIFY:` 줄은 무력화한다 — /test 는 게이트 증거를 내지 않는다
tr_excerpt() {
  {
    grep -nE '(^|[^A-Za-z])(FAIL|FAILED|Error|ERROR|not ok|AssertionError|✗|✕|×|panic:|Exception)' "$1" 2>/dev/null | head -n 15
    echo "  … (끝 20줄)"
    tail -n 20 "$1" 2>/dev/null
  } | sed 's/VERIFY:/VERIFY(원문):/g'
}

# 실패 지문 — 실패한 명령과 그 실패 줄(숫자는 N 으로)을 합친 해시. 같은 실패가 되풀이되는지 자동 수정 루프가 본다
#   인자: `<명령>\t<로그>\t<사유>` 줄들(표준 입력). 실패가 없으면 `-`
#   정규화: 따로 선 숫자(시간·개수·값)만 N — 이름 속 숫자(test_a1·case_2)는 남긴다(다른 테스트가 같은 지문이 되지 않게) ·
#   0x 주소·임시 폴더·UUID 는 지운다(같은 실패가 매번 다른 지문이 되지 않게) · 실패 줄이 없으면 로그 끝 20줄, 로그가 없으면 사유로
_tr_fp_norm() {
  sed -E -e 's/0x[0-9a-fA-F]+/0xX/g' \
    -e 's#(/private)?/(tmp|var/folders)/[^[:space:]:"]*#TMP#g' \
    -e 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/UUID/g' \
    -e 's/(^|[^A-Za-z0-9_])[0-9]+(\.[0-9]+)?/\1N/g' -e 's/(^|[^A-Za-z0-9_])[0-9]+(\.[0-9]+)?/\1N/g'
}
tr_fail_fp() {
  local cmd log why body="" lines
  while IFS=$'\t' read -r cmd log why; do
    [ -n "$cmd" ] || continue
    body="${body}${cmd}"$'\n'
    lines=""
    [ -f "$log" ] && lines=$(grep -E '(^|[^A-Za-z])(FAIL|FAILED|not ok|✗|✕|×|panic:)|[A-Za-z]*(Error|ERROR|Exception)' "$log" 2>/dev/null)
    [ -z "$lines" ] && [ -f "$log" ] && lines=$(tail -n 20 "$log" 2>/dev/null)
    [ -n "$lines" ] || lines="$why"
    body="${body}$(printf '%s\n' "$lines" | _tr_fp_norm | sort -u)"$'\n'
  done
  [ -n "$body" ] || { printf -- '-'; return 0; }
  printf '%s' "$body" | cksum | cut -d' ' -f1   # 10진 그대로 — mawk 의 %x 는 2^31 위를 자른다
}

# 셸을 거치지 않고 실행 — 허용 패턴을 통과한 명령만 온다. `cd <하위> && ` 는 서브셸에서
tr_exec() {
  local cmd="$1" log="$2" limit="$3" sub
  local -a parts
  if [[ "$cmd" =~ ^cd[[:blank:]]+([^[:blank:]]+)[[:blank:]]+\&\&[[:blank:]]+(.*)$ ]]; then
    sub="${BASH_REMATCH[1]}"; read -r -a parts <<< "${BASH_REMATCH[2]}"
    # 폴더가 없으면 테스트 실패가 아니라 환경 문제다(rc 127 로 환경 분류)
    [ -d "$sub" ] || { echo "폴더 없음: $sub (command not found 와 같게 본다)" > "$log"; return 127; }
    ( cd "$sub" && bounded_run "$limit" "${parts[@]}" ) > "$log" 2>&1 < /dev/null
  else
    read -r -a parts <<< "$cmd"
    bounded_run "$limit" "${parts[@]}" > "$log" 2>&1 < /dev/null
  fi
}
