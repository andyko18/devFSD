#!/usr/bin/env bash
# stack-preset.sh — 고른 스택의 표준 구성을 /init-project 답변 파일의 키로 낸다 (20261203 · 읽기 전용)
# Usage: stack-preset.sh <영역> <스택 이름>      영역 = backend · web · ios · android · mobile · desktop
#        stack-preset.sh --list                 표준 구성이 있는 스택 목록 (`<영역><TAB><스택>`)
# 출력 (stdout): `<키>=<값>` 한 줄씩. 표준 구성이 없는 스택이면 아무것도 내지 않는다. rc 는 항상 0(사용법 오류만 2).
# 자료: scripts/_internal/init-project/stack-presets.tsv — 조직의 표준이 있으면 그 파일의 값을 고친다.
# 왜: 프레임워크만 정하면 데이터 접근·마이그레이션·테스트 도구·폴더 배치가 전부 보강 단계의 `가정:` 이 됐다
#   (실주행 20261203: 스택 세부 가정 약 20건). 묶음을 한 번에 보여 주고 확인받으면 가정이 아니라 사용자 결정이다.
#   **이 출력을 확인 없이 답변 파일에 넣지 않는다** — 사용자가 "그대로" 라고 한 묶음만 넣는다.
set -u
export LC_ALL=C
DATA="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/init-project/stack-presets.tsv"
[ -f "$DATA" ] || exit 0

if [ "${1:-}" = "--list" ]; then
  awk -F'\t' '/^#/ || NF < 4 { next } !s[$1 FS $2]++ { print $1 "\t" $2 }' "$DATA"
  exit 0
fi
[ $# -eq 2 ] || { echo "Usage: $0 <backend|web|ios|android|mobile|desktop> <스택 이름> | --list" >&2; exit 2; }

# 이름은 대소문자 무관 · 사용자가 적은 값 안에 스택 이름이 들어 있으면 맞는다(`React 18` → React · `React Native (Expo)` → React Native).
#   여러 개가 맞으면 가장 긴 이름을 쓴다(SvelteKit 이 Svelte 보다, React Native 가 React 보다 먼저).
A="$1" N="$2" awk -F'\t' '
  BEGIN { a = ENVIRON["A"]; n = tolower(ENVIRON["N"]) }
  /^#/ || NF < 4 { next }
  $1 != a { next }
  { s = tolower($2); if (index(n, s) > 0 && length(s) > best) { best = length(s); pick = $2 } rows[++c] = $0 }
  END {
    if (pick == "") exit
    for (i = 1; i <= c; i++) { split(rows[i], f, "\t"); if (f[2] == pick) print f[3] "=" f[4] }
  }
' "$DATA"
exit 0
