#!/usr/bin/env bash
# test-merge-check.sh — 머지 전 필수 검사 확인·설정 (20261224). 가짜 gh 로만 돈다(네트워크·실저장소 없음)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
unset GH_HOST GH_REPO DEVFSD_GH_TIMEOUT_SEC
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
S="$PLUGIN/scripts/merge-check.sh"
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1 — $2"; }
is() { case "$2" in "$3"*) ok "$1" ;; *) no "$1" "[$2]" ;; esac; }

mkdir -p "$TMP/bin" "$TMP/repo" "$TMP/none"
# 가짜 gh — 설정을 바꾸는 호출(-X)은 전부 WRITE 로 적는다. 브랜치 경로는 인코딩된 이름 하나만 안다
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "host=${GH_HOST:-} $*" >> "$GH_LOG"
f() { [ -f "$GH_FIX/$1.err" ] && cat "$GH_FIX/$1.err" >&2; [ -f "$GH_FIX/$1" ] || exit 1; cat "$GH_FIX/$1"; }
B=$(cat "$GH_FIX/ref")
case "$*" in
  "repo view "*) [ ! -f "$GH_FIX/slow" ] || exec sleep 30; f repo ;;
  "api -X POST repos/o/r/rulesets --input "*)
     echo WRITE >> "$GH_LOG"; cp "${*: -1}" "$GH_FIX/post"
     [ ! -f "$GH_FIX/posterr" ] || { cat "$GH_FIX/posterr" >&2; exit 1; }
     [ -f "$GH_FIX/noeffect" ] || jq -s '.[0] + .[1].rules' "$GH_FIX/rules" "$GH_FIX/post" > "$GH_FIX/rules.n" && [ -f "$GH_FIX/noeffect" ] || mv "$GH_FIX/rules.n" "$GH_FIX/rules"
     [ ! -f "$GH_FIX/postslow" ] || exec sleep 30 ;;
  *" -X "*|*"--method"*) echo WRITE >> "$GH_LOG"; exit 1 ;;
  "api repos/o/r/branches/$B") f branch ;;
  "api repos/o/r/rules/branches/$B?per_page=100") f rules ;;
  "pr list --repo ghe.test/o/r --base "*" --state merged "*) f prs ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TMP/bin/gh"
( cd "$TMP/repo" && git init -q && git remote add origin https://ghe.test/o/r.git ); ( cd "$TMP/none" && git init -q )
export GH_FIX="$TMP/fix" GH_LOG="$TMP/log"
base() {  # 보호 없음 · 관리자 · 머지된 PR 3건 모두에서 test·ci/lint 가 돌았다. once 는 최근 1건에서만, slow 는 건너뜀, 맨 뒤 PR 은 CI 가 없던 때
  rm -rf "$GH_FIX"; mkdir -p "$GH_FIX"; : > "$GH_LOG"; echo main > "$GH_FIX/ref"
  echo '{"nameWithOwner":"o/r","defaultBranchRef":{"name":"main"},"viewerPermission":"ADMIN","url":"https://ghe.test/o/r"}' > "$GH_FIX/repo"
  echo '{"protected":false}' > "$GH_FIX/branch"; echo '[]' > "$GH_FIX/rules"
  echo '[{"statusCheckRollup":[{"name":"test","conclusion":"SUCCESS"},{"context":"ci/lint","state":"SUCCESS"},{"name":"once","conclusion":"SUCCESS"},{"name":"slow","conclusion":"SKIPPED"}]},
         {"statusCheckRollup":[{"name":"test","conclusion":"FAILURE"},{"context":"ci/lint","state":"SUCCESS"}]},
         {"statusCheckRollup":[{"name":"test","conclusion":"SUCCESS"},{"context":"ci/lint","state":"SUCCESS"},{"name":"old","conclusion":"SUCCESS"}]},{"statusCheckRollup":[]}]' > "$GH_FIX/prs"
}
mc() { ( cd "${D:-$TMP/repo}" && PATH="$TMP/bin:$PATH" bash "$S" "$@" 2>&1 ); }
wrote() { grep -c '^WRITE' "$GH_LOG"; }
first() { printf '%s\n' "$1" | head -1; }

base; out=$(mc status)
[ "$(first "$out")" = "MERGE-CHECK: OPEN (main — 걸 수 있는 검사: ci/lint, test)" ] && ok "M1 ★ 최근 PR 마다 빠짐없이 돈 검사만 고른다" || no "M1" "$out"
printf '%s\n' "$out" | grep -q '^NOTE: 검사가 하나도 돌지 않은 채 머지된 옛 PR 1건' && ok "M1b ★ 검사 없이 머지된 옛 PR 을 빼고 골랐으면 알린다" || no "M1b" "$out"
[ "$(wrote)" = 0 ] && ok "M2 ★ status 는 아무것도 바꾸지 않는다" || no "M2" "$(cat "$GH_LOG")"
grep -v 'repo view' "$GH_LOG" | grep -qv '^host=ghe.test ' && no "M2b" "$(cat "$GH_LOG")" || ok "M2b ★ 사내 GitHub 이면 그 호스트로만 묻는다"
base; echo '[{"statusCheckRollup":[{"name":"it'"'"'s $(x), a","conclusion":"SUCCESS"}]}]' > "$GH_FIX/prs"; out=$(mc status)
printf '%s\n' "$out" | grep -q '^NOTE: 머지된 PR 1건만' && ok "M3 표본이 1건이면 알린다" || no "M3" "$out"
cmd=$(printf '%s\n' "$out" | sed -n 's/^APPLY: //p'); out=$(cd "$TMP/repo" && PATH="$TMP/bin:$PATH" bash -c "$cmd" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$out" = "MERGE-CHECK: APPLIED (main — it's \$(x), a)" ] && ok "M4 ★ APPLY 줄을 그대로 실행하면 그 검사가 걸린다(따옴표·\$() 포함)" || no "M4" "rc=$rc cmd=$cmd $out"
base; echo '[{"statusCheckRollup":[]},{"statusCheckRollup":[{"name":"test","conclusion":"SUCCESS"}]}]' > "$GH_FIX/prs"; is "M5 ★ 검사 없이 머지된 최근 PR 이 있으면(경로 필터) 걸라고 하지 않는다" "$(mc status)" "MERGE-CHECK: LATER"
base; echo '[]' > "$GH_FIX/prs"; is "M5b 머지된 PR 이 없으면 LATER" "$(mc status)" "MERGE-CHECK: LATER"
base; is "M5c 원격이 없으면 LATER" "$(D="$TMP/none" mc status)" "MERGE-CHECK: LATER (원격"

base; echo '{"protected":true,"protection":{"required_status_checks":{"contexts":["test"]}}}' > "$GH_FIX/branch"; is "M6 필수 검사가 있으면 OK" "$(mc status)" "MERGE-CHECK: OK (main — test)"
out=$(mc apply ci/lint); rc=$?; [ "$rc" = 1 ] && [ "$(wrote)" = 0 ] && is "M6b ★ 요청한 검사가 빠져 있으면 OK 라고 하지 않는다" "$out" "MERGE-CHECK: MANUAL" || no "M6b" "rc=$rc $out"
base; echo '[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"test"}]}}]' > "$GH_FIX/rules"; is "M7 규칙 모음으로 걸린 것도 OK" "$(mc status)" "MERGE-CHECK: OK (main — test)"
for v in '{"protected":true,"protection":{"required_status_checks":{"contexts":[]}}}|[]' '{"protected":false}|[{"type":"pull_request"}]'; do
  base; echo "${v%%|*}" > "$GH_FIX/branch"; echo "${v#*|}" > "$GH_FIX/rules"; out=$(mc apply test); rc=$?
  [ "$rc" = 1 ] && [ "$(wrote)" = 0 ] && is "M8 ★ 이미 정해 둔 규칙이 있으면 손대지 않는다" "$out" "MERGE-CHECK: MANUAL" || no "M8" "rc=$rc $out"
done
base; echo '[{"mergedAt":"2026-01-01T00:00:00Z","statusCheckRollup":[{"name":"test","conclusion":"SUCCESS"}]},{"mergedAt":"2026-02-01T00:00:00Z","statusCheckRollup":[]}]' > "$GH_FIX/prs"; is "M5d 최근 여부는 머지된 때로 본다" "$(mc status)" "MERGE-CHECK: LATER"
base; echo '{"protected":true}' > "$GH_FIX/branch"; echo '[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"test"}]}}]' > "$GH_FIX/rules"; is "M7b 규칙 모음에 필수 검사가 보이면 보호 상세가 없어도 OK" "$(mc status)" "MERGE-CHECK: OK (main — test)"
base; echo '{"protected":true}' > "$GH_FIX/branch"; is "M8b ★ 보호 상세가 안 보이면 없다고 하지 않는다" "$(mc status)" "MERGE-CHECK: SKIP"
for f in repo branch rules prs; do for a in status "apply test"; do
  # shellcheck disable=SC2086
  base; rm "$GH_FIX/$f"; out=$(mc $a); [ "$(wrote)" = 0 ] && is "M9 ★ $f 조회 실패($a) → SKIP" "$out" "MERGE-CHECK: SKIP" || no "M9 $f" "바꿨다"
done; done
base; rm "$GH_FIX/rules"; echo 'Upgrade to GitHub Pro or make this repository public' > "$GH_FIX/rules.err"; is "M10 요금제 제한을 사유로 알린다" "$(mc status)" "MERGE-CHECK: MANUAL (이 요금제"
base; sed 's/ADMIN/WRITE/' "$GH_FIX/repo" > "$GH_FIX/r2"; mv "$GH_FIX/r2" "$GH_FIX/repo"; out=$(mc apply test); [ "$(wrote)" = 0 ] && is "M11 관리자가 아니면 걸지 않는다" "$out" "MERGE-CHECK: MANUAL" || no "M11" "$out"
for c in once slow old; do base; out=$(mc apply "$c"); rc=$?; [ "$rc" = 1 ] && [ "$(wrote)" = 0 ] && ok "M12 ★ PR 마다 돌지 않는 검사($c)는 걸지 않는다" || no "M12 $c" "rc=$rc $out"; done

base; out=$(mc apply test ci/lint); rc=$?
want='{"name":"devFSD required checks","target":"branch","enforcement":"active","bypass_actors":[{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"always"}],"conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,"required_status_checks":[{"context":"ci/lint"},{"context":"test"}]}}]}'
[ "$rc" = 0 ] && [ "$out" = "MERGE-CHECK: APPLIED (main — ci/lint, test)" ] && [ "$(jq -c . "$GH_FIX/post")" = "$want" ] && ok "M13 ★ 고른 검사만 새 규칙으로 더한다" || no "M13" "rc=$rc $out"
base; : > "$GH_FIX/noeffect"; out=$(mc apply test); rc=$?; [ "$rc" = 1 ] && is "M14 ★ 다시 읽어 보이지 않으면 걸었다고 하지 않는다" "$out" "MERGE-CHECK: SKIP (요청했지만" || no "M14" "rc=$rc $out"
base; : > "$GH_FIX/postslow"; out=$(DEVFSD_GH_TIMEOUT_SEC=2 mc apply test); rc=$?; [ "$rc" = 0 ] && is "M15 ★ 응답이 끊겨도 걸렸으면 걸렸다고 말한다" "$out" "MERGE-CHECK: APPLIED" || no "M15" "rc=$rc $out"
base; : > "$GH_FIX/slow"; t=$SECONDS; out=$(DEVFSD_GH_TIMEOUT_SEC=1 mc status); [ $((SECONDS - t)) -lt 15 ] && is "M16 ★ 네트워크가 막히면 상한에서 끝낸다" "$out" "MERGE-CHECK: SKIP" || no "M16" "$((SECONDS - t))초"
base; echo 'rel%2F1' > "$GH_FIX/ref"; sed 's#"main"#"rel/1"#' "$GH_FIX/repo" > "$GH_FIX/r2"; mv "$GH_FIX/r2" "$GH_FIX/repo"; is "M17 이름에 / 가 든 기본 브랜치" "$(mc status)" "MERGE-CHECK: OPEN (rel/1"
mc >/dev/null; [ $? = 2 ] && { mc apply >/dev/null; [ $? = 2 ]; } && ok "M18 인자 오류 rc 2" || no "M18" ""
miss=""; for f in commands/init-project.md commands/start-all.md; do grep -qF 'scripts/merge-check.sh status' "$PLUGIN/$f" && grep -qF '사용자가 켜라고 답한 뒤에만' "$PLUGIN/$f" || miss="$miss $f"; done
[ -z "$miss" ] && ok "M19 init·start-all 문서가 상태를 알리고, 켜는 것은 사용자 답 뒤에만 하라고 적는다" || no "M19" "없음:$miss"
echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]
