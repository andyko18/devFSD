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

# 스택 세부 키(20261203 2차) — `<영역>.<칸>` 꼴의 자유 값. 표준 구성(stack-preset.sh)이 내는 키이고, 손으로 적어도 된다.
#   영역 = backend · web · ios · android · mobile(크로스플랫폼·웹뷰) · desktop
_stack_is_detail() {
  printf '%s' "$1" | grep -qxE '(backend|web|ios|android|mobile|desktop)\.(lang|build|pkg|routing|nav|state|form|style|data|migration|test|e2e|dir)'
}

# 프론트 프레임워크가 서버까지 맡는가(Next.js·Nuxt·SvelteKit 단독 풀스택) — 백엔드 프레임워크가 웹 스택과 같은 이름이다.
_stack_backend_same() {
  local b w
  b=$(_stack_get backend.framework | tr '[:upper:]' '[:lower:]'); w=$(_stack_get frontend.web.stack | tr '[:upper:]' '[:lower:]')
  [ -n "$b" ] && [ -n "$w" ] || return 1
  case "$w" in *"$b"*) return 0 ;; esac
  case "$b" in *"$w"*) return 0 ;; esac
  return 1
}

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
  case "$d" in y|Y) printf 'y'; return 0 ;; n|N) printf 'n'; return 0 ;; esac
  # 엔진만 미뤘다(`db.engine=later`) — DB 는 쓰되 엔진이 미정이다. 종전엔 빈 값으로 읽혀 "빠짐: db" 로 멈췄다(전 조합 616건).
  case "$(_ans_get db.engine 2>/dev/null || true)" in later|LATER|Later|나중에) printf 'y' ;; esac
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

# 표의 둘째 칸만 채운다 — 첫 칸이 $2 이고 둘째 칸이 아직 자리표시자일 때(셋째 칸 이후는 그대로 둔다).
_stack_fill_cell2() {  # $1=파일 $2=첫 칸 $3=값
  [ -n "$3" ] || return 0
  [ -f "$1" ] || return 0
  K="$2" V="$3" awk -F'|' '
    BEGIN { OFS = "|"; k = ENVIRON["K"] }
    !d && NF >= 4 { c = $2; gsub(/^[ \t]+|[ \t]+$/, "", c); if (c == k && index($3, "<") > 0) { $3 = " " ENVIRON["V"] " "; d = 1 } }
    { print }
  ' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# 여러 값을 ` · ` 로 잇는다(빈 값·중복 제외)
_stack_uniq_join() {
  local out="" v
  for v in "$@"; do
    [ -n "$v" ] || continue
    case " · ${out} · " in *" · ${v} · "*) continue ;; esac
    out="${out:+${out} · }${v}"
  done
  printf '%s' "$out"
}

_stack_or_unknown() { [ -n "$1" ] && printf '%s' "$1" || printf '<미확정 — 근거 필요>'; }

# 플랫폼 한 절 — $1=제목 $2=영역(ios·android·mobile·desktop) $3=스택 이름
_stack_platform_block() {
  printf '### %s\n\n' "$1"
  printf -- '- **스택**: %s\n' "$(_stack_or_unknown "$3")"
  # 세부 키가 없어도 스택이 정하는 값은 적는다(SwiftUI 는 Swift · Compose 는 Kotlin · Flutter 는 Dart — 짐작이 아니다).
  local lang build
  lang=$(_stack_get "$2.lang"); build=$(_stack_get "$2.build")
  case "$2:$3" in
    ios:SwiftUI*)                           [ -n "$lang" ] || lang="Swift";  [ -n "$build" ] || build="Xcode" ;;
    android:"Jetpack Compose"*|android:Compose*) [ -n "$lang" ] || lang="Kotlin"; [ -n "$build" ] || build="Gradle" ;;
    mobile:Flutter*)                        [ -n "$lang" ] || lang="Dart";   [ -n "$build" ] || build="Flutter" ;;
  esac
  printf -- '- **언어**: %s\n' "$(_stack_or_unknown "$lang")"
  printf -- '- **빌드·패키지**: %s\n' "$(_stack_or_unknown "$build")"
  printf -- '- **내비게이션·상태**: %s\n' "$(_stack_or_unknown "$(_stack_uniq_join "$(_stack_get "$2.nav")" "$(_stack_get "$2.state")")")"
  printf -- '- **단위 테스트**: %s\n' "$(_stack_or_unknown "$(_stack_get "$2.test")")"
  printf -- '- **화면 테스트**: %s\n' "$(_stack_or_unknown "$(_stack_get "$2.e2e")")"
  printf -- '- **폴더**: %s\n\n' "$(_stack_or_unknown "$(_stack_get "$2.dir")")"
}

# 웹이 아닌 플랫폼의 절들(모바일·데스크톱) — 고른 것만
_stack_platform_sections() {
  local type os stack
  if _stack_has_platform mobile; then
    type=$(_stack_get frontend.mobile.type); os=$(_stack_get frontend.mobile.os); stack=$(_stack_get frontend.mobile.stack)
    if [ "$type" = "native" ]; then
      case "$os" in ios|both|'') _stack_platform_block "모바일 — iOS 네이티브" ios "$(_stack_get frontend.mobile.ios)" ;; esac
      case "$os" in android|both|'') _stack_platform_block "모바일 — Android 네이티브" android "$(_stack_get frontend.mobile.android)" ;; esac
    else
      _stack_platform_block "모바일 — $(_stack_or_unknown "$(_stack_label "$type")")" mobile "$stack"
    fi
  fi
  if _stack_has_platform desktop; then
    type=$(_stack_get frontend.desktop.type)
    case "$type" in web) type="웹 기술 기반" ;; native) type="네이티브" ;; esac
    _stack_platform_block "데스크톱 — $(_stack_or_unknown "$type")" desktop "$(_stack_get frontend.desktop.stack)"
  fi
}

# 프론트 구조 문서를 고른 플랫폼에 맞춘다 — **이번 부트스트랩이 쓴, 아직 손대지 않은 골격**일 때만.
#   웹이 없으면(모바일·데스크톱만) 웹 기준 골격(Vite·React Router·브레이크포인트)을 플랫폼 문서로 바꾸고,
#   웹과 함께 고른 플랫폼은 웹 골격 끝(꼬리 줄 앞)에 절을 덧붙인다.
_stack_front_doc() {
  local f=".specops/memory/frontend-architecture.md" secs front
  [ -f "$f" ] && _init_written "$f" || return 0
  grep -q '^- \*\*빌드\*\*: <Vite / Webpack / Turbopack>' "$f" 2>/dev/null || return 0     # 손댄 문서는 건드리지 않는다
  # 이미 붙인 절은 또 붙이지 않는다 — 웹과 함께 고르면 웹 골격(위 빌드 줄)이 남아 --resume 재실행이 절을 하나 더 붙였다(전 조합 24건)
  ! grep -q '^## 플랫폼별 구성 (웹 외)' "$f" 2>/dev/null || return 0
  _stack_has_platform mobile || _stack_has_platform desktop || return 0
  secs=$(_stack_platform_sections); front=$(_stack_front_line)
  if _stack_has_platform web; then
    S="$secs" awk '
      { L[NR] = $0 } /^---[ \t]*$/ { last = NR }
      END {
        for (i = 1; i <= NR; i++) {
          if (i == last) { print "## 플랫폼별 구성 (웹 외)"; print ""; print ENVIRON["S"]; print "" }
          print L[i]
        }
      }
    ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  else
    {
      printf '<!-- OWNER_COMMAND: /init-project -->\n<!-- layer: Project-Memory -->\n\n# %s 프론트엔드 아키텍처\n\n' "$PROJECT_NAME"
      printf '> 한국 SI 표준 "프론트 아키텍처". `/init-project` Phase 8c 가 고른 플랫폼에 맞춰 1회 생성.\n'
      printf '> 디자인 시스템은 `DESIGN.md` 참조. 정하지 않은 칸은 미확정 마커다 — 값을 지어 넣지 않는다.\n\n'
      printf '## 1. 플랫폼\n\n- **주 프레임워크**: %s\n\n%s\n\n' "$(_stack_or_unknown "$front")" "$secs"
      printf '## 2. 화면 구조\n\n- **화면 목록**: `.specops/memory/screens-overview.md`\n- **내비게이션 구조**: <미확정 — 근거 필요>\n- **인증 가드**: <미확정 — 근거 필요>\n\n'
      printf '## 3. 데이터·통신\n\n- **서버 통신**: <미확정 — 근거 필요>\n- **로컬 저장·오프라인**: <미확정 — 근거 필요>\n- 외부 API 소비: `.specops/memory/api-spec-consumer.md`(Phase 8g에서 y 선택 시 생성)\n\n'
      printf '## 4. 기기 기능·권한\n\n- **쓰는 기기 기능과 권한 요청 시점**: <미확정 — 근거 필요>\n\n'
      printf '## 5. 배포\n\n- **배포 채널**: <미확정 — 근거 필요>\n- **서명·버전 정책**: <미확정 — 근거 필요>\n\n'
      printf -- '---\n\n*작성: <작성자> · <YYYY-MM-DD> · 생성: /init-project (Phase 8c)*\n'
    } > "$f.tmp" && mv "$f.tmp" "$f"
  fi
}

# 전체 구조 문서 §1 의 구성요소 표를 고른 것만으로 다시 쓴다 — 예시 블록(Cache·MQ·Storage)이 그대로인 골격일 때만.
#   §2 이후(통신·배포·구성도)의 예시는 보강 단계가 이 표를 보고 바꾼다.
_stack_arch_components() {
  local f=".specops/memory/architecture.md" rows="" scope e
  [ -f "$f" ] && _init_written "$f" || return 0
  grep -q '^| Cache | 세션·핫데이터 | <Redis / Memcached>' "$f" 2>/dev/null || return 0
  scope=$(_stack_get scope); [ -n "$scope" ] || return 0
  _stack_has_platform web     && rows="${rows}| Web | 사용자 UI (웹) | $(_stack_or_unknown "$(_stack_join "$(_stack_get frontend.web.stack)" "$(_stack_label "$(_stack_get frontend.web.type)")")") | \`frontend-architecture.md\` 참조 |
"
  _stack_has_platform mobile  && rows="${rows}| Mobile App | 사용자 UI (모바일 앱) | $(_stack_or_unknown "$(_stack_uniq_join "$(_stack_get frontend.mobile.stack)" "$(_stack_get frontend.mobile.ios)" "$(_stack_get frontend.mobile.android)")") | \`frontend-architecture.md\` 참조 |
"
  _stack_has_platform desktop && rows="${rows}| Desktop App | 사용자 UI (데스크톱 앱) | $(_stack_or_unknown "$(_stack_get frontend.desktop.stack)") | \`frontend-architecture.md\` 참조 |
"
  case "$scope" in backend|fullstack)
    if _stack_backend_same; then
      rows="${rows}| Server | 화면 렌더링 + 비즈니스 로직 (프론트 프레임워크가 맡는다) | $(_stack_get backend.framework) | \`frontend-architecture.md\` 참조 |
"
    else
      rows="${rows}| API | 비즈니스 로직 + 데이터 접근 | $(_stack_or_unknown "$(_stack_back_line)") | \`backend-architecture.md\` 참조 |
"
    fi ;;
  esac
  if [ "$(_stack_db)" = "y" ]; then
    e=$(_stack_get db.engine)
    rows="${rows}| DB | 영구 저장소 | $(_stack_or_unknown "$e") | \`data-model.md\` 참조 |
"
    [ -z "$(_stack_get db.extra)" ] || rows="${rows}| 보조 저장소 | <미확정 — 근거 필요> | $(_stack_get db.extra) | 용도는 보강에서 적는다 |
"
  fi
  [ -n "$rows" ] || return 0
  R="$rows" awk '
    /^## 1\. / { sec = 1 } /^## 2\. / { sec = 0 }
    sec && /specops:example:start/ { print "| 컴포넌트 | 역할 | 기술 | 비고 |"; print "|---|---|---|---|"; printf "%s", ENVIRON["R"]; skip = 1; next }
    sec && skip && /specops:example:end/ { skip = 0; next }
    skip { next }
    { print }
  ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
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
  # 플랫폼에 맞춘 문서로 먼저 바꾼다 — 아래의 칸 채우기가 골격 판정(자리표시자)을 지우기 전에.
  _stack_front_doc
  _stack_fill_bullet "$mem/frontend-architecture.md" "주 프레임워크" "$front"
  _stack_fill_bullet "$mem/frontend-architecture.md" "언어" "$(_stack_front_derived lang)"
  _stack_fill_bullet "$mem/frontend-architecture.md" "빌드" "$(_stack_front_derived build)"
  _stack_fill_bullet "$mem/frontend-architecture.md" "패키지 매니저" "$(_stack_front_derived pkg)"
  _stack_fill_bullet "$mem/backend-architecture.md" "주 프레임워크" "$(_stack_get backend.framework)"
  _stack_fill_bullet "$mem/backend-architecture.md" "언어" "$(_stack_get backend.lang)"
  _stack_fill_bullet "$mem/backend-architecture.md" "빌드/패키지" "$(_stack_get backend.build)"
  _stack_fill_bullet "$mem/data-model.md" "유형" "$data"
  # ── 세부(표준 구성 · 20261203 2차) — 확인받아 적힌 값만 ──
  local fa="$mem/frontend-architecture.md" ba="$mem/backend-architecture.md" ts="$mem/test-strategy.md" dirs
  _stack_arch_components
  _stack_fill_bullet "$fa" "언어" "$(_stack_get web.lang)"
  _stack_fill_bullet "$fa" "빌드" "$(_stack_get web.build)"
  _stack_fill_bullet "$fa" "패키지 매니저" "$(_stack_get web.pkg)"
  _stack_fill_bullet "$fa" "라이브러리" "$(_stack_get web.routing)"
  _stack_fill_bullet "$fa" "방법" "$(_stack_get web.style)"
  _stack_fill_cell2 "$fa" "서버 상태" "$(_stack_get web.state)"
  _stack_fill_cell2 "$fa" "폼" "$(_stack_get web.form)"
  _stack_fill_bullet "$ba" "ORM/Query Builder" "$(_stack_get backend.data)"
  _stack_fill_bullet "$ba" "마이그레이션" "$(_stack_get backend.migration)"
  _stack_fill_bullet "$mem/data-model.md" "도구" "$(_stack_get backend.migration)"
  _stack_fill_cell2 "$ts" "단위" "$(_stack_uniq_join "$(_stack_get backend.test)" "$(_stack_get web.test)" "$(_stack_get ios.test)" "$(_stack_get android.test)" "$(_stack_get mobile.test)" "$(_stack_get desktop.test)")"
  _stack_fill_cell2 "$ts" "E2E" "$(_stack_uniq_join "$(_stack_get web.e2e)" "$(_stack_get ios.e2e)" "$(_stack_get android.e2e)" "$(_stack_get mobile.e2e)" "$(_stack_get desktop.e2e)")"
  # 폴더 배치 — 풀스택의 프론트·백엔드가 어디 놓이는지(테스트 명령의 `cd <폴더> &&` 가 여기서 정해진다)
  dirs=$(_stack_uniq_join "$(_stack_get web.dir)" "$(_stack_get ios.dir)" "$(_stack_get android.dir)" "$(_stack_get mobile.dir)" "$(_stack_get desktop.dir)" "$(_stack_get backend.dir)")
  if [ -n "$dirs" ] && [ -f "$ctx" ] && ! grep -q '^| 폴더 배치 |' "$ctx"; then
    D="$dirs" S="$src" awk '{ print } /^\| UI 유무 \|/ && !d { print "| 폴더 배치 | " ENVIRON["D"] " | " ENVIRON["S"] " |"; d = 1 }' "$ctx" > "$ctx.tmp" && mv "$ctx.tmp" "$ctx"
  fi
  # 테스트 명령 — 저장소에서 읽어 확인받은 것만(detect-stack.sh). 자리표시자가 남아 있을 때만 바꾼다.
  tc=$(_stack_get test.command)
  if [ -n "$tc" ] && [ -f CLAUDE.md ] && grep -qxF '<TEST_COMMAND>' CLAUDE.md; then
    _replace_line_prefix CLAUDE.md '<TEST_COMMAND>' "$tc"
  fi
  echo "→ 스택 프로필 기록 (${n}개 영역 — project-context §2 · 구조 문서 · data-model §1 · 정하지 않은 칸은 미확정 그대로)"
}
