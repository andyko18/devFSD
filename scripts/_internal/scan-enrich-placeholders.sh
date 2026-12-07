#!/usr/bin/env bash
# scan-enrich-placeholders.sh — Phase 11 보강 후 원시 placeholder 스캔 (e2e V21 판정의 SoT)
# 사용: scan-enrich-placeholders.sh <file...>
#   exit 0 = 검출 없음(clean) · exit 1 = 검출 있음(file:line 출력) · exit 2 = 사용 오류
#
# 제외 3계층:
#   ⓪ 토큰 단위 — **HTML 주석** `<!-- ... -->` (20260806 실측 결함):
#      모든 specops 템플릿이 `<!-- OWNER_COMMAND: ... -->`·`<!-- layer: ... -->` 헤더를 갖는다.
#      이건 구조 계약이라 **지울 수 없는데** 구 패턴이 placeholder 로 셌다 → e2e V21(검출 0)이
#      구조적으로 달성 불가였다(부트스트랩 산출물 163건 중 26건이 이 주석).
#      주석 **밖** 실 placeholder 는 검출을 유지해야 하므로 줄 단위가 아니라 토큰 단위로 지운다.
#   ① 줄 단위 — `미확정 — 근거 필요` 마커 줄 (Phase 11 계약상 허용)
#   ② 토큰 단위 — 규약 표기 (채움 대상 아닌 문서 본문 서술; 문맥 포함 매칭이라
#      같은 줄의 실 placeholder 는 검출 유지):
#      .specops/<FID> · screens/<name> · design-screen <name> · <YYYYMMDDHHMMSS>_<description>
#      · <feature> 경로/테스트 표기 · "<UI 기능>" · "<첫 기능>"
#      · 백틱 단독 표기 <FID>·<fid>·<name>·<task-id> — 채움 대상이 아닌 문서 본문 표기
#      (`<화면A>`·`<화면B>` 는 화면 목록에서 도출 가능한 실 보강 대상 — 제외하지 않음)
#      · 코드 표기 (20261115): 제네릭 타입(`Optional<String>` — 영숫자 2자 이상 바로 뒤의 꺾쇠, 중첩 포함)과 HTML 태그(`<button>`·`<div class="x">`).
#        요청 원문·현재 동작 서술에 흔하고 자리표시가 아니다. `_<description>`·`T<N>` 처럼 앞이 `_`·한 글자면 종전대로 잡는다.
#      · 코드 조각 안의 파일 이름 서식 (20261207): 백틱 조각 안에서 꺾쇠가 `_ . / : -`·영숫자에 붙어 있으면(`V<ts>__<desc>.sql`·
#        `<매장코드>_<YYYYMMDD>.csv`·`user:<id>:profile`) 그 조각을 통째로 지운다. 꺾쇠만 있는 조각(`<경로>`)·공백으로 떨어진 꺾쇠
#        (`Bearer <TOKEN>`)·백틱 밖 평문(`T<N>`)·백틱이 홀수 개인 줄은 종전대로 잡는다. 위 제네릭 규칙과 달리 백틱 밖에는 적용하지 않는다.
set -u
[ $# -ge 1 ] || { echo "Usage: $0 <file...>" >&2; exit 2; }

# 문자 클래스 가-힣 금지: GNU grep + LC_ALL=C 에서 "Invalid collation character"
# → 파이프 전체가 비어 CI(T10.a/c) false-FAIL. ASCII·UTF-8 바이트 안전 패턴 사용.
# `=` 로 시작하는 꺾쇠는 비교 연산자(`a<=b`·`c>=d`)다 — 템플릿은 `<=` 로 시작하는 자리표시자를 쓰지 않는다.
# 숫자 시작(`<20>`·`<1~2 문장>`)은 템플릿의 실 자리표시자라 제외하지 않는다 — 글자·숫자 바로 뒤의 `<숫자`(`x<5`)만 아래서 비교로 무력화한다.
_PH='<([A-Za-z]|[^[:space:][:cntrl:]/<>=])[^>]{0,40}>'
out=$(grep -HnE "$_PH" "$@" 2>/dev/null \
  | grep -v '미확정 — 근거 필요' \
  | sed -E -e 's/<!--([^-]|-[^-])*-->//g' -e 's/([A-Za-z0-9])<([0-9])/\1 LT \2/g' \
  | awk -v glue='[A-Za-z0-9_./:-]<[^<>]*>|<[^<>]*>[A-Za-z0-9_./:-]' '
      # 코드 조각 표기 (20261207): 백틱 조각 안에서 꺾쇠가 파일·경로·식별자 글자에 붙어 있으면(`V<ts>__<desc>.sql`·`<매장코드>_<YYYYMMDD>.csv`·
      #   `user:<id>:profile`) 사용자가 쓴 파일 이름 서식이지 채울 자리가 아니다 — 그 조각을 통째로 지운다. 실주행 6건 중 3건의 첫 종결이 여기 막혔다.
      #   꺾쇠만 있는 조각(`<경로>`)·공백으로 떨어진 꺾쇠(`Bearer <TOKEN>`)는 템플릿의 실 자리표시자라 그대로 둔다. 백틱 밖(`T<N>`)도 그대로다.
      #   백틱이 홀수 개인 줄은 짝을 알 수 없어 건드리지 않는다(검출 우세).
      { n = split($0, a, "`"); if (n % 2 == 0) { print; next }
        out = a[1]
        for (i = 2; i <= n; i++) {
          if (i % 2 == 0) { if (a[i] !~ glue) out = out "`" a[i] "`" } else out = out a[i]
        }
        print out }' \
  | sed -e 's|\.specops/<FID>|.specops/FID|g' \
        -e 's|screens/<name>|screens/name|g' \
        -e 's|design-screen <name>|design-screen name|g' \
        -e 's|<YYYYMMDDHHMMSS>_<description>|TIMESTAMP_DESCRIPTION|g' \
        -e 's|test-<feature>|test-feature|g' \
        -e 's|src/<feature>|src/feature|g' \
        -e 's|tests/<feature>|tests/feature|g' \
        -e 's|<feature>/|feature/|g' \
        -e 's|"<UI 기능>"|"UI-기능"|g' \
        -e 's|"<첫 기능>"|"첫-기능"|g' \
  | sed -E 's/`<(FID|fid|name|task-id)>`//g' \
  | sed -E -e ':g' -e 's/([A-Za-z0-9]{2})<[^<>]*>/\1/' -e 'tg' \
           -e 's#<(a|b|i|p|br|hr|div|span|button|input|form|label|select|option|table|thead|tbody|tr|td|th|ul|ol|li|h[1-6]|img|nav|header|footer|main|section|article|textarea|script|style|html|body|head|link|meta|svg|path|canvas|pre|code|em|strong|small|iframe|video|audio)([[:space:]][^<>]*)?/?>##g' \
  | grep -E "$_PH")

# ── DESIGN.md 의 대괄호·밑줄 자리표시자 (20261203) ───────────────────────────
# DESIGN 템플릿은 꺾쇠가 아니라 `[font]`·`[N]px`·`#______` 로 빈 칸을 적는다 — 위 패턴이 보지 못해
# 골격 그대로인 DESIGN 이 "검출 0" 으로 종결 커밋을 지났다(실주행: 48줄).
# 대괄호 전부를 잡지 않는다(`[data-theme]`·링크·체크박스는 본문이다) — **템플릿이 쓰는 낱말만** 본다.
#   낱말을 템플릿에 더하면 여기에도 더한다(test-init-project T41.c 가 템플릿의 모든 자리표시자 줄이 잡히는지 잠근다).
_DPH='#_{3,}|\[(Project Name|N|font|monospace|primary|surface|error|border-color|shadow-definition|ms|easing|설명|스타일 우선순위|핵심 효과|원칙 [0-9]+|금지 패턴 [0-9]+|(사용 시|다크 모드|웹폰트|권장 레이아웃|추가 |프레임워크별)[^]]*)\]'
d_out=""
for _f in "$@"; do
  case "${_f##*/}" in DESIGN.md) ;; *) continue ;; esac
  [ -f "$_f" ] || continue
  _d=$(grep -HnE -- "$_DPH" "$_f" 2>/dev/null | grep -v '미확정 — 근거 필요' || true)
  [ -z "$_d" ] || d_out="${d_out:+${d_out}
}${_d}"
done
[ -z "$d_out" ] || out="${out:+${out}
}${d_out}"

# ── 예시 블록 잔존 검출 (20260806) ───────────────────────────────────────────
# `<...>` placeholder 는 "안 채운 티" 가 나지만, 템플릿의 **예시 표**(api-spec 의
# `/v1/users/:id`, data-model 의 users/orders/products)는 **완성된 실값처럼 보여서**
# 위 패턴으로는 구조적으로 못 잡는다(실측: 검출 0). 그런데 이 두 문서는 구현의
# **설계 계약**이라, 전자상거래가 아닌 프로젝트에 유령 스키마가 계약으로 남는다.
# 템플릿이 예시를 마커로 감싸고, 채울 때 블록째 삭제한다.
ex_out=$(awk -v FN="" '
  FILENAME != FN { FN = FILENAME; inblk = 0 }
  /specops:example:start/ { inblk = 1; print FILENAME ":" FNR ": [example-block] 예시 블록 잔존 — 실제 내용으로 교체 후 마커째 삭제"; next }
  /specops:example:end/   { inblk = 0; next }
' "$@" 2>/dev/null)

if [ -n "$ex_out" ]; then
  [ -n "$out" ] && printf '%s\n' "$out"
  printf '%s\n' "$ex_out"
  exit 1
fi

[ -z "$out" ] && exit 0
printf '%s\n' "$out"
exit 1
