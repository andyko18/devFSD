#!/usr/bin/env bash
# scan-enrich-placeholders.sh 전용 스위트 — 20261204 소스 점검에서 오탐 3종이 재현돼 신설.
#
# 배경: 스캐너는 Phase 11 종결 커밋 게이트의 판정기다. 오탐이면 사용자가 지울 수 없는 "미채움" 에 막히고
#   (v5.20.6 `<minimum>` 회귀가 같은 계열), 미탐이면 골격이 그대로 종결된다. 그런데 이 스크립트의 직접 단언이
#   test-init-project 의 T10·T41·T44.g 에 흩어져 있어, 패턴을 한 줄 고칠 때 양쪽(오탐·미탐)을 한 번에 못 본다.
#   → 여기서 "잡아야 하는 것"과 "잡으면 안 되는 것"을 같은 파일에서 잠근다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
SCAN="$PLUGIN/scripts/_internal/scan-enrich-placeholders.sh"

TD=$(mktemp -d)
trap 'rm -rf "$TD"' EXIT

# _scan <본문> → 종료 코드를 RC 에, 출력을 OUT 에
_scan() {
  printf '%s\n' "$1" > "$TD/doc.md"
  OUT=$(bash "$SCAN" "$TD/doc.md" 2>&1); RC=$?
}
_clean() { _scan "$2"; [ "$RC" -eq 0 ] && ok "$1" || nope "$1" "rc=$RC out=$OUT"; }
_caught() { _scan "$2"; [ "$RC" -eq 1 ] && ok "$1" || nope "$1" "rc=$RC out=$OUT"; }

# ── 잡아야 하는 것(미탐 방지) ──────────────────────────────────────────────
_caught "S1.a 한글 자리표시자 <화면 이름들> 검출" '대상: <화면 이름들>'
_caught "S1.b 영문 자리표시자 <value> 검출" '값: <value>'
_caught "S1.c 숫자 시작 자리표시자 <20>·<1~2 문장> 검출(템플릿이 쓴다)" '- **기본 크기**: <20>'
_caught "S1.d 숫자 시작 자리표시자 <1~2 문장> 검출" '**근거**: <1~2 문장>'
_caught "S1.e T<N> 처럼 한 글자 뒤 꺾쇠는 종전대로 검출" '테스트 T<N> 를 쓴다'
_caught "S1.f 주석 밖 자리표시자는 같은 줄에 주석이 있어도 검출" '<!-- 안내 --> 값은 <채울 것>'
_caught "S1.g 예시 블록 마커 잔존 검출" '<!-- specops:example:start -->'

# ── 잡으면 안 되는 것(오탐 방지) ──────────────────────────────────────────
_clean "S2.a 부등호 산문 x<5 이면 y>3 은 자리표시자가 아니다" '조건 x<5 이면 y>3 이다.'
_clean "S2.b 코드 표기 a<=b && c>=d 는 자리표시자가 아니다" '`a<=b && c>=d` 로 비교한다.'
_clean "S2.c 주석 안에 꺾쇠가 있어도 주석째 지운다" '<!-- 일부 수정 <화면 이름들> 중 하나 -->'
_clean "S2.d 제네릭 Optional<String> 은 코드 표기다" '반환형은 Optional<String> 이다.'
_clean "S2.e HTML 태그 <button> 은 코드 표기다" '화면에 <button class="x"> 를 둔다.'
_clean "S2.f 미확정 마커 줄은 허용한다" '값: <채울 것> 미확정 — 근거 필요'
_clean "S2.g 규약 표기 .specops/<FID> 는 본문 서술이다" '산출물은 .specops/<FID>/spec.md 에 둔다.'

# ── 코드 조각 안의 파일 이름 서식 (20261207) ──────────────────────────────
# 실주행(v5.20.7 · 6건)에서 첫 종결이 3건 막혔다 — 사용자가 문서에 쓴 파일 이름 서식을 자리표시자로 셌다. 백틱 조각 안에서 꺾쇠가
# 파일·경로·식별자 글자에 붙어 있으면 표기다. 꺾쇠만 있는 조각·공백으로 떨어진 꺾쇠·백틱 밖은 종전대로 잡는다.
_clean "S5.a 마이그레이션 파일 이름 서식(밑줄 두 개)" '파일은 `V<YYYYMMDDHHMMSS>__<description>.sql` 형식이다.'
_clean "S5.b 꺾쇠가 조각 맨 앞에서 밑줄로 이어지는 파일 이름" '일일 파일은 `<매장코드>_<YYYYMMDD>.csv` 로 받는다.'
_clean "S5.c 경로 마디의 꺾쇠" '로그는 `logs/<service>/<date>.log` 에 쌓인다.'
_clean "S5.d 환경 변수 이름 서식" '환경 변수 `APP_<NAME>_URL` 을 읽는다.'
_clean "S5.e 콜론으로 이어지는 캐시 키 서식" '캐시 키는 `user:<id>:profile` 이다.'
_clean "S5.f 한 줄에 조각 둘 — 둘 다 표기" '`a_<x>.log` 와 `b/<y>.log` 를 쓴다.'
_caught "S5.g 꺾쇠만 있는 조각은 템플릿의 실 자리표시자라 검출" '기본 포트는 `<포트>` 이다.'
_caught "S5.h 공백으로 떨어진 조각 안 꺾쇠는 검출" '헤더는 `Authorization: Bearer <TOKEN>` 이다.'
_caught "S5.i 백틱 밖 평문의 자리표시자는 같은 줄에 표기 조각이 있어도 검출" '파일은 `a_<x>.log` 이고 담당자는 <담당자 이름> 이다.'
_caught "S5.j 표기 조각과 평문 T<N> 이 한 줄이어도 평문 T<N> 은 검출(백틱 짝이 어긋나지 않는다)" '`x_<y>.log` 뒤 T<N> 를 쓴다 `z`'
_caught "S5.k 백틱이 홀수 개인 줄은 짝을 알 수 없어 건드리지 않는다" '`V<ts>__<d>.sql 형식'

# ── 종료 코드 계약 ─────────────────────────────────────────────────────────
bash "$SCAN" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ] && ok "S3.a 인자 없음 → 사용 오류 exit 2" || nope "S3.a" "rc=$rc"

# ── 골격 템플릿 가드 ───────────────────────────────────────────────────────
# 패턴을 고치면 "골격이 검출되는가" 와 "본문 서술이 안 걸리는가" 둘 다 변한다. /init-project 가 채우는 골격 템플릿은
# 비어 있는 상태에서 반드시 검출돼야 한다(골격 그대로면 종결 못 한다는 게이트의 전제). 하나라도 검출 0 이면 패턴이 지나치게 넓어졌다.
# 목록 밖 템플릿(SKILL.md·critic-prompt-*·spec-basic 등)은 채움 대상이 아니라 안내 주석·프롬프트라 보지 않는다.
SKELETONS="PRD.md requirements.md constitution.md api-spec.md data-model.md architecture.md test-strategy.md DESIGN.md"
miss=""; n=0
for b in $SKELETONS; do
  f="$PLUGIN/templates/$b"
  [ -f "$f" ] || { miss="$miss $b(없음)"; continue; }
  n=$((n+1))
  rc=$(bash "$SCAN" "$f" >/dev/null 2>&1; echo $?)
  [ "$rc" -eq 1 ] || miss="$miss $b(rc=$rc)"
done
[ -z "$miss" ] && ok "S4.a 골격 템플릿 ${n}개 전부 골격 상태에서 검출된다" || nope "S4.a" "검출 0 인 템플릿:$miss"

finish
