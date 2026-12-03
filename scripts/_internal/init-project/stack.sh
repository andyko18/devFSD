#!/usr/bin/env bash
# library-only — lib.sh 가 input.sh 뒤에 함께 올린다
# 스택 프로필 (20261203) — "무엇을 만드나 → 프론트엔드(플랫폼·방식·스택) → 백엔드 → DB → 인증·배포" 를 답변 파일의 키로 받는다.
#
# 왜: 스택을 구조적으로 묻는 곳이 없어 부트스트랩 직후 project-context §2 가 전부 미확정이었고(풀스택 산출물의 빈칸 260개),
#   프론트·백엔드·DB·인증·배포가 사전 인터뷰 5문항과 보강 단계의 `가정:` 에 맡겨졌다.
# 계약:
#   - 키는 전부 **선택**이다. 없거나 비었거나 `later` 면 "아직 정하지 않음" — 자리표시자를 그대로 둔다(값을 지어 넣지 않는다).
#   - stdin 모드에서는 묻지 않는다(질문 수가 바뀌면 순서대로 넣은 답이 밀린다). 답변 파일 모드 전용이다.
#   - 쓰는 곳은 **아직 자리표시자인 칸**뿐이다 — 보존한 파일의 손으로 채운 값은 건드리지 않는다.
#   - `kind` 가 없고 `scope` 가 있으면 종류를 scope 에서 계산한다(`_stack_kind`). 둘이 어긋나면 preflight 가 알린다.
# shellcheck shell=bash

# shellcheck disable=SC2034  # input.sh 의 _answer_keys 가 읽는다
STACK_KEYS="scope frontend.platform frontend.web.type frontend.web.stack frontend.mobile.type frontend.mobile.os frontend.mobile.stack frontend.mobile.ios frontend.mobile.android frontend.desktop.type frontend.desktop.stack backend.lang backend.framework backend.build db.engine db.extra auth deploy test.command"

# 키의 값 — 없음·빈 값·`later`(대소문자 무관)·`나중에` 는 빈 문자열. 표 칸에 들어가므로 `|` 는 `/` 로, 백틱은 지운다.
_stack_get() {
  local v
  v=$(_ans_get "$1" 2>/dev/null) || v=""
  case "$v" in ''|later|LATER|Later|나중에) printf ''; return 0 ;; esac
  v=${v//|//}; v=${v//\`/}
  printf '%s' "$v"
}

# DB 답 — `y`(쓴다) · `n`(안 쓴다) · 빈 값(정하지 않음). `db.engine` 과 옛 키 `db` 를 한 뜻으로 읽는다:
#   엔진을 적었으면 쓴다(엔진이 `없음`·`none` 이면 안 쓴다), 엔진이 없으면 `db` 를 따른다.
_stack_db() {
  local e d
  e=$(_stack_get db.engine)
  case "$e" in 없음|none|None|NONE|no|No|NO) printf 'n'; return 0 ;; esac
  [ -z "$e" ] || { printf 'y'; return 0; }
  d=$(_ans_get db 2>/dev/null) || d=""
  case "$d" in y|Y) printf 'y' ;; n|N) printf 'n' ;; esac
}

# 플랫폼 목록에 그 이름이 있는가 (콤마·공백 구분)
_stack_has_platform() {
  local p
  p=$(_stack_get frontend.platform | tr ', ' '\n\n' | grep -xF -- "$1" | head -1)
  [ -n "$p" ]
}

# scope → 종류 번호. 프론트엔드만: 모바일뿐이면 5, 그 밖(웹·데스크톱·섞임)은 1. scope 가 없으면 빈 값.
_stack_kind() {
  local scope plats
  scope=$(_stack_get scope)
  case "$scope" in
    backend)   printf '2' ;;
    cli)       printf '3' ;;
    fullstack) printf '4' ;;
    other)     printf '6' ;;
    frontend)
      plats=$(_stack_get frontend.platform | tr ', ' '\n\n' | grep -v '^$' | sort -u | tr '\n' ' ')
      [ "$plats" = "mobile " ] && printf '5' || printf '1' ;;
    *) printf '' ;;
  esac
}

# 선택 키의 값 검사 — 값이 있을 때만 본다. $1=키 $2=허용 ERE $3=허용 설명
_stack_check() {
  local v
  v=$(_stack_get "$1")
  [ -n "$v" ] || return 0
  printf '%s' "$v" | grep -qxE -- "$2" && return 0
  PF_ERRS="${PF_ERRS}  - 잘못된 값: $1=${v} (허용: $3 · 정하지 않았으면 later)
"
}

# preflight — 형식만 본다(빠짐은 오류가 아니다). $1=답변 파일의 kind(없으면 빈 값)
_stack_preflight() {
  local kind="$1" want p
  _stack_check scope 'frontend|backend|fullstack|cli|other' "frontend · backend · fullstack · cli · other"
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in web|mobile|desktop) ;; *)
      PF_ERRS="${PF_ERRS}  - 잘못된 값: frontend.platform 의 '${p}' (허용: web · mobile · desktop — 여러 개는 콤마)
" ;;
    esac
  done <<EOF
$(_stack_get frontend.platform | tr ', ' '\n\n')
EOF
  _stack_check frontend.web.type 'spa|ssr|static' "spa · ssr · static"
  _stack_check frontend.mobile.type 'cross|native|webview' "cross · native · webview"
  _stack_check frontend.mobile.os 'ios|android|both' "ios · android · both"
  _stack_check frontend.desktop.type 'web|native' "web · native"
  # 엔진을 적어 놓고 `db=n` 이면 컨텍스트에는 엔진이, 산출물에는 테이블 설계서 없음이 남는다 — 쓰기 전에 알린다.
  case "$(_stack_db):$(_ans_get db 2>/dev/null || true)" in
    y:n|y:N) PF_ERRS="${PF_ERRS}  - 어긋남: db.engine=$(_stack_get db.engine) 인데 db=n — DB 를 쓰면 db=y(또는 db 줄 삭제), 안 쓰면 db.engine 을 비우세요
" ;;
    n:y|n:Y) PF_ERRS="${PF_ERRS}  - 어긋남: db.engine=$(_stack_get db.engine) 인데 db=y — 하나로 맞추세요
" ;;
  esac
  want=$(_stack_kind)
  if [ -n "$kind" ] && [ -n "$want" ] && [ "$kind" != "$want" ]; then
    # 프론트엔드만은 1·5 둘 다 받는다(웹+모바일을 함께 고른 프로젝트를 모바일로 적는 경우).
    case "$(_stack_get scope):$kind" in frontend:1|frontend:5) ;; *)
      PF_ERRS="${PF_ERRS}  - 어긋남: kind=${kind} 인데 scope=$(_stack_get scope) (종류 ${want}) — 하나만 적거나 맞추세요
" ;;
    esac
  fi
}

_stack_label() {
  case "$1" in
    spa) printf 'SPA' ;; ssr) printf 'SSR' ;; static) printf '정적 사이트' ;;
    cross) printf '크로스플랫폼' ;; native) printf '네이티브' ;; webview) printf '웹뷰 하이브리드' ;;
    web) printf '웹 기술 기반' ;;
    *) printf '%s' "$1" ;;
  esac
}

# "스택 (방식)" 꼴 — 한쪽만 있으면 그것만
_stack_join() {  # $1=스택 $2=방식 라벨
  if [ -n "$1" ] && [ -n "$2" ]; then printf '%s (%s)' "$1" "$2"
  else printf '%s%s' "$1" "$2"; fi
}

# 프론트 한 줄 — 고른 플랫폼마다 "웹: React (SPA)" 를 ` · ` 로 잇는다. 정한 것이 없으면 빈 값.
_stack_front_line() {
  local out="" part type stack ios android
  if _stack_has_platform web; then
    part=$(_stack_join "$(_stack_get frontend.web.stack)" "$(_stack_label "$(_stack_get frontend.web.type)")")
    out="웹${part:+: ${part}}"
  fi
  if _stack_has_platform mobile; then
    type=$(_stack_get frontend.mobile.type); stack=$(_stack_get frontend.mobile.stack)
    ios=$(_stack_get frontend.mobile.ios); android=$(_stack_get frontend.mobile.android)
    part=$(_stack_join "$stack" "$(_stack_label "$type")")
    [ -z "$ios" ] || part="${part:+${part} — }iOS ${ios}"
    [ -z "$android" ] || part="${part:+${part} / }Android ${android}"
    out="${out:+${out} · }모바일${part:+: ${part}}"
  fi
  if _stack_has_platform desktop; then
    type=$(_stack_get frontend.desktop.type)
    # `web` 은 플랫폼 이름과 겹친다 — 데스크톱의 방식일 때만 "웹 기술 기반" 으로 읽는다.
    case "$type" in web) type="웹 기술 기반" ;; native) type="네이티브" ;; esac
    part=$(_stack_join "$(_stack_get frontend.desktop.stack)" "$type")
    out="${out:+${out} · }데스크톱${part:+: ${part}}"
  fi
  printf '%s' "$out"
}

_stack_back_line() {
  local out="" v
  for v in "$(_stack_get backend.lang)" "$(_stack_get backend.framework)" "$(_stack_get backend.build)"; do
    [ -z "$v" ] || out="${out:+${out} · }${v}"
  done
  printf '%s' "$out"
}

_stack_data_line() {
  local e x
  [ "$(_stack_db)" != "n" ] || { printf '없음'; return 0; }
  e=$(_stack_get db.engine); x=$(_stack_get db.extra)
  if [ -n "$e" ] && [ -n "$x" ]; then printf '%s + %s' "$e" "$x"; else printf '%s%s' "$e" "$x"; fi
}

# 프론트 구조 문서의 언어·빌드·패키지 관리 — **스택이 그것을 정하는 경우만** 낸다(SwiftUI 는 Swift, Compose 는 Kotlin,
#   Flutter 는 Dart). 웹의 TypeScript/JavaScript 처럼 갈리는 것은 짐작하지 않는다. 플랫폼이 모바일 하나일 때만 —
#   여러 플랫폼이면 한 줄에 섞이므로 비워 둔다. $1 = lang | build | pkg
_stack_front_derived() {
  local plats ios android stack out=""
  plats=$(_stack_get frontend.platform | tr ', ' '\n\n' | grep -v '^$' | sort -u | tr '\n' ' ')
  [ "$plats" = "mobile " ] || return 0
  stack=$(_stack_get frontend.mobile.stack); ios=$(_stack_get frontend.mobile.ios); android=$(_stack_get frontend.mobile.android)
  case "$stack" in
    Flutter*) case "$1" in lang) printf 'Dart' ;; build) printf 'Flutter' ;; pkg) printf 'pub' ;; esac; return 0 ;;
  esac
  case "$ios" in SwiftUI*)
    case "$1" in lang) out="Swift (iOS)" ;; build) out="Xcode (iOS)" ;; pkg) out="Swift Package Manager (iOS)" ;; esac ;;
  esac
  case "$android" in "Jetpack Compose"*|Compose*)
    case "$1" in lang) out="${out:+${out} · }Kotlin (Android)" ;; build|pkg) out="${out:+${out} · }Gradle (Android)" ;; esac ;;
  esac
  printf '%s' "$out"
}

# 표의 한 행을 채운다 — 첫 칸이 $2 이고 그 행에 아직 자리표시자(`<`)가 있을 때만. $3=값 $4=출처
_stack_fill_row() {
  [ -n "$3" ] || return 0
  [ -f "$1" ] || return 0
  K="$2" V="$3" S="$4" awk '
    BEGIN { k = "| " ENVIRON["K"] " |" }
    !d && index($0, k) == 1 && index($0, "<") > 0 { print k " " ENVIRON["V"] " | " ENVIRON["S"] " |"; d = 1; next }
    { print }
  ' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# `- **이름**: <…>` 줄을 채운다 — 그 줄에 아직 자리표시자(`<`)가 있을 때만(첫 줄 하나).
_stack_fill_bullet() {  # $1=파일 $2=이름 $3=값
  [ -n "$3" ] || return 0
  [ -f "$1" ] || return 0
  K="$2" V="$3" awk '
    BEGIN { k = "- **" ENVIRON["K"] "**:" }
    !d && index($0, k) == 1 && index($0, "<") > 0 { print k " " ENVIRON["V"]; d = 1; next }
    { print }
  ' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# 답변 파일의 스택 프로필을 산출물에 적는다 — Phase 10 이 원장 골격을 만든 뒤, 스테이징 전에 부른다.
_stack_apply() {
  [ -n "${ANSWERS_FILE:-}" ] || return 0
  local mem=".specops/memory" ctx front back data scope src="init 입력" n=0 v tc
  ctx="$mem/project-context.md"
  front=$(_stack_front_line); back=$(_stack_back_line); data=$(_stack_data_line); scope=$(_stack_get scope)
  # 스택 키를 하나도 적지 않은 답변 파일은 종전과 같다 — 옛 키 `db=n` 만으로 "없음" 을 적지 않는다.
  if [ -z "$scope" ] && [ -z "$front" ] && [ -z "$back" ] && [ -z "$(_stack_get db.engine)$(_stack_get db.extra)" ] \
     && [ -z "$(_stack_get auth)$(_stack_get deploy)$(_stack_get test.command)" ]; then
    return 0
  fi
  # 해당 없는 칸은 "없음" 이다 — 미확정으로 두면 인터뷰가 다시 묻거나 보강이 가정한다.
  case "$scope" in
    backend|cli) [ -n "$front" ] || front="없음" ;;
    frontend)    [ -n "$back" ] || back="없음 (프론트엔드만)" ;;
  esac
  for v in "$front" "$back" "$data" "$(_stack_get auth)" "$(_stack_get deploy)"; do [ -z "$v" ] || n=$((n + 1)); done
  _stack_fill_row "$ctx" "프론트" "$front" "$src"
  _stack_fill_row "$ctx" "백엔드" "$back" "$src"
  _stack_fill_row "$ctx" "데이터" "$data" "$src"
  _stack_fill_row "$ctx" "인증" "$(_stack_get auth)" "$src"
  _stack_fill_row "$ctx" "배포" "$(_stack_get deploy)" "$src"
  case "$scope" in
    frontend|fullstack) _stack_fill_row "$ctx" "UI 유무" "있음" "$src" ;;
    backend|cli)        _stack_fill_row "$ctx" "UI 유무" "없음" "$src" ;;
  esac
  _stack_fill_bullet "$mem/frontend-architecture.md" "주 프레임워크" "$front"
  _stack_fill_bullet "$mem/frontend-architecture.md" "언어" "$(_stack_front_derived lang)"
  _stack_fill_bullet "$mem/frontend-architecture.md" "빌드" "$(_stack_front_derived build)"
  _stack_fill_bullet "$mem/frontend-architecture.md" "패키지 매니저" "$(_stack_front_derived pkg)"
  _stack_fill_bullet "$mem/backend-architecture.md" "주 프레임워크" "$(_stack_get backend.framework)"
  _stack_fill_bullet "$mem/backend-architecture.md" "언어" "$(_stack_get backend.lang)"
  _stack_fill_bullet "$mem/backend-architecture.md" "빌드/패키지" "$(_stack_get backend.build)"
  _stack_fill_bullet "$mem/data-model.md" "유형" "$data"
  # 테스트 명령 — 저장소에서 읽어 확인받은 것만(detect-stack.sh). 자리표시자가 남아 있을 때만 바꾼다.
  tc=$(_stack_get test.command)
  if [ -n "$tc" ] && [ -f CLAUDE.md ] && grep -qxF '<TEST_COMMAND>' CLAUDE.md; then
    _replace_line_prefix CLAUDE.md '<TEST_COMMAND>' "$tc"
  fi
  echo "→ 스택 프로필 기록 (${n}개 영역 — project-context §2 · 구조 문서 · data-model §1 · 정하지 않은 칸은 미확정 그대로)"
}
