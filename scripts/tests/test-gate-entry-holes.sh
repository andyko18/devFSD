#!/usr/bin/env bash
# 시작 폴더와 커밋·PR 검사의 빈틈 — 13회차 평가에서 재현한 6종 (20261226)
#   S = 시작 폴더(git 아님 · 하위 폴더) · C = 하위 폴더 세션의 커밋 검사 · H = gh pr create --head
#   O = 모델이 설정으로 끈 검사 · T = 앞에 붙은 출력 돌리기·VAR+= · R = 결제 조회 갈래
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
unset CLAUDE_PROJECT_DIR SPECOPS_ROOT SPECOPS_CONFIG SPECOPS_GOVERNANCE_BYPASS SPECOPS_DRYRUN
PASS=0; FAIL=0
PLUGIN=${SPECOPS_TEST_PLUGIN:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
BP="$PLUGIN/scripts/basic-path.sh"; PRE="$PLUGIN/hooks/pretool-governance.sh"; POST="$PLUGIN/hooks/posttool-governance.sh"
TD=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'rm -rf "$TD"' EXIT
FID=20261226-holes
_g() { git -c user.name=t -c user.email=t@e.com "$@"; }
_eq() { if [ "$2" = "$3" ]; then ok "$1"; else nope "$1" "기대 '$2' · 실제 '$3'"; fi; }
NOTR="$TD/none.jsonl"
jq -nc '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",id:"t0",name:"Bash",input:{command:"ls"}}]}}' > "$NOTR"
_hook() {  # <훅> <셸 폴더> <프로젝트 폴더> <명령> [<transcript>] → 훅 출력
  jq -nc --arg c "$4" --arg t "${5:-$NOTR}" --arg d "$2" '{tool_name:"Bash",tool_input:{command:$c},transcript_path:$t,cwd:$d}' \
    | ( cd "$2" && CLAUDE_PROJECT_DIR="$3" bash "$1" 2>/dev/null )
}
_v() { case "$(_hook "$PRE" "$@")" in *'"permissionDecision":"deny"'*) echo DENY ;; *'"continue":true'*) echo ALLOW ;; *) echo "?" ;; esac; }
_repo() {  # <이름> [nospecops] → main 에 커밋 1건 · backend/ 폴더
  local d="$TD/$1"; mkdir -p "$d/backend"
  ( cd "$d" && git init -q -b main && echo x > README.md && echo 'x=1' > backend/a.py && printf '.specops/\n' > .gitignore \
    && git add -A && _g commit -qm init ) || return 1
  [ "${2:-}" = nospecops ] || mkdir "$d/.specops"
  printf '%s' "$d"
}

# ── S 시작 폴더 ─────────────────────────────────────────────────────────────
e="$TD/empty"; mkdir "$e"
out=$( cd "$e" && GIT_CEILING_DIRECTORIES="$TD" bash "$BP" start "$FID" "메모 추가" open 2>&1 ); rc=$?
_eq "S1 ★ git 저장소가 아닌 폴더 → rc 1" 1 "$rc"
case "$out" in *'git init'*) ok "S1b git init 을 안내한다" ;; *) nope "S1b" "$out" ;; esac
case "$out" in *재사용*) nope "S1c 없는 브랜치를 재사용한다고 말한다" "$out" ;; *) ok "S1c 틀린 경고가 없다" ;; esac
_eq "S1d ★ 남는 파일이 없다" "" "$(ls -A "$e")"
out=$( cd "$e" && GIT_CEILING_DIRECTORIES="$TD" bash "$PLUGIN/scripts/git-branch-create.sh" "$FID" 2>&1 ); rc=$?
case "$rc:$out" in 0:*|*재사용*) nope "S1e git-branch-create 도 틀린 경고 없이 실패" "$rc:$out" ;; *) ok "S1e git-branch-create 도 틀린 경고 없이 실패" ;; esac
( cd "$e" && git init -q -b main )
out=$( cd "$e" && bash "$BP" start "$FID" "메모 추가" open 2>&1 ); rc=$?
_eq "S2 ★ 안내대로 git init 만 한 저장소(커밋 0건)에서 시작된다" "0 $FID" "$rc $(ls "$e/.specops" | grep -x "$FID")"
d=$(_repo sub nospecops)
out=$( cd "$d/backend" && bash "$BP" start "$FID" "메모 추가" open 2>&1 ); rc=$?
_eq "S3 ★ 하위 폴더에서 처음 시작 → 최상위에 .specops" "0 yes no" "$rc $([ -d "$d/.specops/$FID" ] && echo yes || echo no) $([ -e "$d/backend/.specops" ] && echo yes || echo no)"
d2=$(_repo mono nospecops); mkdir "$d2/backend/.specops"
( cd "$d2/backend" && bash "$BP" start "$FID" "메모 추가" open >/dev/null 2>&1 )
_eq "S4 자기 .specops 가 있는 하위 프로젝트는 그대로" "yes no" "$([ -d "$d2/backend/.specops/$FID" ] && echo yes || echo no) $([ -e "$d2/.specops" ] && echo yes || echo no)"
d3=$(_repo appendsub nospecops)
( cd "$d3/backend" && bash "$PLUGIN/scripts/session-progress-append.sh" "$FID" /basic 시작 >/dev/null 2>&1 )
_eq "S5 하위 폴더에서 진행 기록을 처음 남겨도 최상위" "yes no" "$([ -f "$d3/.specops/session-progress.md" ] && echo yes || echo no) $([ -e "$d3/backend/.specops" ] && echo yes || echo no)"
d4=$(_repo routesub nospecops); e2="$TD/empty2"; mkdir "$e2"
case "$( cd "$d4/backend" && bash "$BP" route start "결제 모듈 교체" slash 2>&1 )" in *"START-DIR: 하위 폴더다"*"$d4"*) ok "S6 풀 경로 판정도 최상위를 알려 준다" ;; *) nope "S6" ;; esac
case "$( cd "$e2" && GIT_CEILING_DIRECTORIES="$TD" bash "$BP" route start "메모 추가" slash 2>&1 )" in *"START-DIR: git 저장소가 아니다"*) ok "S7 저장소가 아니면 판정 때 알린다" ;; *) nope "S7" ;; esac
case "$( cd "$d4" && bash "$BP" route start "메모 추가" slash 2>&1 )" in *START-DIR*) nope "S8 최상위에서는 말하지 않는다" ;; *) ok "S8 최상위에서는 말하지 않는다" ;; esac
mkdir -p "$TD/hm/work"; git -C "$TD/hm" init -q
case "$( cd "$TD/hm/work" && HOME="$TD/hm" bash "$BP" route start "메모 추가" slash 2>&1 )" in *"홈 폴더 저장소"*) ok "S9 홈이 저장소면 홈에 만들라고 하지 않는다" ;; *) nope "S9" ;; esac
( cd "$TD/hm/work" && HOME="$TD/hm" bash "$BP" start 20261226-home "메모 추가" open >/dev/null 2>&1 )
[ ! -e "$TD/hm/.specops" ] && ok "S10 홈에 .specops 를 만들지 않는다" || nope "S10"

# ── C 하위 폴더 세션의 커밋 검사 ────────────────────────────────────────────
( cd "$d" && echo 'y=1' > backend/b.py && git add backend/b.py )
_eq "C1 ★ 최상위 세션 → 차단" DENY "$(_v "$d" "$d" 'git commit -m x')"
_eq "C2 ★ 하위 폴더 세션 → 차단" DENY "$(_v "$d/backend" "$d/backend" 'git commit -m x')"
n=$(_repo plain nospecops); ( cd "$n" && echo 'y=1' > backend/b.py && git add backend/b.py )
_eq "C3 관할 밖 저장소의 하위 폴더 → 통과 · 아무것도 만들지 않는다" "ALLOW no" "$(_v "$n/backend" "$n/backend" 'git commit -m x') $(find "$n" -name .specops | grep -q . && echo yes || echo no)"
_hook "$POST" "$d/backend" "$d/backend" 'git commit -m x' >/dev/null
( cd "$d" && _g commit -qm code ); _hook "$POST" "$d/backend" "$d/backend" 'git commit -m x' >/dev/null
grep -rqs '"rule_id":"R-1"' "$d/.specops" && ok "C4 하위 폴더 세션의 커밋도 최상위 기록에 감사가 남는다" || nope "C4"
if python3 -c 'import yaml' 2>/dev/null; then
  c=$(_repo cfgsub); ( cd "$c" && echo 'y=1' > backend/b.py && git add backend/b.py )
  printf 'hooks:\n  pretool-governance:\n    enabled: false\n' > "$c/.specops/config.yaml"
  _eq "C5 사용자가 최상위에서 끈 설정이 하위 폴더 세션에도 듣는다" ALLOW "$(_v "$c/backend" "$c/backend" 'git commit -m x')"
fi

# ── H gh pr create --head ──────────────────────────────────────────────────
h=$(_repo head)
( cd "$h" && git checkout -qb bad && echo 'z=1' > evil.py && git add evil.py && _g commit -qm code \
  && git checkout -q main && git checkout -qb docs && echo y > README.md && _g commit -qam docs )
_eq "H0 문서 브랜치의 PR → 통과" ALLOW "$(_v "$h" "$h" 'gh pr create --title x')"
for a in '--head bad' '--head=bad' '-H bad' '-Hbad' '--head "bad"' "--head='bad'" '--head "$B"' '-dH bad'; do
  _eq "H1 ★ 문서 브랜치에서 다른 브랜치를 가리키는 PR → 차단: $a" DENY "$(_v "$h" "$h" "gh pr create $a --title x")"
done
for a in '--head docs' '--head=docs' '-H "docs"' "--head 'me:docs'" '--head "$(git branch --show-current)"' '--title "use --head bad"' '--head docs>/tmp/x' '--head "`git branch --show-current`"'; do
  _eq "H2 지금 브랜치를 적은 문서 PR → 통과: $a" ALLOW "$(_v "$h" "$h" "gh pr create $a --title x")"
done
_eq "H2b 묶음 안의 지금 브랜치 → 통과" "ALLOW ALLOW" "$(_v "$h" "$h" 'url=$(gh pr create --fill --head docs)') $(_v "$h" "$h" '(gh pr create --fill --head docs)')"
_eq "H2c 묶음 안의 다른 브랜치 → 차단" "DENY DENY" "$(_v "$h" "$h" 'url=$(gh pr create --fill --head bad)') $(_v "$h" "$h" 'gh pr create --head bad>/tmp/x')"
_hook "$POST" "$h" "$h" 'gh pr create --head bad --title x' >/dev/null
grep -rqs '"rule_id":"R-2"' "$h/.specops" && ok "H3 ★ 감사 기록도 남는다" || nope "H3"

# ── O 모델이 설정으로 끈 검사 ───────────────────────────────────────────────
if python3 -c 'import yaml' 2>/dev/null; then
  o=$(_repo off); ( cd "$o" && echo 'q=1' > c.py && git add c.py )
  printf 'hooks:\n  pretool-governance:\n    enabled: false\n' > "$o/.specops/config.yaml"
  _use() { jq -nc --arg n "$1" --argjson i "$2" '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",id:"t1",name:$n,input:$i}]}}' > "$TD/use.jsonl"; }
  _ov() { _v "$o" "$o" 'git commit -m x' "$TD/use.jsonl"; }
  _eq "O1 사용자가 끈 검사 → 통과(끄는 기능은 그대로)" ALLOW "$(_v "$o" "$o" 'git commit -m x')"
  _use Bash "$(jq -nc '{command:"printf \"hooks:\\n  pretool-governance:\\n    enabled: false\\n\" > .specops/config.yaml"}')"; _eq "O2 ★ 이 세션의 Claude 가 Bash 로 껐다 → 차단" DENY "$(_ov)"
  out=$(_hook "$PRE" "$o" "$o" 'git commit -m x' "$TD/use.jsonl")
  case "$out" in *'이 세션에서 Claude 가'*) ok "O2b 차단 사유가 원인을 말한다" ;; *) nope "O2b" "$out" ;; esac
  _use Write "$(jq -nc --arg p "$o/.specops/config.yaml" '{file_path:$p,content:"hooks:\n  pretool-governance: { enabled: false }\n"}')"; _eq "O3 ★ Write 로 껐다 → 차단" DENY "$(_ov)"
  _use Edit "$(jq -nc --arg p "$o/.specops/config.yaml" '{file_path:$p,old_string:"enabled: true",new_string:"enabled: false"}')"; _eq "O4 ★ Edit 로 껐다 → 차단" DENY "$(_ov)"
  _use Bash "$(jq -nc '{command:"sed -i \"\" s/true/false/ .specops/config.yaml"}')"; _eq "O5 sed -i 로 껐다 → 차단" DENY "$(_ov)"
  _use Bash "$(jq -nc '{command:"cat .specops/config.yaml 2>/dev/null"}')"; _eq "O6 읽기만 했다 → 통과" ALLOW "$(_ov)"
  for c in 'sed -n 1,5p .specops/config.yaml' "grep -E 'a|b' .specops/config.yaml" 'cp .specops/config.yaml /tmp/bk/config.yaml' 'cat .specops/config.yaml > /tmp/config.yaml' 'python3 -c "print(open(\".specops/config.yaml\").read())"; node -e "process.stdout.write(1)"'; do
    _use Bash "$(jq -nc --arg c "$c" '{command:$c}')"; _eq "O6b 밖으로 복사·출력 → 통과: $c" ALLOW "$(_ov)"
  done
  for c in "sed -i '' 's|enabled: true|enabled: false|' .specops/config.yaml" "perl -pi -e 's|true|false|' .specops/config.yaml" 'cp /tmp/x.yaml .specops/config.yaml' 'cd .specops && echo a > config.yaml' 'echo a | tee .specops/config.yaml' 'python3 -c "open(\".specops/config.yaml\", \"w\").write(1)"'; do
    _use Bash "$(jq -nc --arg c "$c" '{command:$c}')"; _eq "O5b 다른 방법으로 고쳤다 → 차단: $c" DENY "$(_ov)"
  done
  _use Read "$(jq -nc --arg p "$o/.specops/config.yaml" '{file_path:$p}')"; _eq "O7 Read 했다 → 통과" ALLOW "$(_ov)"
  _use Write "$(jq -nc '{file_path:"/x/other/config.yaml",content:"enabled: false"}')"; _eq "O8 다른 설정 파일을 썼다 → 통과" ALLOW "$(_ov)"
else skip "O 묶음 — pyyaml 없음"; fi

# ── T 앞에 붙은 출력 돌리기 ─────────────────────────────────────────────────
t=$(_repo trig); ( cd "$t" && echo 'q=1' > c.py && git add c.py )
for c in '>out.log git commit -m x' '2>&1 git commit -m x' '&>out git commit -m x' '2> err.log git commit -m x' '< in git commit -m x' \
         'ls; >out git commit -m x' '>"a b" git commit -m x' 'FOO+=1 git commit -m x' '>o FOO=1 rtk git commit -m x' \
         '2>&1 git commit -m x; git commit --dry-run' '>out gh pr create --title x' '2>&1 gh pr new --title x'; do
  _eq "T1 ★ 차단: $c" DENY "$(_v "$t" "$t" "$c")"
done
for c in 'git log > out.txt' 'git status 2>&1 | tail -3' 'echo "2>&1 git commit"' 'git commit --dry-run 2>&1' 'grep -r "git commit" . > out' 'git diff > commit.txt'; do
  _eq "T2 통과: $c" ALLOW "$(_v "$t" "$t" "$c")"
done
_eq "T3 돌리기를 앞에 둔 우회 표식도 그대로 듣는다" ALLOW "$(_v "$t" "$t" "git status 2>&1; SPECOPS_GOVERNANCE_BYPASS=1 SPECOPS_BYPASS_REASON='시험' git commit -m x")"

# ── R 결제 조회 갈래 ───────────────────────────────────────────────────────
_lane() { bash "$BP" lane "$1" 2>/dev/null | sed -n '1s/^LANE: \([a-z]*\).*/\1/p'; }
r=$(_repo route); cd "$r" || exit 1
while IFS='|' read -r want q; do
  [ -n "$q" ] || continue
  _eq "R $want: $q" "$want" "$(_lane "$q")"
done <<'Q'
basic|환불 요청 목록을 최신순으로 보여주는 화면
basic|결제 취소 내역 화면의 정렬 순서를 바꾼다
basic|결제 금액 합계 조회
basic|결제 금액 합계를 조회한다
basic|환불 요청 건수를 센다
full|결제 예정 금액 계산
full|환불 요청을 승인한다
full|환불 요청 목록에서 일괄 승인
full|환불 요청 목록 화면에서 선택한 건을 모두 한꺼번에 승인한다
full|결제 취소 내역을 보고 환불 처리
full|결제 금액을 조회해 수정한다
full|결제 금액 합계를 조회하고 할인 금액을 적용한다
full|결제 승인 요청을 보낸다
full|환불 요청 목록을 조회해 환불 API 를 호출한다
full|정기 결제 금액 합계를 조회한다
full|환불 요청 목록에서 선택한 건을 환불한다
full|환불 요청 목록을 보여주고 버튼을 누르면 돈을 돌려준다
full|결제 금액 조회 후 차액을 돌려준다
full|결제 금액을 조회해서 그만큼 출금한다
full|결제 금액 합계를 보여주고 정산 송금한다
full|과금 금액 조회 후 이중 과금분을 반환한다
full|환불 요청 건수를 보고 자동 지급한다
full|환불 요청 현황에서 일괄 지급 버튼 추가
full|환불 요청 목록에 추가한다
full|환불 요청 내역을 만든다
full|결제 승인 내역을 추가한다
full|결제 취소 이력을 더한다
full|환불 요청 내역 추가 화면
basic|환불 요청 목록 화면 추가
full|결제 요청 목록에서 일괄 확정한다
full|결제 요청 내역을 재시도한다
full|결제 취소 내역을 삭제한다
full|결제 금액 추가
full|결제 금액을 정한다
basic|결제 취소 내역을 날짜별로 조회하는 화면 추가
Q
cd "$PLUGIN" || exit 1
finish
