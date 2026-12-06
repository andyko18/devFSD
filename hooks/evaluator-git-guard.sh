#!/usr/bin/env bash
# specops-ko evaluator-git-guard — pretool-governance.sh 가 source 하는 판정 함수 (20261207)
#   평가자 에이전트(agents/*.md frontmatter `role: evaluator`)는 read-only 다. Write/Edit 는 frontmatter 로 박탈되지만
#   Bash 는 남아 있어 git 으로 저장소 상태를 바꿀 수 있었다 — 실주행(20261207)에서 code-reviewer-ko 가 스테이징본만
#   시험하려고 사용자 저장소에 `git stash push --keep-index` 를 실행했다(뒤에 drop 했지만 중간에 실패하면 작업이 stash 에 묶인다).
#   여기서는 **명령 위치의 git 하위명령**만 본다: 읽기 목록에 있으면 통과, 그 밖은 막는다(모르는 하위명령 = 쓰기로 본다).
#   인용·heredoc 본문은 호출자가 벗긴 뒤 넘긴다(tool_cmd_scan). `bash -c '…'` 같은 래퍼 안쪽은 보지 않는다 —
#   pretool 의 F-3 경계와 같다(정직한 실수를 막는 장치이지 적대적 경계가 아니다).

# 평가자인가 — $1 = 훅 입력의 agent_type(`devfsd:<name>`) · $2 = 플러그인 루트.
#   목록을 복제하지 않는다: 에이전트 정의 파일의 frontmatter 가 단일 소스다. 다른 플러그인의 같은 이름 에이전트는 대상이 아니다.
_is_evaluator_agent() {
  local name f
  case "${1:-}" in devfsd:*) name=${1#devfsd:} ;; *) return 1 ;; esac
  case "$name" in ''|*[!a-z0-9-]*) return 1 ;; esac
  f="${2:-}/agents/$name.md"
  [ -f "$f" ] || return 1
  awk 'NR==1 && $0!="---"{exit 1} NR>1 && $0=="---"{exit 1} /^role:[[:space:]]*evaluator[[:space:]]*$/{found=1; exit 0} END{exit !found}' "$f"
}

# 저장소를 바꾸는 git 호출이 있으면 그 꼴(`git <하위명령> …` 앞 몇 낱말)을 한 줄 내고 rc 0, 없으면 rc 1.
#   $1 = 인용·heredoc 을 벗긴 명령.
_git_write_call() {
  printf '%s\n' "${1:-}" | tr ';&|(){}`' '\n\n\n\n\n\n\n\n' | awk '
    function has(re,   k) { for (k = j + 1; k <= n; k++) if (t[k] ~ re) return 1; return 0 }
    function positional(   k) { for (k = j + 1; k <= n; k++) if (t[k] !~ /^-/) return 1; return 0 }
    function nextword() { return (j + 1 <= n) ? t[j + 1] : "" }
    {
      n = split($0, t, /[[:space:]]+/)
      i = 1
      while (i <= n && t[i] == "") i++
      # 명령 위치까지 건너뛴다: 환경 할당 · 제어 낱말 · 감싸는 명령과 그 옵션
      while (i <= n) {
        if (t[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || t[i] ~ /^(then|do|else|if|elif|while|until|!|time|nohup|command|builtin|exec|env|sudo|xargs)$/ || (i > 1 && t[i] ~ /^-/)) { i++; continue }
        break
      }
      if (i > n || (t[i] != "git" && t[i] !~ /\/git$/)) next
      # git 전역 옵션: 값을 따로 받는 것은 한 낱말 더 건너뛴다
      j = i + 1
      while (j <= n && t[j] ~ /^-/) {
        if (t[j] ~ /^(-C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env)$/) j++
        j++
      }
      if (j > n || t[j] == "") next
      sub_ = t[j]; nw = nextword(); bad = 1
      if (sub_ ~ /^(status|diff|log|show|blame|annotate|ls-files|ls-tree|ls-remote|rev-parse|rev-list|cat-file|grep|merge-base|describe|shortlog|name-rev|for-each-ref|show-ref|show-branch|diff-tree|diff-index|diff-files|check-ignore|check-attr|check-ref-format|var|help|version|count-objects|whatchanged|range-diff|cherry|verify-commit|verify-tag|archive|clone|init)$/) bad = 0
      else if (sub_ == "stash") bad = (nw != "list" && nw != "show")
      else if (sub_ == "worktree") bad = (nw != "list")
      else if (sub_ == "notes") bad = (nw != "list" && nw != "show")
      else if (sub_ == "reflog") bad = !(nw == "" || nw == "show" || nw ~ /^-/)
      else if (sub_ == "submodule") bad = !(nw == "" || nw == "status" || nw == "summary")
      else if (sub_ == "remote") bad = !(nw == "" || nw == "-v" || nw == "--verbose" || nw == "show" || nw == "get-url")
      else if (sub_ == "apply") bad = !has("^--(check|stat|numstat|summary)$")
      else if (sub_ == "checkout-index") bad = !has("^--prefix(=|$)")
      else if (sub_ == "format-patch") bad = !has("^--stdout$")
      else if (sub_ == "config") bad = !(nw == "get" || nw == "list" || has("^--(get|get-all|get-regexp|get-urlmatch|list)$|^-l$"))
      else if (sub_ == "branch" || sub_ == "tag") {
        bad = has("^-(d|D|m|M|c|C|f|u|a?e)$|^--(delete|move|copy|force|set-upstream-to.*|unset-upstream|edit-description|annotate|sign)$")
        if (!bad && positional() && !has("^--(list|contains|no-contains|merged|no-merged|points-at|show-current)(=|$)|^-l$")) bad = 1
      }
      if (bad) {
        out = t[i]; for (k = i + 1; k <= j + 1 && k <= n; k++) out = out " " t[k]
        print out; found = 1; exit
      }
    }
    END { exit !found }'
}
