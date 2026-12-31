#!/usr/bin/env bash
# pr-skipped.sh — PR 본문의 「건너뛴 검사」·「확인받지 않고 정한 것」·「리뷰에서 확인하지 못한 것」 절을 기록에서 만든다 (20261224 · 읽기 전용)
# Usage:
#   pr-skipped.sh <FID>
#   pr-skipped.sh --batch <BATCH_ID>      queue.md 의 IMPL_DONE 기능을 모아 같은 내용은 한 줄로 묶는다
# stdout: 절 셋 — 항목(없으면 '없음' 1줄) · Exit: 0 만듦 · 1 모으지 못함(그 사실도 stdout 에 적는다)
#
# 왜 스크립트인가: 건너뛴 게이트(evidence.md)·브라우저 미실행·개발 중 skip 결정(dev-decisions.md)·검사 우회(friction-log.jsonl)는
#   로컬 기록에만 남고 PR 에는 모델이 옮겨 적은 것만 실렸다. 우회는 어느 양식에도 없었다. PR 명령이 이 출력을 본문에 바로 넣는다.
# 우회를 누가 정했는지(20261224)는 모델이 우회 명령에 적은 값(SPECOPS_BYPASS_BY)이다 — 대화와 대조한 것이 아니라 그렇게 적는다.
# 담지 않는 것: 우회한 명령 원문. PR 은 밖으로 나가는 글이라 홈 경로·키 모양·@호출·HTML 은 가린다(_clean).
# 한계: 어느 작업인지 적히지 않은 우회(.specops/friction-log.jsonl)는 다른 작업의 것일 수 있어 세지 않는다.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_internal/specops-root.sh" 2>/dev/null || true
# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_internal/assumptions-lib.sh"
ASK_TITLE="## 확인받지 않고 정한 것"
UNV_TITLE="## 리뷰에서 확인하지 못한 것"

echo "## 건너뛴 검사"
echo
_fail() { printf -- '- 모으지 못했다 — %s\n\n%s\n\n- 모으지 못했다 — %s\n\n%s\n\n- 모으지 못했다 — %s\n' "$1" "$ASK_TITLE" "$1" "$UNV_TITLE" "$1"; exit 1; }
command -v jq >/dev/null 2>&1 || _fail "jq 가 없다"

mode=fid; id="${1:-}"
[ "$id" = "--batch" ] && { mode="batch"; id="${2:-}"; }
if [ "$mode" = fid ]; then
  printf '%s' "$id" | grep -qE '^[0-9]{8}-[a-z0-9-]+$' || _fail "작업 번호(FID) 형식이 아니다"
else
  printf '%s' "$id" | grep -qE '^batch-[A-Za-z0-9-]+$' || _fail "batch 번호 형식이 아니다"
fi
command -v specops_root_export >/dev/null 2>&1 && specops_root_export "$id" 2>/dev/null
if [ -n "${SPECOPS_ROOT:-}" ]; then SPECOPS="$SPECOPS_ROOT"
elif [ -d .specops ]; then SPECOPS=".specops"
else _top=$(git rev-parse --show-toplevel 2>/dev/null || true); SPECOPS="${_top:+$_top/}.specops"; fi
[ -d "$SPECOPS/$id" ] || _fail "기록 폴더가 없다: .specops/$id"

_clean() {  # [글자 수] 줄마다 — 가리고 그 수(기본 160 · 글자 단위)로 자른다
  jq -Rr --argjson max "${1:-160}" '
    gsub("/(Users|home)/[^/ \"\u0027]+"; "~")
    | gsub("(?i)(?<k>password|passwd|token|secret|api[_-]?key)(?<s> *[=:] *)[^ ,;]+"; "\(.k)\(.s)[가림]")
    | gsub("gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{16,}|sk-[A-Za-z0-9_-]{16,}|AKIA[0-9A-Z]{16}|xox[a-z]-[A-Za-z0-9-]{10,}|eyJ[A-Za-z0-9_-]{16,}[A-Za-z0-9_.-]*"; "[가림]")
    | gsub("@"; "@\u200b") | gsub("<"; "&lt;")
    | if length > $max then .[0:$max - 1] + "…" else . end'
}

_gate() {  # <evidence.md> <제목 토큰> → `<PASS|SKIP|FAIL>\t<근거>` · 여러 번 돌렸으면 마지막 판정 · 없으면 빈 출력
  [ -f "$1" ] || return 0
  # 본문의 `**결과**:` 가 제목보다 우선한다 — `재실행 (위 SKIP 무효)` 같은 제목의 낱말은 판정이 아니다(줄 끝 판정만 본다).
  awk -v tok="/$2" '
    function flush() { if (inside && v != "") { last = v; why = r } }
    function word(s) { return match(s, /PASS|SKIP|FAIL/) ? substr(s, RSTART, RLENGTH) : "" }
    /^## / {
      flush(); inside = ($2 == tok); v = ""; r = ""
      if (inside && $0 ~ /[ —-](PASS|SKIP|FAIL) *$/) { v = $NF }
      next
    }
    !inside { next }
    /^\*\*결과\*\*:/ { if (word($0) != "") v = word($0); next }
    r == "" && /^(\*\*)?근거(\*\*)?:/ { r = $0; sub(/^(\*\*)?근거(\*\*)?: */, "", r); next }
    r == "" && /^(SECURITY|INTEGRATION|PERFORMANCE): SKIP/ { r = $0 }
    END {
      flush()
      sub(/^(SECURITY|INTEGRATION|PERFORMANCE): SKIP *(— *)?/, "", why)
      sub(/ *\(gate-preflight\.sh 사전 판정\) *$/, "", why); gsub(/\t/, " ", why)
      if (last != "") printf "%s\t%s\n", last, why
    }' "$1"
}

_partial() {  # <evidence.md> → 마지막 보안 점검 절에 남은 "일부만 돌았다" 표시(없으면 빈 출력) — security-scan.sh 가 판정 줄 끝에 붙인 괄호
  [ -f "$1" ] || return 0
  awk '
    /^## / { inside = ($2 == "/security-review"); if (inside) p = ""; next }
    !inside { next }
    {
      s = $0
      while (match(s, /\((self-check only|외부 SAST 미반영|semgrep 룰 없는 언어)([^()]|\([^()]*\))*\)/)) {
        got = substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH)
        if (index(p, got) == 0) p = p (p == "" ? "" : " · ") got   # 한 절에 범위가 다른 스캔이 여럿이다 — 새 절에서만 비운다
      }
    }
    END { if (p != "") print p }' "$1"
}

_bypasses() {  # <friction-log.jsonl> → 항목 줄(없으면 빈 출력)
  [ -s "$1" ] || return 0
  # 줄마다 따로 읽는다 — 깨진 줄 하나가 나머지 우회를 가리지 않게 하고, 깨진 줄 수도 적는다.
  jq -Rrn '
    [inputs | select(test("BYPASS-ENV")) | (try fromjson catch "bad")] as $all
    | ($all | map(select(type == "object" and .rule_id == "BYPASS-ENV") | (.evidence_snippet // "")
        | if test("inline BYPASS reason=") then (sub("^.*?inline BYPASS reason="; ""; "s")
              | if test(" \\| cmd:") then sub(" \\| cmd:.*$"; ""; "s") else sub("\ufffd*$"; "…") end   # 기록이 200자에서 잘려 사유가 끊긴 것
              | gsub("\\s+"; " "))
          elif test("session-env") then "세션 설정으로 우회 — 사유 기록 없음"
          else "사유 기록 없음" end)) as $why
    | ($all | map(select(type == "object" and .rule_id == "BYPASS-ENV") | (.evidence_snippet // "")
        | if test("^cat=[^|]*\\| by=user \\| ") then "사용자"
          elif test("^cat=[^|]*\\| by=agent \\| ") then "AI"
          elif test("^cat=[^|]*\\| session-env ") then "세션 설정"
          else "기록 없음" end)) as $who
    | ($all | map(select(type == "object" and .rule_id == "BYPASS-ENV") | select((.evidence_snippet // "")
        | test("^cat=[^|]*\\| by=[a-z]+ \\| unneeded \\| "))) | length) as $idle
    | ($all | map(select(. == "bad")) | length) as $bad
    | (if ($why | length) > 0 then
        "- 커밋·PR 검사 우회 \($why | length)회 — 결정(AI 가 적은 값): "
          + ([("사용자", "AI", "기록 없음", "세션 설정") as $k | ($who | map(select(. == $k)) | length) as $n | select($n > 0) | "\($k) \($n)"] | join(" · ")),
        (if $idle > 0 then "  - 그중 \($idle)회는 필요 없던 우회 — 우회하지 않아도 통과할 변경이었다" else empty end),
        ($why | group_by(.) | sort_by(-length) | . as $g
          | ($g[0:5][] | "  - \(.[0])" + (if length > 1 then " (\(length)회)" else "" end)),
            (if ($g | length) > 5 then "  - 그 밖의 사유 \(($g | length) - 5)가지" else empty end))
      else empty end),
      (if $bad > 0 then "- 읽지 못한 우회 기록 \($bad)줄" else empty end)' "$1" 2>/dev/null \
    || echo "- 우회 기록을 읽지 못했다"
}

_items() {  # <FID> → 항목 줄들(가리기 전)
  local d="$SPECOPS/$1" basic=0 g tok name row v why
  grep -qE '^\*\*§기본\*\*:' "$d/spec.md" 2>/dev/null && basic=1
  for g in "security-review 보안 점검" "integration-test 통합 테스트" "performance-test 성능 테스트"; do
    tok=${g%% *}; name=${g#* }
    row=$(_gate "$d/evidence.md" "$tok"); v=${row%%$'\t'*}; why=${row#*$'\t'}
    case "$v" in
      PASS)
        [ "$tok" != security-review ] || v=$(_partial "$d/evidence.md")
        [ "$tok" != security-review ] || [ -z "$v" ] || printf -- '- %s: 일부만 돌림 — %s\n' "$name" "$v" ;;
      SKIP) printf -- '- %s: 건너뜀 — %s\n' "$name" "${why:-근거가 적혀 있지 않다}" ;;
      FAIL) printf -- '- %s: 실패로 남음%s\n' "$name" "${why:+ — $why}" ;;
      *) if [ "$basic" = 1 ] && [ "$tok" != security-review ]; then
           printf -- '- %s: 돌리지 않음 — 기본 경로는 이 검사를 하지 않는다\n' "$name"
         else printf -- '- %s: 돌린 기록이 없음\n' "$name"; fi ;;
    esac
  done
  # 브라우저 점검·E2E 는 다시 돌 수 있다 — 마지막 줄만 본다.
  for g in "브라우저 브라우저 점검" "E2E E2E 시나리오"; do
    [ -f "$d/evidence.md" ] && grep -E "^\*\*${g%% *}\*\*:" "$d/evidence.md" | tail -1 \
      | sed -nE "s/^\*\*${g%% *}\*\*: *(미실행|USER_SKIP) *\(?(.*)\$/- ${g#* }: 돌리지 않음 — \2/p" | sed -E 's/\) *$//'
  done
  [ -f "$d/dev-decisions.md" ] && sed -nE 's/^- [0-9T:Z-]+ \[skip\] /- 개발 중 건너뜀: /p' "$d/dev-decisions.md"
  _bypasses "$d/friction-log.jsonl"
}

_decided() {  # <FID> <승인됨 0|1> <꼬리표> → `A<탭>- 줄`(확인받지 않음) · `B`(승인 기록이 있는 작업의 가정) · `Q<탭>수`(전문가 질문) · `U<탭>수`(승인 전후 불명)
  # 순서·재시도 같은 진행 결정은 싣지 않는다.
  local docs inline tag=A q
  [ "$2" = 1 ] && tag=B
  docs=$(assum_doc_items "$SPECOPS" "$1"); inline=$(assum_inline_items "$SPECOPS" "$1")
  if [ "$2" = 1 ]; then
    [ -z "$inline" ] || printf 'U\t%s\n' "$(printf '%s\n' "$inline" | grep -c .)"
  else docs=$(printf '%s\n%s\n' "$docs" "$inline" | grep .); fi
  [ -z "$docs" ] || printf '%s\n' "$docs" | sed 's/^ASSUMED · //' | _clean 300 | awk -v t="$tag" -v s="$3" '{ print t "\t- " $0 s }'
  assum_decisions "$SPECOPS" "$1" 'assumed|rejected' | sed -e 's/^\[assumed\] //' -e 's/^\[rejected\] /리뷰 지적 기각: /' | _clean 300 | awk -v s="$3" '{ print "A\t- " $0 s }'
  q=$(assum_open_questions "$SPECOPS" "$1"); [ "$q" = 0 ] || printf 'Q\t%s\n' "$q"
  assum_has_reports "$SPECOPS" "$1" && printf 'R\t1\n'
  assum_unverified "$SPECOPS" "$1" | _clean 240 | awk -v s="$3" '{ print "V\t- " $0 s }'
}

if [ "$mode" = fid ]; then
  ok=0; assum_fid_approved "$SPECOPS" "$id" && ok=1
  dec=$(_decided "$id" "$ok" "")
  out=$(_items "$id" | _clean) || _fail "기록을 다듬지 못했다"
else
  q="$SPECOPS/$id/queue.md"; [ -f "$q" ] || _fail "queue.md 가 없다"
  # 설명 칸에 `|` 가 들어갈 수 있어 앞 두 칸과 마지막 칸만 본다.
  fids=$(awk -F'|' '/^\| *FR-/ { s = $(NF - 1); f = $3; r = $2; gsub(/ /, "", s); gsub(/ /, "", f); gsub(/ /, "", r); if (s == "IMPL_DONE") print r "\t" f }' "$q")
  [ -n "$fids" ] || _fail "구현을 마친 기능이 없다"
  ok=0; assum_batch_approved "$SPECOPS/$id" && ok=1
  dec=$(while IFS=$'\t' read -r fr fid; do _decided "$fid" "$ok" " ($fr)"; done <<< "$fids")
  # 우회 사유(들여쓴 줄)는 윗줄과 떨어지면 뜻을 잃는다 — 한 항목으로 이어 붙여 묶고 펼친다.
  out=$(while IFS=$'\t' read -r fr fid; do
      _items "$fid" | _clean | awk -v fr="$fr" '
        /^  / { buf = buf "\001" $0; next }
        { if (buf != "") print buf "\t" fr; buf = $0 }
        END { if (buf != "") print buf "\t" fr }'
    done <<< "$fids" | awk -F'\t' '
      !($1 in m) { o[++n] = $1 }
      { m[$1] = m[$1] (m[$1] == "" ? "" : ", ") $2 }
      END { for (i = 1; i <= n; i++) { k = o[i]; p = index(k, "\001"); h = p ? substr(k, 1, p - 1) : k; t = p ? substr(k, p) : ""; gsub(/\001/, "\n", t); print h " (" m[k] ")" t } }')
fi

if [ -n "$out" ]; then printf '%s\n' "$out"
else echo "없음 — 보안·통합·성능 검사가 모두 통과로 적혀 있고, 일부만 돌았다는 표시와 우회 기록이 없다."; fi

printf '\n%s\n\n' "$ASK_TITLE"
_pick() { printf '%s\n' "$dec" | awk -F'\t' -v t="$1" '$1 == t { sub(/^[A-Z]\t/, ""); print }'; }
_sum() { _pick "$1" | awk '{ n += $1 } END { print n + 0 }'; }
mine=$(_pick A); seen=$(_pick B); q=$(_sum Q); u=$(_sum U)
[ -z "$mine" ] || printf '%s\n' "$mine"
[ "$q" = 0 ] || echo "- 전문가 검토가 '확인 필요' 질문 ${q}건을 남겼는데, 확인하지 못한 채 진행한 것이 있는지 적은 기록이 없다."
[ "$u" = 0 ] || echo "- 설계 문서 본문에 가정으로 적은 ${u}줄은 승인 전에 적었는지 가려내지 못했다."
[ -n "$mine" ] || [ "$q" != 0 ] || [ "$u" != 0 ] || echo "없음 — AI 가 확인받지 않고 정했다고 적은 것이 없다."
if [ -n "$seen" ]; then
  printf '\n<details><summary>설계 승인 기록이 있는 작업의 가정 %s건 (승인 뒤 더한 것은 가려내지 못한다)</summary>\n\n%s\n\n</details>\n' "$(printf '%s\n' "$seen" | grep -c .)" "$seen"
fi

printf '\n%s\n\n' "$UNV_TITLE"
unv=$(_pick V); UNV_MAX=10
if [ -n "$unv" ]; then
  n=$(printf '%s\n' "$unv" | grep -c .)
  printf '<details><summary>리뷰어가 확인하지 못했다고 적은 것 %s건 — 병합 전에 볼 것</summary>\n\n%s\n' "$n" "$(printf '%s\n' "$unv" | head -n "$UNV_MAX")"
  [ "$n" -le "$UNV_MAX" ] || printf -- '- 그 밖에 %s건 (작업 폴더의 reviews/ 보고서)\n' "$((n - UNV_MAX))"
  printf '\n</details>\n'
elif [ "$(_sum R)" = 0 ]; then echo "리뷰 보고서가 없어 알 수 없다."
else echo "없음 — 리뷰 보고서에 확인하지 못했다는 표시가 없다."; fi
