#!/usr/bin/env bash
# pr-skipped.sh — PR 본문의 「건너뛴 검사」 절 (20261224)
#   건너뛴 게이트·돌리지 않은 브라우저 점검·검사 우회는 로컬 기록에만 남아 PR 을 보는 사람은 몰랐다.
#   이 스위트는 빠뜨리지 않는 것(S)과 돌린 검사를 건너뛰었다고 적지 않는 것(N), 새면 안 되는 글자(M)를 잠근다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
unset SPECOPS_ROOT
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }

PS="$PLUGIN/scripts/pr-skipped.sh"
[ -f "$PS" ] || { nope "T0 스크립트 존재" "부재: $PS"; finish; }
ok "T0 스크립트 존재"

TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
run() { ( cd "$TD" && bash "$PS" "$@" 2>/dev/null ); }
mk() {  # <FID> [spec 추가 줄]
  mkdir -p "$TD/.specops/$1"
  printf '# spec\n%s\n' "${2:-}" > "$TD/.specops/$1/spec.md"
}
gates() {  # <FID> <보안> <통합> <성능> — PASS 로 채운 evidence
  printf '## /security-review — t\n**결과**: %s\n**근거**: 스캔\n\n## /integration-test — t\n**결과**: %s\n**근거**: 통합 근거 L1\n\n## /performance-test — t\n**결과**: %s\n**근거**: PERFORMANCE: SKIP — §5 NFR L84-92 — 성능 임계값 없음 (gate-preflight.sh 사전 판정)\n' \
    "$2" "$3" "$4" > "$TD/.specops/$1/evidence.md"
}
bypass() {  # <FID> <snippet>
  jq -nc --arg f "$1" --arg s "$2" '{ts:"2026-12-24T00:00:00Z",fid:$f,rule_id:"BYPASS-ENV",evidence_snippet:$s}' >> "$TD/.specops/$1/friction-log.jsonl"
}
has() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

# ── N: 돌린 검사는 적지 않는다
A=20261224-all-pass; mk "$A"; gates "$A" PASS PASS PASS
out=$(run "$A"); rc=$?
[ "$rc" = 0 ] && [ "$(printf '%s\n' "$out" | head -1)" = "## 건너뛴 검사" ] && has "없음" "$out" && ! has "- " "$out" \
  && ok "N1 모두 돌렸으면 '없음'" || nope "N1" "rc=$rc $out"

B=20261224-rerun; mk "$B"; gates "$B" PASS SKIP PASS
printf '\n## /integration-test — 재실행 (위 SKIP 무효)\n**결과**: PASS\n**근거**: 3건 통과\n' >> "$TD/.specops/$B/evidence.md"
out=$(run "$B")
! has "통합 테스트" "$out" && has "없음" "$out" && ok "N2 다시 돌려 통과했으면 앞선 SKIP 은 적지 않는다" || nope "N2" "$out"

# ── S: 빠뜨리지 않는다
C=20261224-perf-skip; mk "$C"; gates "$C" PASS PASS SKIP
out=$(run "$C")
printf '%s\n' "$out" | grep -qxF -- '- 성능 테스트: 건너뜀 — §5 NFR L84-92 — 성능 임계값 없음' \
  && ok "S1 건너뛴 게이트 + 근거(기계 접두·접미 제거)" || nope "S1" "$out"

D=20261224-header-skip; mk "$D"; gates "$D" PASS PASS PASS
printf '\n## /performance-test SKIP\n근거: 수치 기준이 없다 L12\n' >> "$TD/.specops/$D/evidence.md"
out=$(run "$D")
has "- 성능 테스트: 건너뜀 — 수치 기준이 없다 L12" "$out" && ok "S2 판정이 제목에만 있는 형식" || nope "S2" "$out"

E=20261224-basic; mk "$E" '**§기본**: true'
printf '## /security-review — t\n**결과**: PASS\n**근거**: 스캔\n\n**브라우저**: 미실행(NO_ENV — 네이티브 앱)\n' > "$TD/.specops/$E/evidence.md"
printf 'security=APPLY\nintegration=APPLY\nperformance=APPLY\n' > "$TD/.specops/$E/gate-preflight.txt"
out=$(run "$E")
has "- 통합 테스트: 돌리지 않음" "$out" && has "- 성능 테스트: 돌리지 않음" "$out" && has "기본 경로" "$out" \
  && ! has "보안" "$out" && has "- 브라우저 점검: 돌리지 않음 — NO_ENV — 네이티브 앱" "$out" \
  && ok "S3 기본 경로가 하지 않는 게이트 · 브라우저 미실행" || nope "S3" "$out"

F=20261224-no-evidence; mk "$F"
out=$(run "$F")
[ "$(printf '%s\n' "$out" | grep -c '돌린 기록이 없음')" = 3 ] && ! has "없음 —" "${out%%## 확인받지*}" \
  && ok "S4 검사 기록이 없으면 '없음' 이 아니라 기록이 없다고 적는다" || nope "S4" "$out"

G=20261224-bypass; mk "$G"; gates "$G" PASS PASS PASS
bypass "$G" "cat=unclassified | inline BYPASS reason=문서만 고침 | cmd: git commit -m a"
bypass "$G" "cat=unclassified | inline BYPASS reason=문서만 고침 | cmd: git commit -m b"
bypass "$G" "cat=unclassified | session-env SPECOPS_GOVERNANCE_BYPASS: git commit -m c"
printf '{"rule_id":"R-1","evidence_snippet":"무관"}\n' >> "$TD/.specops/$G/friction-log.jsonl"
out=$(run "$G")
has "- 커밋·PR 검사 우회 3회" "$out" && [ "$(printf '%s\n' "$out" | grep -c '문서만 고침')" = 1 ] && has "문서만 고침 (2회)" "$out" \
  && has "세션 설정" "$out" && ! has "git commit" "$out" && ! has "무관" "$out" \
  && ok "S5 우회 횟수·사유(같은 사유는 묶고 명령은 싣지 않는다)" || nope "S5" "$out"

G2=20261224-bypass-by; mk "$G2"; gates "$G2" PASS PASS PASS
bypass "$G2" "cat=x | by=user | inline BYPASS reason=사용자가 허락 | cmd: a"
bypass "$G2" "cat=x | by=agent | inline BYPASS reason=무인이라 정함 | cmd: b"
bypass "$G2" "cat=x | by=unstated | inline BYPASS reason=안 적음 | cmd: c"
bypass "$G2" "cat=x | inline BYPASS reason=옛 기록 by=user 언급 | cmd: d"
bypass "$G2" "cat=unclassified | session-env SPECOPS_GOVERNANCE_BYPASS: e"
out=$(run "$G2")
has "- 커밋·PR 검사 우회 5회 — 결정(AI 가 적은 값): 사용자 1 · AI 1 · 기록 없음 2 · 세션 설정 1" "$out" \
  && has "  - 사용자가 허락" "$out" && ! has "by=unstated" "$out" \
  && ok "S5b 우회를 누가 정했는지 센다(옛 기록은 기록 없음)" || nope "S5b" "$out"

G3=20261224-unneeded; mk "$G3"; gates "$G3" PASS PASS PASS
bypass "$G3" "cat=x | by=agent | unneeded | inline BYPASS reason=문서뿐 | cmd: a"
bypass "$G3" "cat=x | by=user | inline BYPASS reason=unneeded 라는 낱말 | cmd: b"
out=$(run "$G3")
has "우회 2회 — 결정(AI 가 적은 값): 사용자 1 · AI 1" "$out" && has "  - 그중 1회는 필요 없던 우회" "$out" && has "  - 문서뿐" "$out" \
  && ! has "필요 없던 우회" "$(run "$G2")" && ok "S5c 필요 없던 우회를 센다(없으면 적지 않는다)" || nope "S5c" "$out"

H=20261224-decision; mk "$H"; gates "$H" PASS PASS PASS
printf -- '# 개발 중 결정\n\n- 2026-12-24T00:00:00Z [skip] 계획 리뷰 3회차 생략 — Important 1건 반영\n- 2026-12-24T00:00:00Z [backlog] 넘긴 것\n' > "$TD/.specops/$H/dev-decisions.md"
out=$(run "$H")
has "- 개발 중 건너뜀: 계획 리뷰 3회차 생략 — Important 1건 반영" "$out" && ! has "넘긴 것" "$out" \
  && ok "S6 개발 중 결정의 skip 만" || nope "S6" "$out"

I=20261224-broken; mk "$I"; gates "$I" PASS PASS PASS
printf '{"rule_id":"BYPASS-ENV", 깨진 줄\n' > "$TD/.specops/$I/friction-log.jsonl"
bypass "$I" "cat=x | inline BYPASS reason=온전한 줄 | cmd: x"
out=$(run "$I")
has "온전한 줄" "$out" && has "읽지 못한 우회 기록 1줄" "$out" && ok "S7 깨진 기록은 건너뛰되 그 사실을 적는다" || nope "S7" "$out"

J=20261224-fail; mk "$J"; gates "$J" PASS FAIL PASS
out=$(run "$J")
has "- 통합 테스트: 실패로 남음" "$out" && ok "S8 실패한 채 남은 검사" || nope "S8" "$out"

# ── M: PR 은 밖으로 나가는 글이다
K=20261224-mask; mk "$K"; gates "$K" PASS PASS PASS
# 가짜 키는 실행 때 이어 붙인다 — 온전한 꼴로 적으면 이 저장소의 보안 스캔이 진짜 키로 센다
fk="abcd1234"; fk="${fk}efgh"; gk="ghp"; gk="${gk}_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345"
bypass "$K" "cat=x | inline BYPASS reason=/Users/someone/work/a.sh 와 /home/other/b 는 @reviewer 확인, token=$fk $gk <!-- x | cmd: y"
out=$(run "$K")
! has "someone" "$out" && ! has "/home/other" "$out" && has '~'/work/a.sh "$out" && ! has "@reviewer" "$out" \
  && ! has "$fk" "$out" && ! has "ghp_ABC" "$out" && ! has "<!--" "$out" \
  && ok "M1 홈 경로·호출 표시·키 모양·HTML 주석을 그대로 싣지 않는다" || nope "M1" "$out"

L=20261224-long; mk "$L"; gates "$L" PASS PASS PASS
long=$(printf '가%.0s' $(seq 1 400))
printf -- '- 2026-12-24T00:00:00Z [skip] %s\n' "$long" > "$TD/.specops/$L/dev-decisions.md"
out=$(run "$L")
has "…" "$out" && [ "$(printf '%s' "$out" | wc -c | tr -d ' ')" -lt 900 ] && printf '%s' "$out" | jq -Rs . >/dev/null 2>&1 \
  && ok "M2 긴 사유는 글자 단위로 자른다" || nope "M2" "$out"

M=20261224-cut; mk "$M"; gates "$M" PASS PASS PASS
printf '{"rule_id":"BYPASS-ENV","evidence_snippet":"cat=x | inline BYPASS reason=끊긴 사\xec\x9c"}\n' > "$TD/.specops/$M/friction-log.jsonl"
out=$(run "$M")
has "  - 끊긴 사…" "$out" && ok "M3 기록에서 잘린 사유는 깨진 글자 없이 … 로 끝낸다" || nope "M3" "$out"

# ── B: 일괄
Q="$TD/.specops/batch-20261224-0900"; mkdir -p "$Q"
printf '| FR-ID | FID | FR 설명(1줄) | Status |\n|---|---|---|---|\n| FR-1 | — | 시드 | SKIP |\n| FR-7 | %s | 가 a \\| b | IMPL_DONE |\n| FR-8 | %s | 나 | IMPL_DONE |\n| FR-9 | %s | 다 | PLAN_DONE |\n' "$C" "$D" "$G" > "$Q/queue.md"
out=$(run --batch batch-20261224-0900)
has "성능 테스트: 건너뜀 — §5 NFR L84-92 — 성능 임계값 없음 (FR-7)" "$out" && has "수치 기준이 없다 L12 (FR-8)" "$out" && ! has "우회" "$out" \
  && ok "B1 구현한 기능만 모으고 기능 번호를 붙인다" || nope "B1" "$out"
cp "$TD/.specops/$C/evidence.md" "$TD/.specops/$D/evidence.md"
out=$(run --batch batch-20261224-0900)
[ "$(printf '%s\n' "$out" | grep -c '성능 테스트')" = 1 ] && has "(FR-7, FR-8)" "$out" \
  && ok "B2 같은 내용은 한 줄로 묶는다" || nope "B2" "$out"

# ── A: 확인받지 않고 정한 것 (20261224)
_ask() { printf '%s\n' "$1" | awk '/^## /{ f = ($0 == "## 확인받지 않고 정한 것") } f'; }
P=20261224-assumed; mk "$P"; gates "$P" PASS PASS PASS
out=$(run "$P"); has "없음" "$(_ask "$out")" && ok "A1 정한 것이 없으면 '없음' 절" || nope "A1" "$out"
printf -- '- 2026-12-24T00:00:00Z [assumed] 회수는 다음 로그인부터 — /Users/someone/x 확인 못 함 @abc\n- 2026-12-24T00:00:00Z [order] 순서만 바꿈\n- 2026-12-24T00:00:00Z [approval] 승인 묶음 승인 · PR 생성 포함\n' > "$TD/.specops/$P/dev-decisions.md"
printf '## Q1 · 저장 기간 · BLOCKING\nstatus: ASSUMED\n**가정 근거**: 관례\n' > "$TD/.specops/$P/clarifications.md"
s=$(_ask "$(run "$P")")
has "회수는 다음 로그인부터" "$s" && ! has "/Users/" "$s" && ! has "@abc" "$s" && ! has "순서만" "$s" \
  && has "<details>" "$s" && has "저장 기간" "${s#*<details>}" && ! has "저장 기간" "${s%%<details>*}" \
  && ok "A2 승인 뒤 정한 것은 드러내고 승인받은 가정은 접어 싣는다 · 가림 적용" || nope "A2" "$s"
printf '**§auto**: true\n' >> "$TD/.specops/$P/spec.md"; rm -f "$TD/.specops/$P/dev-decisions.md"
s=$(_ask "$(run "$P")")
has "저장 기간" "$s" && ! has "<details>" "$s" && ok "A3 승인 기록이 없으면 가정도 드러낸다" || nope "A3" "$s"
sed "s/| FR-8 | $D /| FR-8 | $P /" "$Q/queue.md" > "$Q/q.t" && mv "$Q/q.t" "$Q/queue.md"
s=$(_ask "$(run --batch batch-20261224-0900)")
has "저장 기간" "$s" && has "(FR-8)" "$s" && ok "A4 일괄은 기능 번호를 붙인다" || nope "A4" "$s"

R2=20261224-asked; mk "$R2"; gates "$R2" PASS PASS PASS; mkdir -p "$TD/.specops/$R2/experts"
printf '## 확인 필요\n- 회수가 언제 반영되나?\n' > "$TD/.specops/$R2/experts/security.md"
printf '## 확인 필요\n- 승인 때 물은 것\n' > "$TD/.specops/$R2/experts/req.md"
s=$(_ask "$(run "$R2")")
has "질문 1건" "$s" && ! has "없음 —" "$s" && ok "A5 전문가 질문이 남았는데 기록이 없으면 '없음' 이라 하지 않는다(승인 전 전문가는 세지 않는다)" || nope "A5" "$s"
U=20261224-inline; mk "$U" '- 보관 기간은 30일 (ASSUMED)'; gates "$U" PASS PASS PASS
s=$(_ask "$(run "$U")")
has "보관 기간은 30일" "$s" && ! has "없음 —" "$s" && ok "A6 본문의 (ASSUMED) 도 승인 기록이 없으면 드러낸다" || nope "A6" "$s"
printf -- '- 2026-12-24T00:00:00Z [approval] spec 1장 승인 · PR 생성 포함\n' > "$TD/.specops/$U/dev-decisions.md"
s=$(_ask "$(run "$U")")
has "1줄은 승인 전에 적었는지" "$s" && ! has "<details>" "$s" && ! has "없음 —" "$s" && ok "A7 승인 기록이 있어도 본문의 (ASSUMED) 를 승인받은 것으로 적지 않는다" || nope "A7" "$s"

J=20261231-reject; mk "$J"; gates "$J" PASS PASS PASS
printf -- '- 2026-12-31T00:00:00Z [approval] spec 1장 승인 · PR 생성 포함\n- 2026-12-31T00:00:00Z [rejected] 널 검사 누락 — src/a.ts:10 에서 이미 막는다\n' > "$TD/.specops/$J/dev-decisions.md"
s=$(_ask "$(run "$J")")
has "리뷰 지적 기각: 널 검사 누락" "$s" && has "src/a.ts:10" "$s" && ! has "없음 —" "$s" && ok "A8 기각한 리뷰 지적은 근거와 함께 PR 본문에 실린다" || nope "A8" "$s"

# ── P: 일부만 돈 보안 검사 · E2E (20261224 — "모두 돌렸다" 로 적혔다)
sec() {  # <FID> <근거 줄> — 보안 절의 근거를 바꾼 evidence
  mk "$1"; gates "$1" PASS PASS PASS
  awk -v l="$2" '!d && /^\*\*근거\*\*: 스캔/ { print l; d = 1; next } { print }' "$TD/.specops/$1/evidence.md" > "$TD/e.t" && mv "$TD/e.t" "$TD/.specops/$1/evidence.md"
}
S1=20261224-sec-lang; sec "$S1" 'SECURITY: crit=0 high=0 med=0 (룰셋: 로컬 bash-injection·python·js-ts) (semgrep 룰 없는 언어: kt·java)'
out=$(run "$S1")
has "- 보안 점검: 일부만 돌림 — semgrep 룰 없는 언어: kt·java" "$out" && ! has "없음 — 보안" "$out" && ok "P1 룰 없는 언어" || nope "P1" "$out"
printf 'SECURITY: crit=0 high=0 med=0 (룰셋: 로컬 bash-injection)\n' >> "$TD/.specops/$S1/evidence.md.x"
awk -v x="$(cat "$TD/.specops/$S1/evidence.md.x")" '{ print } /룰 없는 언어/ { print x }' "$TD/.specops/$S1/evidence.md" > "$TD/e.t" && mv "$TD/e.t" "$TD/.specops/$S1/evidence.md"
has "일부만 돌림 — semgrep 룰 없는 언어: kt·java" "$(run "$S1")" && ok "P1b 같은 절의 다른 스캔이 앞의 표시를 지우지 않는다" || nope "P1b" "$(run "$S1")"
S2=20261224-sec-nested; sec "$S2" '**근거**: security-scan.sh crit=0 high=0 (외부 SAST 미반영 — semgrep(실행실패 rc=2), 상한 180s) — a.sh'
out=$(run "$S2")
has "일부만 돌림 — 외부 SAST 미반영 — semgrep(실행실패 rc=2), 상한 180s" "$out" && ok "P2 괄호 속 괄호 · 기본 경로의 근거 줄" || nope "P2" "$out"
printf '\n## /security-review — 재실행\n**결과**: PASS\nSECURITY: crit=0 high=0 med=0 (룰셋: 로컬 bash-injection)\n' >> "$TD/.specops/$S2/evidence.md"
out=$(run "$S2")
! has "일부만 돌림" "$out" && has "없음 — 보안" "$out" && ok "P3 다시 돌려 온전히 끝났으면 적지 않는다" || nope "P3" "$out"
printf '\n**E2E**: 미실행(NO_DEVICE — 연결된 기기 없음)\n' >> "$TD/.specops/$S2/evidence.md"
out=$(run "$S2")
has "- E2E 시나리오: 돌리지 않음 — NO_DEVICE — 연결된 기기 없음" "$out" && ok "P4 돌리지 못한 E2E" || nope "P4" "$out"

# ── V: 리뷰에서 확인하지 못한 것 (20261224)
_unv() { printf '%s\n' "$1" | awk '/^## /{ f = ($0 == "## 리뷰에서 확인하지 못한 것") } f'; }
V=20261224-unverified; mk "$V"; gates "$V" PASS PASS PASS
has "알 수 없다" "$(_unv "$(run "$V")")" && ok "V1 보고서가 없으면 '없음' 이라 하지 않는다" || nope "V1" "$(run "$V")"
mkdir -p "$TD/.specops/$V/reviews"; printf '# B\n- [검증 불가] 없음\n' > "$TD/.specops/$V/reviews/T1-B-report.md"
has "없음 —" "$(_unv "$(run "$V")")" && ok "V2 표시가 없으면(또는 '없음') 없음" || nope "V2" "$(run "$V")"
{ echo '| medium | `[검증 불가]` 아이폰에서 열어 보지 못했다 @abc | /Users/someone/x |'; echo '- [검증 불가] 같은 줄'; echo '- [검증 불가] 같은 줄'; echo '- 걸린 시간은 `[검증 불가]`다'; echo '- **[검증 불가]** 없음 (위 1건 제외)'; } > "$TD/.specops/$V/reviews/T1-C-report.md"
printf -- '- [검증 불가] 옛 지적\n' > "$TD/.specops/$V/reviews/T1-C-feedback.md"
s=$(_unv "$(run "$V")")
has "것 3건" "$s" && has "- 걸린 시간은 검증 불가다" "$s" && has "- medium · 아이폰에서 열어 보지 못했다" "$s" && ! has "@abc" "$s" && ! has "/Users/" "$s" && ! has "옛 지적" "$s" \
  && ok "V3 보고서의 표시를 모은다(같은 줄은 한 번 · 가림 · feedback 사본 제외)" || nope "V3" "$s"
for i in $(seq 1 12); do echo "- [검증 불가] 항목 $i"; done > "$TD/.specops/$V/reviews/T1-C-report.md"
s=$(_unv "$(run "$V")")
has "것 12건" "$s" && has "항목 10" "$s" && ! has "항목 11" "$s" && has "그 밖에 2건" "$s" && ok "V4 10건까지 싣고 나머지는 건수로" || nope "V4" "$s"
sed "s/| FR-7 | $C /| FR-7 | $V /" "$Q/queue.md" > "$Q/q.t" && mv "$Q/q.t" "$Q/queue.md"
s=$(_unv "$(run --batch batch-20261224-0900)")
has "항목 1 (FR-7)" "$s" && ok "V5 일괄은 기능 번호를 붙인다" || nope "V5" "$s"

# ── X: 못 모으면 조용히 비우지 않는다 (본문에 바로 들어가므로 표준 출력에 남아야 한다)
for a in "20261224-nowhere" "../etc" "" "--batch batch-none"; do
  # shellcheck disable=SC2086  # 옵션과 값을 나눠 넘긴다
  out=$(run $a); rc=$?
  [ "$rc" != 0 ] && has "## 건너뛴 검사" "$out" && has "모으지 못했다" "$out" && has "모으지 못했다" "$(_ask "$out")" && has "모으지 못했다" "$(_unv "$out")" \
    && ok "X1 '$a' → 모으지 못했다고 적는다" || nope "X1 '$a'" "rc=$rc $out"
done

# ── D: PR 을 만드는 문서가 이 스크립트를 본문에 넣는다
for f in skills/performance-test-ko/SKILL.md commands/start-all.md commands/basic.md; do
  grep -qF 'scripts/pr-skipped.sh' "$PLUGIN/$f" && ok "D1 $f" || nope "D1 $f" "pr-skipped.sh 언급 없음"
done

finish
