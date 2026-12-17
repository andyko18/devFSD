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

# ── 6. 비우기 ──
(cd "$G" && bash "$SH" clear)
[ -f "$G/.specops/freework-ledger.jsonl" ] && [ ! -s "$G/.specops/freework-ledger.jsonl" ] && [ -z "$(cd "$G" && bash "$SH" show)" ] \
  && ok "F6.a clear 뒤에는 보고가 비어 있다" || nope "F6.a"
out=$(bash "$SH" bogus 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "F6.b 모르는 하위 명령은 rc 2" || nope "F6.b" "rc=$rc"

finish
