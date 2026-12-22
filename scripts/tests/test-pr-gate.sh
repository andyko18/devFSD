#!/usr/bin/env bash
# pr-gate.sh — PR 생성 단계에서 물을지 판정 (20261114)
#   하류 실측: 작업 10건에서 "추천대로·진행·승인" 만 친 발화가 38회였고, PR 생성 질문은 매번 추천안 그대로 답했다.
#   승인 묶음에 "PR 생성 포함"을 싣고 그 기록이 있으면 묻지 않는다. 판단이 서지 않으면 묻는다(ask 가 기본값).
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }

PG="$PLUGIN/scripts/pr-gate.sh"
SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
F=20261114-sample-fid
ck() { if [ "$2" = "$3" ]; then ok "$1"; else nope "$1" "exp '$3' got '$2'"; fi; }

# mk <이름> <spec 머리 라벨 줄…> — FID 폴더와 spec 을 만든다. 승인 기록·데모는 따로 붙인다.
mk() {
  local r="$SB/$1"; shift
  mkdir -p "$r/$F"
  { printf '# 명세\n\n'; for l in "$@"; do printf '%s\n' "$l"; done; printf '\n## 1. 목표\n\nx\n'; } > "$r/$F/spec.md"
  printf '%s' "$r"
}
approve() { printf -- '- 2026-11-14T00:00:00Z [approval] %s\n' "$2" >> "$1/$F/dev-decisions.md"; }
demo() { printf '\n## /demo — 2026-11-14T00:00:00Z\n\n**종류**: %s\n**확인 필요**: %s\n' "$2" "$3" >> "$1/$F/evidence.md"; }
run() { OUT=$(env -u SPECOPS_PR_GATE SPECOPS_ROOT="$1" bash "$PG" decide "$F" 2>"$SB/err"); RC=$?; }

# ── 자동: 승인에 PR 이 들어 있었고 확인할 결과가 없다 ──
R=$(mk a1 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함 — 요지'; demo "$R" 내부 'no (내부 변경)'
run "$R"; ck "G1.a ★ §일괄 + 승인에 PR 포함 + 데모 확인 불필요 → auto (rc 0)" "$RC|$OUT" "0|PR-GATE: auto"
R=$(mk a2 '**§기본**: true'); approve "$R" 'spec 1장 승인 · PR 생성 포함'
run "$R"; ck "G1.b 기본 경로(§기본) + 승인에 PR 포함 → auto (데모 절이 없어도)" "$RC|$OUT" "0|PR-GATE: auto"

# ── 초안으로 자동: 사용자가 보는 결과가 바뀌었다 ──
R=$(mk d1 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'; demo "$R" 화면 'yes (화면 변경)'
run "$R"; ck "G2.a ★ 데모가 확인 필요 yes → auto-draft (초안 PR — 결과 확인 전에 머지되지 않게)" "$RC|${OUT%% (*}" "0|PR-GATE: auto-draft"
demo "$R" 내부 'no (고친 뒤 재확인)'
run "$R"; ck "G2.b 데모 절이 여럿이면 마지막 절을 본다(고친 뒤 no → auto)" "$OUT" "PR-GATE: auto"
R=$(mk d2 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'; demo "$R" 미분류 '예'
run "$R"; ck "G2.c 확인 필요 칸이 yes·no 가 아니면 애매한 쪽 → auto-draft" "${OUT%% (*}" "PR-GATE: auto-draft"

# ── 묻는다: 동의가 없거나 사람이 봐야 하는 모드 ──
R=$(mk k1 '**§일괄**: true'); approve "$R" '승인 묶음 승인 — 요지'
run "$R"; ck "G3.a ★ 승인 기록에 PR 포함이 없다(이 버전 전에 승인한 작업) → ask" "$RC|${OUT%% (*}" "0|PR-GATE: ask"
R=$(mk k2 '**§일괄**: true')
run "$R"; ck "G3.b 승인 기록 자체가 없다 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k3 '**§유형**: 신규'); approve "$R" '승인 묶음 승인 · PR 생성 포함'
run "$R"; ck "G3.c §일괄·§기본 이 아니다(--step 단계별 확인) → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k4 '**§일괄**: true' '**§auto**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'
run "$R"; ck "G3.d ★ 무인(§auto)은 가정 다이제스트를 사람이 본다 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k5 '**§일괄**: true' '**§batch**: b1'); approve "$R" '승인 묶음 승인 · PR 생성 포함'
run "$R"; ck "G3.e batch FR 은 오케스트레이터 소관 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k6 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'; printf 'pr_gate: ask\n' > "$R/config.yaml"
run "$R"; ck "G3.f 설정 pr_gate: ask → ask (자동 조건을 다 채워도)" "${OUT%% (*}" "PR-GATE: ask"
rm -f "$R/config.yaml"
OUT=$(SPECOPS_PR_GATE=ask SPECOPS_ROOT="$R" bash "$PG" decide "$F" 2>/dev/null)
ck "G3.g 환경 변수 SPECOPS_PR_GATE=ask → ask" "${OUT%% (*}" "PR-GATE: ask"
OUT=$(SPECOPS_PR_GATE=Ask SPECOPS_ROOT="$R" bash "$PG" decide "$F" 2>/dev/null)
ck "G3.g2 환경 변수 값은 대소문자를 가리지 않는다(Ask → ask)" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k7 '설명 줄에 **§일괄**: true 가 섞였다'); approve "$R" '승인 묶음 승인 · PR 생성 포함'
run "$R"; ck "G3.h 라벨은 줄 머리만 읽는다(본문 속 언급은 라벨이 아니다) → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k8 '**§일괄**: true'); printf -- '- 손으로 쓴 줄 [approval] PR 생성 포함\n' >> "$R/$F/dev-decisions.md"
run "$R"; ck "G3.i 기록 스크립트 형식(시각 + [approval])이 아닌 줄은 동의로 치지 않는다 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k9 '**§일괄**: true'); printf -- '- 2026-11-14T00:00:00Z [backlog] PR 생성 포함 여부 검토\n' >> "$R/$F/dev-decisions.md"
run "$R"; ck "G3.j approval 이 아닌 종류의 줄에 같은 말이 있어도 동의가 아니다 → ask" "${OUT%% (*}" "PR-GATE: ask"
# G3.k~m 동의 문구는 기록의 **결정 칸 끝**이어야 한다 (20261114 재현 — "PR 생성 포함은 거절" 도 동의로 읽혔다).
#   dev-decision.sh 는 `- <시각> [approval] <결정>[ — <근거>]` 로 쓴다 → "PR 생성 포함" 뒤에는 줄 끝이나 " — " 만 온다.
R=$(mk k10 '**§기본**: true'); approve "$R" '승인했다 · PR 생성 포함은 거절 — 직접 만든다'
run "$R"; ck "G3.k ★ 'PR 생성 포함은 거절' 은 동의가 아니다 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k11 '**§기본**: true'); approve "$R" '승인 · PR 생성 포함하지 않음'
run "$R"; ck "G3.l 'PR 생성 포함하지 않음' → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk k12 '**§기본**: true'); approve "$R" '승인 묶음 승인 — 근거에 PR 생성 포함 이라는 말이 있다'
run "$R"; ck "G3.m 근거 칸(— 뒤)에만 있는 말은 동의가 아니다 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk a3 '**§기본**: true'); approve "$R" 'spec 1장 승인 · PR 생성 포함 — /basic 승인 1회'
run "$R"; ck "G1.c 대조: 기록 스크립트가 쓰는 형태(결정 · PR 생성 포함 — 근거) → auto" "$OUT" "PR-GATE: auto"
R=$(mk a4 '**§일괄**: true'); approve "$R" '화면은 고치지 않는다는 조건으로 승인 묶음을 승인했다 · PR 생성 포함 — 근거도 길게 쓴다'
run "$R"; ck "G1.d 결정 칸에 여러 바이트 글자(는·다·—와 끝 바이트가 겹치는 글자)가 있어도 → auto" "$OUT" "PR-GATE: auto"
R=$(mk k13 '**§기본**: true'); approve "$R" '승인 · 이번엔PR 생성 포함'
run "$R"; ck "G3.n 낱말 중간에 붙은 말(…엔PR 생성 포함)은 동의 문구가 아니다 → ask" "${OUT%% (*}" "PR-GATE: ask"
# G6.e 기록하는 쪽이 실제로 그 줄을 남기고 판정기가 읽는다 (문자열이 파일에 있는지가 아니라 동작으로 — 변이 실측: 기록 호출을 지워도 G6.a 가 통과했다)
BP="$PLUGIN/scripts/basic-path.sh"; E="$SB/e2e"; mkdir -p "$E" && ( cd "$E" && git init -q -b work . && git -c user.name=t -c user.email=t@e.com -c commit.gpgsign=false commit -q --allow-empty -m init && mkdir .specops )
( cd "$E" && bash "$BP" start "$F" "목록 화면 안내 문구를 고친다" >/dev/null 2>&1 )
if [ -f "$E/.specops/$F/spec.md" ]; then
  python3 - "$E/.specops/$F/spec.md" <<'PY'
import re,sys
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
s=re.sub(r'\{\{[^}]*\}\}','내용',s)
if '### AC-1' not in s:
    s=re.sub(r'(^## .*수용 기준.*$)', r'\1\n\n### AC-1: 안내 문구\n\n- **Given** 목록이 비어 있다\n- **When** 화면을 연다\n- **Then** 안내 문구가 보인다\n- **우선순위**: must\n', s, count=1, flags=re.M)
open(p,'w',encoding='utf-8').write(s)
PY
  ( cd "$E" && bash "$BP" approve "$F" >"$SB/ap.out" 2>&1 ); APRC=$?
  ( cd "$E" && bash "$BP" approve "$F" >/dev/null 2>&1 )
  N=$(grep -cE '^- [0-9T:Z-]+ \[approval\] .*PR 생성 포함' "$E/.specops/$F/dev-decisions.md" 2>/dev/null)
  OUT=$(cd "$E" && env -u SPECOPS_PR_GATE -u SPECOPS_ROOT bash "$PG" decide "$F" 2>/dev/null)
  ck "G6.e ★ approve 가 승인 기록을 1줄 남기고(다시 실행해도 1줄) 판정기가 auto 를 낸다" "$APRC|${N:-0}|$OUT" "0|1|PR-GATE: auto"
else
  nope "G6.e" "픽스처: basic-path.sh start 가 spec 을 만들지 못했다"
fi

# ── 판정 불가는 묻는 쪽 · 사용 오류 ──
mkdir -p "$SB/n1/$F"
run "$SB/n1"; ck "G4.a spec.md 가 없다 → ask (rc 0 — 흐름을 끊지 않는다)" "$RC|${OUT%% (*}" "0|PR-GATE: ask"
run "$SB/none"; ck "G4.b FID 폴더가 없다 → ask" "$RC|${OUT%% (*}" "0|PR-GATE: ask"
OUT=$(SPECOPS_ROOT="$SB/a1" bash "$PG" decide 'bad fid' 2>/dev/null); RC=$?
ck "G4.c FID 형식이 틀리면 rc 2 · stdout 비움" "$RC|$OUT" "2|"
OUT=$(SPECOPS_ROOT="$SB/a1" bash "$PG" 2>/dev/null); RC=$?
ck "G4.d 인자 없으면 rc 2" "$RC" "2"
run "$SB/a1"; ck "G4.e 출력은 항상 1줄" "$(printf '%s\n' "$OUT" | grep -c .)" "1"

# ── 읽기 전용 ──
B=$(find "$SB/d1" -type f -exec cksum {} + | cksum); run "$SB/d1"; A=$(find "$SB/d1" -type f -exec cksum {} + | cksum)
ck "G5.a 판정은 아무것도 쓰지 않는다" "$A" "$B"

# ── 변이 측정(20261117 — 대상 등록 시 생존 4건)이 드러낸 미검 분기 ──
R=$(mk m1 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'; printf 'pr_gate: auto\nsession_split:\n  enabled: true\n' > "$R/config.yaml"
run "$R"; ck "G8.a ★ 설정 파일이 있어도 pr_gate: ask 가 아니면 묻지 않는다 → auto" "$OUT" "PR-GATE: auto"
R=$(mk m2 '**§일괄**: true'); approve "$R" 'PR 생성 거절'
run "$R"; ck "G8.b ★ 결정 칸이 'PR 생성 포함' 과 길이만 같은 다른 말 → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mk m3 '**§일괄**: true'); approve "$R" '승인 묶음 승인 · PR 생성 포함'; printf '# 증거\n\n## /verify\n\nPASS\n' > "$R/$F/evidence.md"
run "$R"; ck "G8.c ★ evidence.md 는 있는데 데모 절이 없다 → auto (초안으로 돌리지 않는다)" "$OUT" "PR-GATE: auto"
# worktree 에서 불러도 메인의 FID 기록을 읽는다(SPECOPS_ROOT 를 주지 않는다 — 스크립트가 스스로 찾아야 한다)
WM="$SB/wt-main"; mkdir -p "$WM" && ( cd "$WM" && git init -q . && git -c user.name=t -c user.email=t@e.com commit -q --allow-empty -m init \
  && git worktree add -q "$SB/wt-side" -b side ) >/dev/null 2>&1
mkdir -p "$WM/.specops/$F"; printf '# 명세\n\n**§일괄**: true\n' > "$WM/.specops/$F/spec.md"
printf -- '- 2026-11-14T00:00:00Z [approval] 승인 묶음 승인 · PR 생성 포함\n' > "$WM/.specops/$F/dev-decisions.md"
OUT=$(cd "$SB/wt-side" && env -u SPECOPS_PR_GATE -u SPECOPS_ROOT bash "$PG" decide "$F" 2>/dev/null)
ck "G8.d ★ worktree 에서 불러도 메인의 FID 기록으로 판정한다 → auto" "$OUT" "PR-GATE: auto"

# ── batch PR (20261117) — /start-all 도 단일 경로와 같은 규칙으로 정한다 ──
B=batch-20261117-0900
mkb() {  # <이름> <queue mode 줄> — batch 폴더(queue)와 그 batch 의 FID 1개
  local r="$SB/$1"; mkdir -p "$r/$B" "$r/$F"
  printf '# queue\n\n> %s\n\n| FR | FID | Status |\n|---|---|---|\n| FR-7 | %s | IMPL_DONE |\n' "$2" "$F" > "$r/$B/queue.md"
  printf '# 명세\n\n**§유형**: 신규\n**§batch**: %s\n' "$B" > "$r/$F/spec.md"
  printf '%s' "$r"
}
bdemo() { printf '# 데모\n\n**종류**: %s\n**확인 필요**: %s\n' "$2" "$3" > "$1/$B/demo.md"; }
runb() { OUT=$(env -u SPECOPS_PR_GATE SPECOPS_ROOT="$1" bash "$PG" decide-batch "${2:-$B}" 2>"$SB/err"); RC=$?; }
R=$(mkb b1 'mode: 일괄'); approve "$R" 'batch 승인 묶음 승인 · PR 생성 포함 — 요지'; bdemo "$R" 내부 'no (내부 변경)'
runb "$R"; ck "G7.a ★ 일괄 batch + 승인에 PR 포함 + 데모 확인 불필요 → auto" "$RC|$OUT" "0|PR-GATE: auto"
bdemo "$R" 화면 'yes (화면 변경)'
runb "$R"; ck "G7.b ★ batch 데모가 확인 필요 yes → auto-draft" "${OUT%% (*}" "PR-GATE: auto-draft"
rm -f "$R/$B/demo.md"
runb "$R"; ck "G7.c 데모 기록이 없으면 애매한 쪽 → auto-draft" "${OUT%% (*}" "PR-GATE: auto-draft"
R=$(mkb b2 'mode: 일괄'); approve "$R" 'batch 승인 묶음 승인'; bdemo "$R" 내부 'no'
runb "$R"; ck "G7.d 승인 기록에 PR 생성 포함이 없는 batch(이 버전 전에 승인) → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mkb b3 'mode: step'); approve "$R" 'batch 승인 묶음 승인 · PR 생성 포함'; bdemo "$R" 내부 'no'
runb "$R"; ck "G7.e 일괄이 아닌 batch(--step·무인) → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mkb b4 'mode: 일괄'); bdemo "$R" 내부 'no'
printf '# 명세\n\n**§batch**: batch-20261117-09001\n' > "$R/$F/spec.md"; approve "$R" 'batch 승인 묶음 승인 · PR 생성 포함'
runb "$R"; ck "G7.f 다른 batch 의 FID 승인은 치지 않는다(BATCH_ID 앞부분만 같은 것 포함) → ask" "${OUT%% (*}" "PR-GATE: ask"
R=$(mkb b5 'mode: 일괄'); approve "$R" 'batch 승인 묶음 승인 · PR 생성 포함'; bdemo "$R" 내부 'no'
OUT=$(SPECOPS_PR_GATE=ask SPECOPS_ROOT="$R" bash "$PG" decide-batch "$B" 2>/dev/null)
ck "G7.g SPECOPS_PR_GATE=ask 는 batch 에도 통한다" "${OUT%% (*}" "PR-GATE: ask"
runb "$R" "20261114-not-a-batch"; ck "G7.h BATCH_ID 형식이 아니면 사용 오류(rc 2)" "$RC" "2"
# /start-all 이 만드는 다른 두 꼴도 받는다 — 옛 꼴(batch-<날짜>)·같은 분 재실행 접미(-2) (20261222)
runb "$R" "batch-20261117"; _a=$RC; runb "$R" "batch-20261117-0900-2"; _b=$RC; runb "$R" "batch-20261117-0900-x"; _c=$RC
ck "G7.l ★ 옛 꼴·접미 꼴 BATCH_ID 는 사용 오류가 아니고, 숫자가 아닌 접미는 사용 오류" "$_a|$_b|$_c" "0|0|2"
grep -qF 'mkdir -p ".specops/$BATCH_ID" && : > ".specops/$BATCH_ID/ACTIVE"' "$PLUGIN/commands/start-all.md" \
  && ! grep -qF 'for m in .specops/batch-*/ACTIVE; do [ -f' "$PLUGIN/commands/start-all.md" \
  && ok "G7.m ★ /start-all 이 ACTIVE 를 쓰기 전에 폴더를 만들고, 빈 매치에 죽는 glob 루프를 쓰지 않는다" || nope "G7.m" "start-all.md"
_g=0; for _s in security-review integration-test performance-test; do
  _f="$PLUGIN/skills/${_s}-ko/SKILL.md"
  grep -qF "\`## /${_s} — <시각>\` 머리" "$_f" && grep -qF '기록 없음(MISSING)' "$_f" && ! grep -qF '(나머지 절차 스킵)' "$_f" || _g=1
done
[ "$_g" -eq 0 ] && ok "G7.n ★ 게이트 3종의 건너뛰기 절이 머리 있는 증거 절을 남기게 한다(PR 게이트 MISSING 방지)" || nope "G7.n" "게이트 skill"
grep -qF '**이 줄이 없으면 리뷰어는 검토하지 않고 SKIP 을 돌려준다**' "$PLUGIN/skills/requesting-code-review-ko/SKILL.md" \
  && grep -qF '경로도 병렬 표시도 없으면 SKIP 반환' "$PLUGIN/agents/code-reviewer-ko.md" \
  && ok "G7.o ★ 코드 리뷰 요청이 Phase B 근거 줄을 필수로 넘긴다(리뷰어 SKIP 조건과 짝)" || nope "G7.o" "requesting-code-review-ko"
# worktree 에서 부른 batch 판정도 메인의 기록을 읽는다(위 G8.d 의 저장소 — FID 는 이 batch 소속으로 바꾼다)
mkdir -p "$WM/.specops/$B"; printf '> mode: 일괄\n' > "$WM/.specops/$B/queue.md"; printf '**확인 필요**: no (내부)\n' > "$WM/.specops/$B/demo.md"
printf '# 명세\n\n**§batch**: %s\n' "$B" > "$WM/.specops/$F/spec.md"
OUT=$(cd "$SB/wt-side" && env -u SPECOPS_PR_GATE -u SPECOPS_ROOT bash "$PG" decide-batch "$B" 2>/dev/null)
ck "G7.k ★ worktree 에서 부른 batch 판정도 메인의 기록으로 → auto" "$OUT" "PR-GATE: auto"
grep -qF 'pr-gate.sh decide-batch' "$PLUGIN/commands/start-all.md" && grep -qF 'batch 승인 묶음 승인 · PR 생성 포함' "$PLUGIN/commands/start-all.md" \
  && ok "G7.i ★ /start-all 이 판정 스크립트를 부르고 승인 묶음이 'PR 생성 포함' 을 기록한다" || nope "G7.i" "start-all.md 배선 없음"
! grep -qF 'batch PR 질문 앞에' "$PLUGIN/commands/start-all.md" && ! grep -qF 'batch PR 질문에서 함께' "$PLUGIN/skills/demo-ko/SKILL.md" \
  && ok "G7.j 없는 단계('batch PR 질문')를 가리키던 문구가 남아 있지 않다" || nope "G7.j" "옛 문구 잔존"

# ── 배선: 승인 기록을 남기는 쪽과 읽는 쪽이 같은 말을 쓴다 ──
grep -qF 'PR 생성 포함' "$PLUGIN/scripts/basic-path.sh" \
  && ok "G6.a 기본 경로 승인(basic-path.sh approve)이 'PR 생성 포함' 을 기록한다" || nope "G6.a" "basic-path.sh 에 문구 없음"
grep -qF 'PR 생성 포함' "$PLUGIN/skills/specifying-ko/once-approval.md" \
  && ok "G6.b 풀 경로 승인 묶음(once-approval.md)이 'PR 생성 포함' 을 기록한다" || nope "G6.b" "once-approval.md 에 문구 없음"
grep -qF 'pr-gate.sh decide' "$PLUGIN/skills/performance-test-ko/SKILL.md" && grep -qF 'pr-gate.sh decide' "$PLUGIN/commands/basic.md" \
  && ok "G6.c 두 경로의 PR 단계가 판정 스크립트를 부른다" || nope "G6.c" "pr-gate.sh decide 호출 없음"
grep -qF '머지는 자동으로 하지 않는다' "$PLUGIN/skills/performance-test-ko/SKILL.md" && grep -qF '머지는 자동으로 하지 않는다' "$PLUGIN/commands/basic.md" \
  && grep -qF '머지는 자동으로 하지 않는다' "$PLUGIN/skills/specifying-ko/once-approval.md" \
  && ok "G6.d ★ 두 경로 모두 머지는 자동으로 하지 않는다고 적는다" || nope "G6.d" "머지 금지 문구 없음"

finish
