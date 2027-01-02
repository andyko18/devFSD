#!/usr/bin/env bash
# /basic 경로의 기계 절차 (20261112 speed) — spec 1장 → 주 세션 직접 구현 → 리뷰 1회 → 검증 1회 → PR.
#
# Usage:
#   basic-path.sh route <start|maintain> "<인자 원문>" [slash]   /start·/maintain·자연어 진입의 갈래 고르기(쓰지 않는다) — `ROUTE: basic|full — <이유>` + NOTICE·KIND·PROCEDURE(기본 경로 절차 파일)·ENTRY(진입 명령 파일)·OPTIONS·REQUEST 줄
#                                                        slash = 슬래시 명령으로 명시 진입했다 — .specops 가 없어도 기본 경로를 고를 수 있고, 그때 `OPEN:` 줄을 낸다(start 에 open 을 붙인다)
#   basic-path.sh lane "<요청 한 줄>" [<FID>]   갈래 판정만 한다(쓰지 않는다) — `LANE: basic|full <신호>` 1줄
#   basic-path.sh start <FID> "<요청 한 줄>" [maintain] [open]   갈래 판정 → FID 폴더·진행 기록·spec 골격(기본 브랜치 위면 브랜치도) · maintain = 유지보수 골격(현재 동작 절 · AC-R-1)
#                                                        open = route 가 `OPEN:` 을 냈을 때만 — .specops 가 없으면 만든다(관할을 연다)
#   basic-path.sh approve <FID>                 사용자 승인 뒤: spec 절 확인 → 갈래 재판정 → acceptance-criteria.md 도출 · `SIGNALS:`·`EXPERTS:` 줄(켤 단계)
#   basic-path.sh contract <FID>                계약 문서(memory/api-spec.md·data-model.md)에서 시작 뒤 바뀐 줄 — `CONTRACT: <문서>` + 변경 줄 또는 `CONTRACT: none`(쓰지 않는다)
#   basic-path.sh plan <FID> <태스크 수>        승인 뒤·구현 전: 켤 단계 판정 — `PLAN: yes <경로>|skip` · `EXPERTS: <에이전트…>|none` · 태스크 수가 상한 이상이면 rc 3(풀 경로로)
#   basic-path.sh review <FID>                  구현 뒤·리뷰 dispatch 직전: 진행 기록만 남긴다(구현 완료 · 리뷰 진행 — 관제판 단계 표시)
#   basic-path.sh related                       검증에 쓸 test_command 제안 — `RELATED: <명령>` 또는 `RELATED: none — <사유>`(쓰지 않는다)
#   basic-path.sh seal <FID> "<test_command>"   리뷰 뒤: 변경 파일로 갈래 재판정 → 1-태스크 문서 · 리뷰 감사 행
#   basic-path.sh design-scope <화면 수> [new|flow]   화면 설계 확인 범위 — `DESIGN: none|update|approve` + `UI:` 줄(이식·브라우저 점검 안내 — 항상 1줄)
#   basic-path.sh promote <FID> "<사유>"        풀 경로로 올린다 — 기본 경로 산출물을 basic-draft/ 로 보존 · 진행 기록 · 이어 갈 skill 과 args 줄 안내
#   basic-path.sh done <FID> "<한 줄 요약>"     종결 기록 — 커밋 **전에** 부른다. `STAGE:` 줄의 파일을 같은 커밋에 넣는다
# Exit: 0 = 성공 · 3 = 풀 경로 대상(위험 신호) · 4 = 리뷰 보고서 없음 · 1 = 그 밖(입력 오류 · 절 누락 · 관할 아님)
#
# 통합 절차 (20261114): 위험 신호는 갈래가 아니라 **켤 단계**를 정한다 — 신호가 걸리면 이 경로 안에서 분석 문서(유지보수)·계획·
#   그 신호의 전문가 1종을 켠다. 풀 경로(종전 skill chain)로 넘기는 것은 무거운 신호(데이터 삭제·이관 · 되돌릴 수 없는 외부 작업 ·
#   결제·개인정보) · 태스크 수 상한 이상 · --full · --step 뿐이다. 끄는 스위치: SPECOPS_UNIFIED_PATH=0 또는 .specops/config.yaml 의
#   `unified_path: false` — 끄면 아래 종전 규칙(신호가 하나라도 있으면 풀)이다.
# 갈래(종전 규칙): 풀 = 인증·권한 변경 · DB 스키마 변경 · 데이터 삭제·이관 · 기존 API 응답 형태 변경 · 되돌릴 수 없는 외부 작업.
#   기존 판정기(risk-profile.sh 의 rp::detect_strict_signals — 영문 낱말·경로)를 그대로 쓰고, 그것이 못 잡는 한글 낱말만 여기서 더한다.
#   **애매하면 무거운 쪽이다** — 신호가 하나라도 보이면 풀이다. spec 은 무엇을 바꾸는지 적는 절(목표·범위)만 본다 — "범위 밖"·"현재 동작" 절과
#   수용 기준·비기능 요구의 낱말은 판정에서 뺀다(_spec_corpus). 적지 않은 변경은 seal 이 바뀐 파일 경로로 잡는다(경로 이름에 한함).
# 강제는 여기가 아니라 기존 훅이 한다: 이 경로의 FID 는 spec.md + tasks.md 를 가진 **정식 FID** 다 — 커밋(R-1)·PR(R-2)은
#   run-verification.sh 의 `VERIFY: PASS` 실행 출력과 진행 기록이 있어야 열린다. 훅·검증 러너는 고치지 않았다.
set -u

BASIC_FULL_TASK_MIN=4         # 태스크가 이 수 이상이면 풀 경로로 넘긴다(계획 리뷰·태스크별 구현자가 거기 있다 — 근거 얇은 초기값 · 여기 한 곳)
# 통합 절차에서도 항상 풀 경로인 신호 — 되돌리기 어려운 것. destructive_fs(rm -rf · irreversible: true)·infra(deploy · 워크플로)도 여기다
#   (한글 "운영 배포" 가 irreversible_ext 로 풀인데 영문 deploy 만 가벼우면 어긋난다 — 코드 리뷰 실측).
#   shared_contract = 여러 기능이 함께 쓰는 계약(foundation-baseline 구간)을 바꿨다 — contract-docs.sh 가 낸다(20261224).
BASIC_HARD_SIGNALS="data_move irreversible_ext payment_pii destructive_fs infra shared_contract"
BASIC_SCREEN_APPROVAL_MIN=3   # 이 수 이상의 화면을 고치면 화면 스펙·목업을 먼저 만들고 승인받는다(근거 얇은 기본값 — 여기 한 곳에서 고친다)

ACTION="${1:-}"
# risk-profile.sh 는 source 되면 PLUGIN·SPECOPS 를 자기 기준($0 의 두 단계 위)으로 다시 잡는다 — 이 스크립트는 한 단계 위가 루트라 이름을 달리 쓴다.
BP_ROOT=$(cd "$(dirname "$0")/.." && pwd)
# 하위 폴더에서 불려도 작업 트리 최상위의 .specops 를 쓴다(20261115 — specops-root.sh specops_top_enter). 폴더를 옮기므로 자기 경로(BP_ROOT)를 먼저 잡는다.
# shellcheck source=/dev/null
. "$BP_ROOT/scripts/_internal/specops-root.sh" 2>/dev/null && { specops_top_enter || true; }
SPECOPS="${SPECOPS_ROOT:-.specops}"
BP_SPECOPS="$SPECOPS"
# shellcheck source=/dev/null
. "$BP_ROOT/scripts/_internal/contract-docs.sh" 2>/dev/null || true   # 읽지 못하면 _signals 가 rc 1 — 갈래 판정 불가(무거운 쪽)다
APPEND="$BP_ROOT/scripts/session-progress-append.sh"

_die() { echo "basic-path: $1" >&2; exit "${2:-1}"; }
_fid_ok() { printf '%s' "$1" | grep -qE '^[0-9]{8}-[a-z0-9-]+$' || _die "FID 형식이 아니다 (YYYYMMDD-kebab-slug): $1"; }

# 한글 위험 낱말 — rp::detect_strict_signals 가 보지 않는 것만.
_ko_signals() {  # <말뭉치>
  local c="$1" s="" t
  # `토큰` 은 인증 말고도 쓴다 — 판정 줄(VERIFY 토큰)·LLM 사용량(토큰 비용·출력 토큰·12M 토큰). 그 쓰임만 지우고 본다
  #   (20261112 실측: spec 의 "VERIFY 토큰" 으로 승인 단계에서 풀 판정이 났다). 지우고도 남는 `토큰` 은 종전대로 auth 다 —
  #   맨 `토큰`·"세션 토큰" 은 풀이다(애매하면 무거운 쪽). 괄호식에 한글을 넣지 않는다(C 로케일에서 바이트로 쪼개진다).
  t=$(printf '%s\n' "$c" | sed -E \
    -e 's/VERIFY[^[:space:]]{0,3} ?토큰//g' \
    -e 's/(실행-근거|출력|입력|캐시|판정|PASS|FAIL|LLM|모델|프롬프트|컨텍스트) ?토큰//g' \
    -e 's/토큰 ?(비용|사용량|소비|소진|절감|경제|예산|한도)//g' \
    -e 's/[0-9][0-9.,]*([KMkm]|만|천)? ?토큰//g')
  { printf '%s\n' "$c" | grep -qE '인증|인가|권한|로그인|비밀번호' || printf '%s\n' "$t" | grep -q '토큰' \
    || printf '%s\n' "$c" | grep -qiE '(^|[^a-z])passw(or)?d' \
    || printf '%s\n' "$c" | grep -qiE '(체크|검사|check|권한|auth).{0,24}(우회|bypass)|(우회|bypass).{0,24}(체크|검사|check|권한|auth)'; } && s="$s auth"
  printf '%s\n' "$c" | grep -qE '스키마|마이그레이션|컬럼|테이블 ?(추가|변경|삭제|생성)|인덱스 ?(추가|삭제)' && s="$s db_schema"
  # 영문 낱말은 낱말 경계로만 — 식별자 일부(`expiredTruncated`·`is_backfill`)는 신호가 아니다(20261114 과거 작업 327건 실측: 풀 판정 25건 중 5건이 이것).
  #   레코드 삭제·영문 삭제 형태는 과거 기본 판정 302건에서 오발 0건으로 확인한 것만 더했다(20261114).
  printf '%s\n' "$c" | grep -qiE '데이터 ?(삭제|이관|이전|정리)|일괄 ?삭제|백필|(^|[^a-z0-9_])(backfill|truncate|purge)' && s="$s data_move"
  printf '%s\n' "$c" | grep -qiE '(계정|사용자|회원|고객|주문|레코드|데이터베이스|DB)( ?(내역|정보|목록|데이터|기록))?[^[:space:]]{0,9} ?(전부 |모두 |일괄 |전체 )?(삭제|제거)' && s="$s data_move"
  #   "영구·완전·물리 삭제" (20261204 — "탈퇴 회원 데이터를 영구 삭제하는 기능" 이 위 규칙의 낱말 순서 때문에 신호 없이 기본으로 갔다).
  #   대상(데이터·정보·내역·기록·계정·회원…)이 가까이 있을 때만이다 — "삭제 확인 모달 문구"·"영구 보존 정책" 은 신호가 아니다.
  printf '%s\n' "$c" | grep -qiE '(데이터|정보|내역|기록|계정|회원|고객|주문|레코드|파일).{0,14}(영구|완전|물리) ?(삭제|제거)|(영구|완전|물리) ?(삭제|제거).{0,14}(데이터|정보|내역|기록|계정|회원|고객|주문|레코드)|hard ?delete' && s="$s data_move"
  printf '%s\n' "$c" | grep -qiE '(^|[^a-z])(delete (all|from|every)|drop (the )?[a-z_]+ table|drop table|truncate table)' && s="$s data_move"
  printf '%s\n' "$c" | grep -qiE '응답 ?(형태|형식|구조|필드|스키마)|하위 ?호환|breaking|API ?(변경|수정|삭제)' && s="$s api_shape"
  printf '%s\n' "$c" | grep -qE '운영 ?(배포|반영)|(메일|문자|푸시|알림) ?발송|되돌릴 수 없' && s="$s irreversible_ext"
  # 결제·과금·환불은 낱말만으로는 신호가 아니다 — 돈이 움직이거나 금액이 바뀌는 행위가 가까이 있을 때만이다(20261117 실측:
  #   결제 도메인에서 조회·건수·문구·정렬 9문장이 전부 풀로 갔고, 같은 크기 작업이 기본 2.5분 → 풀 12.1분이 됐다. 과거 spec 377건은 판정 변화 0).
  #   금액 낱말이 가까우면 무거운 쪽이다("결제 예정 금액 계산"). `.{0,40}` 은 바이트다 — 한글 13자쯤.
  #   20261226: 보여 주기만 하는 요청은 뺀다 — "환불 요청 목록을 보여준다"·"결제 금액 합계를 조회한다" 가 풀로 갔다(시험 10문장 중 3).
  #   **허용 목록**이다: 한 줄이 아래 조회·표시 낱말과 조사로만 되어 있을 때만 그 줄을 뺀다. 모르는 낱말이 하나라도 남으면 종전 판정이다
  #   추가·만든다는 화면·조회에 붙을 때만 뺀다 — "환불 요청 목록에 추가한다" 는 기록을 만드는 일이다.
  #   (위험 동사를 나열해 되돌리는 방식은 환불한다·지급·송금·확정·재시도 가 샜다 — 리뷰 재현). 금액은 조회·표시 말이 함께 있어야 한다.
  t=$(printf '%s\n' "$c" | sed -E \
    -e 'h' -e '/금액/{' -e '/조회|표시|보여|보기/!b' -e '}' \
    -e 's/(결제|과금|환불|청구) ?((요청|승인|취소) ?(목록|내역|이력|건수|현황)|(총 ?)?금액( ?의)?( ?(합계|총액|총합))?)//g' \
    -e 's/정렬 ?순서(를)? ?바(꾼다|꿔 ?줘|꾸기)//g' \
    -e 's/(화면|페이지|보기|조회|표시)( ?기능)?(을|를)? ?(추가(한다|해 ?줘)?|만(든다|들기|들어 ?줘))//g' \
    -e 's/조회(한다|하는|하기|해 ?줘)?|표시(한다|하는|하기|해 ?줘)?|보여 ?(준다|주는|주기|줘)|보기|센다|세는|정렬(한다|하는|해 ?줘)?|(최신|오래된|날짜|금액|이름)순|(날짜|기간|월|일|상태|사용자|회원)별|화면|페이지|기능|목록|건수|합계//g' \
    -e 's/으로|에서|을|를|이|가|은|는|의|에|로//g' -e 's/[[:space:][:punct:]0-9]//g' \
    -e '/^$/!{' -e 'g' -e '}')
  printf '%s\n' "$t" | grep -qiE '(결제|과금|환불|청구).{0,40}(PG|호출|요청|승인|취소|연동|전송|API|모듈|교체|금액|수수료|할인|요금|가격|계산|배치|웹훅|webhook)|(정기|자동|부분|일괄|PG) ?(결제|과금|환불|청구)' && s="$s irreversible_ext"
  # 운영 대상 배포·대량 발송·청구의 다른 표현 (20261114 — "운영 서버에 배포한다"·"이메일을 발송한다" 가 신호 없이 기본으로 갔다)
  printf '%s\n' "$c" | grep -qiE '(프로덕션|실서버|운영 ?서버|운영 ?환경)[^[:space:]]{0,9} ?(배포|반영|릴리즈)|(deploy|release|ship)[a-z]* (it )?(to|into|on) (prod|production)|production (deploy|release)' && s="$s irreversible_ext"
  printf '%s\n' "$c" | grep -qiE '(메일|문자|푸시|알림)[^[:space:]]{0,9} ?(일괄 |전체 |모두 )?(발송|전송)|send (emails?|push|sms|notifications?|messages?) to|(^|[^a-z])(refund|charge (the|a|an|their) )' && s="$s irreversible_ext"
  # 금융·주민 식별 번호, 사용자 데이터의 외부 전송 — 개인정보
  printf '%s\n' "$c" | grep -qE '카드 ?번호|계좌 ?번호|주민 ?(등록 ?)?번호|외부.{0,30}(사용자|개인|고객|회원) ?(데이터|정보).{0,12}(전송|보낸|보내|제공)' && s="$s payment_pii"
  # 강제 푸시 — 원격 이력을 덮는다
  printf '%s\n' "$c" | grep -qiE 'push (--force|-f)([^a-z-]|$)|force[- ]push' && s="$s destructive_fs"
  # 20261117 소스 검토 잔여 — 흔한 다른 말씨가 신호 없이 기본으로 갔다(재현 15문장). 과거 spec 대조로 새 풀 판정을 확인하고 더했다.
  #   운영 DB 를 직접 손대는 일 · 낱말 사이가 벌어진 이관("데이터를 새 구조로 이관")
  printf '%s\n' "$c" | grep -qiE '(프로덕션|실서버|운영|(^|[^a-z])prod(uction)?) ?(DB|디비|데이터베이스|database).{0,80}(직접|수정|삭제|지워|지운|변경|update|delete)|데이터.{0,40}이관' && s="$s data_move"
  #   운영에 올리는 일의 입말("운영에 올려줘"·"production 에 푸시"·"라이브로 내보낸다")
  printf '%s\n' "$c" | grep -qiE '(프로덕션|실서버|운영|라이브|(^|[^a-z])prod(uction)?) ?(서버|환경)? ?(에|으로|로) ?(올려|올린|올리|푸시|내보내|내보낸)' && s="$s irreversible_ext"
  #   여럿에게 보내는 일("모든 회원에게 메일 보내기") — `알림` 은 앱 안 알림이 흔해 넣지 않는다. `문자열을 보낸다` 는 문자 발송이 아니다
  printf '%s\n' "$c" | grep -qiE '(전체|모든) ?(사용자|고객|회원|직원|구독자|가입자).{0,60}(메일|문자|SMS|푸시)|메일(을|를)? ?(보내|보낸)|문자( ?메시지)?(을|를)? ?(보내|보낸)' && s="$s irreversible_ext"
  #   보호 장치를 끄거나 여는 일 — 인증 낱말 없이도 접근 통제 변경이다(가벼운 신호: 보안 전문가를 켠다)
  printf '%s\n' "$c" | grep -qiE '(csrf|cors|xss|ssl|tls).{0,60}(끄|끈|해제|비활성|disable|(전체|모두|전부) ?허용)|(관리자|어드민|(^|[^a-z])admin).{0,60}(공개|개방)|접근 ?(제한|제어|통제).{0,30}(해제|제거|없애|풀어)' && s="$s auth"
  #   `컬럼` 낱말 없이 적은 열 추가("users 테이블에 age 추가")
  #   `테이블에서`·`테이블의` 형태도 같다(20261204 — "users 테이블에서 age 를 삭제한다" 가 신호 없이 기본으로 갔다). 행 정렬·조회는 추가·삭제·제거 낱말이 없어 걸리지 않는다.
  printf '%s\n' "$c" | grep -qE '테이블(에서|에|의) .{0,60}(추가|삭제|제거)' && s="$s db_schema"
  #   테이블을 새로 두는 흔한 말씨(20261205 — "테이블을 추가한다"·"테이블 신설"·"테이블을 만든다"·"새 테이블" 이 신호 없이 기본으로 갔다.
  #   승인 때 spec 본문 재판정도 `컬럼`·`스키마` 낱말이 없으면 못 잡았다). 화면의 표 컴포넌트도 걸릴 수 있다 — 가벼운 신호(계획·전문가)라 받는다.
  printf '%s\n' "$c" | grep -qE '테이블(을|를|이|도)? ?(새로 |신규로 )?(추가|생성|신설|신규|만들|만든|만듦)|(^|[[:space:]])(새|신규|새로운) ?테이블' && s="$s db_schema"
  printf '%s' "$s"
}

# spec 에서 **무엇을 바꾸는지 적는 절(목표·범위)** 만 꺼낸다 — 갈래는 낱말이 나왔는가가 아니라 그 일을 하는가로 정한다.
#   수용 기준의 전제("로그인한 사용자가…")·현재 동작 설명·비기능 요구에 나온 낱말은 바꾸는 일이 아니다
#   (20261114 실측: 하류 앱 spec 144건을 전문으로 보면 기본 15% · 목표·범위 절만 보면 43%).
#   그 안에서도 "범위 밖"·"제외"·"현재 동작" 절은 뺀다(하지 않는 일 · 지금 코드의 설명). 가림은 그 절에서 끝난다.
#   목표·범위 절이 하나도 없는 문서(골격이 다른 spec)는 종전대로 전문을 본다 — 모르면 무거운 쪽이다.
#   안전망: seal 이 **바뀐 파일 경로**로 한 번 더 판정한다(_path_signals — 경로 이름에 한한다. 파일 내용은 보지 않으므로
#   평범한 이름의 파일 안에서 한 위험 변경은 여기서 걸리지 않는다 — 그것은 범위 절에 적는 규칙과 리뷰·보안 스캔이 받는다).
_spec_corpus() {  # <spec.md>
  [ -f "$1" ] || return 0
  awk '
    function lvl(s,  n) { n = 0; while (substr(s, n + 1, 1) == "#") n++; return n }
    # 제목으로 치는 것은 코드 펜스 밖의 2단계 이상뿐이다 — 1단계 제목(문서 제목)과 펜스 안 `# 주석` 이 가림을 열면 문서 끝까지 닫히지 않는다.
    function head(s) { return (!fence && s ~ /^##+ /) }
    { all[++na] = $0 }
    /^(```|~~~)/ { fence = !fence }
    head($0) { d = lvl($0)
               if (skip && d <= depth) skip = 0
               # 2단계: 목표·범위 절만 남긴다. 제목에 "제외" 같은 말이 붙어도 그 절은 본다("## 2. 범위 (인증 제외)") — "범위 밖" 절만 뺀다.
               if (d == 2) { keep = ($0 ~ /(목표|범위)/ && $0 !~ /범위 밖/); if (keep) found = 1 }
               else if (!skip && $0 ~ /(범위 밖|제외|하지 않는|현재 동작)/) { skip = 1; depth = d; next } }
    keep && !skip { out[++no] = $0 }
    END {
      if (found) { for (i = 1; i <= no; i++) print out[i]; exit }
      skip = 0; fence = 0
      for (i = 1; i <= na; i++) {
        l = all[i]
        if (l ~ /^(```|~~~)/) fence = !fence
        if (head(l)) { if (skip && lvl(l) <= depth) skip = 0
                       if (!skip && l ~ /(범위 밖|제외|하지 않는)/) { skip = 1; depth = lvl(l); continue } }
        if (!skip) print l
      }
    }
  ' "$1"
}

# 바뀐 파일 경로의 위험 신호 — rp::detect_strict_signals 의 경로 패턴이 못 잡는 것만(봉인 단계의 안전망).
#   경로만 본다(파일 내용은 보지 않는다): 스키마 정의·ORM 모델 파일 → DB 스키마, 인증·세션 이름이 든 경로 → 인증.
#   새 화면·새 라우트 파일은 신호가 아니다(풀 신호는 "기존 API 응답 형태 변경"이고 경로로는 알 수 없다 — 그것은 범위 절과 리뷰가 받는다).
_path_signals() {  # <변경 파일 목록(줄 단위)>
  local f="$1" s=""
  [ -n "$f" ] || return 0
  printf '%s\n' "$f" | grep -qiE '(^|/)schema\.[a-z]+$|\.sql$|(^|/)(models|entities|entity)(/|\.py$)|\.entity\.[a-z]+$|(^|/)models\.py$' && s="$s db_schema"
  # `author`(글쓴이)·`session-progress` 같은 이름은 인증이 아니다 — auth 뒤에 o 가 오면 빼고, session 은 그 이름의 파일·폴더만 친다.
  # 연속 누름·중복 제출 방지 이름(`RapidClickGuard`)은 그 낱말만 지우고 본다(20261228) — 모르는 `XxxGuard` 는 그대로 신호다.
  #   `press` 앞의 ex 는 뺀다(ExpressGuard 는 인증 미들웨어다). 점으로 이은 `click.guard.ts` 는 틀의 접근 제어 파일 이름이라 지우지 않는다.
  # 시험 파일은 뺀다(20270102) — DB 스키마 신호(위)는 그대로 전체 목록을 본다.
  rp::drop_test_files "$f" | tr '[:upper:]' '[:lower:]' | sed -E 's/(click|tap|submit|double|duplicate|debounce|reentr(y|ancy|ant)|(^|[^x])press)[-_]?guards?/_/g' \
    | grep -qE 'auth([^o]|$)|login|(^|/)sessions?(\.|/|$)|permission|password|passwd|guard|rbac' && s="$s auth"
  printf '%s' "$s"
}

# 통합 절차 스위치 — 기본 켬. rc 0 = 켬.
_unified() {
  case "${SPECOPS_UNIFIED_PATH:-}" in 0|false|off) return 1 ;; 1|true|on) return 0 ;; esac
  # 따옴표·대소문자·no 도 끈 것으로 읽는다 — 끄려던 뜻이 조용히 무시되면 안 된다.
  [ -f "$BP_SPECOPS/config.yaml" ] && grep -qiE "^[[:space:]]*unified_path:[[:space:]]*[\"']?(false|off|no|0)[\"']?[[:space:]]*(#.*)?\$" "$BP_SPECOPS/config.yaml" && return 1
  return 0
}
# 신호 중 통합 절차에서도 풀 경로인 것만
_hard_of() {  # <신호…>
  local w out=""
  for w in $1; do case " $BASIC_HARD_SIGNALS " in *" $w "*) out="${out:+$out }$w" ;; esac; done
  printf '%s' "$out"
}
# 신호 → 켤 전문가 에이전트(중복 없이). 무거운 신호는 대상이 아니다(풀 경로가 받는다).
_experts_of() {  # <신호…>
  local w a out=""
  for w in $1; do
    case "$w" in
      db_schema|db_migration) a="devfsd:db-designer-ko" ;;
      api_shape|public_api) a="devfsd:api-designer-ko" ;;
      cross_service) a="devfsd:arch-designer-ko" ;;
      auth|destructive_fs|external_exec|infra) a="devfsd:security-designer-ko" ;;
      *) a="" ;;
    esac
    [ -n "$a" ] || continue
    case " $out " in *" $a "*) ;; *) out="${out:+$out }$a" ;; esac
  done
  printf '%s' "$out"
}
# 신호 수집 — stdout 신호 목록(공백 구분 · 없으면 빈 줄) · rc 1 = 판정기 로드 불가
_signals() {  # <요청 문장> [<FID>] [<변경 파일 목록>]
  local text="$1" fid="${2:-}" files="${3:-}" corpus sig strict
  # shellcheck source=/dev/null
  . "$BP_ROOT/scripts/_internal/risk-profile.sh" 2>/dev/null || return 1
  command -v cd_signals >/dev/null 2>&1 || return 1
  SPECOPS="$BP_SPECOPS"
  # 화면 설계 문서(루트 screens/ 의 스펙·미리보기·댓글 기록)는 코드가 아니다 — 이름의 login·auth 를 경로 신호로 읽지 않는다.
  files=$(printf '%s\n' "$files" | grep -vE '^screens/(\.review/|.*\.(md|html)$)')
  corpus="$text"
  [ -n "$fid" ] && corpus="$corpus
$(_spec_corpus "$SPECOPS/$fid/spec.md")"
  strict=$(rp::detect_strict_signals "$corpus" "$files")
  # 인증 신호가 시험 파일 이름에서만 왔으면 뺀다 — 요청·명세 글과 나머지 파일로 다시 물어 여전히 나오면 그대로다(다른 신호는 건드리지 않는다).
  case " $strict " in *" auth "*)
    case " $(rp::detect_strict_signals "$corpus" "$(rp::drop_test_files "$files")") " in *" auth "*) ;;
      *) strict=$(printf '%s' "$strict" | xargs -n1 2>/dev/null | grep -vx auth | xargs) ;;
    esac ;;
  esac
  sig="$strict $(_ko_signals "$corpus") $(_path_signals "$files")"
  [ -z "$fid" ] || sig="$sig $(cd_signals "$BP_SPECOPS" "$fid")"   # 계약 문서는 변경 파일 목록(.specops 제외)에 없다
  printf '%s' "$sig" | xargs -n1 2>/dev/null | sort -u | xargs
}
# 갈래 판정 — stdout `LANE: basic`(+ 통합 절차에서 가벼운 신호가 있으면 `SIGNALS: <신호…>` 1줄) 또는 `LANE: full <신호…>`
#   rc 0 = basic, 3 = full, 1 = 판정기 로드 불가(막는다). 통합 절차: 무거운 신호만 풀. 스위치를 끄면 신호가 하나라도 있으면 풀.
_lane() {  # <요청 문장> [<FID>] [<변경 파일 목록>]
  local sig hard
  sig=$(_signals "$@") || { echo "LANE: full 판정기(risk-profile.sh)를 읽을 수 없다"; return 1; }
  if [ -z "$sig" ]; then echo "LANE: basic"; return 0; fi
  if _unified; then
    hard=$(_hard_of "$sig")
    if [ -n "$hard" ]; then echo "LANE: full $sig"; return 3; fi
    echo "LANE: basic"; echo "SIGNALS: $sig"; return 0
  fi
  echo "LANE: full $sig"; return 3
}
_full_msg() {  # [<FID>] — FID 가 있으면(만든 것이 있다) promote 로 올린다. 없으면 아무것도 만들지 않았다.
  if [ -n "${1:-}" ]; then
    echo "basic-path: 위험 신호가 있어 풀 경로 대상이다 — basic-path.sh promote $1 \"<사유>\" 로 풀 경로에 올린다(spec·코드는 그대로 남는다 · commands/basic.md 「풀 경로로 올리기」)." >&2
  else
    echo "basic-path: 위험 신호가 있어 풀 경로 대상이다 — 풀 경로(신규 specifying-ko · 유지보수 analyzing-ko)로 진행한다. 만든 것은 없다." >&2
  fi
}
# 신호 이름 → 사용자에게 보일 말
_sig_ko() {  # <신호…>
  local w out=""
  for w in $1; do
    case "$w" in
      auth) w="인증·권한" ;; db_schema|db_migration) w="DB 스키마" ;; data_move) w="데이터 삭제·이관" ;;
      api_shape|public_api) w="API 계약" ;; irreversible_ext) w="되돌릴 수 없는 외부 작업" ;; destructive_fs) w="파일 삭제" ;;
      payment_pii) w="결제·개인정보" ;; infra) w="배포·인프라" ;; external_exec) w="외부 명령 실행" ;; cross_service) w="서비스 간 연동" ;; shared_contract) w="공통 계약" ;;
    esac
    case ", $out, " in *", $w, "*) ;; *) out="${out:+$out, }$w" ;; esac
  done
  printf '%s' "$out"
}
# 검증 러너의 허용 형식 — 정의는 run-verification.sh 한 곳이다(check-rule-commands.sh 와 같은 읽기).
_runner_accepts() {  # <test_command> → rc 0 = 받는다 · 1 = 받지 않는다 · 2 = 허용 형식을 읽을 수 없다
  local pat
  pat=$(grep -m1 '^_WHITELIST_PAT=' "$BP_ROOT/scripts/_internal/run-verification.sh" 2>/dev/null | sed -E "s/^_WHITELIST_PAT='(.*)'\$/\1/")
  [ -n "$pat" ] || return 2
  [[ "$1" =~ $pat ]] && [[ "$1" != *..* ]]
}

# 채우지 않은 자리표시(`{{…}}`)가 남았는가 — 코드 펜스와 인라인 코드(백틱) 안은 보지 않는다 (20261115).
#   골격의 자리표시는 늘 맨 글자로 적힌다. 문서 전체에서 `{{` 를 찾으면 Vue·Jinja·GitHub Actions(`${{ … }}`)를 말하는 spec·계획이
#   영구 거부됐다 — 그런 표기는 백틱이나 코드 펜스로 감싸 적는다.
_ph_left() {
  awk '/^[[:space:]]*(```|~~~)/ { f = !f; next } f { next } { gsub(/`[^`]*`/, "") } /\{\{/ { found = 1; exit } END { exit !found }' "$1" 2>/dev/null
}

_changed_files() {
  # shellcheck source=/dev/null
  . "$BP_ROOT/scripts/_internal/risk-profile.sh" 2>/dev/null || return 1
  SPECOPS="$BP_SPECOPS"
  { rp::collect_files; git -c core.quotePath=false ls-files -o --exclude-standard 2>/dev/null; } | sed '/^$/d' | grep -v '^\.specops/' | sort -u
}

# 변경 파일 중 이 작업이 바꾼 것만(20261228) — 한 브랜치에 작업을 이어 쌓으면 앞 작업이 커밋한 파일까지 이 작업의 위험 신호로 읽혔다.
#   시작점(start-head.txt — start 가 처음 한 번만 쓴다)과 지금(작업 트리·스테이징·새 파일)이 다른 파일만 남긴다.
#   앞 작업의 파일을 이 작업이 다시 고쳤으면 남는다. 시작점을 모르거나 지금 이력에 없으면(rebase·amend) 줄이지 않는다.
#   위험 판정과 승격 기록에만 쓴다 — 태스크 문서·리뷰·관련 스위트의 목록은 줄이지 않는다.
_own_files() {  # <FID> <변경 파일 목록>
  local f="$BP_SPECOPS/$1/start-head.txt" sha own
  sha=$(head -1 "$f" 2>/dev/null) || sha=""
  case "$sha" in ''|*[!0-9a-f]*) printf '%s' "$2"; return 0 ;; esac
  git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || { printf '%s' "$2"; return 0; }
  own=$( { git -c core.quotePath=false diff "$sha" --name-only --no-renames \
    && git -c core.quotePath=false diff --cached "$sha" --name-only --no-renames \
    && git -c core.quotePath=false ls-files -o --exclude-standard; } 2>/dev/null ) || { printf '%s' "$2"; return 0; }
  [ -n "$own" ] || return 0
  printf '%s\n' "$2" | grep -xF -- "$own"
  return 0
}

# 변경 파일에서 "내용이 그대로인 이동" 을 뺀다(20261224) — 옮긴 파일의 경로가 새 위험 신호로 읽혀 풀 경로로 올라가던 것(하류 승격 17건 중 4건).
#   옮기기 전과 후의 폴더가 같은 위험 신호를 낼 때만 뺀다 — 위험한 폴더로 들어가거나 거기서 나오는 이동은 그대로 신호다.
#   위험 판정에만 쓴다. 태스크 문서·리뷰·관련 스위트가 보는 변경 파일 목록은 줄이지 않는다.
_without_pure_moves() {  # <변경 파일 목록>
  local ref base drop="" old new octx nctx seen="" key
  # shellcheck source=/dev/null
  . "$BP_ROOT/scripts/_internal/risk-profile.sh" 2>/dev/null || { printf '%s' "$1"; return 0; }
  ref=$(rp::base_ref); base=$(git merge-base "${ref:-HEAD}" HEAD 2>/dev/null) || { printf '%s' "$1"; return 0; }
  while IFS='	' read -r old new octx nctx; do
    [ -n "$new" ] || continue
    key="|$octx>$nctx"
    case "$seen" in
      *"$key=y|"*) ;;
      *"$key=n|"*) continue ;;
      *) if [ "$(_signals "" "" "$octx")" = "$(_signals "" "" "$nctx")" ]; then seen="$seen$key=y|"; else seen="$seen$key=n|"; continue; fi ;;
    esac
    drop="$drop$old
$new
"
  done <<EOF
$(printf '%s\n' "$1" | bash "$BP_ROOT/scripts/_internal/pure-moves.sh" "$base")
EOF
  [ -n "$drop" ] || { printf '%s' "$1"; return 0; }
  printf '%s\n' "$1" | grep -vxF -- "${drop%?}"
  return 0
}

# 관련 스위트 — 이 저장소가 스위트 매핑(scripts/tests/run-related.sh)을 가질 때만 변경 파일이 닿는 스위트를 고른다.
#   stdout: 스위트 경로(한 줄에 하나) · rc 0 = 골랐다 · 3 = 매핑이 없거나 고를 수 없다(사유 1줄을 stdout 에 — 호출자는 프로젝트의 테스트 명령 전체를 쓴다)
BP_RELATED="scripts/tests/run-related.sh"
_related_suites() {
  local files out
  [ -f "$BP_RELATED" ] && [ -f scripts/tests/run-all.sh ] || { echo "이 저장소에는 관련 스위트 매핑($BP_RELATED)이 없다"; return 3; }
  files=$(_changed_files) || { echo "변경 파일을 알 수 없다"; return 3; }
  [ -n "$files" ] || { echo "변경된 파일이 없다"; return 3; }
  out=$(printf '%s\n' "$files" | bash "$BP_RELATED" --list 2>&1) || { printf '%s\n' "$out" | tail -1; return 3; }
  [ -n "$out" ] || { echo "고른 스위트가 없다"; return 3; }
  printf '%s\n' "$out"
}

# 기본 브랜치를 합쳐 들어온 남의 계약 변경을 먼저 걷어 낸다(이 작업의 변경만 판정한다)
case "$ACTION" in approve|contract|plan|seal|done)
  case "${2:-}" in ''|*/*|*..*|-*) ;; *) ! command -v cd_sync >/dev/null 2>&1 || cd_sync "$BP_SPECOPS" "$2" ;; esac ;;
esac

case "$ACTION" in
  related)
    # 검증 1회에 쓸 명령을 제안한다(쓰지 않는다). 전체 스위트는 push 전 게이트와 PR 의 CI 가 맡는다 — 여기서 고르는 것은 그 앞의 빠른 확인이다.
    if out=$(_related_suites); then
      echo "RELATED: bash $BP_RELATED $(printf '%s\n' "$out" | paste -sd' ' -)"
    else
      echo "RELATED: none — $out (프로젝트의 테스트 명령 전체를 test_command 로 쓴다)"
    fi
    ;;

  route)
    # /start·/maintain·자연어 진입이 갈래를 고르는 한 곳. 판정은 _lane 그대로다(둘로 만들지 않는다). 쓰지 않는다.
    #   풀: --full · --step(단계별 확인은 풀 경로의 기능) · 위험 신호 · 진입 약속어가 든 인자 · .specops 없음(자연어 진입) · 판정 불가. 애매하면 풀.
    #   .specops 없음은 **자연어 진입**에서만 풀이다(20261205) — 슬래시 명령(`slash`)은 사용자가 이 저장소를 쓰겠다고 밝힌 것이라
    #   관할을 여는 것이 풀 경로와 같고 비용만 다르다(실측: 첫 `/start 계산기 CLI` 가 풀 경로 — 중앙 124분). 자연어 진입은 종전대로
    #   풀(메타 skill 이 /init-project 를 먼저 권한다 — 플러그인을 쓰지 않는 저장소가 말 한마디로 편입되지 않게).
    KIND="${2:-}"; RAW="${3:-}"; VIA="${4:-}"
    case "$KIND" in start|maintain) ;; *) _die "usage: $0 route <start|maintain> \"<인자 원문>\" [slash]" ;; esac
    case "$VIA" in ""|slash) ;; *) _die "넷째 인자는 slash(슬래시 명령 진입) 뿐이다" ;; esac
    opts=""; req=""
    set -f   # 요청 문장의 * ? 가 파일 이름으로 풀리지 않게
    for w in $(printf '%s' "$RAW" | tr '\n' ' '); do
      case "$w" in
        --full|--step|--no-split) opts="$opts $w" ;;
        *) req="${req:+$req }$w" ;;
      esac
    done
    set +f
    [ -n "$req" ] || _die "요청이 비었다 — 무엇을 만들거나 고칠지 먼저 묻는다"
    why=""
    case " $opts " in *" --full "*) why="--full 지정" ;; esac
    [ -n "$why" ] || case " $opts " in *" --step "*) why="--step 지정(단계별 확인은 풀 경로)" ;; esac
    [ -n "$why" ] || case "$RAW" in *'<!--'*) why="진입 약속어가 든 인자(일괄·공통부 등은 종전 경로)" ;; esac
    open=""
    if [ -z "$why" ] && [ ! -d "$SPECOPS" ]; then
      if [ "$VIA" = slash ]; then open=1
      else why="이 저장소에 $SPECOPS 가 없다(자연어 진입 — 관할은 /init-project 나 슬래시 명령이 연다)"; fi
    fi
    if [ -z "$why" ]; then
      out=$(_lane "$req" "" ""); rc=$?
      case "$rc" in
        0) ;;
        3) why="위험 신호($(_sig_ko "$(printf '%s\n' "$out" | sed -n '1s/^LANE: full //p')"))" ;;
        *) why="위험 신호 판정 불가" ;;
      esac
    fi
    # 끝나지 않은 /init-project 는 NOTICE 줄에 덧붙인다(20261224) — 갈래는 바꾸지 않는다.
    ini=""
    [ -z "$(SPECOPS_ROOT="$SPECOPS" bash "$BP_ROOT/scripts/_internal/init-resume-check.sh" 2>/dev/null)" ] \
      || ini=" ⚠️ /init-project 가 끝나지 않았다 — 먼저 마치려면 \`/init-project --enrich\`."
    if [ -n "$why" ]; then
      echo "ROUTE: full — $why"
      echo "NOTICE: 풀 경로로 진행 — $why.$ini"
    else
      soft=$(printf '%s\n' "${out:-}" | sed -n 's/^SIGNALS: //p')
      if [ -n "$soft" ]; then
        echo "ROUTE: basic — 위험 신호($(_sig_ko "$soft")): 계획·전문가 검토를 켠다"
        echo "NOTICE: 기본 경로로 진행 — 위험 신호($(_sig_ko "$soft"))가 있어 계획과 전문가 검토를 켠다. 풀 경로는 \`--full\`.$ini"
      else
        echo "ROUTE: basic — 위험 신호 없음"
        echo "NOTICE: 기본 경로로 진행 — 위험 신호 없음. 풀 경로는 \`--full\`.$ini"
      fi
      echo "KIND: $KIND"
      [ -z "$open" ] || echo "OPEN: $SPECOPS — 이 저장소에 아직 없다. 명시 진입이라 기본 경로가 관할을 연다(start 끝에 open 을 붙인다)"
      echo "PROCEDURE: $BP_ROOT/commands/basic.md"
    fi
    echo "ENTRY: $BP_ROOT/commands/$KIND.md"
    echo "OPTIONS:${opts:- (없음)}"
    echo "REQUEST: $req"
    # 시작 폴더가 저장소가 아니거나 하위 폴더면 미리 알린다(20261226) — 풀 경로는 모델이 .specops/<FID> 를 직접 만든다.
    if [ -z "${SPECOPS_ROOT:-}" ] && [ ! -e "$SPECOPS" ]; then
      top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
      if [ -z "$top" ]; then echo "START-DIR: git 저장소가 아니다($PWD) — 시작 전에 사용자에게 확인하고 \`git init\` 을 실행한다"
      elif [ "$top" -ef "${HOME:-/}" ] && ! [ "$PWD" -ef "$top" ]; then echo "START-DIR: 홈 폴더 저장소의 하위 폴더다($PWD) — 홈에 .specops 를 만들지 않는다. 이 폴더를 따로 \`git init\` 할지 사용자에게 묻는다"
      elif ! [ "$PWD" -ef "$top" ]; then echo "START-DIR: 하위 폴더다 — .specops 는 저장소 최상위($top)에 만든다. 최상위로 옮겨서 진행한다"; fi
    fi
    # 어느 브랜치에서 시작하는가 — 문제가 있을 때만 `BRANCH-START:` 줄이 나온다(20261226).
    bash "$BP_ROOT/scripts/_internal/branch-start.sh" check 2>/dev/null || true
    # devFSD 밖에서 고친 파일(자유작업 기록)이 있으면 따라잡기 방향을 덧붙인다 — 보여 주기만 한다(20261217).
    bash "$BP_ROOT/scripts/freework-ledger.sh" show 2>/dev/null || true
    ;;

  lane)
    [ -n "${2:-}" ] || _die "usage: $0 lane \"<요청 한 줄>\" [<FID>]"
    [ -z "${3:-}" ] || _fid_ok "$3"
    _lane "$2" "${3:-}" ""; exit $?
    ;;

  design-scope)
    n="${2:-}"; kind="${3:-}"
    case "$n" in ''|*[!0-9]*) _die "usage: $0 design-scope <화면 수> [new|flow]" ;; esac
    case "$kind" in ""|new|flow) ;; *) _die "둘째 인자는 new(새 화면) 또는 flow(흐름 변경)" ;; esac
    if [ -n "$kind" ] || [ "$n" -ge "$BASIC_SCREEN_APPROVAL_MIN" ]; then
      echo "DESIGN: approve — 화면 스펙·목업을 먼저 만들고 승인받는다 (/design-screen · /design-screens)"
    elif [ "$n" -ge 1 ]; then
      echo "DESIGN: update — 기존 화면 스펙(screens/<name>.md)의 해당 부분을 구현과 함께 갱신한다"
    else
      echo "DESIGN: none — 문구·스타일만 바뀐다(화면 설계 확인 없음)"
    fi
    # 설계 확인 범위와 별개 — 화면을 건드리는 작업이면 구현 품질 두 가지를 항상 알린다(하류 실측: 목업 클래스 생존율 8%·33%)
    echo "UI: 목업 CSS 이식을 구현 첫 일로(목업이 있는 화면) · 봉인 전 브라우저 점검 1회(ui-probe.cjs — commands/basic.md 5번·7번) · 절차: $BP_ROOT/skills/specifying-ko/basic-ui.md"
    ;;

  start)
    FID="${2:-}"; ARG="${3:-}"; MODE=""; OPEN=""
    [ -n "$FID" ] && [ -n "$ARG" ] || _die "usage: $0 start <FID> \"<요청 한 줄>\" [maintain] [open]"
    for a in "${4:-}" "${5:-}"; do
      case "$a" in "") ;; maintain) MODE=maintain ;; open) OPEN=1 ;; *) _die "넷째·다섯째 인자는 maintain(유지보수)·open(관할 열기) 뿐이다" ;; esac
    done
    _fid_ok "$FID"
    case "$ARG" in *$'\n'*) _die "요청은 한 줄이어야 한다" ;; esac
    # git 저장소가 아니면 브랜치를 딸 수 없다 — 파일을 만들기 전에 알린다(20261226).
    [ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = true ] \
      || _die "git 저장소가 아니다($PWD) — 사용자에게 확인한 뒤 이 폴더에서 \`git init\` 을 먼저 실행하고 다시 부른다(이미 있는 저장소의 작업이면 그 폴더에서 연다)"
    [ -z "$OPEN" ] || ! declare -F specops_open_enter >/dev/null || specops_open_enter || true   # 처음 여는 자리는 저장소 최상위다
    # 관할은 여는 쪽(/init-project · 슬래시 명령)만 연다 — 여기서 말없이 .specops 를 만들면 specops 를 쓰지 않는 저장소가 편입된다.
    #   open 은 route 가 슬래시 명시 진입에 낸 `OPEN:` 을 받은 것이다(20261205). 만드는 시점은 아래 mkdir — 풀 신호(rc 3)면 아무것도 만들지 않는다.
    [ -d "$SPECOPS" ] || [ -n "$OPEN" ] || _die "이 저장소에는 $SPECOPS 가 없다 — specops 관할이 아니다(/init-project 또는 슬래시 /start·/maintain 으로 시작한다)"
    [ ! -L "$SPECOPS" ] && [ ! -L "$SPECOPS/$FID" ] || _die "symlink 거부"
    [ ! -f "$SPECOPS/$FID/tasks.md" ] || _die "$FID 에는 이미 태스크 문서가 있다 — 다른 경로의 FID 는 다루지 않는다"
    lo=$(_lane "$ARG" "" ""); rc=$?
    printf '%s\n' "$lo"
    [ "$rc" = 0 ] || { _full_msg ""; exit 3; }
    soft=$(printf '%s\n' "$lo" | sed -n 's/^SIGNALS: //p')
    mkdir -p "$SPECOPS/$FID" || _die "FID 폴더를 만들 수 없다"
    # 기본 브랜치(main·master·origin/HEAD 가 가리키는 develop 등) 위거나 분리(detached) HEAD 면 작업 브랜치를 딴다(20261115 — base-branch.sh).
    # shellcheck source=/dev/null
    . "$BP_ROOT/scripts/_internal/base-branch.sh" || _die "base-branch.sh 를 읽을 수 없다"
    specops_prepare_branch_base
    if specops_on_default_branch; then
      bash "$BP_ROOT/scripts/git-branch-create.sh" "$FID" || _die "브랜치를 만들 수 없다"
    fi
    # 이미 spec 이 있는데 사본이 없는 FID(이 기능 이전에 시작) — 지금 뜨면 이미 고친 문서가 기준이 된다. 모른다고 둔다(CONTRACT: unknown).
    [ -f "$SPECOPS/$FID/spec.md" ] || cd_snapshot "$SPECOPS" "$FID" || _die "계약 문서 사본을 만들 수 없다"
    if [ ! -f "$SPECOPS/$FID/spec.md" ]; then
      # 시작점 — 봉인이 앞 작업의 커밋을 가려내는 기준(_own_files). 다시 시작할 때 쓰면 그 사이 커밋이 숨는다. 커밋이 없는 저장소는 두지 않는다.
      [ -e "$SPECOPS/$FID/start-head.txt" ] || ! _sh=$(git rev-parse --verify -q HEAD) || printf '%s\n' "$_sh" > "$SPECOPS/$FID/start-head.txt" || _die "시작점을 기록할 수 없다"
      # §FR — 이 작업이 완성하는 요구사항. 검증을 통과하면 요구사항 표에 완료로 적힌다(fr-done.sh).
      #   표가 있으면 자리표시로 두어 정하게 한다(approve 가 남은 자리표시를 거부한다) — 요청에 번호가 없다고 "없음" 으로 두면
      #   끝난 기능이 다시 대상이 되고, 요청에 나온 번호를 그대로 옮기면 언급만 한 FR 이 완료로 적힌다.
      #   유지보수 요청의 FR 번호는 고칠 대상이지 새로 완성하는 것이 아니라 옮기지 않는다.
      frs=""
      if [ "$MODE" != maintain ] && [ -f "$SPECOPS/memory/requirements.md" ]; then
        frs=$(printf '%s' "$ARG" | grep -oE 'FR-[0-9]+[A-Za-z]?' | sort -u | paste -sd, - | sed 's/,/, /g')
        frs="{{완성하는 FR 번호만 — 없으면 없음${frs:+ · 요청에 나온 번호 $frs}}}"
      fi
      sed "s|{{FID}}|$FID|g; s|{{FR}}|${frs:-없음}|g" "$BP_ROOT/templates/spec-basic.md" > "$SPECOPS/$FID/spec.md" || _die "spec 골격을 쓸 수 없다"
      if [ "$MODE" = maintain ]; then
        # 유지보수 — 분석 단계(analyzing-ko) 대신 spec 1장이 현재 동작과 "기존 동작 유지" 수용 기준(AC-R-1)을 받는다. approve 가 둘을 검사한다.
        awk '
          /^\*\*§기본\*\*/ { print; print "**§유형**: 유지보수"; next }
          /^### 범위 밖/ { print "### 현재 동작과 영향\n\n<!-- 고치는 파일·함수 · 그것을 부르는 곳 · 지금 통과하는 관련 테스트 · 깨질 수 있는 기존 동작. 코드를 읽고 3~6줄로 적는다. -->\n" }
          /^## 4\. / { print "### AC-R-1: {{유지할 기존 동작}}\n\n**우선순위**: must\n**Given** {{기존 전제}}\n**When** {{지금까지의 사용 방식}}\n**Then** {{지금과 같은 결과}}\n**검증 방법**: {{기존 테스트 명령}}\n" }
          { print }
        ' "$SPECOPS/$FID/spec.md" > "$SPECOPS/$FID/spec.md.tmp" && mv "$SPECOPS/$FID/spec.md.tmp" "$SPECOPS/$FID/spec.md" || _die "유지보수 골격을 쓸 수 없다"
      fi
    fi
    # 데이터 보존 수용 기준 — DB 스키마 신호가 걸리면 골격에 AC-R-2 를 넣는다(풀 경로가 스키마 변경에 요구하던 기준 — approve 가 검사한다).
    case " $soft " in *" db_schema "*|*" db_migration "*)
      if ! grep -q '^### AC-R-2' "$SPECOPS/$FID/spec.md"; then
        awk '/^## 4\. / { print "### AC-R-2: 데이터 보존 — {{지켜야 할 기존 데이터}}\n\n**우선순위**: must\n**Given** {{변경 전 데이터 상태(행 수·대표 값) — 기존 데이터가 없으면 그 근거}}\n**When** {{스키마 변경을 적용한다}}\n**Then** {{기존 데이터가 그대로 읽히고, 되돌리는 방법이 있다}}\n**검증 방법**: {{적용 전후 대조 명령 또는 테스트}}\n" } { print }' \
          "$SPECOPS/$FID/spec.md" > "$SPECOPS/$FID/spec.md.tmp" && mv "$SPECOPS/$FID/spec.md.tmp" "$SPECOPS/$FID/spec.md" || _die "AC-R-2 골격을 쓸 수 없다"
      fi ;;
    esac
    # 분석 문서 — 위험 신호가 걸린 유지보수만. spec 의 "현재 동작과 영향" 절(신호 없는 유지보수는 그 절로 충분하다)보다 먼저, 따로 쓴다.
    if [ "$MODE" = maintain ] && [ -n "$soft" ] && [ ! -f "$SPECOPS/$FID/analysis.md" ]; then
      {
        printf '# %s — 분석 (유지보수)\n\n' "$FID"
        printf '> 위험 신호(%s)가 걸린 유지보수라 spec 보다 먼저 쓴다. 코드를 읽고 사실만 적는다 — 추측은 "확인 못 함" 으로.\n\n' "$(_sig_ko "$soft")"
        printf '## 1. 현재 동작\n\n{{고치는 파일·함수가 지금 하는 일 — 파일:줄과 함께}}\n\n'
        printf '## 2. 영향 범위\n\n{{그것을 부르는 곳 · 같은 데이터·계약을 쓰는 곳 · 지금 통과하는 관련 테스트}}\n\n'
        printf '## 3. 깨질 수 있는 기존 동작\n\n{{이 변경으로 달라질 수 있는 기존 동작과, 그것을 지키는 방법(되돌리는 방법 포함)}}\n'
      } > "$SPECOPS/$FID/analysis.md" || _die "분석 문서 골격을 쓸 수 없다"
    fi
    # 자유작업 따라잡기에서 "이번 작업에 넣기" 를 고른 코드 맞추기 — FID 로 옮기고 spec 범위에 싣는다(4단계 · 20261217).
    #   받는 AC 칸을 자리표시로 두어 approve 의 자리표시 검사가 빠뜨림을 막는다.
    carry=$(bash "$BP_ROOT/scripts/freework-ledger.sh" carry "$FID" 2>/dev/null || true)
    if [ -n "$carry" ]; then
      printf '%s\n' "$carry"
      if ! grep -q '^### 자유작업에서 넘어온 일' "$SPECOPS/$FID/spec.md"; then
        items=$(printf '%s\n' "$carry" | sed -n 's/^CARRY: \(.*\)$/- \1 → 받는 AC: {{AC 번호}}/p')
        CARRY_ITEMS="$items" awk '
          BEGIN { items = ENVIRON["CARRY_ITEMS"] }   # -v 는 역슬래시를 풀어 요청 문장을 바꾼다
          !done && /^### 범위 밖/ { print "### 자유작업에서 넘어온 일\n\n<!-- devFSD 밖에서 바뀐 설계서·요구사항을 코드가 따라간다(자유작업 따라잡기의 \"이번 작업에 넣기\"). 범위에 넣고 받는 수용 기준을 적는다. -->\n" items "\n"; done = 1 }
          { print }
          END { if (!done) print "\n### 자유작업에서 넘어온 일\n\n" items }
        ' "$SPECOPS/$FID/spec.md" > "$SPECOPS/$FID/spec.md.tmp" && mv "$SPECOPS/$FID/spec.md.tmp" "$SPECOPS/$FID/spec.md" || _die "넘어온 일을 spec 에 쓸 수 없다"
      fi
    fi
    bash "$APPEND" "$FID" /basic 시작 "$ARG" "$ARG" >/dev/null || _die "진행 기록을 남길 수 없다"
    if [ -f "$SPECOPS/$FID/analysis.md" ]; then
      echo "ANALYSIS: doc $SPECOPS/$FID/analysis.md — spec 보다 먼저 채운다(승인은 spec 과 함께 받는다)"
    elif [ "$MODE" = maintain ]; then echo "ANALYSIS: section — spec 의 '현재 동작과 영향' 절로 쓴다"
    else echo "ANALYSIS: none"; fi
    echo "BASIC: STARTED $FID — $SPECOPS/$FID/spec.md 를 채우고 승인받는다"
    ;;

  approve)
    FID="${2:-}"; [ -n "$FID" ] || _die "usage: $0 approve <FID>"; _fid_ok "$FID"
    SPEC="$SPECOPS/$FID/spec.md"
    [ -f "$SPEC" ] || _die "spec.md 가 없다 — 먼저 start 를 실행한다"
    for sec in '목표' '범위' '수용 기준'; do
      grep -qE "^## .*${sec}" "$SPEC" || _die "spec.md 에 '## … ${sec}' 절이 없다"
    done
    _ph_left "$SPEC" && _die "spec.md 에 채우지 않은 자리표시({{…}})가 남아 있다(글자 그대로 적어야 하는 여는 중괄호 둘은 백틱으로 감싼다)"
    if grep -qE '^\*\*§유형\*\*:[[:space:]]*유지보수' "$SPEC"; then
      grep -qE '^### .*현재 동작' "$SPEC" || _die "유지보수 spec 에 '### 현재 동작과 영향' 절이 없다"
      grep -qE '^### AC-R-1' "$SPEC" || _die "유지보수 spec 에 기존 동작 유지 수용 기준(### AC-R-1)이 없다"
    fi
    if [ -f "$SPECOPS/$FID/analysis.md" ]; then
      _ph_left "$SPECOPS/$FID/analysis.md" && _die "analysis.md 에 채우지 않은 자리표시({{…}})가 남아 있다(글자 그대로 적어야 하는 여는 중괄호 둘은 백틱으로 감싼다) — 분석을 먼저 끝낸다"
      for sec in '현재 동작' '영향 범위' '깨질 수 있는'; do
        grep -qE "^## .*${sec}" "$SPECOPS/$FID/analysis.md" || _die "analysis.md 에 '## … ${sec}' 절이 없다"
      done
    fi
    lo=$(_lane "" "$FID" ""); rc=$?
    printf '%s\n' "$lo"
    [ "$rc" = 0 ] || { _full_msg "$FID"; exit 3; }
    soft=$(printf '%s\n' "$lo" | sed -n 's/^SIGNALS: //p')
    # DB 스키마를 바꾸는 작업은 데이터 보존 수용 기준(AC-R-2)이 있어야 한다 — 풀 경로의 check-regression-ac 가 스키마 변경에
    #   요구하던 것이다(통합 절차로 스키마 변경이 이 경로에 남으면서 빠졌다 — 20261114 점검).
    case " $soft " in *" db_schema "*|*" db_migration "*)
      grep -qE '^### AC-R-2' "$SPEC" || _die "DB 스키마 신호가 있는데 데이터 보존 수용 기준(### AC-R-2)이 없다 — spec 의 수용 기준 절에 '### AC-R-2: 데이터 보존 — <지켜야 할 기존 데이터>' 블록(우선순위 must · Given 변경 전 데이터 상태 · When 스키마 변경 적용 · Then 기존 데이터가 그대로 읽히고 되돌리는 방법이 있다 · 검증 방법)을 더한다(기존 데이터가 없으면 Given 에 그 근거를 적는다)" ;;
    esac
    # 계약 문서를 고쳤으면 무엇이 어떻게 바뀌는지가 승인받는 문서(spec)에 있어야 한다 — memory 만 고치면 사용자가 못 본다.
    ct=$(cd_changed "$SPECOPS" "$FID")
    [ -z "$ct" ] || grep -qE '^### .*바뀌는 계약' "$SPEC" || _die "계약 문서($ct)를 고쳤는데 spec 의 범위 절에 '### 바뀌는 계약' 이 없다 — 바꾼 엔드포인트·테이블과 지금 쓰는 호출자·기존 데이터에 주는 영향을 적고, basic-path.sh contract $FID 의 출력과 함께 승인받은 뒤 다시 실행한다"
    # 수용 기준 절을 acceptance-criteria.md 로 옮긴다 — 검증 러너와 스펙 리뷰어가 읽는 계약 파일이다(사용자가 보는 것은 spec 1장).
    {
      printf '# 수용 기준 — %s\n\n> `/basic` 경로: spec.md 의 수용 기준 절에서 도출했다(basic-path.sh approve). 고칠 때는 spec.md 를 고치고 approve 를 다시 실행한다.\n\n' "$FID"
      awk '/^## .*수용 기준/ { f = 1; next } f && /^## / { exit } f { print }' "$SPEC"
    } > "$SPECOPS/$FID/acceptance-criteria.md" || _die "acceptance-criteria.md 를 쓸 수 없다"
    out=$(bash "$BP_ROOT/scripts/_internal/check-ac-format.sh" "$FID" 2>&1); rc=$?
    [ "$rc" = 0 ] || { printf '%s\n' "$out" >&2; rm -f "$SPECOPS/$FID/acceptance-criteria.md"; _die "수용 기준 형식이 맞지 않다 — spec.md 의 수용 기준 절을 고친 뒤 다시 실행한다"; }
    # 유지보수면 회귀 수용 기준(AC-R-1)이 채워져 있어야 한다 — 풀 경로와 같은 검사기다.
    out=$(SPECOPS_ROOT="$SPECOPS" bash "$BP_ROOT/scripts/_internal/check-regression-ac.sh" "$FID" 2>&1); rc=$?
    [ "$rc" = 0 ] || { printf '%s\n' "$out" >&2; rm -f "$SPECOPS/$FID/acceptance-criteria.md"; _die "기존 동작 유지 수용 기준(AC-R-1)이 채워지지 않았다 — spec.md 를 고친 뒤 다시 실행한다"; }
    [ ! -f "$SPECOPS/$FID/analysis.md" ] || bash "$APPEND" "$FID" /analyze 완료 "analysis.md (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    cd_retire_reports "$SPECOPS" "$FID" || _die "옛 전문가 보고서를 옮길 수 없다"
    cd_keep "$SPECOPS" "$FID" approved || _die "계약 승인 기록을 쓸 수 없다"
    [ -z "$ct" ] || echo "CONTRACT: approved $ct"
    bash "$APPEND" "$FID" /approve 완료 "spec 1장 승인 (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    # 승인에 PR 생성까지가 들어 있다(commands/basic.md 4번 문구) — PR 단계의 판정기(scripts/pr-gate.sh)가 이 줄을 읽어 다시 묻지 않는다.
    #   다시 실행해도(spec 수정 뒤 재승인) 한 줄만 둔다.
    grep -qE '\[approval\] .*PR 생성 포함' "$SPECOPS/$FID/dev-decisions.md" 2>/dev/null \
      || SPECOPS_ROOT="$SPECOPS" bash "$BP_ROOT/scripts/dev-decision.sh" add "$FID" approval "spec 1장 승인 · PR 생성 포함" "/basic 승인 1회" >/dev/null \
      || _die "승인 기록을 남길 수 없다"
    ex=$(_experts_of "$soft")
    echo "EXPERTS: ${ex:-none}"
    echo "BASIC: APPROVED $FID — 다음: basic-path.sh plan $FID <태스크 수>"
    ;;

  contract)
    FID="${2:-}"; [ -n "$FID" ] || _die "usage: $0 contract <FID>"; _fid_ok "$FID"
    [ -d "$SPECOPS/$FID" ] || _die "$FID 폴더가 없다"
    if [ ! -f "$SPECOPS/$FID/contract-base/.taken" ]; then echo "CONTRACT: unknown — 시작할 때 뜬 사본이 없어 바뀐 것을 알 수 없다. 계약 문서를 고쳐야 하면 promote 로 풀 경로에 올린다"
    elif [ -z "$(cd_changed "$SPECOPS" "$FID")" ]; then echo "CONTRACT: none"
    else cd_show "$SPECOPS" "$FID"; fi
    ;;

  plan)
    # 승인 뒤·구현 전 — 켤 단계를 판정한다. 태스크 수는 주 세션이 spec 과 코드를 보고 센다(함께 변하는 파일 묶음 = 1태스크).
    #   계획: 태스크 2개 이상이거나 위험 신호가 있을 때(전문가는 계획 문서를 읽는다). 태스크 1개·신호 없음이면 건너뛴다(spec 의 수용 기준이 곧 계획이다).
    #   태스크가 상한 이상이면 rc 3 — 계획 리뷰·태스크별 구현자가 있는 풀 경로로 올린다.
    FID="${2:-}"; N="${3:-}"
    [ -n "$FID" ] || _die "usage: $0 plan <FID> <태스크 수>"; _fid_ok "$FID"
    # 0 으로 시작하는 수·네 자리 이상은 받지 않는다 — 큰 수는 `[ -ge ]` 가 오류(rc 2)를 내 상한 검사를 그냥 지나간다(코드 리뷰 실측).
    case "$N" in ''|*[!0-9]*|0*|????*) _die "태스크 수는 1~999 의 정수다: '${N}'" ;; esac
    D="$SPECOPS/$FID"
    [ -f "$D/acceptance-criteria.md" ] || _die "acceptance-criteria.md 가 없다 — start → approve 를 먼저 실행한다"
    lo=$(_lane "" "$FID" ""); rc=$?
    [ "$rc" = 0 ] || { printf '%s\n' "$lo"; _full_msg "$FID"; exit 3; }
    soft=$(printf '%s\n' "$lo" | sed -n 's/^SIGNALS: //p')
    if _unified && [ "$N" -ge "$BASIC_FULL_TASK_MIN" ]; then
      echo "PLAN: full — 태스크 ${N}개(상한 ${BASIC_FULL_TASK_MIN}개 이상)"
      echo "basic-path: 태스크가 ${N}개다 — 계획 리뷰와 태스크별 구현자가 있는 풀 경로 대상이다. basic-path.sh promote $FID \"태스크 ${N}개\" 로 풀 경로에 올린다(commands/basic.md 「풀 경로로 올리기」)." >&2
      exit 3
    fi
    ex=$(_experts_of "$soft")
    # 판정 기록 — seal 이 이 줄들로 "계획 때 없던 신호"와 "전문가 보고서 유무"를 본다(모델의 기억이 아니라 파일).
    printf 'tasks=%s\nsignals=%s\nexperts=%s\n' "$N" "$soft" "$ex" > "$D/steps.txt" || _die "판정 기록을 쓸 수 없다"
    # 다시 실행했을 때 — 손대지 않은 골격(자리표시가 남은 plan.md)은 새 수로 다시 만들고, 이미 채운 계획은 건드리지 않고 칸 수만 알린다.
    #   지우지 않고 plan.md.prev 로 옮긴다 — 절반쯤 채운 계획이나 `${{ … }}` 를 적은 계획을 잃지 않게(코드 리뷰).
    if [ -f "$D/plan.md" ] && _ph_left "$D/plan.md"; then
      mv -f "$D/plan.md" "$D/plan.md.prev" || _die "이전 계획을 옮길 수 없다"
      echo "PLAN-NOTE: 자리표시가 남은 이전 plan.md 를 plan.md.prev 로 옮겼다 — 적어 둔 내용이 있으면 거기서 가져온다"
    fi
    if [ -f "$D/plan.md" ]; then
      have=$(grep -cE '^### Task ' "$D/plan.md")
      [ "$have" = "$N" ] || echo "PLAN-NOTE: plan.md 의 태스크 칸은 ${have}개인데 ${N}개로 실행했다 — 계획을 직접 고쳐 맞춘다(채운 계획은 다시 만들지 않는다)"
    fi
    if [ "$N" -ge 2 ] || [ -n "$soft" ] || [ -f "$D/plan.md" ]; then
      if [ ! -f "$D/plan.md" ]; then
        {
          printf '# %s — plan (기본 경로)\n\n' "$FID"
          printf '> **결정만 적는다** — 파일·시그니처·테스트 단언. 함수 본문은 적지 않는다(시그니처와 테스트가 정하지 못하는 알고리즘만 예외). 기준은 spec.md 이고 이 문서는 그 구현 순서다. 이 문서가 구현할 코드보다 길면 코드를 대신 쓴 것이다.\n\n'
          printf '## 1. 파일 구조\n\n{{만들거나 고치는 파일과 각 파일의 책임 — 한 줄씩}}\n\n'
          printf '## 2. 태스크 (%s개)\n\n' "$N"
          i=1
          while [ "$i" -le "$N" ]; do
            printf '### Task %s: {{이름}}\n\n- 파일: {{경로}}\n- 인터페이스: {{시그니처 · 앞 태스크에서 받는 것 / 뒤 태스크에 주는 것}}\n- 테스트: {{테스트 이름과 단언(spec 의 값 그대로) · 실행 명령}}\n- 수용 기준: {{AC-n}}\n\n' "$i"
            i=$((i+1))
          done
          if [ -n "$soft" ]; then
            printf '## 3. 위험 신호 대응 (%s)\n\n{{걸린 신호마다 — 무엇을 바꾸는가 · 기존 데이터·호출자에 주는 영향 · 되돌리는 방법}}\n' "$(_sig_ko "$soft")"
          fi
        } > "$D/plan.md" || _die "계획 골격을 쓸 수 없다"
      fi
      bash "$APPEND" "$FID" /plan 진행 "계획 ${N}태스크 · 전문가 ${ex:-없음} (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
      echo "PLAN: yes $D/plan.md"
    else
      echo "PLAN: skip — 태스크 1개 · 위험 신호 없음(spec 의 수용 기준으로 구현한다)"
    fi
    echo "EXPERTS: ${ex:-none}"
    ;;

  review)
    # 진행 기록만 남긴다 — 관제판(hooks/progress-pane.tsx 의 BASIC_STAGES)이 이 줄로 구현·리뷰 단계를 표시한다. 판정·산출물은 없다.
    #   `/implement` 줄은 훅이 코드 변경 시각으로 읽는다(governance-lib.sh _verify_passed_in_progress) — 검증보다 앞에 남으므로 뜻이 맞다.
    FID="${2:-}"; [ -n "$FID" ] || _die "usage: $0 review <FID>"; _fid_ok "$FID"
    [ -f "$SPECOPS/$FID/acceptance-criteria.md" ] || _die "acceptance-criteria.md 가 없다 — start → approve 를 먼저 실행한다"
    [ ! -f "$SPECOPS/$FID/plan.md" ] || ! _ph_left "$SPECOPS/$FID/plan.md" || _die "plan.md 에 채우지 않은 자리표시({{…}})가 남아 있다(글자 그대로 적어야 하는 여는 중괄호 둘은 백틱으로 감싼다) — 계획을 끝내고 구현한 뒤 다시 실행한다"
    # 계획이 있었으면 여기서 끝났다고 남긴다 — 관제판이 계획 단계를 ✓ 로 바꾼다(없으면 그 단계는 보이지 않는다).
    [ ! -f "$SPECOPS/$FID/plan.md" ] || bash "$APPEND" "$FID" /plan 완료 "계획·전문가 반영 (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    bash "$APPEND" "$FID" /implement 완료 "주 세션 직접 구현 (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    bash "$APPEND" "$FID" /review 진행 "스펙·코드 리뷰 + 보안 스캔 (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    # 리뷰어가 볼 diff 기준 — 기본 브랜치와의 merge-base (20261114). 종전엔 리뷰어 프롬프트의 `<base>` 를 정의 없이 모델이
    #   정해 실행마다 달랐다. 기본 브랜치 후보: origin/HEAD → main → master. 못 찾으면 none(리뷰를 막지 않는다).
    _bp_base=""
    # shellcheck source=/dev/null
    . "$BP_ROOT/scripts/_internal/base-branch.sh" 2>/dev/null || true
    for _bp_b in "$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)" main master "$(specops_default_branch 2>/dev/null || true)"; do
      [ -n "$_bp_b" ] || continue
      git rev-parse --verify -q "${_bp_b}^{commit}" >/dev/null 2>&1 || continue
      _bp_base=$(git merge-base HEAD "$_bp_b" 2>/dev/null) && [ -n "$_bp_base" ] && break
      _bp_base=""
    done
    if [ -n "$_bp_base" ]; then echo "BASE: $_bp_base"; else echo "BASE: none — 기본 브랜치(origin/HEAD·main·master)를 찾지 못했다 · git diff HEAD 로 작업 트리 변경만 본다"; fi
    echo "BASIC: REVIEWING $FID"
    ;;

  seal)
    FID="${2:-}"; ARG="${3:-}"
    [ -n "$FID" ] && [ -n "$ARG" ] || _die "usage: $0 seal <FID> \"<test_command>\""
    _fid_ok "$FID"
    D="$SPECOPS/$FID"
    [ -f "$D/spec.md" ] && [ -f "$D/acceptance-criteria.md" ] || _die "spec.md·acceptance-criteria.md 가 없다 — start → approve 를 먼저 실행한다"
    case "$ARG" in *'"'*|*'\'*|*$'\n'*) _die "test_command 에 따옴표·역슬래시·줄바꿈을 쓸 수 없다" ;; esac
    files=$(_changed_files) || _die "변경 파일을 알 수 없다"
    [ -n "$files" ] || _die "변경된 파일이 없다"
    case "$files" in *'"'*|*'\'*) _die "따옴표·역슬래시가 든 파일 이름은 다룰 수 없다" ;; esac
    own=$(_own_files "$FID" "$files")
    lo=$(_lane "" "$FID" "$own"); rc=$?
    printf '%s\n' "$lo"
    [ "$own" = "$files" ] || echo "EARLIER: 이 작업을 시작하기 전에 커밋된 파일 $(( $(printf '%s\n' "$files" | grep -c .) - $(printf '%s\n' "$own" | grep -c .) ))개는 위험 판정에서 뺐다"
    [ "$rc" = 0 ] || { _full_msg "$FID"; exit 3; }
    if _unified; then
      # 통합 절차의 안전망 둘 — ① 계획 때 없던 위험 신호가 바뀐 파일에서 나왔으면 그 신호의 전문가 검토 없이 구현된 것이다 → 풀 경로로.
      #   ② 켜기로 한 전문가의 보고서가 없으면 그 단계를 건너뛴 것이다 → 받지 않는다.
      [ -f "$D/steps.txt" ] || _die "판정 기록(steps.txt)이 없다 — 승인 뒤 basic-path.sh plan $FID <태스크 수> 를 실행하지 않았다"
      # 승인 화면에 없던 계약 변경은 받지 않는다. 승인받은 계약을 전문가 지적으로 더 고친 것은 막지 않고 기록한다(끝 보고·PR 에 실린다).
      ct=$(cd_unapproved "$SPECOPS" "$FID")
      [ -z "$ct" ] || _die "승인받지 않은 계약 변경이 있다(${ct% }) — spec 의 '### 바뀌는 계약' 을 고치고 basic-path.sh contract $FID 의 출력을 보여 승인받은 뒤 approve → plan 을 다시 실행한다(commands/basic.md 「계약 문서를 고칠 때」)"
      ct=$(cd_revised "$SPECOPS" "$FID"); ct="${ct% }"
      if [ -n "$ct" ] && ! grep -qF "승인 뒤 계약 문서를 더 고쳤다: $ct" "$D/dev-decisions.md" 2>/dev/null; then
        SPECOPS_ROOT="$SPECOPS" bash "$BP_ROOT/scripts/dev-decision.sh" add "$FID" assumed "승인 뒤 계약 문서를 더 고쳤다: $ct" "승인 화면에서 본 계약과 다르다 — basic-path.sh contract $FID 로 지금 내용을 본다" >/dev/null || _die "계약 변경 기록을 남길 수 없다"
        echo "CONTRACT: revised $ct — 끝 보고와 PR 에 싣는다"
      fi
      seen=$(sed -n 's/^signals=//p' "$D/steps.txt" | head -1)
      # db_schema(spec 낱말·스키마 경로)와 db_migration(마이그레이션 경로)은 같은 DB 위험·같은 전문가다 — 하나를 검토했으면 다른 하나는 새 신호가 아니다.
      case " $seen " in *" db_schema "*|*" db_migration "*) seen="$seen db_schema db_migration" ;; esac
      _new_signals() { local w out=""; for w in $(printf '%s\n' "$lo" | sed -n 's/^SIGNALS: //p'); do case " $seen " in *" $w "*) ;; *) out="${out:+$out }$w" ;; esac; done; printf '%s' "$out"; }
      new=$(_new_signals)
      if [ -n "$new" ]; then
        rest=$(_without_pure_moves "$own")
        if [ "$rest" != "$own" ]; then
          lo=$(_lane "" "$FID" "$rest"); new=$(_new_signals)
          [ -n "$new" ] || echo "MOVED: 내용이 그대로인 이동 $(( ($(printf '%s\n' "$own" | grep -c .) - $(printf '%s\n' "$rest" | grep -c .)) / 2 ))개는 새 위험 신호로 보지 않았다"
        fi
      fi
      if [ -n "$new" ]; then
        echo "basic-path: 계획 때 없던 위험 신호가 바뀐 파일에서 나왔다($(_sig_ko "$new")) — 그 검토 없이 구현됐다. basic-path.sh promote $FID \"<사유>\" 로 풀 경로에 올린다." >&2
        exit 3
      fi
      # 켤 전문가는 기록(steps.txt)이 아니라 **지금 spec 의 신호에서 다시 구한다** — 기록을 고치거나 비워도 빠지지 않는다.
      for a in $(_experts_of "$(printf '%s\n' "$lo" | sed -n 's/^SIGNALS: //p')") $(sed -n 's/^experts=//p' "$D/steps.txt" | head -1); do
        case "$a" in
          devfsd:db-designer-ko) r=db ;; devfsd:api-designer-ko) r=api ;; devfsd:arch-designer-ko) r=arch ;; devfsd:security-designer-ko) r=security ;; *) r="" ;;
        esac
        [ -n "$r" ] || continue
        [ -s "$D/experts/$r.md" ] || _die "전문가 보고서가 없다: experts/$r.md — $a 를 호출해 계획을 검토받은 뒤 다시 실행한다(commands/basic.md 4-1번)"
        grep -qE '^## .*반영' "$D/experts/$r.md" || _die "experts/$r.md 에 '## 반영' 절이 없다 — 지적마다 반영·기각을 1줄씩 적은 뒤 다시 실행한다"
        # 제목만으로는 통과시키지 않는다(20261115) — 전문가 산출 틀에 `## 반영 (메인 planning 이 채운다)` 가 이미 있어 종전 검사는 항상 통과했다.
        #   반영 절의 항목 줄(`- …`)이 하나 이상이고, 틀 그대로인 줄(`<지적 N>` 자리표시 · `반영(…) | 기각(…)` 둘 다 남음)이 없어야 한다.
        _rf=$(awk '/^## .*반영/ { f = 1; next } f && /^## / { f = 0 } f && /^[[:space:]]*[-*] / { n++; if ($0 ~ /^[[:space:]]*[-*] <[^>]*>/ || ($0 ~ /반영\(/ && $0 ~ /\| *기각\(/)) u++ } END { printf "%d %d", n + 0, u + 0 }' "$D/experts/$r.md")
        [ "${_rf%% *}" -gt 0 ] || _die "experts/$r.md 의 반영 절이 비어 있다 — 지적마다 반영·기각을 1줄씩 적는다(지적이 없었으면 '- 지적 없음')"
        [ "${_rf##* }" -eq 0 ] || _die "experts/$r.md 의 반영 절에 반영·기각을 고르지 않은 줄이 ${_rf##* }개 있다 — 틀의 자리표시를 실제 결정으로 바꾼다"
      done
      # 채우지 않은 계획으로는 봉인하지 않는다 — review 를 건너뛰면 그 검사를 지나칠 수 있었다(20261114 주행 실측).
      [ ! -f "$D/plan.md" ] || ! _ph_left "$D/plan.md" || _die "plan.md 에 채우지 않은 자리표시({{…}})가 남아 있다(글자 그대로 적어야 하는 여는 중괄호 둘은 백틱으로 감싼다) — 계획을 끝낸 뒤 다시 실행한다"
      # 계획의 태스크 칸 수가 상한 이상이면 풀 경로다 — plan 에 작은 수를 주고 계획에 태스크를 더 적는 길을 막는다.
      if [ -f "$D/plan.md" ]; then
        tn=$(grep -cE '^### Task ' "$D/plan.md")
        if [ "${tn:-0}" -ge "$BASIC_FULL_TASK_MIN" ]; then
          echo "basic-path: plan.md 의 태스크가 ${tn}개다(상한 ${BASIC_FULL_TASK_MIN}개 이상) — basic-path.sh promote $FID \"태스크 ${tn}개\" 로 풀 경로에 올린다." >&2
          exit 3
        fi
      fi
    fi
    # 관련 스위트 명령으로 봉인하면 **지금 변경 파일**이 닿는 스위트를 빠짐없이 담아야 한다 — related 뒤에 코드를 더 고쳤거나
    #   스위트를 손으로 뺀 명령은 받지 않는다(고를 수 없는 변경이면 전체 테스트 명령으로 봉인한다).
    case "$ARG" in
      "bash $BP_RELATED "*)
        need=$(_related_suites) || _die "관련 스위트를 고를 수 없는 변경이다($need) — 프로젝트의 테스트 명령 전체로 봉인한다"
        for s in $need; do
          case " ${ARG#"bash $BP_RELATED "} " in *" $s "*) ;; *) _die "test_command 에 관련 스위트가 빠졌다: $s — basic-path.sh related 를 다시 실행한다" ;; esac
        done ;;
      *run-related.sh*) _die "관련 스위트 명령은 'bash $BP_RELATED <스위트…>' 형태만 받는다(basic-path.sh related 의 답 그대로)" ;;
    esac
    # 검증 러너가 받지 않는 명령으로 봉인하면 검증에서야 `VERIFY: PARTIAL — whitelist 미통과` 로 걸린다(20261112 실측: related 의 `none — …` 안내문).
    _runner_accepts "$ARG"; rc=$?
    [ "$rc" != 2 ] || _die "검증 러너의 허용 형식을 읽을 수 없다(run-verification.sh)"
    [ "$rc" = 0 ] || _die "test_command 를 검증 러너가 받지 않는다: '$ARG' — 실행할 테스트 명령을 준다(bash scripts|tests/….sh · pytest · npm|pnpm|yarn test · go test · cargo test · mvn|./mvnw test|verify · gradle|./gradlew test|check · dotnet test · npx <bin>). related 가 none 이면 프로젝트의 테스트 명령 전체를 쓴다."
    [ -f "$D/reviews/T1-B-report.md" ] && [ -f "$D/reviews/T1-C-report.md" ] \
      || { echo "basic-path: 리뷰 보고서가 없다 — spec-reviewer-ko·code-reviewer-ko 를 tid=T1 로 호출한 뒤 다시 실행한다" >&2; exit 4; }
    # B 보고서의 종합 판정을 읽는다 (20261114). 저장 훅이 T1-B-feedback.md 를 만드는 것은 판정이 NEEDS_FIX 일 때뿐인데, 훅이 안 돈 실행
    #   (부모 fallback 저장)에서는 그 파일이 없어 NEEDS_FIX 도 아래 감사 행에 "B PASS" 로 적혔다 — 감사(check-review-audit)도 feedback 유무만
    #   보므로 위장이 통과했다. 보고서 `## 종합 판정` 절의 고정 판정 줄(agents/spec-reviewer-ko.md — `판정: PASS|NEEDS_FIX`, 줄 전체 일치)이
    #   NEEDS_FIX 인데 feedback 이 없으면 봉인하지 않는다. 판정 줄이 없는 보고서(이전 형식)는 종전대로 feedback 유무로 본다(하위 호환).
    _bv=$(awk '/^## 종합 판정/ { f = 1; next } f && /^## / { exit } f && /^판정: (PASS|NEEDS_FIX)$/ { print $2; exit }' "$D/reviews/T1-B-report.md" 2>/dev/null)
    if [ "$_bv" = NEEDS_FIX ] && [ ! -f "$D/reviews/T1-B-feedback.md" ]; then
      echo "basic-path: B 보고서의 종합 판정이 NEEDS_FIX 인데 reviews/T1-B-feedback.md 가 없다 — 저장 훅이 돌지 않았다. 보고서 전문을 reviews/T1-B-feedback.md 로 저장하고 지적을 처리한(6번 지적 처리) 뒤 다시 실행한다" >&2; exit 4
    fi
    acs=$(grep -oE '^#{2,3} AC-[A-Za-z0-9-]+' "$D/acceptance-criteria.md" | sed -E 's/^#+ //' | sort -u | paste -sd, - | sed 's/,/, /g')
    {
      printf '# tasks — %s (/basic)\n\n' "$FID"
      printf '> `/basic` 경로가 만든 1-태스크 문서다. 주 세션이 직접 구현했다 — plan·분해·구현자 dispatch 가 없다.\n\n'
      printf '### Task 1: 구현 (주 세션)\n\n## 의존 그래프\n\n```yaml\nreview_mode: end-loaded\ntasks:\n  - id: T1\n    depends_on: []\n    inputs: []\n    outputs:\n'
      printf '%s\n' "$files" | while IFS= read -r f; do [ -n "$f" ] && printf '      - "%s"\n' "$f"; done
      printf '    ac: [%s]\n    test_command: "%s"\n```\n' "$acs" "$ARG"
    } > "$D/tasks.md" || _die "태스크 문서를 쓸 수 없다"
    # 리뷰 감사 행 — check-review-audit.sh 가 reviews 파일마다 dispatch-log 행을 요구한다(병렬 쌍의 사후 대조 포함).
    LOG="$D/dispatch-log.md"
    [ -f "$LOG" ] || printf '# dispatch-log — %s (/basic)\n\n| # | 시각 | Phase | agent | 결과 | 비고 |\n|---|---|---|---|---|---|\n' "$FID" > "$LOG"
    ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    if ! grep -q 'BC-PAR-CHECK:T1' "$LOG"; then
      if [ -f "$D/reviews/T1-B-feedback.md" ]; then par="C 폐기(B FAIL) — 지적은 주 세션이 고쳤다"; else par="B PASS"; fi
      {
        printf '| - | %s | B:T1 | spec-reviewer-ko | 기록 | reviews/T1-B-report.md |\n' "$ts"
        printf '| - | %s | C:T1 | code-reviewer-ko | 기록 | reviews/T1-C-report.md |\n' "$ts"
        printf '| - | %s | BC-PAR-CHECK:T1 | - | %s | reviews/T1-B-report.md · reviews/T1-C-report.md |\n' "$ts" "$par"
        for fb in T1-B-feedback.md T1-C-feedback.md; do
          [ -f "$D/reviews/$fb" ] && printf '| - | %s | REVIEW-FIX:T1 | 주 세션 | FIXED | reviews/%s |\n' "$ts" "$fb"
        done
      } >> "$LOG"
    fi
    bash "$APPEND" "$FID" /review 완료 "리뷰 반영·봉인 (/basic)" >/dev/null || _die "진행 기록을 남길 수 없다"
    cd_keep "$SPECOPS" "$FID" sealed || _die "계약 봉인 기록을 쓸 수 없다"
    echo "BASIC: SEALED $FID — 이제 run-verification.sh $FID 를 실행한다(봉인 뒤 코드를 고치면 다시 seal)"
    ;;

  promote)
    # 기본 경로 → 풀 경로. 만든 것을 버리지 않는다: spec 1장·리뷰 보고서·1-태스크 문서를 basic-draft/ 로 보존하고(풀 경로의
    #   리뷰 감사·분해가 기본 경로 산출물을 자기 것으로 읽지 않게 자리에서 뺀다), 코드 변경은 작업 트리에 그대로 둔다.
    #   이어 가는 절차는 skills/specifying-ko/basic-promote.md — 여기서는 기계 절차와 안내만 한다.
    FID="${2:-}"; ARG="${3:-}"
    [ -n "$FID" ] && [ -n "$ARG" ] || _die "usage: $0 promote <FID> \"<사유>\""
    _fid_ok "$FID"
    case "$ARG" in *$'\n'*) _die "사유는 한 줄이어야 한다" ;; esac
    D="$SPECOPS/$FID"; DR="$D/basic-draft"
    [ ! -L "$SPECOPS" ] && [ ! -L "$D" ] && [ ! -L "$DR" ] || _die "symlink 거부"
    [ -f "$D/spec.md" ] || _die "spec.md 가 없다 — 올릴 것이 없다(풀 경로로 바로 진입한다)"
    if [ ! -f "$DR/promoted.md" ]; then
      grep -q '^\*\*§기본\*\*' "$D/spec.md" || _die "$FID 는 기본 경로의 FID 가 아니다"
      [ ! -f "$D/tasks.md" ] || grep -q '(/basic)' "$D/tasks.md" || _die "$FID 의 태스크 문서는 기본 경로 것이 아니다 — 다루지 않는다"
      files=$(_changed_files) || files=""
      files=$(_own_files "$FID" "$files")
      stage=spec; [ -z "$files" ] || stage=code
      kind=new; ! grep -qE '^\*\*§유형\*\*:[[:space:]]*유지보수' "$D/spec.md" || kind=maintain
      sig=$(_lane "" "$FID" "$files" | head -1); sig="${sig#LANE: }"
      mkdir -p "$DR" || _die "보존 폴더를 만들 수 없다"
      cp "$D/spec.md" "$DR/spec.md" || _die "spec 을 보존할 수 없다"
      [ ! -f "$D/acceptance-criteria.md" ] || cp "$D/acceptance-criteria.md" "$DR/acceptance-criteria.md"
      for f in tasks.md dispatch-log.md reviews plan.md steps.txt experts analysis.md; do
        [ ! -e "$D/$f" ] || mv "$D/$f" "$DR/$f" || _die "$f 를 보존 폴더로 옮길 수 없다"
      done
      {
        printf '# 기본 경로 → 풀 경로 승격 — %s\n\n' "$FID"
        printf -- '- 사유: %s\n- 판정: %s\n- 단계: %s\n- 종류: %s\n- 시각: %s\n\n' "$ARG" "$sig" "$stage" "$kind" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf '## 이미 쓴 코드 (작업 트리 — 커밋하지 않았다)\n\n'
        if [ -n "$files" ]; then printf '%s\n' "$files" | sed 's/^/- /'; else printf '없음\n'; fi
      } > "$DR/promoted.md" || _die "승격 기록을 쓸 수 없다"
      # 진행 기록의 `/full 승격` 줄 — 관제판이 이 FID 를 풀 경로 단계로 바꿔 표시한다(hooks/progress-pane.tsx).
      bash "$APPEND" "$FID" /full 승격 "$ARG — 기본 경로에서 올림" >/dev/null || _die "진행 기록을 남길 수 없다"
    fi
    stage=$(sed -n 's/^- 단계: //p' "$DR/promoted.md" | head -1); kind=$(sed -n 's/^- 종류: //p' "$DR/promoted.md" | head -1)
    echo "BASIC: PROMOTED $FID stage=$stage kind=$kind"
    echo "NOTICE: $(sed -n 's/^- 사유: //p' "$DR/promoted.md" | head -1) — 풀 경로로 올림."
    if [ "$kind" = maintain ]; then echo "NEXT: devfsd:analyzing-ko"; echo "ARGS: <!-- entry: maintain -->"; else echo "NEXT: devfsd:specifying-ko"; fi
    echo "ARGS: <!-- promoted-from-basic: $FID -->"
    # 구현 뒤(stage=code) 승격도 세션 분리를 끄지 않는다(20261221) — 자식 세션은 같은 작업 트리에서 돌아 커밋되지 않은 코드를
    #   그대로 본다. 종전엔 여기서 끄는 바람에 12월 하류 풀 경로 13건 중 10건이 계획~PR 을 전부 큰 주 세션에서 돌았다.
    echo "ARGS: <원래 요청 한 줄>"
    echo "PROCEDURE: $BP_ROOT/skills/specifying-ko/basic-promote.md"
    ;;

  done)
    FID="${2:-}"; ARG="${3:-}"
    [ -n "$FID" ] && [ -n "$ARG" ] || _die "usage: $0 done <FID> \"<한 줄 요약>\""
    _fid_ok "$FID"
    [ -d "$SPECOPS/$FID" ] || _die "$FID 폴더가 없다"
    ct=$(cd_unapproved "$SPECOPS" "$FID")
    [ -z "$ct" ] || _die "승인받지 않은 계약 변경이 있다(${ct% }) — 승인(approve)·봉인(seal)을 거친 뒤 마무리한다"
    ct=$(cd_after_seal "$SPECOPS" "$FID")
    [ -z "$ct" ] || _die "봉인 뒤 계약 문서가 바뀌었다(${ct% }) — seal 과 run-verification.sh 를 다시 실행한 뒤 마무리한다"
    bash "$APPEND" "$FID" /lifecycle DONE "/basic — $ARG" >/dev/null || _die "진행 기록을 남길 수 없다"
    echo "BASIC: DONE $FID"
    # 이 작업이 고친 계약 문서도 같은 커밋에 넣는다 — 코드만 커밋하면 설계서가 뒤처진다.
    set --; for f in $(cd_changed "$SPECOPS" "$FID"); do set -- "$@" "memory/$f"; done
    bash "$BP_ROOT/scripts/_internal/progress-stage.sh" "$@"
    ;;

  *) _die "usage: $0 {route <start|maintain> \"<인자>\" | promote <FID> \"<사유>\" | related | lane \"<요청>\" [<FID>] | start <FID> \"<요청>\" | approve <FID> | contract <FID> | plan <FID> <태스크 수> | review <FID> | seal <FID> \"<test_command>\" | design-scope <화면 수> [new|flow] | done <FID> \"<요약>\"}" ;;
esac
