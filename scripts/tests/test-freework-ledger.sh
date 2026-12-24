#!/usr/bin/env bash
# test-freework-ledger — devFSD 밖 수정(자유작업) 기록과 따라잡기 판정 보고 (scripts/freework-ledger.sh)
#   근거(20261217): 자유작업이 설계서·요구사항·소스 어느 쪽이든 바꿀 수 있는데, 다음 devFSD 작업이 그 사실을 모른 채 낡은 설계서를 근거로 삼았다.
#   기록은 관제판 모듈이 "수동 작업 중"일 때 Claude 의 파일 수정마다 부른다(record). 보고(show)는 /start·/maintain·/basic 진입에서 보여 주기만 한다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
SH="$PLUGIN/scripts/freework-ledger.sh"
TD=$(mktemp -d); trap 'rm -rf "$TD"' EXIT
R="$TD/repo"; mkdir -p "$R/.specops/memory"
L="$R/.specops/freework-ledger.jsonl"

# $1=파일 $2=요청 [$3=fid] — 관제판 모듈과 같은 모양의 stdin
rec() { jq -cn --arg f "$1" --arg r "$2" --arg fid "${3:-}" '{file:$f, request:$r, fid:$fid}' | (cd "$R" && bash "$SH" record); }
last() { tail -n 1 "$L" 2>/dev/null; }
field() { last | jq -r ".$1" 2>/dev/null; }

# ── 1. 기록 — 층 분류 ──
rec "$R/server/src/main/java/app/ReceiptController.java" "입고 등록 API 에 수량 상한 추가"
[ "$(field file)" = "server/src/main/java/app/ReceiptController.java" ] && [ "$(field layer)" = source ] && [ "$(field surface)" = api ] \
  && [ "$(field request)" = "입고 등록 API 에 수량 상한 추가" ] && [ -n "$(field ts)" ] \
  && ok "F1.a 소스(API) — 저장소 상대 경로·층 source·면 api·요청" || nope "F1.a" "$(last)"
rec "screens/login.md" "로그인 화면 문구 수정"
[ "$(field layer)" = design ] && ok "F1.b screens/ → 설계서" || nope "F1.b" "$(last)"
rec ".specops/memory/api-spec.md" "API 표 정리"
[ "$(field layer)" = design ] && ok "F1.c .specops/memory/api-spec.md → 설계서" || nope "F1.c" "$(last)"
rec ".specops/memory/requirements.md" "요구사항 추가"
[ "$(field layer)" = requirements ] && ok "F1.d requirements.md → 요구사항" || nope "F1.d" "$(last)"
rec "app/src/test/java/app/ReceiptTest.kt" "시험 보강"
[ "$(field layer)" = test ] && ok "F1.e 테스트 파일 → test" || nope "F1.e" "$(last)"
rec ".specops/20261217-x/spec.md" "명세 고침"
[ "$(field layer)" = design ] && ok "F1.f FID 명세 → 설계서" || nope "F1.f" "$(last)"
rec "server/src/main/resources/db/migration/V3__add_qty.sql" "수량 칼럼"
[ "$(field surface)" = db ] && ok "F1.g 마이그레이션 → 면 db" || nope "F1.g" "$(last)"
rec "app/src/main/java/app/ui/LoginScreen.kt" "로그인 버튼"
[ "$(field surface)" = ui ] && ok "F1.h 화면 소스 → 면 ui" || nope "F1.h" "$(last)"
rec "README.md" "설명 보강"
[ "$(field layer)" = doc ] && ok "F1.i README → 기타 문서" || nope "F1.i" "$(last)"

# ── 2. 적지 않는 것 ──
n=$(wc -l < "$L")
rec ".specops/session-progress.md" "x"
rec ".specops/freework-ledger.jsonl" "x"
rec "/elsewhere/outside.txt" "x"
[ "$(wc -l < "$L")" -eq "$n" ] && ok "F2.a devFSD 기록 파일·저장소 밖 경로는 적지 않는다" || nope "F2.a" "$(tail -3 "$L")"
rec "app/a.kt" "같은 요청"; rec "app/a.kt" "같은 요청"
[ "$(grep -c '"app/a.kt"' "$L")" -eq 1 ] && ok "F2.b 바로 앞과 같은 파일·요청은 다시 쌓지 않는다" || nope "F2.b"
printf 'not json' | (cd "$R" && bash "$SH" record); rc=$?
[ "$rc" -eq 0 ] && ok "F2.c 깨진 입력은 rc 0(편집을 막지 않는다)" || nope "F2.c" "rc=$rc"

# 끝나지 않은 /init-project 중의 문서 수정(20261224 실주행) — 인터뷰에 글로 답한 뒤 만든 화면 문서 3개가 자유작업으로 남아,
#   초기화 직후 첫 /start 가 "devFSD 밖에서 고친 파일"을 따라잡으라고 했다. 그 문서들은 종결이 함께 커밋한다.
I="$TD/init"; mkdir -p "$I/.specops/memory"; IL="$I/.specops/freework-ledger.jsonl"
git -C "$I" init -q; git -C "$I" config user.email t@t; git -C "$I" config user.name t
printf '# PRD\n' > "$I/PRD.md"; printf 'PRD.md\n' > "$I/.specops/.init-written"
reci() { jq -cn --arg f "$1" '{file:$f, request:"2번은 평일만, 나머지는 추천대로", fid:""}' | (cd "$I" && bash "$SH" record); }
reci "screens/room.md"; reci "PRD.md"; reci ".specops/memory/api-spec.md"; reci "README.md"
[ ! -s "$IL" ] && ok "F2.d 끝나지 않은 init 의 문서 수정은 적지 않는다" || nope "F2.d" "$(cat "$IL")"
reci "src/app.ts"
[ "$(jq -r .file "$IL" 2>/dev/null)" = "src/app.ts" ] && ok "F2.e 그 사이의 코드 수정은 적는다" || nope "F2.e" "$(cat "$IL" 2>/dev/null)"
git -C "$I" add PRD.md; git -C "$I" commit -q -m 'chore(init): x'
reci "screens/room.md"
[ "$(tail -n 1 "$IL" | jq -r .file)" = "screens/room.md" ] && ok "F2.f 커밋된 뒤의 문서 수정은 적는다(목록이 남아 있어도)" || nope "F2.f" "$(tail -n 1 "$IL")"

# ── 3. 비밀 가리기 ──
rec "app/b.kt" "api_key=sk-ant-abcdefghijklmnopqrstuvwxyz0123 로 바꿔"
grep -q 'sk-ant-abcdefghij' "$L" && nope "F3.a 요청의 키가 그대로 저장됐다" || ok "F3.a 요청의 키는 가려서 저장"
long=$(printf '가%.0s' $(seq 1 400))
rec "app/c.kt" "$long"
[ "$(last | jq '.request | length')" -le 320 ] && ok "F3.b 요청은 300자 근처에서 자른다" || nope "F3.b" "$(last | jq '.request | length')"

# ── 4. 관할 밖·symlink ──
N="$TD/nogov"; mkdir -p "$N"
jq -cn '{file:"a.kt",request:"x",fid:""}' | (cd "$N" && bash "$SH" record); rc=$?
[ "$rc" -eq 0 ] && [ ! -e "$N/.specops" ] && ok "F4.a .specops 없는 저장소는 아무것도 만들지 않는다" || nope "F4.a"
S="$TD/sym"; mkdir -p "$S" "$TD/target"; ln -s "$TD/target" "$S/.specops"
jq -cn '{file:"a.kt",request:"x",fid:""}' | (cd "$S" && bash "$SH" record)
[ ! -e "$TD/target/freework-ledger.jsonl" ] && ok "F4.b symlink .specops 에는 쓰지 않는다" || nope "F4.b"

# ── 5. 보고 — 요청 단위로 따라잡기 방향을 가른다 ──
G="$TD/show"; mkdir -p "$G/.specops"
gl() { jq -cn --arg f "$1" --arg r "$2" '{file:$f, request:$r, fid:""}' | (cd "$G" && bash "$SH" record); }
gl "server/api/OrderController.java" "주문 API 응답에 상태 추가"
gl "server/api/OrderService.java" "주문 API 응답에 상태 추가"
gl "screens/order.md" "주문 화면 정렬을 날짜순으로"
gl "app/ui/CartScreen.kt" "장바구니 화면과 설계를 같이 수정"
gl "screens/cart.md" "장바구니 화면과 설계를 같이 수정"
out=$(cd "$G" && bash "$SH" show); rc=$?
[ "$rc" -eq 0 ] && grep -q '^FREEWORK: ' <<<"$out" && ok "F5.a 기록이 있으면 FREEWORK: 머리줄" || nope "F5.a" "$out"
sec() { awk -v h="$1" 'index($0, "  ▸ ") == 1 { on = (index($0, h) > 0); next } on' <<<"$out"; }
sec '설계서를 코드에 맞출 후보' | grep -q '"주문 API 응답에 상태 추가" — 소스 2 → 맞출 설계서: api-spec.md$' \
  && sec '설계서를 코드에 맞출 후보' | grep -q 'OrderController.java' \
  && ok "F5.b 소스만 바뀐 요청 → 설계서를 코드에 맞출 후보(개수·짝 설계서 api-spec.md·파일)" || nope "F5.b" "$out"
sec '코드가 따라가야 할 후보' | grep -q '"주문 화면 정렬을 날짜순으로" — 설계서 1$' && sec '코드가 따라가야 할 후보' | grep -q 'screens/order.md' \
  && ! sec '코드가 따라가야 할 후보' | grep -q 'Order\(Controller\|Service\)' \
  && ok "F5.c 설계서만 바뀐 요청 → 코드가 따라가야 할 후보(다른 요청은 섞지 않는다)" || nope "F5.c" "$out"
sec '서로 맞는지 확인' | grep -q '설계서 1 · 소스 1 → 맞출 설계서: screens/' && sec '서로 맞는지 확인' | grep -q 'screens/cart.md, app/ui/CartScreen.kt' \
  && ok "F5.d 둘 다 바뀐 요청 → 서로 맞는지 확인(설계서 먼저 보인다)" || nope "F5.d" "$out"
grep -q '주문 API 응답에 상태 추가' <<<"$out" && ok "F5.e 요청 문장을 보여 준다" || nope "F5.e" "$out"
p=$(sed -n 's/^  절차: //p' <<<"$out")
[ "$p" = "$PLUGIN/skills/using-specops-ko/freework-sync.md" ] && [ -f "$p" ] && grep -qF "$SH\" resolve <#번호>" <<<"$out" \
  && ok "F5.g2 따라잡기 절차 파일·끝내기 명령을 절대경로로 보인다(파일 실재)" || nope "F5.g2" "$out"
H="$TD/many"; mkdir -p "$H/.specops"
for i in 1 2 3 4 5; do jq -cn --arg f "src/a$i.ts" '{file:$f, request:"큰 요청", fid:""}' | (cd "$H" && bash "$SH" record); done
jq -cn '{file:"src/a1.ts", request:"큰 요청", fid:""}' | (cd "$H" && bash "$SH" record)
out=$(cd "$H" && bash "$SH" show)
grep -q '"큰 요청" — 소스 5$' <<<"$out" && grep -q 'src/a1.ts, src/a2.ts, src/a3.ts 외 2개$' <<<"$out" \
  && ok "F5.f 파일은 한 번만 세고, 3개를 넘으면 '외 N개'로 줄인다" || nope "F5.f" "$out"

E="$TD/empty"; mkdir -p "$E/.specops"
out=$(cd "$E" && bash "$SH" show); rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "F5.g 기록이 없으면 아무것도 출력하지 않는다" || nope "F5.g" "rc=$rc out=$out"
out=$(cd "$N" && bash "$SH" show); rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "F5.h 관할 밖에서도 조용히 rc 0" || nope "F5.h" "rc=$rc out=$out"

# ── 5b. 요청 번호와 따라잡기 끝내기(resolve) — 3단계: 맞춘 요청만 기록에서 지우고 freelog 에 한 줄 남긴다 ──
K="$TD/resolve"; mkdir -p "$K/.specops"
kl() { jq -cn --arg f "$1" --arg r "$2" '{file:$f, request:$r, fid:""}' | (cd "$K" && bash "$SH" record); }
kl "server/api/A.java" "A 고침"; kl "screens/b.md" "B 화면"; kl "server/api/A2.java" "A 고침"
out=$(cd "$K" && bash "$SH" show)
grep -q '^    - #1 "A 고침" — 소스 2' <<<"$out" && grep -q '^    - #2 "B 화면" — 설계서 1' <<<"$out" \
  && ok "F5b.a 요청마다 번호(#기록 줄 번호 — 뒤에 기록이 붙어도 그대로)" || nope "F5b.a" "$out"
r=$(cd "$K" && bash "$SH" resolve 1 docs "api-spec.md 의 A 응답 표를 코드에 맞춤"); rc=$?
left=$(jq -r 'select(.resolved != true) | .request' "$K/.specops/freework-ledger.jsonl" | sort -u | tr '\n' '|')
[ "$rc" -eq 0 ] && [ "$r" = "RESOLVED: #1 docs 2" ] && [ "$left" = "B 화면|" ] \
  && ok "F5b.b resolve 는 그 요청의 기록만 끝낸다(다른 요청은 남김)" || nope "F5b.b" "rc=$rc r=$r left=$left"
grep -q '^## [0-9]\{8\}$' "$K/.specops/freelog.md" && grep -q '\[freework:docs\] "A 고침" (파일 2개) — api-spec.md 의 A 응답 표를 코드에 맞춤$' "$K/.specops/freelog.md" \
  && ok "F5b.c freelog.md 에 날짜 머리와 한 줄을 남긴다" || nope "F5b.c" "$(cat "$K/.specops/freelog.md" 2>/dev/null)"
out=$(cd "$K" && bash "$SH" show)
grep -q '^    - #2 "B 화면"' <<<"$out" && ! grep -q 'A 고침' <<<"$out" && grep -q '고친 파일 1개 (요청 1건)' <<<"$out" \
  && ok "F5b.d 끝낸 요청은 보고에서 빠지고 남은 요청의 번호는 그대로다" || nope "F5b.d" "$out"
snap=$(cat "$K/.specops/freework-ledger.jsonl")
(cd "$K" && bash "$SH" resolve 9 docs "x" >/dev/null 2>&1); rc=$?
(cd "$K" && bash "$SH" resolve 1 docs "x" >/dev/null 2>&1); rc0=$?
[ "$rc" -eq 1 ] && [ "$rc0" -eq 1 ] && [ "$(cat "$K/.specops/freework-ledger.jsonl")" = "$snap" ] \
  && ok "F5b.e 없는 번호·이미 끝낸 번호는 rc 1 · 기록 그대로" || nope "F5b.e" "rc=$rc rc0=$rc0"
(cd "$K" && bash "$SH" resolve 2 wrongkind "x" >/dev/null 2>&1); rc1=$?
(cd "$K" && bash "$SH" resolve x docs "x" >/dev/null 2>&1); rc2=$?
(cd "$K" && bash "$SH" resolve 2 docs >/dev/null 2>&1); rc3=$?
[ "$rc1" -eq 2 ] && [ "$rc2" -eq 2 ] && [ "$rc3" -eq 2 ] && [ "$(cat "$K/.specops/freework-ledger.jsonl")" = "$snap" ] \
  && ok "F5b.f 모르는 결과 종류·숫자 아닌 번호·메모 없음은 rc 2" || nope "F5b.f" "$rc1 $rc2 $rc3"
r=$(cd "$K" && bash "$SH" resolve 2 code "devFSD 작업으로 넘김 — 다음 /maintain"); rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$K/.specops/freework-ledger.jsonl" ] && [ "$(grep -c '^## ' "$K/.specops/freelog.md")" -eq 1 ] \
  && grep -q '\[freework:code\] "B 화면"' "$K/.specops/freelog.md" \
  && ok "F5b.g 전부 끝나면 기록을 비우고, 같은 날 두 번째 줄은 날짜 머리를 다시 쓰지 않는다" || nope "F5b.g" "$(cat "$K/.specops/freelog.md")"
kl "a/b.kt" "새 요청"; r=$(cd "$K" && bash "$SH" resolve 1 skip "사용자: 맞출 필요 없음"); rc=$?
[ "$rc" -eq 0 ] && [ "$r" = "RESOLVED: #1 skip 1" ] && ok "F5b.h 결과 종류 skip(사용자가 버림)도 받는다" || nope "F5b.h" "rc=$rc r=$r"
kl "a/c.kt" "다시"; (cd "$K" && bash "$SH" resolve 1 ok "맞음" >/dev/null); kl "a/c.kt" "다시"
kl "a/d.kt" "또"; (cd "$K" && bash "$SH" resolve 2 ok "맞음" >/dev/null); kl "a/d.kt" "또"
[ "$(cd "$K" && bash "$SH" show | grep -c '"또"')" -eq 1 ] \
  && ok "F5b.i 끝낸 기록과 같은 파일·요청이 다시 오면 새로 쌓는다(중복 거르기는 끝나지 않은 줄만)" || nope "F5b.i" "$(cat "$K/.specops/freework-ledger.jsonl")"

# ── 6. 비우기 ──
(cd "$G" && bash "$SH" clear)
[ -f "$G/.specops/freework-ledger.jsonl" ] && [ ! -s "$G/.specops/freework-ledger.jsonl" ] && [ -z "$(cd "$G" && bash "$SH" show)" ] \
  && ok "F6.a clear 뒤에는 보고가 비어 있다" || nope "F6.a"
out=$(bash "$SH" bogus 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "F6.b 모르는 하위 명령은 rc 2" || nope "F6.b" "rc=$rc"

# F7 끄는 법 — 요청 문장을 디스크에 남기므로 옛 캡처 훅처럼 끌 수 있어야 한다 (config · 프로파일)
(cd "$R" && bash "$SH" clear >/dev/null 2>&1)
printf 'hooks:\n  freework-ledger: { enabled: false }\n' > "$R/.specops/config.yaml"
rec "app/off.kt" "꺼진 기록"
if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  ! grep -q 'off.kt' "$R/.specops/freework-ledger.jsonl" 2>/dev/null \
    && ok "F7.a config 로 끄면 기록하지 않는다" || nope "F7.a" "$(cat "$R/.specops/freework-ledger.jsonl" 2>/dev/null)"
else ok "F7.a (pyyaml 없음 — config 판독 불가라 생략)"; fi
rm -f "$R/.specops/config.yaml"
jq -cn '{file:"app/prof.kt", request:"프로파일", fid:""}' | (cd "$R" && SPECOPS_GOVERNANCE_PROFILE=standard bash "$SH" record)
! grep -q 'prof.kt' "$R/.specops/freework-ledger.jsonl" 2>/dev/null \
  && ok "F7.b 프로파일 standard 면 기록하지 않는다" || nope "F7.b"
rec "app/on.kt" "다시 켜짐"
grep -q 'on.kt' "$R/.specops/freework-ledger.jsonl" 2>/dev/null \
  && ok "F7.c 설정이 없으면 다시 기록한다(공허 가드)" || nope "F7.c"

# ── 8. 넘길 일(carry) — 4단계: "이번 작업에 넣기"(resolve code)는 FID 가 생기기 전이라 넘길 일로 남기고, 이번 작업이 받는다 ──
C="$TD/carry"; mkdir -p "$C/.specops/20261217-fx"
cl() { jq -cn --arg f "$1" --arg r "$2" '{file:$f, request:$r, fid:""}' | (cd "$C" && bash "$SH" record); }
cl ".specops/memory/requirements.md" "목록 20명"; cl "screens/list.md" "목록 20명"; cl "src/api/x.js" "삭제 API"
(cd "$C" && bash "$SH" resolve 3 docs "api-spec 에 DELETE 추가" >/dev/null)
[ ! -e "$C/.specops/freework-carry.jsonl" ] && ok "F8.a docs 끝내기는 넘길 일을 만들지 않는다" || nope "F8.a" "$(cat "$C/.specops/freework-carry.jsonl")"
(cd "$C" && bash "$SH" resolve 1 code 'PAGE_SIZE 50→20 \n 그대로' >/dev/null); rc=$?
cj="$C/.specops/freework-carry.jsonl"
[ "$rc" -eq 0 ] && [ "$(jq -r '.id' "$cj")" = 1 ] && [ "$(jq -r '.request' "$cj")" = "목록 20명" ] \
  && [ "$(jq -r '.files | join(",")' "$cj")" = ".specops/memory/requirements.md,screens/list.md" ] && [ "$(jq -r '.note' "$cj")" = 'PAGE_SIZE 50→20 \n 그대로' ] \
  && ok "F8.b code 끝내기는 요청·번호·파일 전부·메모를 넘길 일로 남긴다" || nope "F8.b" "$(cat "$cj" 2>/dev/null)"
out=$(cd "$C" && bash "$SH" carry 20261217-fx); rc=$?
[ "$rc" -eq 0 ] && grep -qF 'CARRY: #1 "목록 20명" (.specops/memory/requirements.md, screens/list.md) — PAGE_SIZE 50→20 \n 그대로' <<<"$out" \
  && grep -q '^CARRY-RULE: ' <<<"$out" && [ ! -s "$cj" ] && [ "$(jq -r '.id' "$C/.specops/20261217-fx/freework-carry.jsonl")" = 1 ] \
  && ok "F8.c carry <FID> 는 CARRY 줄을 보이고 FID 폴더로 옮긴 뒤 비운다" || nope "F8.c" "rc=$rc $out"
out=$(cd "$C" && bash "$SH" carry 20261217-fx); rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "F8.d 넘길 일이 없으면 아무것도 내지 않는다(두 번 받지 않는다)" || nope "F8.d" "$out"
cl "a.md" "x"; cl "docs/r.md" "풀"
n=$(cd "$C" && bash "$SH" show | sed -n 's/^    - #\([0-9]*\) "풀".*/\1/p')
(cd "$C" && bash "$SH" resolve "$n" code "풀 경로로" >/dev/null)
out=$(cd "$C" && bash "$SH" carry); rc=$?
[ "$rc" -eq 0 ] && grep -q '^CARRY: #[0-9]* "풀"' <<<"$out" && [ ! -s "$cj" ] && [ "$(wc -l < "$C/.specops/20261217-fx/freework-carry.jsonl")" -eq 1 ] \
  && ok "F8.e FID 없이 부르면 보이고 비우기만 한다(풀 경로 — 인자에 덧붙인다)" || nope "F8.e" "rc=$rc $out"
(cd "$C" && bash "$SH" carry 'bad/../fid' >/dev/null 2>&1); rc1=$?
(cd "$C" && bash "$SH" carry 20261217-none >/dev/null 2>&1); rc2=$?
[ "$rc1" -eq 2 ] && [ "$rc2" -eq 0 ] && ok "F8.f FID 형식이 아니면 rc 2 (넘길 일이 없으면 폴더 검사 전에 끝)" || nope "F8.f" "$rc1 $rc2"
cl "c.md" "z"; n=$(cd "$C" && bash "$SH" show | sed -n 's/^    - #\([0-9]*\) "z".*/\1/p')
ln -s "$TD/elsewhere" "$cj" 2>/dev/null || { rm -f "$cj"; ln -s "$TD/elsewhere" "$cj"; }
(cd "$C" && bash "$SH" resolve "$n" code "symlink" >/dev/null 2>&1); rc=$?
[ "$rc" -eq 1 ] && [ ! -e "$TD/elsewhere" ] && (cd "$C" && bash "$SH" show | grep -q '"z"') \
  && ok "F8.g 넘길 일 파일이 symlink 면 거부하고 기록을 끝내지 않는다" || nope "F8.g" "rc=$rc"
rm -f "$cj"
mkdir -p "$TD/main-specops/20261217-wt"
printf '%s\n' '{"ts":"t","id":9,"request":"wt","files":["a.md"],"note":"n"}' > "$cj"
out=$(cd "$C" && SPECOPS_ROOT="$TD/main-specops" bash "$SH" carry 20261217-wt); rc=$?
[ "$rc" -eq 0 ] && grep -q '^CARRY: #9 "wt"' <<<"$out" && [ -s "$TD/main-specops/20261217-wt/freework-carry.jsonl" ] && [ ! -s "$cj" ] \
  && ok "F8.h FID 폴더는 SPECOPS_ROOT 를 따른다(worktree → 메인 저장소 — basic-path 와 같은 해석)" || nope "F8.h" "rc=$rc $out"

finish
