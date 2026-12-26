#!/usr/bin/env bash
# 결정 원장 확정값 판정 — 20260806 /start-foundation 후속
#
# 결함: `decisions.md` 소비 규칙(HARD)은 "확정값이 있는 주제는 BLOCKING 재질문 금지" 인데,
#   판정이 모델 눈대중이었다. 그런데 `/init-project` Phase 10 이 만드는 **골격에는
#   예시 행이 들어 있다**:
#     | D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
#   빈 원장이 "행이 있는 원장" 처럼 보이므로, foundation BLOCKING 면제(스택 확정)가
#   근거 없이 열릴 수 있다. 소비처가 6곳(clarifying·specifying·start-all(-auto)·
#   start-foundation·init-project)이라 공유 판정기가 필요하다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
CHK="$PLUGIN/scripts/_internal/check-decisions-ledger.sh"

_ledger() {  # $1=dir  (stdin = 표 행들)
  mkdir -p "$1/.specops/memory"
  { printf '# 결정 원장\n\n| DECISION-ID | 주제 | 확정값 | 출처 | 갱신일 |\n|---|---|---|---|---|\n'
    printf '<!-- decisions-table:start -->\n'
    cat
    printf '<!-- decisions-table:end -->\n'
  } > "$1/.specops/memory/decisions.md"
}

# T1: ★ 골격 그대로(예시 행만) → 미확정 (핵심 — 눈대중이면 "확정됨" 으로 오독)
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
EOF
(cd "$TD" && bash "$CHK" '프론트' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && ok "T1 골격(예시 행만) → 미확정" || nope "T1" "rc=$rc"
rm -rf "$TD"

# T2: 예시 행 자체를 주제로 물어도 미확정 ((예시) 접두는 실결정 아님)
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
EOF
(cd "$TD" && bash "$CHK" 'UI 유무' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && ok "T2 (예시) 접두 행 → 미확정" || nope "T2" "rc=$rc"
rm -rf "$TD"

# T3: 실제 확정 행 → 확정
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | 프론트엔드 스택 | React 19 + Vite | clarify 20260806-x | 2026-08-06 |
EOF
(cd "$TD" && bash "$CHK" '프론트' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 0 ] && ok "T3 실제 확정 행 → 확정" || nope "T3" "rc=$rc"
rm -rf "$TD"

# T4: 확정값이 placeholder → 미확정
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | 백엔드 스택 | <미확정 — 근거 필요> | init Phase11.5 | 2026-08-06 |
EOF
(cd "$TD" && bash "$CHK" '백엔드' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && ok "T4 placeholder 확정값 → 미확정" || nope "T4" "rc=$rc"
rm -rf "$TD"

# T5: 확정값이 빈칸 → 미확정
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | 백엔드 스택 |  | init Phase11.5 | 2026-08-06 |
EOF
(cd "$TD" && bash "$CHK" '백엔드' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && ok "T5 빈 확정값 → 미확정" || nope "T5" "rc=$rc"
rm -rf "$TD"

# T6: 무정보 값(TBD·미정) → 미확정
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | 배포 | TBD | init Phase11.5 | 2026-08-06 |
| D-002 | 인증 | (미정) | init Phase11.5 | 2026-08-06 |
EOF
(cd "$TD" && bash "$CHK" '배포' >/dev/null 2>&1); rc1=$?
(cd "$TD" && bash "$CHK" '인증' >/dev/null 2>&1); rc2=$?
[ "$rc1" -eq 1 ] && [ "$rc2" -eq 1 ] && ok "T6 TBD·(미정) → 미확정" || nope "T6" "rc=$rc1/$rc2"
rm -rf "$TD"

# T7: 원장 파일 부재 → 미확정(1) — 없으면 물어야 한다
TD=$(mktemp -d); mkdir -p "$TD/.specops/memory"
(cd "$TD" && bash "$CHK" '프론트' >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && ok "T7 원장 부재 → 미확정" || nope "T7" "rc=$rc"
rm -rf "$TD"

# T8: 예시 행 + 실결정 혼재 → 실결정만 인정
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
| D-002 | 프론트엔드 스택 | React 19 | clarify 20260806-x | 2026-08-06 |
EOF
(cd "$TD" && bash "$CHK" '프론트' >/dev/null 2>&1); rc1=$?
(cd "$TD" && bash "$CHK" 'UI 유무' >/dev/null 2>&1); rc2=$?
[ "$rc1" -eq 0 ] && [ "$rc2" -eq 1 ] && ok "T8 혼재 — 실결정만 인정" || nope "T8" "rc=$rc1/$rc2"
rm -rf "$TD"

# T9: --list — 확정 주제만 출력 (예시·미확정 제외)
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
| D-002 | 프론트엔드 스택 | React 19 | clarify x | 2026-08-06 |
| D-003 | 배포 | TBD | init | 2026-08-06 |
EOF
out=$(cd "$TD" && bash "$CHK" --list 2>/dev/null)
[ "$(printf '%s\n' "$out" | grep -c .)" -eq 1 ] && printf '%s' "$out" | grep -q '프론트엔드 스택' \
  && ok "T9 --list 확정 주제만" || nope "T9" "out=$out"
rm -rf "$TD"

# T10: clarifying-ko 가 판정기를 SoT 로 지목 (눈대중 금지)
grep -q 'check-decisions-ledger.sh' "$PLUGIN/skills/clarifying-ko/SKILL.md" \
  && ok "T10 clarifying-ko 스크립트 지목" || nope "T10" "스킬 본문 미갱신"

# T11: 템플릿 예시 행이 판정에서 제외됨을 템플릿 자신도 명시
grep -qE '예시 행은.*삭제' "$PLUGIN/templates/decisions.md" \
  && ok "T11 템플릿 예시 행 삭제 지침 존재" || nope "T11" "템플릿 지침 부재"

# ── 20261015-design-quality-stage1: 이유·검토한 대안 칸 (끝에 붙인 7칸) ──
_ledger7() {  # $1=dir  (stdin = 표 행들) — 머리 7칸
  mkdir -p "$1/.specops/memory"
  { printf '# 결정 원장\n\n| DECISION-ID | 주제 | 확정값 | 출처 | 갱신일 | 이유 | 검토한 대안 |\n|---|---|---|---|---|---|---|\n'
    printf '<!-- decisions-table:start -->\n'
    cat
    printf '<!-- decisions-table:end -->\n'
  } > "$1/.specops/memory/decisions.md"
}
_judge() {  # $1=dir → "--list 결과(쉼표)|백엔드 rc|배포 rc|UI rc"
  local l r1 r2 r3
  l=$(cd "$1" && bash "$CHK" --list 2>/dev/null | tr '\n' ',')
  (cd "$1" && bash "$CHK" '백엔드' >/dev/null 2>&1); r1=$?
  (cd "$1" && bash "$CHK" '배포' >/dev/null 2>&1); r2=$?
  (cd "$1" && bash "$CHK" 'UI 유무' >/dev/null 2>&1); r3=$?
  printf '%s|%s|%s|%s' "$l" "$r1" "$r2" "$r3"
}

# T12: 같은 결정을 담은 5칸·7칸 원장 — 판정이 같다 (예시·TBD 제외 · 이유 빈칸 확정 행은 확정)
TD5=$(mktemp -d); TD7=$(mktemp -d)
_ledger "$TD5" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD |
| D-002 | 백엔드 스택 | FastAPI 0.115 | clarify x | 2026-10-15 |
| D-003 | 배포 | TBD | init | 2026-10-15 |
| D-004 | 저장소 | PostgreSQL 16 | init | 2026-10-15 |
EOF
_ledger7 "$TD7" <<'EOF'
| D-001 | (예시) UI 유무 | 있음 | init Phase11.5 | YYYY-MM-DD | (예시) 이유 | (예시) 대안 |
| D-002 | 백엔드 스택 | FastAPI 0.115 | clarify x | 2026-10-15 | 팀 경험 | Django — 무거움 |
| D-003 | 배포 | TBD | init | 2026-10-15 | | |
| D-004 | 저장소 | PostgreSQL 16 | init | 2026-10-15 | | |
EOF
j5=$(_judge "$TD5"); j7=$(_judge "$TD7")
[ "$j5" = "$j7" ] && [ "$j5" = "백엔드 스택,저장소,|0|1|1" ] \
  && ok "T12 5칸·7칸 원장 판정 동일 ($j7)" || nope "T12" "5칸=$j5 / 7칸=$j7"
rm -rf "$TD5" "$TD7"

# T13: 5칸 원장을 머리만 7칸으로 늘린 혼합 원장 — 기존 5칸 행·새 7칸 행 모두 판정
TD=$(mktemp -d)
_ledger7 "$TD" <<'EOF'
| D-001 | 배포 | Fly.io | init | 2026-10-01 |
| D-002 | 백엔드 스택 | FastAPI 0.115 | clarify x | 2026-10-15 | 팀 경험 | Django — 무거움 |
EOF
jm=$(_judge "$TD")
[ "$jm" = "배포,백엔드 스택,|0|0|1" ] && ok "T13 혼합 원장(5칸 행 + 7칸 행) 판정" || nope "T13" "$jm"
rm -rf "$TD"

# T14: foundation-kind 판독도 5칸·7칸·혼합에서 같다 (UI 유무 있음=필수 0 · 없음=비필수 1)
fk_all=""
for v in 있음 없음; do
  for shape in 5 7 m; do
    TD=$(mktemp -d)
    case "$shape" in
      5) printf '| D-002 | UI 유무 | %s | init | 2026-10-15 |\n' "$v" | _ledger "$TD" ;;
      7) printf '| D-002 | UI 유무 | %s | init | 2026-10-15 | 화면 필요 | CLI 전용 — 기각 |\n' "$v" | _ledger7 "$TD" ;;
      m) printf '| D-001 | 배포 | Fly.io | init | 2026-10-01 |\n| D-002 | UI 유무 | %s | clarify x | 2026-10-15 | 화면 필요 | CLI 전용 — 기각 |\n' "$v" | _ledger7 "$TD" ;;
    esac
    ( SPECOPS_ROOT="$TD/.specops"; export SPECOPS_ROOT
      # shellcheck source=/dev/null
      source "$PLUGIN/scripts/_internal/foundation-kind.sh"
      foundation_kind_is_required ); fk_all="$fk_all$v$shape=$?,"
    rm -rf "$TD"
  done
done
[ "$fk_all" = "있음5=0,있음7=0,있음m=0,없음5=1,없음7=1,없음m=1," ] \
  && ok "T14 foundation-kind 5칸·7칸·혼합 동일" || nope "T14" "$fk_all"

# T15: 템플릿이 7칸 머리를 갖고 칸 계약·5칸 확장 규약을 적는다
TPL="$PLUGIN/templates/decisions.md"
grep -qF '| DECISION-ID | 주제 | 확정값 | 출처 | 갱신일 | 이유 | 검토한 대안 |' "$TPL" \
  && grep -qF '새 칸은 **끝에만**' "$TPL" \
  && grep -qF '머리·구분선 끝에' "$TPL" \
  && ok "T15 템플릿 7칸·칸 계약·5칸 확장 규약" || nope "T15" "templates/decisions.md 미갱신"

# T16: 두 판독기가 칸 위치 계약을 주석으로 적는다 (새 칸은 끝에만)
grep -qF '새 칸은 끝에만' "$PLUGIN/scripts/_internal/check-decisions-ledger.sh" \
  && grep -qF '새 칸은 끝에만' "$PLUGIN/scripts/_internal/foundation-kind.sh" \
  && ok "T16 판독기 칸 계약 주석" || nope "T16" "판독기 주석 부재"

# T18: 승인 대기 가정(중단된 init) — 무인 수락과 같이 확정으로 읽되 알린다 (20261224)
TD=$(mktemp -d)
printf '| D-002 | 배포 | Fly.io | init Phase11 가정 (승인 대기) | 2026-12-24 |\n' | _ledger "$TD"
a=$(cd "$TD" && bash "$CHK" '배포' 2>&1); ra=$?
{ [ "$ra" = 0 ] && printf '%s' "$a" | grep -q '승인하지 않은 값.*배포'; } && ok "T18 승인 대기 → 확정 + 고지" || nope "T18" "ra=$ra a=[$a]"
rm -rf "$TD"

# T17: 무인 수락한 가정 — 판정(rc 0)은 그대로 두고, 사람이 승인하지 않은 값이라고 알린다 (20261224)
TD=$(mktemp -d)
_ledger "$TD" <<'EOF'
| D-002 | 배포 | Fly.io | init Phase11 가정 (무인 수락) | 2026-12-24 |
| D-003 | 인증 | 세션 쿠키 | init Phase11 가정 (일괄 승인) | 2026-12-24 |
EOF
a=$(cd "$TD" && bash "$CHK" '배포' 2>&1); ra=$?; b=$(cd "$TD" && bash "$CHK" '인증' 2>&1); rb=$?
l=$(cd "$TD" && bash "$CHK" --list 2>/dev/null | tr '\n' ','); le=$(cd "$TD" && bash "$CHK" --list 2>&1 >/dev/null)
{ [ "$ra$rb" = 00 ] && printf '%s' "$a" | grep -q '승인하지 않은 값.*배포' && ! printf '%s' "$b" | grep -q '승인하지 않은' \
  && [ "$l" = '배포,인증,' ] && printf '%s' "$le" | grep -q '배포' && ! printf '%s' "$le" | grep -q '인증'; } \
  && ok "T17 무인 수락 → 확정(rc 0) + 고지 · 일괄 승인은 조용 · --list 표준 출력 불변" || nope "T17" "ra=$ra rb=$rb a=[$a] l=[$l] le=[$le]"
rm -rf "$TD"

# T19: 인자 없이 부르면 사용법 오류(2) — '미확정'(1)으로 읽히지 않는다. 문서는 실행되는 형태로 적는다 (20261226 실주행)
a=$(bash "$CHK" 2>&1); ra=$?
{ [ "$ra" = 2 ] && printf '%s' "$a" | grep -q '^usage: ' \
  && grep -qF 'check-decisions-ledger.sh --list` 로 확인해 뺀다' "$PLUGIN/commands/start-all.md"; } \
  && ok "T19 인자 없음 → rc 2 · start-all 은 --list 로 부른다" || nope "T19" "ra=$ra a=[$a]"

finish
