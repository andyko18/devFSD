#!/usr/bin/env bash
# specops-ko unattended-push-guard — pretool-governance.sh 가 source 하는 판정 함수 (20261213)
#   무인 일괄 실행(/start-all-auto)은 사람이 보지 않는 동안 커밋·push 를 이어 간다. 지시문은 `feat/<BATCH_ID>` 만 push 하라고
#   적지만 훅에는 기본 브랜치 push·강제 push·PR 병합을 막는 규칙이 없었다 — 헛돈 실행 하나가 main 을 바꿀 수 있었다.
#   여기서는 무인 실행 중일 때만 그 셋을 막는다. 사람이 보는 세션·release.sh(스크립트 안의 push)는 판정 밖이다.
#   인용·heredoc 본문은 호출자가 벗긴 뒤 넘긴다(tool_cmd_scan). `bash -c '…'` 래퍼 안쪽은 보지 않는다 — F-3 경계와 같다.

# 무인 일괄 실행 중인가 — 진행 중 batch(ACTIVE 마커) 가운데 §auto 로 도는 것이 있으면 rc 0 과 BATCH_ID 한 줄.
#   §auto 판별: 그 batch 의 FID 명세(`**§batch**: <id>`)에 `**§auto**: true` 가 있다(start-all-auto 가 셋째 줄 `auto: true` 로 심는다).
#   오래된 마커는 보지 않는다: 중단된 batch 의 ACTIVE 는 지워지지 않고 남는다(pretool `_batch_pr_gate` 주석). queue.md 가
#   UNATTENDED_STALE_MIN 분(기본 1440 = 24시간) 넘게 안 바뀌었으면 끝난 실행으로 본다 — 엉뚱한 날의 사람 push 를 막지 않게.
_unattended_batch() {
  local m d id stale=${UNATTENDED_STALE_MIN:-1440} s
  for m in .specops/batch-*/ACTIVE; do
    [ -f "$m" ] || continue
    d=$(dirname "$m"); id=$(basename "$d")
    [ -f "$d/queue.md" ] || continue
    [ -n "$(find "$d/queue.md" -mmin "-$stale" 2>/dev/null)" ] || continue
    # 사람이 보는 batch 는 무인이 아니다(20261222): /start-all 의 §일괄·--step 은 queue 머리에 `mode:` 줄을 남기고
    #   /start-all-auto 의 queue 에는 그 줄이 없다. §일괄 도 FR 명세에 `§auto: true` 가 적히므로 라벨만으로는 가르지 못한다.
    grep -qE '^[>[:space:]]*mode:[[:space:]]*(일괄|step)' <<< "$(head -20 "$d/queue.md" 2>/dev/null)" && continue
    for s in .specops/*/spec.md; do
      [ -f "$s" ] || continue
      grep -qF "**§batch**: $id" "$s" 2>/dev/null || continue
      grep -qE '^\*\*§auto\*\*:[[:space:]]*true' "$s" 2>/dev/null && { printf '%s\n' "$id"; return 0; }
    done
  done
  return 1
}

# 막을 호출이 있으면 그 꼴 한 줄과 rc 0, 없으면 rc 1.
#   $1 = 인용·heredoc 을 벗긴 명령 · $2 = 기본 브랜치(모르면 빈 값 → main·master 로 본다) · $3 = 현재 브랜치
#   막는 것: `gh pr merge` · `git push` 의 강제(-f·--force*·+refspec · 묶은 짧은 플래그 -fu)·삭제(--delete·-d·:dst · -ud)·
#            --mirror·--all·--branches · 대상이 기본 브랜치인 refspec · refspec 없는 push 인데 현재 브랜치가 기본 브랜치 ·
#            `gh api` 의 쓰기(-X 가 GET 아님, 또는 -f·-F·--field·--raw-field·--input)가 PR 병합(…/pulls/N/merge·…/merges)·
#            ref(…/git/refs)·릴리즈(…/releases)·파일(…/contents/)·graphql 로 가는 것 · `gh release create|delete|edit|upload`.
#   graphql 은 질의 본문이 인용 안이라 벗긴 뒤에는 변경(mutation)과 조회를 가르지 못한다 — 필드를 준 graphql 은 모두 막는다
#   (무인 실행의 절차에는 graphql 호출이 없다 · 사람이 보는 세션은 판정 밖).
_unattended_push_call() {
  printf '%s\n' "${1:-}" | tr ';&|(){}`' '\n\n\n\n\n\n\n\n' | awk -v def="${2:-}" -v cur="${3:-}" '
    function isdef(b) { sub(/^refs\/heads\//, "", b); return (def != "" ? b == def : (b == "main" || b == "master")) }
    {
      n = split($0, t, /[[:space:]]+/)
      i = 1
      while (i <= n && t[i] == "") i++
      while (i <= n) {
        if (t[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || t[i] ~ /^(then|do|else|if|elif|while|until|!|time|nohup|command|builtin|exec|env|sudo|rtk|timeout|nice)$/ || (i > 1 && t[i] ~ /^-|^[0-9]+$/)) { i++; continue }
        break
      }
      if (i > n) next
      if (t[i] == "gh" || t[i] ~ /\/gh$/) {
        # gh pr merge (전역 옵션 -R x 는 건너뛴다)
        j = i + 1; while (j <= n && t[j] ~ /^-/) { if (t[j] ~ /^(-R|--repo)$/) j++; j++ }
        if (t[j] == "pr") { j++; while (j <= n && t[j] ~ /^-/) { if (t[j] ~ /^(-R|--repo)$/) j++; j++ }
          if (t[j] == "merge") { print "gh pr merge"; found = 1; exit } }
        if (t[j] == "release") { j++; while (j <= n && t[j] ~ /^-/) { if (t[j] ~ /^(-R|--repo)$/) j++; j++ }
          if (t[j] ~ /^(create|delete|edit|upload|delete-asset)$/) { print "gh release " t[j]; found = 1; exit } }
        if (t[j] == "api") {
          method = ""; wr = 0; path = ""
          for (k = j + 1; k <= n; k++) {
            if (t[k] == "") continue
            if (t[k] ~ /^(-X|--method)$/) { method = toupper(t[k + 1]); k++; continue }
            if (t[k] ~ /^--method=/) { method = toupper(substr(t[k], 10)); continue }
            if (t[k] ~ /^-X[A-Za-z]+$/) { method = toupper(substr(t[k], 3)); continue }
            if (t[k] ~ /^(-f|-F|--field|--raw-field|--input)$/) { wr = 1; k++; continue }
            if (t[k] ~ /^-[fF]./ || t[k] ~ /^--(field|raw-field|input)=/) { wr = 1; continue }
            if (t[k] ~ /^(-H|--header|-p|--preview|-q|--jq|-t|--template|--hostname|--cache|-R|--repo)$/) { k++; continue }
            if (t[k] ~ /^-/) continue
            if (path == "") path = t[k]
          }
          if (method == "") method = wr ? "POST" : "GET"
          if (method != "GET" && method != "HEAD") {
            if (path == "graphql" || path ~ /\/graphql$/) { print "gh api graphql (변경 가능)"; found = 1; exit }
            if (path ~ /\/pulls\/[^\/]+\/merge$|\/merges$|\/git\/refs|\/releases|\/contents\//) { print "gh api " method " " path; found = 1; exit }
          }
        }
        next
      }
      if (t[i] != "git" && t[i] !~ /\/git$/) next
      j = i + 1
      while (j <= n && t[j] ~ /^-/) { if (t[j] ~ /^(-C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env)$/) j++; j++ }
      if (t[j] != "push") next
      pos = 0; why = ""
      for (k = j + 1; k <= n; k++) {
        if (t[k] == "") continue
        if (t[k] ~ /^(-f|--force|--force-with-lease.*|--force-if-includes|--mirror|--all|--branches|--delete|-d|--prune)$/) { why = t[k]; break }
        if (t[k] ~ /^-[A-Za-z][A-Za-z]+$/) {          # 묶은 짧은 플래그(-fu · -ud) — 하나씩 본다
          if (index(t[k], "f")) { why = t[k] " (강제)"; break }
          if (index(t[k], "d")) { why = t[k] " (삭제)"; break }
          continue
        }
        if (t[k] ~ /^(-o|--push-option|--repo|--receive-pack|--exec)$/) { k++; continue }
        if (t[k] ~ /^-/) continue
        pos++
        if (pos == 1) continue                       # 원격 이름
        r = t[k]
        if (r ~ /^\+/) { why = r " (강제)"; break }
        if (r ~ /^:/) { why = r " (삭제)"; break }
        dst = r; if (index(r, ":")) dst = substr(r, index(r, ":") + 1)
        if (dst == "HEAD") dst = cur
        if (isdef(dst)) { why = r " (기본 브랜치)"; break }
      }
      if (why == "" && pos <= 1 && isdef(cur)) why = "(refspec 없음 · 현재 브랜치 " cur ")"
      if (why != "") { print "git push " why; found = 1; exit }
    }
    END { exit !found }'
}
