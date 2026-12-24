#!/usr/bin/env bash
# library-only — 기본 경로가 계약 문서(memory/api-spec.md · memory/data-model.md)의 변경을 안다 (20261224).
#
# 왜: 봉인이 보는 변경 파일 목록은 `.specops/` 를 뺀다. 그래서 종전엔 계약 문서를 고쳐야 하면 풀 경로로 올렸다
#   (하류 승격 17건 중 9건 · 그것만이 이유인 6건은 계획 리뷰 Critical 0). 기본 경로에 남기려면 "무엇이 바뀌었나" 를
#   모델의 기억이 아니라 파일로 알아야 전문가 검토와 승인을 요구할 수 있다.
# 어떻게: start 가 사본을 떠 두고(`<FID>/contract-base/`) 그것과 견준다 — `.specops/` 를 커밋하지 않는 저장소에서도 된다.
#   사본이 없는 FID(이 기능 이전에 시작)는 바뀐 것을 알 수 없어 빈 답을 낸다.
# 인자 공통: <SPECOPS> <FID>

CD_DOCS="api-spec.md data-model.md"
_CD_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

cd_snapshot() {
  local d="$1/$2/contract-base" f
  [ ! -L "$d" ] || return 1
  [ ! -f "$d/.taken" ] || return 0   # 다시 시작해도 처음 사본을 지킨다 — 이미 고친 문서를 기준으로 삼지 않는다
  mkdir -p "$d" || return 1
  for f in $CD_DOCS; do
    [ ! -f "$1/memory/$f" ] || cp "$1/memory/$f" "$d/$f" || return 1
  done
  _cd_base "$1" > "$d/base.txt"
  : > "$d/.taken"
}

# 이 작업이 기본 브랜치에서 갈라진(또는 마지막으로 합친) 커밋 — 알 수 없으면 빈 답(반영하지 않는다 = 막는 쪽).
#   기준은 기본 브랜치 하나뿐이다. 여러 브랜치에서 가장 뒤를 고르면, 내 커밋을 담은 통합 브랜치 하나로 내 변경이 "남의 것" 이 된다(리뷰 재현).
#   원격이 있으면 원격만 본다. 로컬뿐이면 내 커밋이 이미 섞였을 수 있어(_cd_own_in) 그때는 반영하지 않는다.
#   한계: 원격이 없는 저장소에서 rebase·빨리 감기로 합치면 남의 변경도 이 작업의 변경으로 보인다(막는 쪽으로 틀린다).
#         반대로 로컬 기본 브랜치에 작업 도중 squash 로 합친 내 변경은 가려내지 못한다(조상 관계가 남지 않는다).
_cd_base() {
  local def ref
  def=$(cd "$1" 2>/dev/null && . "$_CD_HERE/base-branch.sh" 2>/dev/null && specops_default_branch 2>/dev/null)
  def="${def#origin/}"
  [ -n "$def" ] && [ "$(git -C "$1" symbolic-ref -q --short HEAD 2>/dev/null)" != "$def" ] || return 0
  ref="refs/remotes/origin/$def"
  git -C "$1" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1 || ref="refs/heads/$def"
  git -C "$1" merge-base HEAD "$ref" 2>/dev/null
}
# <SPECOPS> <옛 기준> <새 기준> <문서> — rc 0 = 로컬 기본 브랜치에 이 브랜치의 커밋이 들어가 있을 수 있다
_cd_own_in() {
  local def c
  def=$(cd "$1" && . "$_CD_HERE/base-branch.sh" 2>/dev/null && specops_default_branch 2>/dev/null)
  ! git -C "$1" rev-parse -q --verify "refs/remotes/origin/${def#origin/}^{commit}" >/dev/null 2>&1 || return 1
  [ "$3" != "$(git -C "$1" rev-parse HEAD 2>/dev/null)" ] || return 0
  for c in $(git -C "$1" rev-list --first-parent --no-merges "$2..HEAD" -- "./memory/$4" 2>/dev/null); do
    ! git -C "$1" merge-base --is-ancestor "$c" "$3" 2>/dev/null || return 0
  done
  return 1
}

# 기본 브랜치를 합쳤으면 거기서 온 계약 변경을 사본들에 반영한다 — 남의 변경을 이 작업의 변경으로 세지 않게.
#   같은 줄을 둘 다 고쳐 합칠 수 없으면: 시작 사본은 그대로(이 작업의 변경으로 보인다) · 승인/봉인 사본은 지운다(다시 승인/봉인).
cd_sync() {
  local d="$1/$2/contract-base" old new f s c o n
  [ -f "$d/.taken" ] && [ ! -L "$d" ] || return 0
  old=$(cat "$d/base.txt" 2>/dev/null); new=$(_cd_base "$1")
  [ -n "$old" ] && [ -n "$new" ] && [ "$old" != "$new" ] || return 0
  for f in $CD_DOCS; do ! _cd_own_in "$1" "$old" "$new" "$f" || return 0; done
  o="$d/.old"; n="$d/.new"
  for f in $CD_DOCS; do
    git -C "$1" show "$old:./memory/$f" > "$o" 2>/dev/null || rm -f "$o"
    git -C "$1" show "$new:./memory/$f" > "$n" 2>/dev/null || rm -f "$n"
    [ -f "$o" ] || [ -f "$n" ] || continue
    ! cmp -s "$o" "$n" || continue
    for s in . approved sealed; do
      [ -d "$d/$s" ] || continue
      c="$d/$s/$f"
      if [ ! -f "$n" ]; then ! cmp -s "$c" "$o" || rm -f "$c"
      elif [ ! -f "$c" ]; then [ "$s" = approved ] || [ -f "$o" ] || cp "$n" "$c"
      else
        [ -f "$o" ] || : > "$o"
        if git merge-file -p -q "$c" "$o" "$n" > "$d/.merged" 2>/dev/null; then mv "$d/.merged" "$c"
        elif [ "$s" != . ]; then rm -f "$c"; fi
      fi
    done
  done
  rm -f "$o" "$n" "$d/.merged"
  printf '%s' "$new" > "$d/base.txt"
}

# 바뀐 문서 이름(공백 구분 · 없으면 빈 줄). 새로 생긴 문서와 지워진 문서도 바뀐 것이다.
cd_changed() {
  local d="$1/$2/contract-base" f out=""
  [ -f "$d/.taken" ] || return 0
  for f in $CD_DOCS; do
    [ -f "$d/$f" ] || [ -f "$1/memory/$f" ] || continue
    cmp -s "$d/$f" "$1/memory/$f" || out="${out:+$out }$f"
  done
  printf '%s' "$out"
}

_cd_baseline() { awk '/<!--[[:space:]]*foundation-baseline:start/ { on = 1 } on { print } /<!--[[:space:]]*foundation-baseline:end/ { on = 0 }' "$1" 2>/dev/null; }

# 여러 기능이 함께 쓰는 계약을 건드렸는가 — foundation-baseline 구간이 달라졌거나 문서가 지워졌다. rc 0 = 그렇다.
cd_shared_changed() {
  local d="$1/$2/contract-base" f
  for f in $(cd_changed "$1" "$2"); do
    [ -f "$d/$f" ] || continue
    [ -f "$1/memory/$f" ] || return 0
    [ "$(_cd_baseline "$d/$f")" = "$(_cd_baseline "$1/memory/$f")" ] || return 0
  done
  return 1
}

# 바뀐 문서 → 위험 신호 이름(basic-path.sh 의 신호와 같은 이름 — 전문가·데이터 보존 기준이 그대로 따라온다)
cd_signals() {
  local f out=""
  for f in $(cd_changed "$1" "$2"); do
    case "$f" in api-spec.md) out="$out public_api" ;; data-model.md) out="$out db_schema" ;; esac
  done
  ! cd_shared_changed "$1" "$2" || out="$out shared_contract"
  printf '%s' "$out"
}

# 사람이 볼 변경 줄 — `CONTRACT: <문서>` 아래에 더한 줄(+)과 뺀 줄(-)
cd_show() {
  local d="$1/$2/contract-base" f a b
  for f in $(cd_changed "$1" "$2"); do
    a="$d/$f"; [ -f "$a" ] || a=/dev/null
    b="$1/memory/$f"; [ -f "$b" ] || b=/dev/null
    echo "CONTRACT: $f"
    diff -U0 "$a" "$b" | sed -e '1,2d' -e '/^@@/d' -e '/^[-+][[:space:]]*$/d'
  done
}

# 승인·봉인 때의 사본 — 봉인과 마무리가 지금 문서와 견준다. <SPECOPS> <FID> <approved|sealed>
cd_keep() {
  local d="$1/$2/contract-base" f
  [ -f "$d/.taken" ] || return 0
  rm -rf "${d:?}/$3" && mkdir -p "$d/$3" || return 1
  for f in $CD_DOCS; do
    [ -f "$1/memory/$f" ] || continue
    if [ "$3" = approved ]; then case " $(cd_changed "$1" "$2") " in *" $f "*) ;; *) continue ;; esac; fi
    cp "$1/memory/$f" "$d/$3/$f" || return 1
  done
}

# 견줄 내용 — 줄 끝 공백 · 표 행의 공백 · 표의 상태 칸(2xx·3xx 가 든 숫자 칸)에 적힌 오류 코드(4xx·5xx)만 뺀다. 그 밖은 전부 계약이다(인증·요청·응답·타입·설명).
#   빼는 것을 넓히지 않는다: 앞 두 칸만 봤더니 인증 칸을 없애도 지나갔다(리뷰 재현).
_cd_norm() {
  LC_ALL=C awk '
    { sub(/[ \t\r]+$/, "") } $0 == "" { next }   # 표가 아닌 줄의 들여쓰기는 남긴다 — YAML 은 들여쓰기가 구조다
    /^[ \t]*\|/ { gsub(/[ \t]/, ""); n = split($0, c, "|"); out = ""
      for (i = 2; i < n; i++) { x = c[i]; gsub(/·/, "", x); gsub(/[,\/]/, "", x); y = x; gsub(/[45][0-9][0-9]/, "", y)
        if (x ~ /^([2-5][0-9][0-9])+$/ && y ~ /^([23][0-9][0-9])+$/) c[i] = y
        out = out "|" c[i] }
      print out "|" c[n]; next }
    { print }' "$1"
}
# <옛 문서> <새 문서> — rc 0 = 계약이 달라졌다(오류 상태 코드 보충 말고 무엇이든)
_cd_structural() { [ "$(_cd_norm "$1")" != "$(_cd_norm "$2")" ]; }

# 승인받지 않은 계약 변경 — 승인한 적이 없거나, 승인 뒤 계약이 달라졌다 / 승인 뒤 오류 상태 코드만 보충한 문서
cd_unapproved() {
  local d="$1/$2/contract-base/approved" f
  for f in $(cd_changed "$1" "$2"); do
    if [ ! -f "$d/$f" ] || { [ -f "$1/memory/$f" ] && _cd_structural "$d/$f" "$1/memory/$f"; }; then printf '%s ' "$f"; fi
  done
}
cd_revised() {
  local d="$1/$2/contract-base/approved" f un
  un=" $(cd_unapproved "$1" "$2") "
  for f in $(cd_changed "$1" "$2"); do
    case "$un" in *" $f "*) continue ;; esac
    cmp -s "$d/$f" "$1/memory/$f" || printf '%s ' "$f"
  done
}

# 다시 승인할 때 — 전문가가 보지 못한 계약이면 그 보고서를 `.prev` 로 옮긴다(봉인이 새 보고서를 요구한다). cd_keep approved **전에** 부른다.
cd_retire_reports() {
  local f r
  for f in $(cd_unapproved "$1" "$2"); do
    case "$f" in api-spec.md) r=api ;; *) r=db ;; esac
    [ -f "$1/$2/experts/$r.md" ] || continue
    mv "$1/$2/experts/$r.md" "$1/$2/experts/$r.md.prev" || return 1
    echo "EXPERT-STALE: experts/$r.md — 바뀐 계약을 보지 못한 보고서라 .prev 로 옮겼다. plan 뒤 그 전문가를 다시 부른다"
  done
}

# 봉인 뒤 바뀐 문서(봉인 기록이 없으면 빈 답)
cd_after_seal() {
  local d="$1/$2/contract-base/sealed" f
  [ -d "$d" ] || return 0
  for f in $CD_DOCS; do
    [ -f "$d/$f" ] || [ -f "$1/memory/$f" ] || continue
    cmp -s "$d/$f" "$1/memory/$f" || printf '%s ' "$f"
  done
}
