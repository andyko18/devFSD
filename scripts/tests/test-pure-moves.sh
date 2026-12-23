#!/usr/bin/env bash
# 내용이 그대로인 파일 이동은 "계획 때 없던 위험 신호" 가 아니다 (20261224 — 하류 실측: 승격 17건 중 4건이 이동·개명 오판).
#   계약: basic-path.sh seal 이 옮긴 파일의 경로만 보고 풀 경로로 올리지 않는다. 다만 빼 주는 조건은 좁다 —
#   옛 패키지 이름을 새 이름으로 바꾸면 내용이 똑같고, 경로의 위험 신호도 옮기기 전과 같은 JVM·C#·Swift 소스만이다.
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
BP="$PLUGIN/scripts/basic-path.sh"
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1 — ${2:-}"; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
FID=20261224-move-fixture
OLD=app/src/main/java/com/acme/old
NEW=app/src/main/java/com/acme/fresh

_put() {  # <파일> <패키지> <본문 한 줄>
  mkdir -p "$(dirname "$1")"; printf 'package %s\n\nimport %s.Base\n\n%s\n' "$2" "${2%.*}" "$3" > "$1"
}
_bp() { ( cd "$D" && bash "$BP" "$@" 2>&1 ); }
_repo() {  # <이름> → 봉인 직전까지 간 기본 경로 저장소. 옮기기 전 파일은 main 에 있다
  D="$TMP/$1"; mkdir -p "$D/.specops" "$D/scripts/tests"
  ( cd "$D" && git init -q -b main && printf '.specops/\n' > .gitignore
    _put $OLD/auth/PinStore.kt com.acme.old.auth 'class PinStore { val limit = 5 }'
    _put $OLD/api/Client.kt com.acme.old.api 'class Client { val path = "items" }'
    _put $OLD/util/Text.kt com.acme.old.util 'class Text { val pad = 2 }'
    mkdir -p web/pages/login; printf 'export default 1\n' > web/pages/login/index.tsx
    printf '#!/usr/bin/env bash\nexit 0\n' > scripts/tests/test-count.sh
    git add -A && git -c user.name=t -c user.email=t@e.com commit -qm init && git checkout -q -b work ) || return 1
  _bp start "$FID" "패키지 이름을 바꾼다" >/dev/null
  cat > "$D/.specops/$FID/spec.md" <<SPEC
# $FID — spec (기본 경로)

**§기본**: true

## 1. 목표

패키지 이름을 바꾼다.

## 2. 범위

- 소스 폴더 위치와 패키지 이름을 바꾼다

### 범위 밖

- 동작은 고치지 않는다

### 화면 변경

없음

## 3. 수용 기준

### AC-1: 이름이 바뀐다

**우선순위**: must
**Given** 옛 이름의 소스
**When** 빌드한다
**Then** 새 이름으로 통과한다
**검증 방법**: bash scripts/tests/test-count.sh

## 4. 비기능 요구 (NFR)

없음
SPEC
  _bp approve "$FID" >/dev/null; _bp plan "$FID" 1 >/dev/null; _bp review "$FID" >/dev/null
  mkdir -p "$D/.specops/$FID/reviews"
  printf '# B\n**판정**: PASS\n' > "$D/.specops/$FID/reviews/T1-B-report.md"
  printf '# C\n**Phase B 상태**: PENDING(병렬 dispatch)\n**판정**: READY_TO_MERGE\n' > "$D/.specops/$FID/reviews/T1-C-report.md"
}
_rename_all() {  # old → fresh 전체 개명(내용의 패키지 이름도 함께)
  local f
  ( cd "$D" && mv $OLD $NEW && find $NEW -name '*.kt' | while IFS= read -r f; do sed 's/com\.acme\.old/com.acme.fresh/g' "$f" > "$f.t" && mv "$f.t" "$f"; done )
}
_seal() { out=$(_bp seal "$FID" "bash scripts/tests/test-count.sh"); rc=$?; }

_repo m1; mkdir -p "$D/android"; mv "$D/app" "$D/android/app"; _seal
[ "$rc" = 0 ] && ok "V1 ★ 내용이 그대로인 폴더 이동(미추적) → 봉인 통과" || no "V1" "rc=$rc $out"
printf '%s\n' "$out" | grep -q '^MOVED: ' && ok "V1b 뺀 파일 수를 1줄로 알린다" || no "V1b" "$out"
grep -q 'android/app/src/main/java/com/acme/old/auth/PinStore.kt' "$D/.specops/$FID/tasks.md" 2>/dev/null \
  && ok "V1c ★ 태스크 문서의 변경 파일 목록에는 옮긴 파일이 그대로 남는다" || no "V1c"

_repo m2; _rename_all; ( cd "$D" && git add -A ); _seal
[ "$rc" = 0 ] && ok "V2 ★ 패키지 개명(내용은 패키지 이름만 바뀜 · 스테이징) → 봉인 통과" || no "V2" "rc=$rc $out"

_repo m3; _rename_all; ( cd "$D" && git add -A && git -c user.name=t -c user.email=t@e.com commit -qm mv ); _seal
[ "$rc" = 0 ] && ok "V3 이미 커밋한 이동도 같다" || no "V3" "rc=$rc $out"

_repo x1; _rename_all; sed 's/limit = 5/limit = 50/' "$D/$NEW/auth/PinStore.kt" > "$D/t" && mv "$D/t" "$D/$NEW/auth/PinStore.kt"; _seal
[ "$rc" = 3 ] && ok "X1 ★ 옮기면서 값을 고친 인증 파일 → 종전대로 rc 3" || no "X1" "rc=$rc $out"

_repo x2; _rename_all; _put "$D/$NEW/auth/Extra.kt" com.acme.fresh.auth 'class Extra'; _seal
[ "$rc" = 3 ] && ok "X2 ★ 이동과 함께 새로 만든 인증 파일 → rc 3" || no "X2" "rc=$rc $out"

_repo x3; mkdir -p "$D/$OLD/guard"; mv "$D/$OLD/util/Text.kt" "$D/$OLD/guard/Text.kt"
sed 's/old\.util/old.guard/g' "$D/$OLD/guard/Text.kt" > "$D/t" && mv "$D/t" "$D/$OLD/guard/Text.kt"; _seal
[ "$rc" = 3 ] && ok "X3 ★ 평범한 폴더에서 위험한 폴더로 옮김 → rc 3(경로 신호가 새로 생겼다)" || no "X3" "rc=$rc $out"

_repo x4; mkdir -p "$D/$OLD/misc"; mv "$D/$OLD/auth/PinStore.kt" "$D/$OLD/misc/PinStore.kt"
sed 's/old\.auth/old.misc/g' "$D/$OLD/misc/PinStore.kt" > "$D/t" && mv "$D/t" "$D/$OLD/misc/PinStore.kt"; _seal
[ "$rc" = 3 ] && ok "X4 ★ 인증 폴더 밖으로 옮김 → rc 3" || no "X4" "rc=$rc $out"

_repo x5; mkdir -p "$D/web/pages/member"; mv "$D/web/pages/login" "$D/web/pages/member/login"; _seal
[ "$rc" = 3 ] && ok "X5 ★ 위치가 곧 주소인 웹 파일은 그대로 옮겨도 rc 3" || no "X5" "rc=$rc $out"

_repo x6; rm "$D/$OLD/auth/PinStore.kt"; _seal
[ "$rc" = 3 ] && ok "X6 ★ 인증 파일을 지우기만 함 → rc 3" || no "X6" "rc=$rc $out"

_repo x7; mkdir -p "$D/copy1" "$D/copy2"; cp "$D/$OLD/auth/PinStore.kt" "$D/copy1/"; mv "$D/$OLD/auth/PinStore.kt" "$D/copy2/"
mkdir -p "$D/copy1/auth" "$D/copy2/auth"; mv "$D/copy1/PinStore.kt" "$D/copy1/auth/"; mv "$D/copy2/PinStore.kt" "$D/copy2/auth/"; _seal
[ "$rc" = 3 ] && ok "X7 ★ 하나를 옮기며 둘로 늘리면 하나만 이동이다 → rc 3" || no "X7" "rc=$rc $out"

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
