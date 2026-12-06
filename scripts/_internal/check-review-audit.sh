#!/usr/bin/env bash
# 리뷰 산출물 ↔ dispatch-log 기록 대조 — Generator↔Evaluator 감사 추적 teeth
# Usage: check-review-audit.sh <FID>
#
# 동작: `.specops/<FID>/reviews/<task-id>-[BC]-{report,feedback}.md` 각각에 대해
#       `.specops/<FID>/dispatch-log.md` 에 해당 task-id 행이 있는지 확인.
#   - 전건 기록 → "REVIEW-AUDIT: PASS (N건)" exit 0
#   - 미기록 존재 → "REVIEW-AUDIT: FAIL" + task-id 목록 exit 1
#   - reviews/dispatch-log/대상 리포트 부재 → "REVIEW-AUDIT: SKIP" exit 0 (fail-open)
#
# 배경 (dogfood test1 20260717-approval-rbac, 2026-07-21): implementing-ko 는 Evaluator
#   degradation(지정 모델 불가 → 모델 override 재dispatch)을 dispatch-log 에 기록하도록
#   명문화했는데, T10 은 `reviews/T10-B-report.md` 만 남기고 dispatch-log 행이 없었다.
#   규칙은 본문에만 있고 산출물을 보는 층이 없어 위반이 조용히 통과했다.
#
# 스코프 한계 (5원칙 5 — 정직): **누락(omission) + 산문위장** 방지.
#   인정: (1) reviews/<basename> 경로 (2) Phase 셀 B:tid/C:tid (3) ## task-<tid> 섹션 내 B/C 행.
#   tid 문자열이 산문에만 있으면 FAIL. 행은 있으나 내용이 거짓인 falsification 은 자기보고라
#   파일 대조로 판별 불가 (#120 동일 클래스).
set -u

# usage: _has_audit_row <log> <tid> <basename>
# 구조화 감사 행/경로가 있으면 0, 없으면 1.
_has_audit_row() {
  local log="$1" tid="$2" base="$3" phase
  case "$base" in
    *-B-report.md|*-B-feedback.md) phase=B ;;
    *-C-report.md|*-C-feedback.md) phase=C ;;
    *) return 1 ;;
  esac
  # 1) 경로 리터럴
  grep -Fq "reviews/$base" "$log" && return 0
  # 2) 컴팩트 Phase 셀: B:tid / C:tid / B (재):tid / C (재):tid
  if grep -Eq "^[[:space:]]*\|[^|]*\|[^|]*\|[[:space:]]*${phase}([[:space:]]*\\(재\\))?:${tid}[[:space:]]*\|" "$log"; then
    return 0
  fi
  # 3) 섹션 스코프: ## task-<tid> 블록 안의 Phase 셀 B/C/(재)
  #   END 가 exit 상태를 덮어쓰므로 found 플래그로 판정한다.
  awk -v tid="$tid" -v phase="$phase" '
    BEGIN { insec=0; found=0 }
    /^##[[:space:]]+task-/ {
      insec = ($0 ~ ("^##[[:space:]]+task-" tid "(:|[[:space:]]|$)"))
      next
    }
    /^##[[:space:]]/ { insec=0; next }
    insec && /^\|/ {
      n = split($0, a, "|")
      if (n >= 4) {
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", a[4])
        if (a[4] == phase || a[4] == (phase " (재)")) { found=1; exit }
      }
    }
    END { exit (found ? 0 : 1) }
  ' "$log"
}

FID="${1:?usage: $0 <FID>}"
REVIEWS=".specops/$FID/reviews"
LOG=".specops/$FID/dispatch-log.md"

# dispatch-log 부재 = dispatch 루프를 돌지 않은 작업(직접 TDD·self-maintenance·e2e fixture).
#   리뷰 산출물을 요구할 근거가 없다 → SKIP. 실측(20260721): reviews 0건 FID 5건 중 4건이 이 경우다.
if [ ! -f "$LOG" ]; then
  echo "REVIEW-AUDIT: SKIP (dispatch-log.md 부재)"
  exit 0
fi

# ── 역방향 대조 (20260721 HIGH-4) — dispatch-log 가 **참조하는** reviews 파일이 실재하는가.
#   정방향(reviews → log)만 있으면, 리뷰 리포트를 아예 파일로 안 남긴 경우 `reviews/ 부재 = SKIP`
#   으로 통째로 비껴간다. 실물: 20260713-llm-eval-nrun 이 dispatch-log 에 reviews/all-B-report.md·
#   all-C-report.md 를 기록해 놓고 그 파일이 없었다 — 판정을 대화로만 흘린 것이다.
#   로그가 있다 = 루프를 돌았다 = 판정 산출물이 있어야 한다.
#   꺾쇠 placeholder(`reviews/<task-id>-B-feedback.md`)는 제외 — 템플릿을 복사한 모든 FID 가
#   즉시 FAIL 하는 false-block 이 된다.
dangling=""
refs=$(grep -oE 'reviews/[^ |)`]+\.md' "$LOG" 2>/dev/null | sort -u || true)
for ref in $refs; do
  case "$ref" in *"<"*|*">"*) continue ;; esac
  [ -f ".specops/$FID/$ref" ] || dangling="${dangling}${dangling:+ }${ref}"
done
if [ -n "$dangling" ]; then
  echo "REVIEW-AUDIT: FAIL — dispatch-log.md 가 기록한 리뷰 산출물이 없습니다: $dangling"
  echo "  Phase B/C 판정은 PASS 여도 파일로 남겨야 합니다 (implementing-ko §B/C 판정 file-based 감사 추적)."
  echo "  대화 선언만으로 흘리면 다음 단계가 검증 불가능한 부모 말을 근거로 삼게 되고 사후 감사가 비어버립니다."
  exit 1
fi

if [ ! -d "$REVIEWS" ]; then
  echo "REVIEW-AUDIT: SKIP (reviews/ 부재)"
  exit 0
fi

missing=""
checked=0
# 대상 = Phase B/C 판정 산출물만. review.diff·code-review.md 등 종합 문서는 task-id 가 없어 제외.
for f in "$REVIEWS"/*-[BC]-report.md "$REVIEWS"/*-[BC]-feedback.md; do
  [ -f "$f" ] || continue
  base=$(basename "$f")
  # <task-id>-B-report.md → <task-id>
  tid="${base%-[BC]-report.md}"
  tid="${tid%-[BC]-feedback.md}"
  [ -n "$tid" ] || continue
  checked=$((checked + 1))
  # 구조화 행/경로만 인정 — 산문 tid·부분문자열 위장 거부 (T1⊂T10 경계 포함).
  if ! _has_audit_row "$LOG" "$tid" "$base"; then
    missing="${missing}${missing:+ }${tid}"
  fi
done

if [ "$checked" -eq 0 ]; then
  echo "REVIEW-AUDIT: SKIP (Phase B/C 리포트 0건)"
  exit 0
fi

# ── 병렬 C 리포트 사후 대조 (20261006-review-bc-parallel) ──
#   code-reviewer-ko 가 최초 B/C 병렬 dispatch 로 돌면 보고서 헤더가 `PENDING(병렬` — B 판정을 못 본 채 쓴 리포트다.
#   부모가 B-report 를 읽어 남기는 사후 대조 행(Phase 셀 `BC-PAR-CHECK:<tid>`)이 없으면 "B PASS 근거가 부모 선언뿐"
#   (20260716 관찰 B)이 재발한다. 훅은 판정과 무관하게 -C-report.md 를 항상 저장하므로 report 만 본다.
#   행의 결론은 B 판정 산출물과 맞아야 한다 — 훅은 통과가 아닐 때만 -B-feedback.md 를 저장하므로 B-feedback 이 있는데 `폐기` 표기가
#   없거나, 없는데 `B PASS` 표기가 없으면 자기보고가 B 판정과 모순이다(B FAIL 을 B PASS 로 적는 위장 차단).
#   병렬 판정은 보고서 헤더 줄(`**Phase B 상태**: PENDING(병렬`) 앵커 — 본문 인용은 무시한다.
#   한계: 병렬 여부를 C 리포트의 PENDING 헤더로 판정하므로 헤더를 생략하면 이 검사는 건너뛴다(자기보고 — 5원칙 5).
unchecked=""; contradict=""
for f in "$REVIEWS"/*-C-report.md; do
  [ -f "$f" ] || continue
  grep -Eq '^\*\*Phase B 상태\*\*:[[:space:]]*PENDING\(병렬' "$f" || continue
  base=$(basename "$f"); tid="${base%-C-report.md}"
  [ -n "$tid" ] || continue
  row=$(grep -E "^[[:space:]]*\|[^|]*\|[^|]*\|[[:space:]]*BC-PAR-CHECK:${tid}[[:space:]]*\|" "$LOG" | tail -1)
  if [ -z "$row" ]; then unchecked="${unchecked}${unchecked:+ }${tid}"; continue; fi
  if [ -f "$REVIEWS/${tid}-B-feedback.md" ]; then
    case "$row" in *폐기*) ;; *) contradict="${contradict}${contradict:+ }${tid}" ;; esac
  else
    case "$row" in *"B PASS"*) ;; *) contradict="${contradict}${contradict:+ }${tid}" ;; esac
  fi
done

if [ -n "$missing" ]; then
  echo "REVIEW-AUDIT: FAIL — dispatch-log.md 미기록 리뷰: $missing"
  echo "  리뷰 판정은 dispatch-log.md 에 행으로 남겨야 감사 추적이 성립합니다 (implementing-ko §dispatch-log)."
  echo "  Evaluator 를 모델 override 로 재dispatch 했거나 degradation 이 있었다면 그 사실도 같은 행에 기록하세요."
  exit 1
fi

if [ -n "$unchecked" ]; then
  echo "REVIEW-AUDIT: FAIL — 병렬 C 리포트에 BC-PAR-CHECK 사후 대조 행이 없습니다: $unchecked"
  echo "  최초 B/C 병렬 dispatch 뒤 부모가 reviews/<tid>-B-report.md 판정을 읽고 Phase 셀 BC-PAR-CHECK:<tid> 행을 남겨야 합니다 (implementing-ko §최초 B/C 쌍 병렬)."
  exit 1
fi

if [ -n "$contradict" ]; then
  echo "REVIEW-AUDIT: FAIL — BC-PAR-CHECK 행의 결론이 B 판정과 모순됩니다(B-feedback 이 있으면 'C 폐기', 없으면 'B PASS' 표기 필요): $contradict"
  echo "  reviews/<tid>-B-report.md·-B-feedback.md 를 다시 읽고 행을 실제 판정에 맞게 고치세요 (implementing-ko §최초 B/C 쌍 병렬)."
  exit 1
fi

# ── NEEDS_DISCUSSION 보류 (20261206) ──
#   코드 리뷰가 사용자 판단(trade-off)을 요구했으면, 그 판단을 받은 기록 행(Phase 셀 `DISCUSSION:<tid>`)이 있어야 통과한다.
#   종전에는 NEEDS_DISCUSSION 도 NEEDS_FIX 와 같은 파일(report+feedback)만 남아, 부모가 선택지를 스스로 골라 고쳐도
#   검증이 열렸다(§auto 도 자동 선택 금지라고 적혀 있었지만 막는 층이 없었다).
#   판정은 C 보고서 `## 종합 판정` 절의 고정 줄(`판정: NEEDS_DISCUSSION` — agents/code-reviewer-ko.md)로만 읽는다.
#   판정 줄이 없는 이전 형식 보고서는 추정하지 않는다(설명 줄에 세 낱말이 다 있어 낱말 유무로는 가릴 수 없다).
#   다시 리뷰받아 판정 줄이 바뀌면(같은 report 경로를 덮어쓴다) 결정 행 없이도 통과한다.
#   한계(5원칙 5): 결정 행 자체는 자기보고다 — 사용자에게 실제로 물었는지는 파일로 판별할 수 없다.
held=""
for f in "$REVIEWS"/*-C-report.md; do
  [ -f "$f" ] || continue
  v=$(awk '/^## 종합 판정/ { f = 1; next } f && /^## / { exit } f && /^판정: (READY_TO_MERGE|NEEDS_FIX|NEEDS_DISCUSSION)$/ { print $2; exit }' "$f" 2>/dev/null)
  [ "$v" = NEEDS_DISCUSSION ] || continue
  base=$(basename "$f"); tid="${base%-C-report.md}"
  [ -n "$tid" ] || continue
  grep -Eq "^[[:space:]]*\|[^|]*\|[^|]*\|[[:space:]]*DISCUSSION:${tid}[[:space:]]*\|" "$LOG" || held="${held}${held:+ }${tid}"
done
if [ -n "$held" ]; then
  echo "REVIEW-AUDIT: FAIL — 코드 리뷰가 사용자 판단(NEEDS_DISCUSSION)을 요구했는데 결정 기록이 없습니다: $held"
  echo "  reviews/<tid>-C-report.md 의 선택지를 사용자에게 그대로 보이고 답을 받은 뒤(§auto 도 스스로 고르지 않는다),"
  echo "  dispatch-log.md 에 tid 마다 아래 행을 남긴다. 고른 대로 고친 뒤 검증을 다시 돌린다."
  for t in $held; do echo "  | - | <ISO-8601> | DISCUSSION:$t | 사용자 | DECIDED | <고른 선택지> |"; done
  exit 1
fi

echo "REVIEW-AUDIT: PASS (${checked}건 대조)"
exit 0
