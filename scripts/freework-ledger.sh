#!/usr/bin/env bash
# freework-ledger.sh — devFSD 밖에서 한 수정(자유작업)의 기록과 따라잡기 판정 보고 (20261217)
# Usage: freework-ledger.sh record   < {"file":"<경로>","request":"<요청 문장>","fid":"<진행 중 FID>"}
#        freework-ledger.sh show     — 기록을 요청 단위로 묶어 따라잡기 방향을 보인다(아무것도 고치지 않는다)
#        freework-ledger.sh resolve <#N> <docs|code|ok|skip> "<한 줄>" — 요청 하나를 끝낸다(code 는 넘길 일로 남긴다)
#        freework-ledger.sh carry [<FID>] — 넘길 일을 CARRY 줄로 보이고 비운다(FID 를 주면 그 폴더에 옮겨 적는다)
#        freework-ledger.sh clear    — 기록을 비운다(따라잡기를 끝낸 뒤)
# 현재 폴더가 저장소 루트다(관제판 모듈이 `.specops/` 가 있는 폴더를 cwd 로 준다). 기록: .specops/freework-ledger.jsonl
#   {ts, file(저장소 상대), layer(requirements|design|source|test|doc), surface(api|db|ui|code — source·test 만), request, fid[, redact_failed]}
# rc: 0 (record 는 어떤 경우에도 0 — 편집을 막지 않는다) · 2 인자 오류
#
# 왜: 자유작업은 설계서·요구사항·소스 어느 것이든 바꿀 수 있는데 다음 devFSD 작업은 그 사실을 모른 채 낡은 설계서를 근거로
#   삼았다. "devFSD 밖" 판정은 계기판의 "수동 작업 중"과 같은 것이다(관제판 모듈 hooks/progress-pane.tsx 가 그때만 record 를 부른다).
#   여기서는 고친 쪽을 기준으로 나머지가 따라갈 방향만 가른다 — 소스만 바뀌면 설계서가, 설계서·요구사항만 바뀌면 코드가
#   (devFSD 절차로) 따라가고, 둘 다 바뀌면 서로 맞는지 사람이 본다.
set -u
umask 077
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LEDGER=".specops/freework-ledger.jsonl"
CARRY=".specops/freework-carry.jsonl"   # resolve code 가 남기고 carry 가 받는 "이번 작업에 넣은 코드 맞추기"
REQUEST_MAX=300

governed() { [ -d .specops ] && [ ! -L .specops ] && [ ! -L "$LEDGER" ]; }

# 층 — 저장소 상대 경로 하나. 빈 출력 = 적지 않는다(devFSD 자기 기록).
layer_of() {
  local p="$1" base="${1##*/}"
  case "$p" in
    .specops/memory/requirements.md) echo requirements; return ;;
    .specops/memory/*.md) echo design; return ;;
    .specops/*/spec.md|.specops/*/acceptance-criteria.md|.specops/*/plan.md|.specops/*/clarifications.md|.specops/*/tasks.md)
      case "$p" in .specops/*/*/*) return ;; esac
      echo design; return ;;
    .specops/*) return ;;
    screens/*|*/screens/*|DESIGN.md|*/DESIGN.md) echo design; return ;;
    requirements.md|PRD.md|*/PRD.md) echo requirements; return ;;
  esac
  if printf '%s\n' "$p" | grep -Eq '(^|/)(tests?|__tests__|spec)/|(^|/)test[-_][^/]*$|[-_.](test|spec)s?\.[A-Za-z]+$|Tests?\.(kt|java|swift)$|_test\.go$'; then
    echo test; return
  fi
  case "$base" in *.md|*.txt|*.rst|*.adoc) echo doc; return ;; esac
  echo source
}

# 면 — 소스가 어느 설계서와 짝인지 가늠한다(경로만 본다 · 대소문자 무시).
surface_of() {
  local p
  p=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  # API 를 먼저 본다 — 앱의 `data/api/…Repository` 는 DB 가 아니라 API 호출부다(pda 재생 20261217). 도메인 model 폴더는 DB 로 보지 않는다.
  if printf '%s\n' "$p" | grep -Eq 'controller|route|handler|endpoint|/api/|/dto/|/rest/'; then echo api
  elif printf '%s\n' "$p" | grep -Eq 'migrat|schema|mapper|\.sql$|entity|repositor|prisma|ddl'; then echo db
  elif printf '%s\n' "$p" | grep -Eq '/ui/|screen|page|/views?/|component|activity|fragment|\.(tsx|jsx|vue|svelte|html|css|scss)$'; then echo ui
  else echo code
  fi
}

cmd_record() {
  local input file request fid root rel layer surface req rf=false ts last
  input=$(cat 2>/dev/null) || exit 0
  governed || exit 0
  # 끄는 법(옛 Stop 캡처 훅과 같은 자리): .specops/config.yaml 의 hooks.freework-ledger.enabled: false · 프로파일 standard·minimal
  bash "$DIR/_internal/is-hook-enabled.sh" freework-ledger >/dev/null 2>&1 || exit 0
  file=$(printf '%s' "$input" | jq -r '.file // empty' 2>/dev/null) || exit 0
  request=$(printf '%s' "$input" | jq -r '.request // ""' 2>/dev/null) || exit 0
  fid=$(printf '%s' "$input" | jq -r '.fid // ""' 2>/dev/null) || exit 0
  [ -n "$file" ] || exit 0
  root=$(pwd -P)
  case "$file" in
    "$root"/*) rel="${file#"$root"/}" ;;
    "$PWD"/*) rel="${file#"$PWD"/}" ;;
    /*) exit 0 ;;                       # 저장소 밖
    *) rel="${file#./}" ;;
  esac
  layer=$(layer_of "$rel")
  [ -n "$layer" ] || exit 0
  # 끝나지 않은 /init-project 의 문서는 종결이 함께 커밋한다 — 따라잡을 것이 아니다(20261224 실주행: 인터뷰에 글로 답하면 관제판이
  #   수동 요청으로 읽어, 초기화 직후 첫 /start 가 화면 문서 3개를 따라잡으라고 했다). 코드 수정은 그대로 적는다.
  case "$layer" in requirements|design|doc)
    [ -z "$(SPECOPS_ROOT=.specops bash "$DIR/_internal/init-resume-check.sh" 2>/dev/null)" ] || exit 0 ;;
  esac
  surface=""
  case "$layer" in source|test) surface=$(surface_of "$rel") ;; esac
  if [ -n "$request" ]; then
    if ! req=$(printf '%s' "$request" | bash "$DIR/_internal/redact.sh" --max "$REQUEST_MAX" 2>/dev/null); then
      req=""; rf=true
    fi
  else
    req=""
  fi
  last=$(tail -n 1 "$LEDGER" 2>/dev/null || true)
  if [ -n "$last" ] && printf '%s' "$last" | jq -e --arg f "$rel" --arg r "$req" '.file == $f and .request == $r and .resolved != true' >/dev/null 2>&1; then
    exit 0
  fi
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  jq -cn --arg ts "$ts" --arg f "$rel" --arg l "$layer" --arg s "$surface" --arg r "$req" --arg fid "$fid" --argjson rf "$rf" \
    '{ts:$ts, file:$f, layer:$l} + (if $s == "" then {} else {surface:$s} end) + {request:$r, fid:$fid} + (if $rf then {redact_failed:true} else {} end)' \
    >> "$LEDGER" 2>/dev/null
  exit 0
}

cmd_show() {
  governed || exit 0
  [ -s "$LEDGER" ] || exit 0
  # 줄 단위로 읽어 줄 번호를 지킨다 — 요청 번호(#N)는 그 요청의 첫 기록 줄 번호라 resolve 뒤에도 바뀌지 않는다. 깨진 줄은 건너뛴다.
  jq -Rrn --arg tool "bash \"$DIR/freework-ledger.sh\"" '
    [ inputs | (try fromjson catch null) ] | to_entries
    | map(select((.value | type) == "object" and .value.file? != null and .value.resolved != true) | .value + {line: (.key + 1)})
    | if length == 0 then empty else . end
    |
    # 요청 하나 = 2줄: 층별 개수와 짝 설계서 · 앞 파일 3개(소스 먼저). 큰 요청도 읽을 수 있게 줄인다(pda 재생: 요청 7건에 파일 182개).
    def docof: if .surface == "api" then "api-spec.md" elif .surface == "db" then "data-model.md" elif .surface == "ui" then "screens/" else empty end;
    def kinds: [ (map(select(.layer == "requirements")) | length | select(. > 0) | "요구사항 \(.)"),
                 (map(select(.layer == "design")) | length | select(. > 0) | "설계서 \(.)"),
                 (map(select(.layer == "source")) | length | select(. > 0) | "소스 \(.)"),
                 (map(select(.layer == "test")) | length | select(. > 0) | "테스트 \(.)"),
                 (map(select(.layer == "doc")) | length | select(. > 0) | "문서 \(.)") ] | join(" · ");
    def rank: {requirements: 0, design: 1, source: 2, test: 3, doc: 4}[.layer] // 5;
    . as $all
    | ($all | group_by(.request) | sort_by(map(.line) | min)) as $groups
    | [ $groups[] | (unique_by(.file)) as $u | {
          id: (map(.line) | min),
          request: (.[0].request | if . == "" then "(요청 문장 없음)" else . end),
          kinds: ($u | kinds),
          docs_for_code: ([ $u[] | select(.layer == "source") | docof ] | unique),
          sample: ($u | sort_by(rank, .file) | map(.file)),
          code: (map(select(.layer == "source")) | length > 0),
          docs: (map(select(.layer == "design" or .layer == "requirements")) | length > 0) } ] as $g
    | def files: (.sample[:3] | join(", ")) + (if (.sample | length) > 3 then " 외 \((.sample | length) - 3)개" else "" end);
      def target: if (.docs_for_code | length) > 0 then " → 맞출 설계서: \(.docs_for_code | join("·"))" else "" end;
      def lines(sel): [ $g[] | select(sel) | "    - #\(.id) \"\(.request)\" — \(.kinds)\(target)", "        \(files)" ];
      "FREEWORK: devFSD 밖에서 고친 파일 \($all | map(.file) | unique | length)개 (요청 \($g | length)건) — 설계서·요구사항·소스를 아직 맞추지 않았다",
      ( lines(.code and (.docs | not)) | if length > 0 then "  ▸ 설계서를 코드에 맞출 후보 (소스만 바뀜):", .[] else empty end ),
      ( lines(.docs and (.code | not)) | if length > 0 then "  ▸ 코드가 따라가야 할 후보 (설계서·요구사항만 바뀜 — devFSD 작업으로):", .[] else empty end ),
      ( lines(.code and .docs) | if length > 0 then "  ▸ 서로 맞는지 확인 (둘 다 바뀜):", .[] else empty end ),
      ( lines((.code | not) and (.docs | not)) | if length > 0 then "  ▸ 그 밖 (테스트·문서만 — 따라잡을 것 없음):", .[] else empty end ),
      "  요청마다 끝내기: \($tool) resolve <#번호> <docs|code|ok|skip> \"<한 줄>\"",
      "  절차: \($sync)"
  ' --arg sync "$(cd "$DIR/.." && pwd)/skills/using-specops-ko/freework-sync.md" < "$LEDGER" || true
  exit 0
}

# 요청 하나의 따라잡기를 끝낸다 — 그 요청의 기록을 끝냄으로 표시하고 .specops/freelog.md 에 한 줄 남긴다.
#   결과: docs 설계서·요구사항을 코드에 맞춤 · code 코드를 설계서에 맞출 devFSD 작업으로 넘김 · ok 이미 맞음 · skip 사용자가 버림
#   rc: 0 끝냄 · 1 없는(또는 이미 끝낸) 번호 · 2 인자 오류. 남은 기록이 없으면 파일을 비운다.
cmd_resolve() {
  local id="${1:-}" kind="${2:-}" note="${3:-}" req n tmp day hm log
  case "$id" in ''|*[!0-9]*) echo "resolve: 번호는 숫자(show 의 #N)" >&2; exit 2 ;; esac
  case "$kind" in docs|code|ok|skip) ;; *) echo "resolve: 결과는 docs|code|ok|skip" >&2; exit 2 ;; esac
  [ -n "$note" ] || { echo "resolve: 무엇을 했는지 한 줄이 필요하다" >&2; exit 2; }
  governed || exit 0
  [ -s "$LEDGER" ] || { echo "resolve: 기록 없음" >&2; exit 1; }
  req=$(sed -n "${id}p" "$LEDGER" | jq -r 'select(type == "object" and .resolved != true and .file != null) | .request' 2>/dev/null)
  [ -n "$(sed -n "${id}p" "$LEDGER" | jq -r 'select(type == "object" and .resolved != true and .file != null) | "y"' 2>/dev/null)" ] \
    || { echo "resolve: #$id 없음(또는 이미 끝냄) — show 로 다시 확인" >&2; exit 1; }
  tmp=$(mktemp "${LEDGER}.XXXXXX") || exit 1
  jq -Rc --arg r "$req" '(try fromjson catch null) as $o | if ($o | type) == "object" and $o.resolved != true and $o.request == $r then $o + {resolved: true} elif $o == null then . else $o end' \
    < "$LEDGER" > "$tmp" || { rm -f "$tmp"; exit 1; }
  n=$(( $(grep -c '"resolved":true' "$tmp") - $(grep -c '"resolved":true' "$LEDGER") ))
  # code = 코드가 따라갈 일을 이번 devFSD 작업에 넣었다 — 이 단계에는 FID 가 아직 없으므로 넘길 일을 따로 적어 두고,
  #   기본 경로 start(또는 풀 경로의 carry 실행)가 받아 spec 범위에 싣는다(4단계 · 모델의 기억에 기대지 않는다).
  if [ "$kind" = code ]; then
    [ ! -L "$CARRY" ] || { rm -f "$tmp"; echo "resolve: $CARRY 가 symlink 다 — 거부" >&2; exit 1; }
    jq -Rn --arg r "$req" --argjson id "$id" --arg note "$note" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      '[ inputs | (try fromjson catch null) | select(type == "object" and .resolved != true and .request == $r and .file != null) | .file ] | unique
       | {ts: $ts, id: $id, request: $r, files: ., note: $note}' < "$LEDGER" | jq -c . >> "$CARRY" \
      || { rm -f "$tmp"; echo "resolve: 넘길 일을 적을 수 없다" >&2; exit 1; }
  fi
  if jq -Re '(try fromjson catch null) | select(type == "object" and .resolved != true and .file != null)' < "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$LEDGER"
  else
    rm -f "$tmp"; : > "$LEDGER"
  fi
  log=".specops/freelog.md"; day=$(date +%Y%m%d); hm=$(date +%H:%M)
  [ -L "$log" ] && { echo "RESOLVED: #$id $kind $n"; exit 0; }
  grep -qx "## $day" "$log" 2>/dev/null || printf '\n## %s\n' "$day" >> "$log"
  printf -- '- %s [freework:%s] "%s" (파일 %s개) — %s\n' "$hm" "$kind" "${req:-(요청 문장 없음)}" "$n" "$note" >> "$log"
  echo "RESOLVED: #$id $kind $n"
  exit 0
}

cmd_clear() {
  governed || exit 0
  : > "$LEDGER"
  exit 0
}

# 넘길 일(resolve code)을 이번 작업이 받는다 — CARRY 줄로 보이고 넘길 일 파일을 비운다.
#   FID 를 주면 .specops/<FID>/freework-carry.jsonl 에 옮겨 적는다(기본 경로 start 가 부른다 · 무엇이 넘어왔는지 FID 에 남는다).
#   FID 없이 부르면 보이기만 하고 비운다(풀 경로 — 진입 인자에 덧붙인다). 넘길 일이 없으면 아무것도 내지 않는다.
cmd_carry() {
  local fid="${1:-}" dst root
  if [ -n "$fid" ]; then
    printf '%s' "$fid" | grep -qE '^[0-9]{8}-[a-z0-9-]+$' || { echo "carry: FID 형식이 아니다: $fid" >&2; exit 2; }
  fi
  governed || exit 0
  [ ! -L "$CARRY" ] && [ -s "$CARRY" ] || exit 0
  if [ -n "$fid" ]; then
    # FID 폴더는 basic-path 와 같은 해석(SPECOPS_ROOT — worktree 에서 메인 저장소를 가리킬 수 있다)을 따른다. 기록·넘길 일 자체는 cwd 의 .specops 다.
    root="${SPECOPS_ROOT:-.specops}"
    dst="$root/$fid/freework-carry.jsonl"
    [ -d "$root/$fid" ] && [ ! -L "$root/$fid" ] && [ ! -L "$dst" ] || { echo "carry: $root/$fid 가 없거나 symlink 다" >&2; exit 1; }
    cat "$CARRY" >> "$dst" || exit 1
  fi
  jq -r 'select(type == "object") | "CARRY: #\(.id) \"\(.request)\" (\(.files | join(", "))) — \(.note)"' < "$CARRY" 2>/dev/null
  echo "CARRY-RULE: 위 일은 devFSD 밖에서 바뀐 설계서·요구사항을 코드가 따라가는 것이다 — 이번 spec 범위에 넣고 받는 수용 기준(AC)을 1개 이상 둔다"
  : > "$CARRY"
  exit 0
}

case "${1:-}" in
  record) cmd_record ;;
  show) cmd_show ;;
  clear) cmd_clear ;;
  resolve) shift; cmd_resolve "$@" ;;
  carry) cmd_carry "${2:-}" ;;
  *) echo "usage: freework-ledger.sh record|show|resolve|clear|carry" >&2; exit 2 ;;
esac
