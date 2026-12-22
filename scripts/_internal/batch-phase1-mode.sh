#!/usr/bin/env bash
# batch-phase1-mode.sh — /start-all Phase 1 을 FR 병렬 작업자로 돌릴지 판정한다 (20261207-startall-phase1-parallel)
#
# usage: batch-phase1-mode.sh <queue.md>
#
# 출력 1줄:
#   PHASE1: parallel max=<N> pending=<P>   — 계약 메모(contracts.md)를 쓰고 PENDING FR 을 작업자로 동시 dispatch
#   PHASE1: serial — <이유>                 — 종전대로 주 세션이 FR 을 하나씩
# rc: 0 = 판정함 · 2 = 입력 없음/읽기 불가
#
# 병렬 조건(전부):
#   - queue 머리 `mode: 일괄` 줄 (`--step` 은 FR 마다 묻는 대화형이라 질문이 섞인다 · `/start-all-auto` 는 실측 전이라 아직 직렬)
#   - PENDING FR 2개 이상
#   - 스위치가 꺼져 있지 않다: 환경변수 SPECOPS_PHASE1_PARALLEL=0 또는 `.specops/config.yaml` 의 `start_all:` 블록 `phase1_parallel: false`
# 동시 작업자 상한: SPECOPS_PHASE1_MAX_WORKERS → `start_all.phase1_max_workers` → 3 (1~8 정수만 · 그 밖은 3)
#
# 근거(20261207 스파이크 · 같은 3 FR 한 사슬): Phase 1 28.7분 → 13.5분 · 비용 같음 · FR 간 계약 지적 0 → 0.
set -u
Q="${1:-}"
[ -n "$Q" ] && [ -r "$Q" ] || { echo "usage: batch-phase1-mode.sh <queue.md>" >&2; exit 2; }

ROOT=$(cd "$(dirname "$Q")/../.." 2>/dev/null && pwd) || ROOT=.
CONFIG="${SPECOPS_CONFIG:-$ROOT/.specops/config.yaml}"

# `start_all:` 블록의 한 단계 키만 읽는다(YAML 파서 의존 없음 — split-session.sh cfg 와 같은 방식). 없으면 빈 문자열.
cfg() {
  [ -r "$CONFIG" ] || return 0
  awk -v key="$1" '
    /^start_all:[[:space:]]*(#.*)?$/ { inb = 1; next }
    inb && /^[^[:space:]#]/ { inb = 0 }
    inb {
      line = $0; sub(/[[:space:]]+#.*$/, "", line)
      if (match(line, "^[[:space:]]+" key ":[[:space:]]*")) {
        v = substr(line, RLENGTH + 1); sub(/[[:space:]]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); print v; exit
      }
    }' "$CONFIG"
}

grep -qE '^>?[[:space:]]*mode:[[:space:]]*일괄[[:space:]]*$' "$Q" || { echo "PHASE1: serial — mode 일괄 아님(--step·무인·옛 batch)"; exit 0; }

sw="${SPECOPS_PHASE1_PARALLEL:-}"
[ -n "$sw" ] || sw=$(cfg phase1_parallel)
case "$sw" in
  0|false|False|FALSE|off|no) echo "PHASE1: serial — 스위치 꺼짐(phase1_parallel: $sw)"; exit 0 ;;
esac

# Status 칸(마지막 칸)이 PENDING 인 FR 행 — 강조 표기(**PENDING**)도 센다
pending=$(awk -F'|' '/^\|[[:space:]]*FR-[0-9]+[a-z]?[[:space:]]*\|/ {
  s = $(NF-1); gsub(/[[:space:]*]/, "", s); if (s == "PENDING") n++ } END { print n + 0 }' "$Q")
[ "$pending" -ge 2 ] || { echo "PHASE1: serial — PENDING FR $pending 개(2개 이상일 때만 병렬)"; exit 0; }

max="${SPECOPS_PHASE1_MAX_WORKERS:-}"
[ -n "$max" ] || max=$(cfg phase1_max_workers)
case "$max" in [1-8]) ;; *) max=3 ;; esac

echo "PHASE1: parallel max=$max pending=$pending"
