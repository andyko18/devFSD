#!/usr/bin/env bash
# specops-ko · SKILL.md frontmatter + 섹션 규약 정적 검증
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PASS=0; FAIL=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PLUGIN="${SPECOPS_PLUGIN_ROOT:-$PLUGIN}"
SELF="${BASH_SOURCE[0]}"

# T1.a: SKILL.md 개수 ≥ 23
count=$(find "$PLUGIN/skills" -name 'SKILL.md' | wc -l | tr -d ' ')
if [ "$count" -ge 23 ]; then
  PASS=$((PASS+1)); echo "PASS: T1.a SKILL.md 개수 $count ≥ 23"
else
  FAIL=$((FAIL+1)); echo "FAIL: T1.a SKILL.md 개수 $count < 23"
fi

# T2.a: 모든 SKILL.md — frontmatter 6 필드 존재
fields="name description layer reference_upstream specops_version used_by"
missing_all=()
while IFS= read -r -d '' f; do
  fm=$(sed -n '/^---$/,/^---$/p' "$f" | head -50)
  for field in $fields; do
    if ! printf '%s' "$fm" | grep -q "^${field}:"; then
      missing_all+=("$f:$field")
    fi
  done
done < <(find "$PLUGIN/skills" -name 'SKILL.md' -print0)

if [ ${#missing_all[@]} -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T2.a 모든 SKILL.md frontmatter 6 필드 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T2.a frontmatter 필드 누락 (${#missing_all[@]}건)"
  for item in "${missing_all[@]}"; do echo "  - $item"; done
fi

# T3.a: layer 값이 1, 2, 3 중 하나 (잘못된 값 없음)
invalid_layer=()
while IFS= read -r -d '' f; do
  layer=$(sed -n '/^---$/,/^---$/p' "$f" | head -50 | grep '^layer:' | head -1 | sed 's/layer: *//')
  case "$layer" in
    1|2|3) ;;
    *) invalid_layer+=("$f: layer='$layer'") ;;
  esac
done < <(find "$PLUGIN/skills" -name 'SKILL.md' -print0)

if [ ${#invalid_layer[@]} -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T3.a 모든 SKILL.md layer 값 유효 (1|2|3)"
else
  FAIL=$((FAIL+1)); echo "FAIL: T3.a layer 값 비유효 (${#invalid_layer[@]}건)"
  for item in "${invalid_layer[@]}"; do echo "  - $item"; done
fi

# T4.a: layer == 2 SKILL.md — ## 5원칙 주입 섹션 존재 (harness layer 3은 제외)
missing_5p=()
while IFS= read -r -d '' f; do
  layer=$(sed -n '/^---$/,/^---$/p' "$f" | head -50 | grep '^layer:' | head -1 | sed 's/layer: *//')
  if [ "$layer" = "2" ]; then
    if ! grep -qE '^## 5원칙' "$f"; then
      missing_5p+=("$f")
    fi
  fi
done < <(find "$PLUGIN/skills" -name 'SKILL.md' -print0)

if [ ${#missing_5p[@]} -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T4.a 모든 layer=2 SKILL.md 에 '## 5원칙' 섹션 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T4.a '## 5원칙' 섹션 누락 (${#missing_5p[@]}건)"
  for item in "${missing_5p[@]}"; do echo "  - $item"; done
fi

# T5.a: layer == 2 SKILL.md — ## 다음 skill 또는 ## 참조 섹션 존재 (harness layer 3은 제외)
missing_ref=()
while IFS= read -r -d '' f; do
  layer=$(sed -n '/^---$/,/^---$/p' "$f" | head -50 | grep '^layer:' | head -1 | sed 's/layer: *//')
  if [ "$layer" = "2" ]; then
    if ! grep -qE '^## (다음 skill|참조)' "$f"; then
      missing_ref+=("$f")
    fi
  fi
done < <(find "$PLUGIN/skills" -name 'SKILL.md' -print0)

if [ ${#missing_ref[@]} -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T5.a 모든 layer=2 SKILL.md 에 '## 다음 skill' 또는 '## 참조' 섹션 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T5.a 섹션 누락 (${#missing_ref[@]}건)"
  for item in "${missing_ref[@]}"; do echo "  - $item"; done
fi

# T6.a: templates/SKILL.md 존재
if [ -f "$PLUGIN/templates/SKILL.md" ]; then
  PASS=$((PASS+1)); echo "PASS: T6.a templates/SKILL.md 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T6.a templates/SKILL.md 없음"
fi

# T6.b: templates/SKILL.md — frontmatter 6 필드 포함
if [ -f "$PLUGIN/templates/SKILL.md" ]; then
  fm=$(sed -n '/^---$/,/^---$/p' "$PLUGIN/templates/SKILL.md" | head -50)
  missing_tmpl=()
  for field in $fields; do
    if ! printf '%s' "$fm" | grep -q "^${field}:"; then
      missing_tmpl+=("$field")
    fi
  done
  if [ ${#missing_tmpl[@]} -eq 0 ]; then
    PASS=$((PASS+1)); echo "PASS: T6.b templates/SKILL.md frontmatter 6 필드 존재"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T6.b templates/SKILL.md 필드 누락: ${missing_tmpl[*]}"
  fi
else
  FAIL=$((FAIL+1)); echo "FAIL: T6.b templates/SKILL.md 없어서 검사 불가"
fi

# T7: 메타 skill(using-specops-ko) — rationalization 차단 문구 존재
# discipline-class 핵심 skill 이 합리화 차단을 명시적으로 포함하는지 검증
META_SKILL="$PLUGIN/skills/using-specops-ko/SKILL.md"
if [ -f "$META_SKILL" ] && grep -qE '합리화.*우회|rationalization|rationalize|우회.*금지' "$META_SKILL"; then
  PASS=$((PASS+1)); echo "PASS: T7 메타 skill 합리화 차단 문구 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T7 메타 skill 합리화 차단 문구 없음 (using-specops-ko)"
fi

# T8: templates/SKILL.md — rationalization-table 섹션 양식 존재
# 신규 discipline-class skill 작성자가 양식을 즉시 참조할 수 있어야 함
if [ -f "$PLUGIN/templates/SKILL.md" ] && grep -q '합리화 차단표' "$PLUGIN/templates/SKILL.md"; then
  PASS=$((PASS+1)); echo "PASS: T8 templates/SKILL.md 합리화 차단표 섹션 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T8 templates/SKILL.md 합리화 차단표 섹션 없음"
fi

# T9: discipline-class skill (frontmatter `^discipline: true`) — 합리화 차단표 존재 + 하한 3
# 한계 고백: 미마킹 신규 discipline skill 은 사각 — 마킹 규약(CLAUDE.md)으로 안내
disc_files=$(grep -l '^discipline: true' "$PLUGIN"/skills/*/SKILL.md 2>/dev/null || true)
disc_count=$(printf '%s' "$disc_files" | grep -c . || true)
disc_missing=()
disc_nored=()
for ds in $disc_files; do
  grep -q '^## 합리화 차단표' "$ds" || disc_missing+=("${ds#"$PLUGIN"/}")
  grep -q '^## 레드 플래그' "$ds" || disc_nored+=("${ds#"$PLUGIN"/}")
done
if [ "$disc_count" -ge 3 ] && [ ${#disc_missing[@]} -eq 0 ] && [ ${#disc_nored[@]} -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T9 discipline marker ${disc_count}종 합리화 차단표·레드 플래그 존재"
else
  FAIL=$((FAIL+1)); echo "FAIL: T9 discipline 하한/차단표 위반 (count=$disc_count, 누락=${disc_missing[*]:-없음}, 레드플래그누락=${disc_nored[*]:-없음})"
fi

# T9.r/T9.s red-green — inner 재귀 1회 (grep 판정만, inner exit code 미사용)
if [ -z "${SPECOPS_T9_INNER:-}" ]; then
  # T9.r 가짜 discipline (차단표 없음) 자동 편입 적발
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/fake-discipline-ko"
  printf -- '---\nname: fake-discipline-ko\ndiscipline: true\n---\n' > "$sb/skills/fake-discipline-ko/SKILL.md"
  for real in systematic-debugging-ko tdd-ko verifying-evidence-ko; do
    mkdir -p "$sb/skills/$real"; cp "$PLUGIN/skills/$real/SKILL.md" "$sb/skills/$real/"
  done
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -q 'FAIL: T9.*fake-discipline-ko'; then
    PASS=$((PASS+1)); echo "PASS: T9.r 가짜 discipline 자동 편입 적발"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T9.r 가짜 discipline 미적발"
  fi
  rm -rf "$sb"

  # T9.s 하한 3 방어 (real 2종만)
  sb=$(mktemp -d) || exit 1
  for real in systematic-debugging-ko tdd-ko; do
    mkdir -p "$sb/skills/$real"; cp "$PLUGIN/skills/$real/SKILL.md" "$sb/skills/$real/"
  done
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -q 'FAIL: T9 discipline 하한/차단표 위반 (count=2'; then
    PASS=$((PASS+1)); echo "PASS: T9.s 하한 3 방어"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T9.s 하한 미방어"
  fi
  rm -rf "$sb"

  # T9.t 레드 플래그 없는 discipline(차단표는 있음) 적발
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/fake-nored-ko"
  printf -- '---\nname: fake-nored-ko\ndiscipline: true\n---\n\n## 합리화 차단표\n\n| 변명 | 실제 |\n|---|---|\n' > "$sb/skills/fake-nored-ko/SKILL.md"
  for real in systematic-debugging-ko tdd-ko verifying-evidence-ko; do
    mkdir -p "$sb/skills/$real"; cp "$PLUGIN/skills/$real/SKILL.md" "$sb/skills/$real/"
  done
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -q 'FAIL: T9 .*레드플래그누락=skills/fake-nored-ko/SKILL.md' && ! printf '%s' "$out" | grep -q '레드플래그누락=.*tdd-ko'; then
    PASS=$((PASS+1)); echo "PASS: T9.t 레드 플래그 없는 discipline 적발(실제 3종은 통과)"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T9.t 레드 플래그 누락 미적발"
  fi
  rm -rf "$sb"
fi

# ── T10 정적 밀도/bloat lint (리포트/정보성) ──
# outer+inner 모두 실행 (meta-test 가 inner 산출 라인을 grep)
T10_BLOAT_MAX=800                 # specops coding-style "800 max" norm
T10_BLOAT_EXCEPTIONS="e2e-test-ko"   # 문서화된 예외 (대규모 리팩터 별개)
T10_DENSITY_MAX=25                # 현 최댓값(22) 위 — 현재 0건 flag, 미래 폭증만 포착
# T10.a bloat: 예외 밖 >800 → FAIL (회귀 가드)
t10_bloat_fail=""
for f in "$PLUGIN"/skills/*/SKILL.md; do
  [ -f "$f" ] || continue
  name=$(basename "$(dirname "$f")")
  lc=$(wc -l < "$f" | tr -d ' ')
  if [ "$lc" -gt "$T10_BLOAT_MAX" ]; then
    case " $T10_BLOAT_EXCEPTIONS " in
      *" $name "*) echo "  INFO: T10.a bloat 예외 $name (${lc}줄 — 문서화 예외)" ;;
      *) t10_bloat_fail="$t10_bloat_fail $name(${lc})" ;;
    esac
  fi
done
if [ -z "$t10_bloat_fail" ]; then
  PASS=$((PASS+1)); echo "PASS: T10.a 예외 밖 >${T10_BLOAT_MAX}줄 bloat 없음"
else
  FAIL=$((FAIL+1)); echo "FAIL: T10.a bloat 예외 밖 >${T10_BLOAT_MAX}줄:$t10_bloat_fail"
fi
# T10.b 밀도: discipline 제외, 임계 초과 → INFO (FAIL 아님 — OVER_CONSTRAINED 는 사용자 판단)
t10_dense=""
for f in "$PLUGIN"/skills/*/SKILL.md; do
  [ -f "$f" ] || continue
  grep -q '^discipline: true' "$f" && continue
  name=$(basename "$(dirname "$f")")
  dc=$(grep -oE "반드시|금지|의무|강제|MUST|NEVER|ALWAYS|절대" "$f" | wc -l | tr -d ' ')
  [ "$dc" -gt "$T10_DENSITY_MAX" ] && t10_dense="$t10_dense $name($dc)"
done
[ -n "$t10_dense" ] && echo "  INFO: T10.b 밀도 임계(${T10_DENSITY_MAX}) 초과 — 검토 권고(단순화 또는 discipline:true):$t10_dense"
PASS=$((PASS+1)); echo "PASS: T10.b 밀도 스캔 완료 (discipline 제외)"

# ── T10 meta-tests (outer only — SPECOPS_T9_INNER 가드로 inner 재귀 차단) ──
if [ -z "${SPECOPS_T9_INNER:-}" ]; then
  # T10.a-red: bloat 예외 목록 밖 >800 skill → 적발(FAIL)
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/huge-ko"; yes '# line' | head -900 > "$sb/skills/huge-ko/SKILL.md"
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -q 'FAIL: T10.a bloat'; then
    PASS=$((PASS+1)); echo "PASS: T10.a-red 예외 밖 >800 적발"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T10.a-red 미적발"
  fi
  rm -rf "$sb"

  # T10.a-green: 예외 목록(e2e-test-ko) >800 → 미적발
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/e2e-test-ko"; yes '# line' | head -900 > "$sb/skills/e2e-test-ko/SKILL.md"
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  # AC-2: FAIL 부재 AND INFO 출력 존재 (정보 출력 계약도 잠금)
  if ! printf '%s' "$out" | grep -q 'FAIL: T10.a bloat' \
     && printf '%s' "$out" | grep -q 'INFO: T10.a bloat 예외 e2e-test-ko'; then
    PASS=$((PASS+1)); echo "PASS: T10.a-green 예외 목록 적용(INFO 출력)"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T10.a-green 예외 미적용 또는 INFO 누락"
  fi
  rm -rf "$sb"

  # T10.b-info: 비-discipline dense(>25) → INFO 출력
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/loud-ko"
  { printf -- '---\nname: loud\n---\n'; for _ in $(seq 1 30); do echo '반드시 금지 의무'; done; } > "$sb/skills/loud-ko/SKILL.md"
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -qE 'T10.b 밀도 임계.*loud-ko'; then
    PASS=$((PASS+1)); echo "PASS: T10.b-info 비discipline dense INFO"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T10.b-info INFO 누락"
  fi
  rm -rf "$sb"

  # T10.b-exempt: discipline:true dense → INFO 미출력(제외)
  sb=$(mktemp -d) || exit 1
  mkdir -p "$sb/skills/dense-ko"
  { printf -- '---\ndiscipline: true\n---\n'; for _ in $(seq 1 30); do echo '반드시 금지 의무'; done; } > "$sb/skills/dense-ko/SKILL.md"
  out=$(SPECOPS_T9_INNER=1 SPECOPS_PLUGIN_ROOT="$sb" bash "$SELF" 2>&1)
  if printf '%s' "$out" | grep -qE 'T10.b 밀도 임계.*dense-ko'; then
    FAIL=$((FAIL+1)); echo "FAIL: T10.b-exempt discipline 밀도 미제외"
  else
    PASS=$((PASS+1)); echo "PASS: T10.b-exempt discipline 밀도 제외"
  fi
  rm -rf "$sb"
fi

# T11: skills/engine/* 유령 경로 금지 (플랫 skills/<name>/SKILL.md 만)
if command -v rg >/dev/null 2>&1; then
  eng=$(rg -l 'skills/engine/' "$PLUGIN/skills" "$PLUGIN/commands" "$PLUGIN/scripts/README.md" --glob '*.md' 2>/dev/null || true)
else
  eng=$(grep -rl 'skills/engine/' "$PLUGIN/skills" "$PLUGIN/commands" "$PLUGIN/scripts/README.md" 2>/dev/null || true)
fi
if [ -z "$eng" ]; then
  PASS=$((PASS+1)); echo "PASS: T11 skills/engine/ 유령 경로 0건"
else
  FAIL=$((FAIL+1)); echo "FAIL: T11 skills/engine/ 잔존: $eng"
fi

# T12: specops_version 하한 단언 (FID 20261005-version-stamp-cleanup · outer 전용)
# 하한 근거: release.sh pre-flight 경고가 v2.0.0·v2.1.0 에서 가리킨 6파일의 값을, 인접 태그 쌍 git diff 에서
#   푸터·스탬프 줄 외 변경이 있는 마지막 릴리즈로 실측한 것이다. 하한이라 이후 정상 상향은 통과한다.
if [ -z "${SPECOPS_T9_INNER:-}" ]; then
  _ver_ge() { # $1 >= $2 — X.Y.Z 숫자 비교(bash 3.2: 연관 배열·sort -V 비의존)
    local IFS=.
    set -- $1 $2
    [ "${1:-0}" -gt "${4:-0}" ] && return 0
    [ "${1:-0}" -lt "${4:-0}" ] && return 1
    [ "${2:-0}" -gt "${5:-0}" ] && return 0
    [ "${2:-0}" -lt "${5:-0}" ] && return 1
    [ "${3:-0}" -ge "${6:-0}" ]
  }
  # T12.c: 비교 헬퍼 자체 — 숫자 비교(사전식 아님)·경계 동치·하위 판정
  if _ver_ge 10.0.0 2.1.0 && _ver_ge 2.10.0 2.9.0 && _ver_ge 2.1.0 2.1.0 && ! _ver_ge 2.0.9 2.1.0 && ! _ver_ge 1.99.9 2.0.0; then
    PASS=$((PASS+1)); echo "PASS: T12.c _ver_ge 숫자 비교·경계 동치·하위 판정"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T12.c _ver_ge 비교 오판"
  fi
  _fm_ver() { awk 'BEGIN{n=0} /^---/{n++; if(n==2)exit} /^specops_version:/{print $2; exit}' "$1" 2>/dev/null; }
  for pair in commands/start-all.md:2.1.0 skills/implementing-ko/SKILL.md:2.1.0 skills/planning-ko/SKILL.md:2.1.0 \
              skills/decomposing-ko/SKILL.md:2.0.0 skills/specifying-ko/SKILL.md:2.0.0 skills/verifying-evidence-ko/SKILL.md:2.0.0; do
    f=${pair%%:*}; floor=${pair##*:}
    cur=$(_fm_ver "$PLUGIN/$f")
    if printf '%s' "$cur" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' && _ver_ge "$cur" "$floor"; then
      PASS=$((PASS+1)); echo "PASS: T12.a $f 스탬프 $cur ≥ 하한 $floor"
    else
      FAIL=$((FAIL+1)); echo "FAIL: T12.a $f 스탬프 '$cur' < 하한 $floor (또는 형식 오류)"
    fi
  done
  sv=$(_fm_ver "$PLUGIN/commands/start-all.md")
  fv=$(grep -m1 '^\*specops-ko v' "$PLUGIN/commands/start-all.md" | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -1 | tr -d v)
  if [ -n "$fv" ] && [ "$fv" = "$sv" ]; then
    PASS=$((PASS+1)); echo "PASS: T12.b start-all 푸터 v$fv = frontmatter $sv"
  else
    FAIL=$((FAIL+1)); echo "FAIL: T12.b start-all 푸터 'v$fv' ≠ frontmatter '$sv'"
  fi
fi


# T13: skill·command 본문에 `$<숫자>` 금지 (인자 치환 — 20261120 실측)
#   Claude Code 는 skill·command 본문의 `$0`·`$1`… 을 호출 인자로 바꾼다. `/x alpha beta` 로 부르면
#   `awk '{print $1}'` 이 `awk '{print beta}'` 가 되어 모델에 전달된다. 백슬래시 이스케이프(`\$1`)는
#   **인자가 없어도** 백슬래시가 벗겨져 `$1` 이 되므로 heredoc 안의 `\$0` 도 깨진다.
#   치환을 타지 않는 표기를 쓴다 — bash 위치 인자는 `${1}`, awk 필드는 `$(1)`.
_argsub_pat='\$[0-9]'
# T13.a: 판정식 자체의 양성·음성 대조 — 이 식이 아무것도 못 잡으면 T13.b 는 항상 통과한다
_ctl_bad=$(printf '%s\n' "awk '{print \$1}'" 'x="\$0"' | grep -cE "$_argsub_pat")
_ctl_ok=$(printf '%s\n' 'x="${1}"' "awk '{print \$(1)}'" '$ARGUMENTS' '${CLAUDE_PLUGIN_ROOT}' | grep -cE "$_argsub_pat")
if [ "$_ctl_bad" -eq 2 ] && [ "$_ctl_ok" -eq 0 ]; then
  PASS=$((PASS+1)); echo "PASS: T13.a 인자 치환 판정식 대조 (잡을 것 2/2 · 안 잡을 것 0/4)"
else
  FAIL=$((FAIL+1)); echo "FAIL: T13.a 판정식 대조 — bad=$_ctl_bad(기대 2) ok=$_ctl_ok(기대 0)"
fi
# T13.b: 실제 본문 전수
_argsub_hits=$(grep -nE "$_argsub_pat" "$PLUGIN"/skills/*/SKILL.md "$PLUGIN"/commands/*.md 2>/dev/null | sed "s#^$PLUGIN/##")
if [ -z "$_argsub_hits" ]; then
  PASS=$((PASS+1)); echo "PASS: T13.b skill·command 본문에 \$<숫자> 0건"
else
  FAIL=$((FAIL+1)); echo "FAIL: T13.b 인자 치환에 깨지는 표기 — \${1}(bash)·\$(1)(awk) 로 바꾼다:"
  printf '%s\n' "$_argsub_hits" | cut -c1-160 | sed 's/^/    /'
fi

# T14: 긴 skill 본문의 압축 대비 (20261120 실측)
#   자동 압축 뒤 Claude Code 는 호출된 skill 을 **앞 20,000 글자만** 다시 붙이고 끝에
#   `[... skill content truncated for compaction; use Read on the skill path …]` 를 단다(글자 수 기준 — 토큰·바이트 아님).
#   그 뒤에 있는 규칙·`## 다음 skill` 절은 컨텍스트에서 사라진다. 실측(실제 implementing-ko 사본 · 2만 자 뒤 규칙 1줄 ·
#   규칙을 언급하지 않는 상황 질문): 상단 안내가 없으면 0/6 이 그 규칙을 적용했고(파일을 다시 읽지 않는다), 있으면 5/6 이 적용했다.
#   그래서 (a) 긴 본문은 맨 위에 안내 블록을 두고 (b) 긴 본문의 목록을 잠가 새로 늘지 않게 한다.
_long_limit=19500    # 20,000 에서 여유 — 첨부 전체가 20,000자라 남는 본문은 그보다 조금 짧다
# 20261206: decomposing·implementing·planning·specifying·verifying-evidence 는 조건부 절을 같은 폴더 보조 문서로 옮겨 상한 아래로 내렸다.
#   e2e-test-ko 는 사용자가 /e2e-test 로만 부르는 수동 skill 이라(chain 안에서 압축을 겪을 일이 드물다) 안내 블록으로 둔다.
_long_allow="e2e-test-ko"
_long_now=""; _long_noguide=""
for _f in "$PLUGIN"/skills/*/SKILL.md; do
  _n=$(basename "$(dirname "$_f")")
  _len=$(perl -CSD -0777 -ne 'print length($_)' "$_f" 2>/dev/null)
  [ -n "$_len" ] || { FAIL=$((FAIL+1)); echo "FAIL: T14 글자 수를 셀 수 없다 — $_n (perl 필요)"; continue; }
  [ "$_len" -gt "$_long_limit" ] || continue
  _long_now="$_long_now $_n"
  # 안내는 본문 앞 1,500자 안에 있어야 한다 — 뒤에 두면 그것부터 잘린다
  perl -CSD -0777 -ne 'exit(index(substr($_,0,1500),"truncated for compaction") >= 0 ? 0 : 1)' "$_f" || _long_noguide="$_long_noguide $_n"
done
if [ -z "$_long_noguide" ]; then
  PASS=$((PASS+1)); echo "PASS: T14.a ${_long_limit}자 넘는 본문은 모두 앞 1,500자 안에 압축 대비 안내가 있다 ($(echo $_long_now | wc -w | tr -d ' ')개)"
else
  FAIL=$((FAIL+1)); echo "FAIL: T14.a 압축 대비 안내 없음(본문 ${_long_limit}자 초과):$_long_noguide"
fi
_long_new=""
for _n in $_long_now; do case " $_long_allow " in *" $_n "*) ;; *) _long_new="$_long_new $_n" ;; esac; done
if [ -z "$_long_new" ]; then
  PASS=$((PASS+1)); echo "PASS: T14.b ${_long_limit}자 넘는 본문이 새로 늘지 않았다"
else
  FAIL=$((FAIL+1)); echo "FAIL: T14.b 본문이 ${_long_limit}자를 넘었다 — 뒤쪽을 보조 파일로 나누거나, 안내 블록을 넣고 이 테스트의 _long_allow 에 사유와 함께 올린다:$_long_new"
fi
# T14.c: 본문이 「같은 디렉터리 `<파일>.md`」로 가리키는 보조 문서는 그 skill 폴더에 실재한다
#   (보조 문서로 옮긴 규칙은 포인터가 끊기면 아무도 읽지 않는다 — 이름을 바꾸거나 지울 때 여기서 걸린다)
_ptr_miss=""; _ptr_n=0
for _f in "$PLUGIN"/skills/*/SKILL.md "$PLUGIN"/skills/*/procedure.md; do
  _d=$(dirname "$_f")
  for _p in $(grep -oE '같은 디렉터리 `[A-Za-z0-9._-]+\.md`' "$_f" | sed -E 's/.*`([^`]+)`/\1/' | sort -u); do
    _ptr_n=$((_ptr_n+1))
    [ -f "$_d/$_p" ] || _ptr_miss="$_ptr_miss $(basename "$_d")/$_p"
  done
done
if [ -z "$_ptr_miss" ] && [ "$_ptr_n" -ge 20 ]; then
  PASS=$((PASS+1)); echo "PASS: T14.c 「같은 디렉터리」 포인터 ${_ptr_n}개가 모두 실재 파일을 가리킨다"
else
  FAIL=$((FAIL+1)); echo "FAIL: T14.c 끊긴 포인터(${_ptr_n}개 중):${_ptr_miss:- 없음 — 포인터 수가 20 미만(추출이 깨졌다)}"
fi

# T14.d: 본문을 procedure.md 로 옮긴 skill (20261225) — 압축 뒤 끝난 단계의 본문이 되붙지 않게 SKILL.md 를 얇게 둔다.
#   얇은 SKILL.md 만 대화에 남으므로 거기에 ① 절대 경로로 풀리는 본문 위치 ② 압축 뒤 다시 읽으라는 규칙 ③ 다음 skill 이 있어야 하고,
#   다시 두꺼워지면(5,000자 초과) 옮긴 뜻이 없어진다. 본문은 19,500자를 넘기지 않는다(Read 한 번에 끝까지 읽히게). 본문에는 플러그인 루트 변수를 바꿔 쓰라는 안내가 있어야 한다.
_thin_bad=""; _thin_n=0
for _p in "$PLUGIN"/skills/*/procedure.md; do
  [ -f "$_p" ] || continue
  _thin_n=$((_thin_n+1)); _d=$(dirname "$_p"); _n=$(basename "$_d"); _s="$_d/SKILL.md"
  _len=$(perl -CSD -0777 -ne 'print length($_)' "$_s")
  _plen=$(perl -CSD -0777 -ne 'print length($_)' "$_p")
  { [ "$_len" -le 5000 ] && [ "${_plen:-99999}" -le 19500 ] && grep -qF "\${CLAUDE_PLUGIN_ROOT}/skills/$_n/procedure.md" "$_s" && grep -qF '대화가 압축된 뒤' "$_s" \
    && grep -qF '다시 Read 한다' "$_s" && grep -qF '일부만 보지 않는다' "$_s" && grep -q '^## 다음 skill' "$_s" && grep -qF '플러그인 루트 절대경로' "$_p"; } || _thin_bad="$_thin_bad $_n"
done
if [ -z "$_thin_bad" ] && [ "$_thin_n" -ge 1 ]; then
  PASS=$((PASS+1)); echo "PASS: T14.d 본문을 옮긴 skill ${_thin_n}개 — 얇은 안내·절대 경로·압축 뒤 다시 읽기·다음 skill"
else
  FAIL=$((FAIL+1)); echo "FAIL: T14.d 본문을 옮긴 skill(${_thin_n}개) 규칙 위반:${_thin_bad:- 대상 없음}"
fi

# T14.e: 구현 절차가 부모 커밋 메시지의 `Task:` 줄을 지시한다 (20261225 — 실주행 4번 중 2번, 이 줄이 없어 훅이 커밋을 막았다)
if grep -F '커밋 분리' "$PLUGIN/skills/implementing-ko/procedure.md" | grep -qF 'Task: <task-id>'; then
  PASS=$((PASS+1)); echo "PASS: T14.e 구현 절차에 커밋 메시지 Task 줄 지시"
else
  FAIL=$((FAIL+1)); echo "FAIL: T14.e 구현 절차에 커밋 메시지 Task 줄 지시가 없다"
fi

# T15: 추적 파일에 개인 절대 경로가 없다 (20261123 — 공개 저장소에 작업자 홈 경로 4곳이 들어가 있었다).
#   예시용 이름(me·mac·x·dev·someone·secret)만 허용한다. 진짜 사용자 이름이 보이면 `/home/dev/project/` 같은 중립 경로로 바꾼다.
_pp_bad=$(cd "$PLUGIN" && git grep -noE '/Users/[A-Za-z0-9._-]+' -- . ':!CHANGELOG.md' ':!docs/CHANGELOG-v*.md' 2>/dev/null | grep -vE '/Users/(me|mac|x|dev|someone|secret)$' | cut -d: -f1,3 | sort -u | head -5)
if [ -z "$_pp_bad" ] && git -C "$PLUGIN" rev-parse --git-dir >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS: T15.a 추적 파일에 작업자 개인 홈 경로가 없다"
elif ! git -C "$PLUGIN" rev-parse --git-dir >/dev/null 2>&1; then
  PASS=$((PASS+1)); echo "PASS: T15.a (git 저장소가 아니라 건너뜀)"
else
  FAIL=$((FAIL+1)); echo "FAIL: T15.a 개인 홈 경로:"; printf '%s\n' "$_pp_bad" | sed 's/^/  /'
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
