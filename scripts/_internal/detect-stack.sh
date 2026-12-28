#!/usr/bin/env bash
# detect-stack.sh — 저장소에 이미 있는 파일에서 스택을 읽어 /init-project 답변 파일의 키로 낸다 (20261203 · 읽기 전용)
# Usage: detect-stack.sh [<폴더>]        (기본: 현재 폴더)
# 출력 (stdout): `<키>=<값><TAB><출처 파일>` 한 줄씩. 읽힌 것이 없으면 아무것도 내지 않는다. rc 는 항상 0.
#   키는 scripts/_internal/init-project/stack.sh 의 STACK_KEYS 다. 같은 키가 여러 번 나올 수 있다(출처가 다르다) —
#   고르는 것은 호출자(/init-project ① 입력 확정)이고, **사용자 확인 없이 답변 파일에 넣지 않는다**.
# 왜 스크립트인가: 매니페스트를 읽는 규칙을 명령 본문에 풀어 쓰면 실행마다 달리 읽힌다. 여기 한 곳에 둔다.
# 한계: 매니페스트에 이름이 적힌 것만 읽는다 — 버전·설정까지 해석하지 않는다. 깊이 3 까지만 본다.
set -u
export LC_ALL=C
ROOT="${1:-.}"
[ -d "$ROOT" ] || exit 0
cd "$ROOT" || exit 0

_emit() { printf '%s=%s\t%s\n' "$1" "$2" "$3"; }

# 깊이 3 · 의존성·빌드 산출 폴더 제외
_find() {
  find . -maxdepth 3 \( -name node_modules -o -name .git -o -name .worktrees -o -name build -o -name dist -o -name target -o -name .gradle -o -name Pods -o -name .venv -o -name venv \) -prune -o -type f -name "$1" -print 2>/dev/null | sed 's|^\./||' | sort
}

# package.json 의 의존성 이름 — jq 없이 `"이름":` 꼴만 본다(값은 해석하지 않는다)
_has_dep() { grep -qE "\"$2\"[[:space:]]*:" "$1" 2>/dev/null; }

HAS_FRONT=0; HAS_BACK=0

while IFS= read -r f; do
  [ -n "$f" ] || continue
  # ── 프론트 (웹·모바일·데스크톱) ──
  if _has_dep "$f" 'react-native' || _has_dep "$f" 'expo'; then
    _emit frontend.platform mobile "$f"; _emit frontend.mobile.type cross "$f"
    if _has_dep "$f" 'expo'; then _emit frontend.mobile.stack "React Native (Expo)" "$f"; else _emit frontend.mobile.stack "React Native" "$f"; fi
    HAS_FRONT=1
  elif _has_dep "$f" 'electron'; then
    _emit frontend.platform desktop "$f"; _emit frontend.desktop.type web "$f"; _emit frontend.desktop.stack Electron "$f"; HAS_FRONT=1
  elif _has_dep "$f" '@tauri-apps/api' || _has_dep "$f" '@tauri-apps/cli'; then
    _emit frontend.platform desktop "$f"; _emit frontend.desktop.type web "$f"; _emit frontend.desktop.stack Tauri "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'next'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type ssr "$f"; _emit frontend.web.stack Next.js "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'nuxt'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type ssr "$f"; _emit frontend.web.stack Nuxt "$f"; HAS_FRONT=1
  elif _has_dep "$f" '@sveltejs/kit'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type ssr "$f"; _emit frontend.web.stack SvelteKit "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'astro'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type static "$f"; _emit frontend.web.stack Astro "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'react'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type spa "$f"; _emit frontend.web.stack React "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'vue'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type spa "$f"; _emit frontend.web.stack Vue "$f"; HAS_FRONT=1
  elif _has_dep "$f" 'svelte'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type spa "$f"; _emit frontend.web.stack Svelte "$f"; HAS_FRONT=1
  elif _has_dep "$f" '@angular/core'; then
    _emit frontend.platform web "$f"; _emit frontend.web.type spa "$f"; _emit frontend.web.stack Angular "$f"; HAS_FRONT=1
  fi
  # ── 백엔드 (Node) ──
  for pair in '@nestjs/core:NestJS' 'fastify:Fastify' 'express:Express' 'hono:Hono'; do
    if _has_dep "$f" "${pair%%:*}"; then
      _emit backend.framework "${pair##*:}" "$f"
      if _has_dep "$f" 'typescript'; then _emit backend.lang TypeScript "$f"; else _emit backend.lang JavaScript "$f"; fi
      HAS_BACK=1; break
    fi
  done
  # ── DB (Node 드라이버) ──
  for pair in 'pg:PostgreSQL' 'mysql2:MySQL' 'mongodb:MongoDB' 'mongoose:MongoDB' 'oracledb:Oracle' 'mssql:SQL Server' 'better-sqlite3:SQLite'; do
    _has_dep "$f" "${pair%%:*}" && _emit db.engine "${pair##*:}" "$f"
  done
  { _has_dep "$f" 'redis' || _has_dep "$f" 'ioredis'; } && _emit db.extra Redis "$f"
done <<EOF
$(_find package.json)
EOF

# ── JVM (Gradle · Maven) ──
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if grep -qE 'com\.android\.(application|library)' "$f" 2>/dev/null; then
    _emit frontend.platform mobile "$f"; _emit frontend.mobile.type native "$f"; _emit frontend.mobile.os android "$f"
    grep -q 'compose' "$f" 2>/dev/null && _emit frontend.mobile.android "Jetpack Compose" "$f"
    HAS_FRONT=1; continue
  fi
  if grep -qE 'org\.springframework\.boot|spring-boot' "$f" 2>/dev/null; then
    _emit backend.framework "Spring Boot" "$f"; _emit backend.build Gradle "$f"
    if grep -qE 'kotlin\("jvm"\)|org\.jetbrains\.kotlin\.jvm' "$f" 2>/dev/null; then _emit backend.lang Kotlin "$f"; else _emit backend.lang Java "$f"; fi
    HAS_BACK=1
  fi
  for pair in 'postgresql:PostgreSQL' 'mysql-connector:MySQL' 'mariadb-java-client:MariaDB' 'ojdbc:Oracle' 'mssql-jdbc:SQL Server' 'mongodb:MongoDB'; do
    grep -q "${pair%%:*}" "$f" 2>/dev/null && _emit db.engine "${pair##*:}" "$f"
  done
  grep -q 'spring-boot-starter-data-redis' "$f" 2>/dev/null && _emit db.extra Redis "$f"
done <<EOF
$(_find build.gradle; _find build.gradle.kts)
EOF

while IFS= read -r f; do
  [ -n "$f" ] || continue
  if grep -q 'spring-boot' "$f" 2>/dev/null; then
    _emit backend.framework "Spring Boot" "$f"; _emit backend.build Maven "$f"; _emit backend.lang Java "$f"; HAS_BACK=1
  fi
  for pair in '<artifactId>postgresql:PostgreSQL' 'mysql-connector:MySQL' 'ojdbc:Oracle' 'mssql-jdbc:SQL Server'; do
    grep -q "${pair%%:*}" "$f" 2>/dev/null && _emit db.engine "${pair##*:}" "$f"
  done
done <<EOF
$(_find pom.xml)
EOF

# ── Python ──
while IFS= read -r f; do
  [ -n "$f" ] || continue
  for pair in 'fastapi:FastAPI' 'django:Django' 'flask:Flask'; do
    if grep -qiE "(^|[\"' ])${pair%%:*}([\"' =<>~\\[]|\$)" "$f" 2>/dev/null; then
      _emit backend.framework "${pair##*:}" "$f"; _emit backend.lang Python "$f"; HAS_BACK=1
      case "$f" in *pyproject.toml) grep -q '^\[tool\.poetry' "$f" 2>/dev/null && _emit backend.build poetry "$f" ;; esac
      break
    fi
  done
  for pair in 'psycopg:PostgreSQL' 'asyncpg:PostgreSQL' 'pymysql:MySQL' 'pymongo:MongoDB' 'oracledb:Oracle'; do
    grep -qi "${pair%%:*}" "$f" 2>/dev/null && _emit db.engine "${pair##*:}" "$f"
  done
done <<EOF
$(_find pyproject.toml; _find requirements.txt)
EOF

# ── Go ──
while IFS= read -r f; do
  [ -n "$f" ] || continue
  for pair in 'gin-gonic/gin:Gin' 'labstack/echo:Echo' 'gofiber/fiber:Fiber'; do
    if grep -q "${pair%%:*}" "$f" 2>/dev/null; then
      _emit backend.framework "${pair##*:}" "$f"; _emit backend.lang Go "$f"; _emit backend.build "go mod" "$f"; HAS_BACK=1; break
    fi
  done
done <<EOF
$(_find go.mod)
EOF

# ── Flutter · iOS ──
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if grep -qE '^[[:space:]]*flutter:' "$f" 2>/dev/null; then
    _emit frontend.platform mobile "$f"; _emit frontend.mobile.type cross "$f"; _emit frontend.mobile.stack Flutter "$f"; HAS_FRONT=1
  fi
done <<EOF
$(_find pubspec.yaml)
EOF

IOS=$(find . -maxdepth 3 \( -name node_modules -o -name .git -o -name .worktrees -o -name Pods \) -prune -o -type d -name '*.xcodeproj' -print 2>/dev/null | sed 's|^\./||' | sort | head -1)
if [ -n "$IOS" ]; then
  # React Native·Flutter 의 ios/ 폴더는 네이티브 프로젝트가 아니다 — 크로스플랫폼으로 이미 읽혔으면 적지 않는다.
  case "$IOS" in ios/*|*/ios/*) ;; *)
    _emit frontend.platform mobile "$IOS"; _emit frontend.mobile.type native "$IOS"; _emit frontend.mobile.os ios "$IOS"; HAS_FRONT=1 ;;
  esac
fi

# ── 배포 ──
D=$(_find Dockerfile | head -1)
[ -z "$D" ] || _emit deploy "컨테이너" "$D"

# ── 테스트 명령 — 래퍼·스크립트가 **실제로 있을 때만**(검증 러너가 받는 꼴: run-verification.sh 의 허용 목록) ──
_in() { case "$1" in */*) printf 'cd %s && ' "${1%/*}" ;; esac; }   # 하위 폴더면 `cd <폴더> && ` 접두
while IFS= read -r f; do
  [ -n "$f" ] || continue
  _emit test.command "$(_in "$f")./gradlew test" "$f"
done <<EOF
$(_find gradlew)
EOF
while IFS= read -r f; do
  [ -n "$f" ] || continue
  _emit test.command "$(_in "$f")./mvnw test" "$f"
done <<EOF
$(_find mvnw)
EOF
while IFS= read -r f; do
  [ -n "$f" ] || continue
  grep -qE '"test"[[:space:]]*:' "$f" 2>/dev/null || continue
  d="${f%package.json}"; pm=npm
  [ -f "${d}pnpm-lock.yaml" ] && pm=pnpm
  [ -f "${d}yarn.lock" ] && pm=yarn
  _emit test.command "$(_in "$f")${pm} test" "$f"
done <<EOF
$(_find package.json)
EOF

# ── 무엇을 만드나 ──
if [ "$HAS_FRONT" = 1 ] && [ "$HAS_BACK" = 1 ]; then _emit scope fullstack "(프론트·백엔드 둘 다 읽힘)"
elif [ "$HAS_FRONT" = 1 ]; then _emit scope frontend "(프론트만 읽힘)"
elif [ "$HAS_BACK" = 1 ]; then _emit scope backend "(백엔드만 읽힘)"
fi
exit 0
