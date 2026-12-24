#!/usr/bin/env bash
# assumptions-lib.sh — AI 가 정한 것과 사용자가 승인한 것을 기록에서 나눠 뽑는다 (20261224 · source 전용 · 읽기 전용)
#   소비자: collect-assumptions.sh(batch 다이제스트) · pr-skipped.sh(PR 본문 「확인받지 않고 정한 것」·「리뷰에서 확인하지 못한 것」)
#          · dev-decision.sh show(전문가 질문 수 · 리뷰에서 확인하지 못한 것)
# 왜 나누나: 승인받은 batch 의 가정까지 "사용자 확인 없이" 로 적혀 누가 정했는지가 뒤바뀌었다(하류 6/6).
# 승인 판정은 기록(dev-decision.sh 가 쓴 [approval] 줄)으로만 한다 — 기록이 없으면 확인받지 않은 쪽이다.
# 한계: 승인 뒤 clarifications.md·spec.md 에 더 적은 가정은 가려내지 못한다 — 승인 뒤 정한 것은 `assumed` 종류로 적는다.

_ASSUM_STAMP='^- [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z'

_assum_has_approval() {  # <dev-decisions.md> <결정 칸 머리 정규식>
  [ -f "$1" ] && [ ! -L "$1" ] && grep -qE "$_ASSUM_STAMP \[approval\] ($2)" "$1"
}

assum_fid_approved() {  # <.specops> <FID> — 단일 작업의 승인 묶음(풀 §일괄 · 기본 경로)
  _assum_has_approval "$1/$2/dev-decisions.md" '승인 묶음 승인|spec 1장 승인'
}

assum_batch_approved() {  # <batch-dir> — Phase 2.5-E 승인 묶음. 대표 FID 는 미구현 행일 수 있어 queue 의 모든 FID 를 본다
  local q="$1/queue.md" base f
  base=$(dirname "$1")
  grep -qE 'mode:[[:space:]]*일괄' "$q" 2>/dev/null || return 1
  for f in $(grep -E '^\|' "$q" | grep -oE '[0-9]{8}-[a-z0-9-]+' | sort -u); do
    _assum_has_approval "$base/$f/dev-decisions.md" 'batch 승인 묶음 승인' && return 0
  done
  return 1
}

assum_doc_items() {  # <.specops> <FID> → 가정 줄(clarifications.md 의 ASSUMED 블록 · spec.md 의 자동 결정 줄)
  local d="$1/$2"
  [ -f "$d/clarifications.md" ] && awk '
    function out() { if (hdr != "" && asm) print "ASSUMED · " hdr (reason != "" ? " — 근거: " reason : "") }
    /^##[[:space:]]/ { out(); hdr = $0; sub(/^##[[:space:]]*/, "", hdr); asm = (hdr ~ /· *ASSUMED/); reason = ""; next }
    /^[[:space:]]*status:/ { asm = ($0 ~ /status:[[:space:]]*ASSUMED/) }   # 상태 줄이 제목보다 우선한다 — 사용자가 답을 바꾸면 RESOLVED 로 고친다
    /^\*\*가정 근거\*\*:/ { reason = $0; sub(/^\*\*가정 근거\*\*:[[:space:]]*/, "", reason) }
    END { out() }' "$d/clarifications.md"
  [ -f "$d/spec.md" ] && grep -E '^\*\*자동 결정 (화면|인터페이스|intent)\*\*:' "$d/spec.md" | sed 's/^\*\*/ASSUMED · /; s/\*\*//'
  return 0
}

assum_decisions() {  # <.specops> <FID> <종류 정규식> → `[종류] 결정 — 근거` (이 형식의 줄만 · 심볼릭 링크는 읽지 않는다)
  local f="$1/$2/dev-decisions.md"
  [ -f "$f" ] && [ ! -L "$f" ] || return 0
  grep -E "$_ASSUM_STAMP \[($3)\] " "$f" | sed -E 's/^- [^ ]+ //'
  return 0
}

assum_inline_items() {  # <.specops> <FID> → 본문에 `(ASSUMED)` 로 적은 줄. 기본 경로는 승인 **뒤에도** 이 표시를 쓰므로 승인받은 것으로 치지 않는다
  local d="$1/$2" f
  for f in "$d/intent.md" "$d/spec.md"; do
    [ -f "$f" ] && grep -E '\(ASSUMED' "$f" | grep -vE '^\*\*자동 결정 ' | sed -E 's/^[[:space:]]*([-*] |[0-9]+\. |#+ )?//; s/^/ASSUMED · /'
  done
  return 0
}

assum_open_questions() {  # <.specops> <FID> → 전문가가 `## 확인 필요` 에 남긴 질문 수. `assumed` 기록이 하나라도 있으면 0
  # 승인 뒤에 도는 전문가만 센다 — req·ui 의 질문은 승인 묶음에서 사용자가 답한다.
  local q=0 r e
  if [ -z "$(assum_decisions "$1" "$2" assumed)" ]; then
    for r in db api arch security test; do
      e="$1/$2/experts/$r.md"; [ -f "$e" ] || continue
      q=$((q + $(awk '/^## /{ f = ($0 ~ /^## 확인 필요/) } f && /^[-*] / && !/^[-*] *(\(?없음|해당 없음)/ { n++ } END { print n + 0 }' "$e")))
    done
  fi
  printf '%s' "$q"
}

assum_has_reports() {  # <.specops> <FID> — 리뷰 보고서가 하나라도 있나
  local f
  for f in "$1/$2/reviews/"*-report.md; do [ -f "$f" ] && [ ! -L "$f" ] && return 0; done
  return 1
}

assum_unverified() {  # <.specops> <FID> → 리뷰어가 `[검증 불가]` 로 적은 줄(표시·표 테두리는 뗀다 · 같은 줄은 한 번)
  # 리뷰어는 확인하지 못한 것을 보고서에 적는데 보고서는 사용자가 보지 않는다(20261224 하류: 작업 258건 중 166건에 표시, 결정 기록까지 간 것 5건).
  local f
  for f in "$1/$2/reviews/"*-report.md; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    grep -F '[검증 불가]' "$f"
  done | sed -E 's/^[[:space:]]*([-*] |[0-9]+\. |#+ )?//; s/^\| *//; s/ *\| *$//
      s/^(\**)`?\[검증 불가\]`?(\**):? */\1\2/; s/^\*{4} *//; s/\| *`?\[검증 불가\]`? */| /; s/`?\[검증 불가\]`?/검증 불가/g; s/ *\| */ · /g' \
    | grep -vE '^[ *:—-]*(항목 *)?(없음|0건|[0-9]+건 *\(위)' | awk 'NF && !s[$0]++'   # 문장 속 표시는 글로 남긴다(떼면 문장이 깨진다)
  return 0
}
