#!/usr/bin/env bash
# 중단된 /init-project 알림과 승인 게이트 규칙 전달 (20261224)
#
# 결함: bash 단계만 끝나고 멈춘 init 을 새 세션·/status·/start 어디에서도 알리지 않았고(실사용 1건은 약 13시간 방치),
#   /doctor 만 알리면서 보강이 아니라 종결 명령을 권했다. 또 대화가 압축되면 명령 문서의 승인 규칙이 잘려
#   승인 화면에 가정 20건 중 6줄만 번호 없이 나온 실사용이 있다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
CHK="$PLUGIN/scripts/_internal/init-resume-check.sh"
FIN="$PLUGIN/scripts/_internal/init-finalize.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export DEVFSD_HOME="$TMP/home"   # 세션 시작 훅이 이 컴퓨터의 설정을 읽지 않게

_repo() {   # $1=이름 — 골격까지 만들고 멈춘 저장소
  mkdir -p "$TMP/$1/.specops/memory"; cd "$TMP/$1" || exit 1
  git init -q; git config user.email t@t; git config user.name t
  printf '# PRD\n' > PRD.md; printf '# 요구\n' > .specops/memory/requirements.md
  printf '.init-*\n' > .specops/.gitignore
  printf 'PRD.md\n.specops/memory/requirements.md\n' > .specops/.init-written
  printf '1000\tbash-start\n1001\tbash-end\n' > .specops/.init-timing
  git add -A
}
_hook() { printf '{"source":"%s"}' "$1" | bash "$PLUGIN/hooks/session-start.sh" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext'; }

# R1 판정기 — 단계별 문구
_repo r1; a=$(bash "$CHK"); rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$a" | grep -q '^INIT-UNFINISHED: .*문서 2개.*골격' && printf '%s' "$a" | grep -q -- '/init-project --enrich'; } \
  && ok "R1.a 골격만 → 미완 고지 · 이어가는 명령" || nope "R1.a" "rc=$rc [$a]"
printf '1002\tinterview\n' >> .specops/.init-timing; bash "$CHK" | grep -q '인터뷰' && ok "R1.b 인터뷰까지" || nope "R1.b" "$(bash "$CHK")"
printf '1003\treview\n' >> .specops/.init-timing; bash "$CHK" | grep -q '승인.*남' && ok "R1.c 설계까지 → 승인이 남았다" || nope "R1.c" "$(bash "$CHK")"
rm .specops/.init-timing; bash "$CHK" | grep -q '골격' && ok "R1.d 시각 기록 없음 → 골격으로 본다" || nope "R1.d" "$(bash "$CHK")"

# R2 조용해야 하는 곳 — 기록 없음 · 손으로 커밋함(기록만 남음) · git 아님
_repo r2; git commit -q -m '손으로 커밋'; [ -z "$(bash "$CHK")" ] && ok "R2.a 손으로 커밋한 뒤 남은 기록 → 조용" || nope "R2.a" "$(bash "$CHK")"
_repo r2b; rm .specops/.init-written; [ -z "$(bash "$CHK")" ] && ok "R2.b 기록 없음 → 조용" || nope "R2.b" "오발"
mkdir -p "$TMP/r2c/.specops"; cd "$TMP/r2c" || exit 1; printf 'PRD.md\n' > .specops/.init-written; [ -z "$(bash "$CHK" 2>&1)" ] && ok "R2.c git 아님 → 조용" || nope "R2.c" "오발"

# R3 새 세션 훅
_repo r3; h=$(_hook startup); hc=$(_hook compact)
{ printf '%s' "$h" | grep -q '^<init-unfinished>' && printf '%s' "$h" | grep -q 'INIT-UNFINISHED' && ! printf '%s' "$h" | grep -q 'commands/init-project.md'; } \
  && ok "R3.a 새 세션 → 미완 블록" || nope "R3.a" "$(printf '%s' "$h" | head -c 300)"
printf '%s' "$hc" | grep -qF "$PLUGIN/commands/init-project.md" && ok "R3.b 압축 직후 → 명령 문서를 다시 읽으라는 절대 경로" || nope "R3.b" "경로 없음"
[ "$(printf '%s\n' "$hc" | grep -n '^<init-unfinished>' | cut -d: -f1)" -lt "$(printf '%s\n' "$hc" | grep -n '^<EXTREMELY_IMPORTANT>' | cut -d: -f1)" ] \
  && ok "R3.c 메타 본문보다 앞" || nope "R3.c" "순서"
bash "$FIN" >/dev/null 2>&1; _hook startup | grep -q 'init-unfinished' && nope "R3.d" "종결 뒤에도 남음" || ok "R3.d 종결 뒤 → 블록 없음"

# R4 /status · 갈래 판정 · /doctor
_repo r4
bash "$PLUGIN/scripts/show-fid-status.sh" | head -1 | grep -q 'INIT-UNFINISHED' && ok "R4.a /status 첫 줄" || nope "R4.a" "$(bash "$PLUGIN/scripts/show-fid-status.sh" | head -2)"
r=$(bash "$PLUGIN/scripts/basic-path.sh" route start "메모 추가 명령" slash)
{ [ "$(printf '%s\n' "$r" | grep -c '^NOTICE: ')" = 1 ] && printf '%s\n' "$r" | grep '^NOTICE: ' | grep -q -- '/init-project --enrich' && printf '%s\n' "$r" | head -1 | grep -q '^ROUTE: basic'; } \
  && ok "R4.b 갈래는 그대로 · NOTICE 한 줄에 미완 고지" || nope "R4.b" "$r"
d=$(bash "$PLUGIN/scripts/doctor.sh" | grep '^| bootstrap ')
{ printf '%s' "$d" | grep -q -- '/init-project --enrich' && ! printf '%s' "$d" | grep -q 'init-finalize'; } \
  && ok "R4.c /doctor → 종결이 아니라 보강을 권한다" || nope "R4.c" "$d"
git commit -q -m x; bash "$PLUGIN/scripts/basic-path.sh" route start "메모 추가 명령" slash | grep -q 'init-project' && nope "R4.d" "오발" || ok "R4.d 커밋된 저장소 → 갈래 고지 없음"

# R5 미리보기가 승인 화면 규칙과 가정 수를 낸다 — 명령 문서가 압축으로 잘려도 승인 직전에 닿는다
_repo r5
printf '# PRD\n\n## §보강 가정 다이제스트\n\n1. ★ 상한 30분\n2. ★ 역할 둘\n3. PK 는 UUID\n' > PRD.md; git add -A
p=$(bash "$FIN" --preview)
{ printf '%s' "$p" | grep -q '가정 3건(★ 2건)' && printf '%s' "$p" | grep -q '승인 화면' && printf '%s' "$p" | grep -q -- '--mark approved' && printf '%s' "$p" | grep -qF "$PLUGIN/commands/init-project.md"; } \
  && ok "R5.a 미리보기 → 가정 수 · 승인 화면 규칙 · 문서 경로" || nope "R5.a" "$p"
o=$(bash "$FIN" 2>&1); { printf '%s' "$o" | grep -q '승인 기록' && printf '%s' "$o" | grep -q '커밋 완료'; } && ok "R5.b 승인 기록 없이 종결 → 고지(차단 아님)" || nope "R5.b" "$o"
_repo r5c; bash "$FIN" --preview >/dev/null; bash "$PLUGIN/scripts/_internal/init-project.sh" --mark approved
bash "$FIN" 2>&1 | grep -q '승인 기록' && nope "R5.c" "오발" || ok "R5.c 승인 기록 있음 → 조용"

# R6 문서 — 이어받을 때 답을 다시 묻지 않는다
grep -q '중단된 init 이어받기' "$PLUGIN/commands/init-project.md" && grep -q '인터뷰 답은 받은 직후' "$PLUGIN/commands/init-project.md" \
  && ok "R6 이어받기 절차 · 인터뷰 답 즉시 기록" || nope "R6" "명령 문서 미갱신"

finish
