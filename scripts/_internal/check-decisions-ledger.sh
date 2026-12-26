#!/usr/bin/env bash
# check-decisions-ledger.sh — 결정 원장의 "확정값" 기계 판정 (20260806)
#
# Usage:
#   check-decisions-ledger.sh <주제 regex>   # exit 0 = 확정됨 · 1 = 미확정
#   check-decisions-ledger.sh --list         # 확정된 주제만 줄단위 출력
#   인자가 없으면 exit 2(사용법) — '미확정'(1)으로 읽히지 않게 가른다
#
# 왜 필요한가: `decisions.md` 소비 규칙(HARD)은 "확정값이 있는 주제는 BLOCKING 재질문 금지"
#   인데 판정이 모델 눈대중이었다. 그런데 `/init-project` Phase 10 이 만드는 **골격에 예시
#   행이 들어 있다** — `| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |`.
#   빈 원장이 "행이 있는 원장" 처럼 보여서, foundation 의 기술스택 BLOCKING 면제가
#   근거 없이 열릴 수 있다(재질문 금지 → 미확정 스택으로 plan 진입).
#   소비처가 6곳(clarifying·specifying·start-all(-auto)·start-foundation·init-project)이라
#   판정을 한곳에 모은다.
#
# 확정으로 인정하지 않는 값:
#   - 주제가 `(예시)` 로 시작 (템플릿 골격 행)
#   - 확정값이 빈칸 · `<...>` placeholder(백틱으로 감싼 것 포함) · TBD/미정/해당없음 류 무정보 토큰
#
# 칸 계약 (20261015): 칸 **위치**로 읽는다 — $3=주제 · $4=확정값. 템플릿의 6·7번째 칸(이유·검토한 대안)은
#   기록용이라 판정에 쓰지 않고, 5칸 원장과 7칸·혼합 원장이 같은 판정을 받는다(test-decisions-ledger T12~T14).
#   새 칸은 끝에만 붙인다 — 앞·가운데 삽입은 이 판정과 foundation-kind.sh 를 함께 어긋나게 한다.
set -u

SPECOPS="${SPECOPS_ROOT:-.specops}"
LEDGER="$SPECOPS/memory/decisions.md"

# 무인 수락·승인 대기 (20261224): 출처가 `… (무인 수락)` 이거나 `… (승인 대기)`(승인 전에 멈춘 init) 인 행은 사람이 승인하지 않은 값이다. 판정(확정)은 그대로 두고 알리기만 한다 —
#   미확정으로 읽으면 무인 실행의 스택 관문이 막힌다. 알림은 판정 줄 뒤에, --list 에서는 표준 오류로 낸다.
_rows() {   # $1=1 이면 사람이 승인하지 않은 행만
  # 표 본문만 — 헤더·구분선·fence 주석 제외
  [ -f "$LEDGER" ] || return 0
  awk -F'|' -v unatt="${1:-0}" '
    /^\|/ {
      # 헤더/구분선 제외
      if ($2 ~ /DECISION-ID/) next
      if ($2 ~ /^[[:space:]]*-+[[:space:]]*$/) next
      if (NF < 4) next
      topic = $3; value = $4
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", topic)
      # 백틱을 벗기고 본다 — `<미확정 — 근거 필요>` 처럼 백틱으로 감싼 자리표시자가 "확정" 으로 읽혔다
      #   (foundation-kind.sh 는 벗겨 읽는다 — 같은 표를 두 판정기가 다르게 읽었다 · 20261009).
      gsub(/`/, "", value)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
      if (topic == "" ) next
      # 템플릿 예시 행 — 실결정 아님
      if (topic ~ /^\(예시\)/) next
      # 무정보·미채움 확정값
      if (value == "") next
      if (value ~ /^<[^>]*>$/) next
      if (value ~ /^(TBD|tbd|N\/A|n\/a|-|—|\(미정\)|미정|미확정|해당없음|해당 없음|\?\?\?)$/) next
      if (unatt == 1 && $5 !~ /무인 수락|승인 대기/) next
      print topic
    }
  ' "$LEDGER"
}

_note_unattended() {   # stdin=주제 목록
  local t; t=$(awk 'NF { printf "%s%s", (n++ ? " · " : ""), $0 }')
  [ -z "$t" ] || echo "DECISIONS-NOTE: 사람이 승인하지 않은 값(무인 수락·승인 대기) — ${t}. 사용자와 대화할 수 있고 답에 따라 설계가 달라지면 1회 확인하고 출처를 고친다."
}

if [ "${1:-}" = "--list" ]; then
  _rows
  _rows 1 | _note_unattended >&2
  exit 0
fi

TOPIC="${1:-}"
[ -n "$TOPIC" ] || { echo "usage: $0 <주제 regex> | --list" >&2; exit 2; }
if _rows | grep -qE "$TOPIC"; then
  echo "DECISIONS: RESOLVED — $TOPIC"
  _rows 1 | grep -E "$TOPIC" | _note_unattended
  exit 0
fi
echo "DECISIONS: UNRESOLVED — $TOPIC (확정 행 없음·예시 행·무정보 값)"
exit 1
