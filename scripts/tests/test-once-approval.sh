#!/usr/bin/env bash
# test-once-approval.sh — §일괄(질문 묶음 → 승인 묶음 1회 → 무정지) 문서 계약 잠금 (20261023-speed-l1-single)
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES   # 훅 환경 격리 — 직접 실행돼도 픽스처가 실저장소를 건드리지 않게 (test-git-hooks GH-env.4 가 잠근다)
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd) || exit 1
source "$PLUGIN/scripts/tests/harness.sh"
command -v finish >/dev/null 2>&1 || { echo "FATAL: harness 미로드" >&2; exit 1; }
SK="$PLUGIN/skills"
# $1=파일 $2=시작 줄 정규식(awk ERE) $3=끝 줄 정규식 — 시작 줄 다음부터 끝 줄 앞까지(끝이 없으면 파일 끝)
#   정규식은 ENVIRON 으로 넘긴다 — awk -v 는 역슬래시 이스케이프를 풀어 `\[` 가 문자 클래스가 된다
_sec() { _S="$2" _E="$3" awk 'f&&$0~ENVIRON["_E"]{exit} f{print} $0~ENVIRON["_S"]{f=1}' "$1"; }
# $1=ID $2=본문 $3…=모두 들어 있어야 하는 고정 문자열
_has() { local id=$1 body=$2 miss="" n; shift 2; for n in "$@"; do printf '%s' "$body" | grep -qF -- "$n" || miss="$miss [$n]"; done
  [ -z "$miss" ] && ok "$id" || nope "$id" "없음:$miss"; }
OA="$SK/specifying-ko/once-approval.md"
[ -f "$OA" ] && ok "O1.a once-approval.md 실재 (AC-3)" || nope "O1.a"
_ob=$(_sec "$OA" '^## 2\. 승인 묶음' '^## 3\. ')
_has "O1.b 승인 묶음 항목 고정 목록 (AC-3)" "$_ob" \
  "1. **intent**" "2. **분석 요약**" "**버린 대안**" "4. **spec·AC**" "5. **화면 경로**" "6. **IF 변경**" "7. **질문 답**" "ASSUMED" "8. **승인 뒤 자동 진행**" "9. **그래도 멈추는 곳**" "**병렬 worktree**"
[ "$(printf '%s\n' "$_ob" | grep -cE '^[0-9]+\. \*\*')" = 9 ] && ok "O1.e 승인 묶음 항목 정확히 9개 (AC-3)" || nope "O1.e" "$(printf '%s\n' "$_ob" | grep -cE '^[0-9]+\. \*\*')"
_has "O1.c 질문 묶음 규칙 (AC-3)" "$(_sec "$OA" '^## 1\. 질문 묶음' '^## 2\. ')" "최대 2회" "많아야 4개" "추천"
_has "O1.d 수정 요청·기록 (AC-3)" "$(_sec "$OA" '^## 3\. ' '^## 4\. ')" "다시 제시" "dev-decision.sh add <FID> approval" "Status: accepted" "/approve"
SP="$SK/specifying-ko/procedure.md"
_has "O2.a specifying §일괄 판정 — Step 1 분기 검사 안 (AC-2)" "$(_sec "$SP" '진입 신호 검사' '^1\.5\. ')" \
  '**§일괄 판정' '`<!-- step: true -->` 가 없으면 `§일괄` 이다' '신규·유지보수·foundation 분기에서' '(`batch` 는 해당 없음' 'Step 6 에서 spec §1 에 `**§일괄**: true` 를 적고' 'once-approval.md' '`<!-- step: true -->` 줄은 FID 슬러그·대상 설명에서 뺀다'
_has "O2.b intent 표에 §일괄 행 (AC-4)" "$(_sec "$SP" '^1\.5\. ' '^2\. ')" '| §일괄' '승인 묶음'
_has "O2.c Step 3~5 §일괄 (AC-4)" "$(_sec "$SP" '^2\. \*\*Visual' '^5\.5\. ')" '**§일괄**: 질문을 한 번에 묶어 1회' '**§일괄**: 고르게 하지 않고' '**§일괄**: 섹션별 승인 없이'
_has "O2.d 화면 5.5 §일괄 (AC-4)" "$(cat "$SK/specifying-ko/screen-design.md")" '**§일괄 이면 화면을 모두 만든 뒤**' '화면마다 하지 않고'
_has "O2.e IF 5.6 §일괄 (AC-4)" "$(cat "$SK/specifying-ko/interface-design.md")" '**§일괄 이면 바꾸는 인터페이스를**' '확인을 묻지 않은 채'
_has "O2.h Step 6 §일괄 라벨 (AC-2)" "$(_sec "$SP" '^6\. \*\*설계 문서 작성' '^7\. ')" '**§일괄 라벨**' '`**§일괄**: true`'
_g=$(_sec "$SP" '^### 사용자 검토 게이트' '^## ')
_has "O2.f 스펙 검토 게이트 §일괄 — 위치 lite·trivial = 여기 · 정상 = clarifying 끝 (AC-4)" "$_g" '**[§일괄 모드]**' '승인 묶음은 clarifying-ko 끝에서' '정상 경로는 묻지 않고 clarifying-ko 를 호출한다' '아래 기존 동작은 `--step`(`<!-- step: true -->`)일 때만 적용한다' '위 trivial 통합 규칙(설계 승인 + 축약 승인 2회 전제)은 `§일괄` 에 적용하지 않는다' '**[§auto·trivial 이외 모드]** (기존 동작)'
printf '%s\n' "$_g" | grep -F '**[§auto 모드]**' -A3 | grep -q '§lite' && nope "O2.k 검토 게이트 [§auto 모드] 에 §lite 단축 경로 잔존 (20261024)" || ok "O2.k 검토 게이트 [§auto 모드] 에 §lite 언급 없음 (20261024)"
_has "O2.i 스펙 검토·슬러그 줄 (AC-4)" "$(cat "$SP")" '(**§일괄**: `### 사용자 검토 게이트` 의 [§일괄 모드])' '#   args 의 주석 줄(`<!-- step: true -->` 등)은 슬러그에서 뺀다'
_l1=$(printf '%s\n' "$_g" | grep -nF '**[§일괄 모드]**' | head -1 | cut -d: -f1); _l2=$(printf '%s\n' "$_g" | grep -nF '**[§auto·trivial 이외 모드]** (기존 동작)' | head -1 | cut -d: -f1)
{ [ -n "$_l1" ] && [ -n "$_l2" ] && [ "$_l1" -lt "$_l2" ]; } && ok "O2.g §일괄 문단이 기존 동작 앞 (AC-4)" || nope "O2.g" "l1=$_l1 l2=$_l2"
# O2.l~ foundation 도 §일괄 (20261207 — 실측: /start-foundation 이 intent·설계·스펙 게이트 3회 + 구현 질문으로 멈췄다)
_has "O2.l foundation §일괄 — intent 표·라벨" "$(cat "$SP")" '| 신규 · foundation (`--step`) |' '| §일괄 (기본 · 신규·유지보수·foundation) |' '(`--step`·무인·batch 는 적지 않는다)'
printf '%s\n' "$(_sec "$SP" '진입 신호 검사' '^1\.5\. ')" | grep -qF '`foundation` 은 해당 없음' && nope "O2.m foundation 제외 문구 잔존" || ok "O2.m foundation 제외 문구 없음"
_has "O2.n once-approval 적용 범위에 /start-foundation · foundation 스택 질문 예외" "$(cat "$OA")" '`/start`·`/maintain`·`/start-foundation` 과 자연어 진입의 기본' '`§auto`·`§batch` 는 해당 없음.' '**foundation 의 스택 질문은 추천이 있어도 묻는다**' '`check-stack-decided.sh`' '`status: RESOLVED`'
_has "O2.o clarifying §일괄 — foundation 스택은 RESOLVED" "$(_sec "$SK/clarifying-ko/SKILL.md" '^## §일괄 모드' '^## ')" '단 foundation 스택 질문은 원장에 없으면 추천이 있어도 묻는다'
FD="$PLUGIN/commands/start-foundation.md"
_has "O2.p /start-foundation --step — 약속어 다음 줄 · 기본 §일괄" "$(cat "$FD")" '# /start-foundation [--step]' '약속어 줄(`<!-- entry: foundation -->`) **바로 다음 줄**' '기본은 `§일괄`(20261207)'
AN="$SK/analyzing-ko/SKILL.md"
_has "O3.a analyzing Step 7 §일괄 (AC-4)" "$(_sec "$AN" '^### Step 7' '^### Step 8')" '**[§일괄]**' '분석 검토는 승인 묶음으로 넘깁니다(§일괄)' 'once-approval.md' '[y/n] 을 묻지 않고 Step 8 로 간다' '아래는 `--step` 일 때의 동작이다'
_has "O3.c analyzing Step 0 step 표지 제거 (AC-1)" "$(_sec "$AN" '^### Step 0' '^### Step 1')" '`<!-- step: true -->` 줄도 함께 뺀다'
CL="$SK/clarifying-ko/SKILL.md"
# O1.d~ 2회째 묶음은 추천을 정할 수 없는 질문에만 (20261119 — 풀 경로 실주행에서 2회째 두 문항이 둘 다 추천 그대로였다)
_has "O1.g 2회째는 추천을 정할 수 없는 질문에만" "$(_sec "$OA" '^## 1\. 질문 묶음' '^## 2\. ')" '2회째는 추천을 정할 수 없는 질문에만 쓴다' '근거를 댈 수 있는 추천안이 있으면 묻지 않는다' '승인 묶음 7번에 싣는다' '곧바로 승인 묶음이다'
_has "O1.h 승인 묶음 7번 — 정해 둔 것을 고를 수 있게 싣는다" "$(_sec "$OA" '^## 2\. 승인 묶음' '^## 3\. ')" '고를 수 있게' '← 정해 둠' '`A1`·`A2`' '(예: `A1b`)'
_has "O1.i 정해 둔 것을 바꾸는 답은 수정 요청이다" "$(_sec "$OA" '^## 3\. ' '^## 4\. ')" '`A1b` 처럼 정해 둔 것을 바꾸는 답도 수정 요청이다' '`status: RESOLVED`' '`y` 는 정해 둔 것을 그대로 받아들인다'
_has "O4.c clarifying — 추천안이 있으면 묻지 않고 승인 묶음에 싣는다" "$(_sec "$CL" '^## §일괄 모드' '^## ')" '근거를 댈 수 있는 추천안이 있는가' '**묻지 않는다**' '`status: ASSUMED`' '승인 묶음 7번에 선택지와 함께' '물을 것이 없으면 2회째는 건너뛴다'
_has "O4.a clarifying §일괄 절 (AC-4)" "$(_sec "$CL" '^## §일괄 모드' '^## ')" '질문 묶음 2회째' '많아야 4개' 'once-approval.md' '승인 전에는 planning-ko 를 호출하지 않는다' '`status: ASSUMED`'
# AC-R-1 — --step 경로의 기존 게이트 문구 보존 (개수까지)
_has "O9.a 기존 게이트 문구 보존 (AC-R-1)" "$(cat "$SP" "$CL" "$AN")" \
  '**[§auto·trivial 이외 모드]** (기존 동작)' '**BLOCKING**: 한 번에 한 질문'
[ "$(grep -cF '분석 결과 검토. 진행? [y/n]' "$AN")" = 2 ] && ok "O9.c analyzing 검토 게이트 문구 2곳 보존 (AC-R-1)" || nope "O9.c" "$(grep -cF '분석 결과 검토. 진행? [y/n]' "$AN")"
# ── 승인 뒤 게이트 (Task 3) ──
_pe=$(_sec "$SK/planning-ko/exec-choice.md" '^## 실행 전환' '^## ')   # 20261206: --step 질문 절을 보조 파일로 옮겼다
_has "O5.a planning 실행 전환 §일괄 (AC-5)" "$_pe" '**[§일괄 모드]**' '묻지 않고 서브에이전트 주도' '아래 질문은 `--step` 일 때만 한다' '어느 쪽으로 할까요?'
_l1=$(printf '%s\n' "$_pe" | grep -nF '**[§일괄 모드]**' | head -1 | cut -d: -f1); _l2=$(printf '%s\n' "$_pe" | grep -nF '어느 쪽으로 할까요?' | head -1 | cut -d: -f1)
{ [ -n "$_l1" ] && [ -n "$_l2" ] && [ "$_l1" -lt "$_l2" ]; } && ok "O5.f §일괄 문단이 실행 방식 질문 앞 (AC-5)" || nope "O5.f" "l1=$_l1 l2=$_l2"
_has "O5.b worktree 동의 표 §일괄 행 (AC-5)" "$(_sec "$SK/using-git-worktrees-ko/SKILL.md" '^## 생성 동의 게이트' '^## ')" '| §일괄 | 승인 묶음이 동의' '§auto/batch/§일괄 면 해당 행 적용' '`§일괄` 은 `^\*\*§일괄\*\*:[[:space:]]*true`'
_has "O5.c decomposing 규모 초과 §일괄 승격 (AC-5)" "$(_sec "$SK/decomposing-ko/procedure.md" '^## trivial 단축 분기' '^## 체크리스트')" '**`§일괄`** 도 묻지 않고' 'dev-decision.sh add <FID> order' '정상 경로(clarify → plan)에 올리고'
_has "O5.d verify 상한 §일괄 (AC-5)" "$(_sec "$SK/verifying-evidence-ko/fix-loop.md" '^### \[§auto 모드\] fix_loop cap 초과 처리' '^### ')" '**`§일괄`**' '사용자에게 보이고 판단을 받는다' '`§auto` 또는 `§일괄` 로 읽는다' '전역 재시도 뒤에도 남으면'
_has "O5.e PR 게이트 §일괄 ASSUMED (AC-5)" "$(_sec "$SK/performance-test-ko/SKILL.md" '^### 2\. 끝 보고' '^### 3\. ')" '`§일괄` 이면' "grep -n 'ASSUMED'" 'auto-state.md'
[ "$(grep -cF 'PR을 생성하시겠습니까? [y/n]' "$SK/performance-test-ko/SKILL.md")$(grep -cF 'PR을 생성하시겠습니까? [y/n]' "$SK/performance-test-ko/auto-gate.md")" = 11 ] && ok "O9.b PR 게이트 문구 2곳 보존 (AC-R-1)" || nope "O9.b" "$(grep -cF 'PR을 생성하시겠습니까? [y/n]' "$SK/performance-test-ko/SKILL.md")"
# 라벨 계약 — 쓰는 쪽(spec §1 `**§일괄**: true`)과 읽는 쪽 5곳의 정규식이 한 종류이고 실제로 맞는다
_re=$(grep -ohE "grep -qE '[^']*§일괄[^']*' \.specops/<FID>/spec\.md" "$SK/specifying-ko/procedure.md" "$SK/clarifying-ko/SKILL.md" "$SK/planning-ko/SKILL.md" "$SK/verifying-evidence-ko/fix-loop.md" "$SK/performance-test-ko/SKILL.md" | sed -E "s/^grep -qE '([^']*)'.*/\1/")
_n=$(printf '%s\n' "$_re" | grep -c .); _u=$(printf '%s\n' "$_re" | sort -u | grep -c .); _r1=$(printf '%s\n' "$_re" | head -1)
{ [ "$_n" = 5 ] && [ "$_u" = 1 ] && printf '**§일괄**: true\n' | grep -qE "$_r1" \
  && ! printf '**§일괄**: false\n' | grep -qE "$_r1" && ! printf '§일괄: true\n' | grep -qE "$_r1" && ! printf '**§auto**: true\n' | grep -qE "$_r1"; } \
  && ok "O8.a 라벨 정규식 5곳·1종 · 양성 1 음성 3 (AC-2·4·5)" || nope "O8.a" "n=$_n u=$_u re=$_r1"
# ── 진입 명령 --step (Task 4) ──
for c in start maintain; do
  _has "O6.$c commands/$c.md Process 의 --step·기본 §일괄 (AC-1)" "$(_sec "$PLUGIN/commands/$c.md" '^## Process' '^## ')" '`--step`' '<!-- step: true -->' '`§일괄`' 'once-approval.md' '없으면 넣지 않는다'
done
_has "O6.pos.start step 줄은 args 맨 앞 (AC-1)" "$(_sec "$PLUGIN/commands/start.md" '^## Process' '^## ')" '`<!-- step: true -->` 줄을 args 맨 앞에'
for c in maintain; do
  _has "O6.pos.$c step 줄은 약속어 다음 (AC-1)" "$(_sec "$PLUGIN/commands/$c.md" '^## Process' '^## ')" '약속어 줄(`<!-- entry: … -->`) 바로 다음 줄에'
done
_has "O7.a using-specops-ko 기본 동작 안내 (AC-1)" "$(cat "$SK/using-specops-ko/SKILL.md")" '**기본 동작 `§일괄`**' '`--step` — 사용자가 직접 말해도 같다' '로는 추론하지 않는다'
_has "O7.b README 진입로 --step (AC-1)" "$(_sec "$PLUGIN/README.md" '^## 진입로' '^## ')" '`--step`' '한 번에 승인'
# ── /start-all §일괄 (20261023-speed-l1-batch) ──
SA="$PLUGIN/commands/start-all.md"
_has "O10.a start-all 0번 기본 모드·--step·mode 헤더 (AC-1)" "$(_sec "$SA" '^## Process' '^### Phase 0')" \
  '0. **기본 동작과 `--step`**' '`--step` 으로 시작하면 그 낱말을 떼고 `--step` 모드' '없으면 `§일괄` 모드' 'queue.md 생성 직후 헤더에 `mode: 일괄` 또는 `mode: step` 1줄' '재진입하면 그 줄을 읽어 같은 모드로' '줄이 없는 기존 ACTIVE queue' '인자가 이긴다' 'once-approval.md' '`/start-all-auto` 는 이 절과 무관하다' 'FR spec 라벨로 판정하지 않는다'
_has "O10.b Phase 1a 질문 묶음 (AC-2)" "$(_sec "$SA" '^### Phase 1a ' '^### Phase 1 ')" \
  '`mode: 일괄` 이 아니면(`--step`·`/start-all-auto`) 건너뛴다' '`## 1a` 절이 이미 있으면(재진입) 건너뛴다' 'check-decisions-ledger.sh' '많아야 4개를 한 메시지로 묻는다' '추천과 근거 1줄을 맨 앞에' '넘는 것은 묻지 않고 Phase 1 체인이 ASSUMED 로 정한다' 'questions.md' '`## 1a`' '`결정:` 줄'
_has "O10.c Phase 1 체인 auto 셋째 줄 · HARD GATE 보존 (AC-3·AC-R-1)" "$(_sec "$SA" '^### Phase 1 — ' '^### Phase 1c ')" \
  '**`§일괄`**: 둘째 줄 다음에 `<!-- auto: true -->` 셋째 줄' '`결정: <질문> → <답>`' '체인은 묻지 않고 BLOCKING 을 `status: ASSUMED` 로 적는다' '(`§일괄` 이면 체인은 묻지 않는다' '> **HARD GATE**: clarifying-ko의 BLOCKING 질문은 사용자 응답 필수. Phase 1은 대화형이다.'
_p1c=$(_sec "$SA" '^### Phase 1c ' '^### Phase 2 ')
_has "O10.d Phase 1c 확인 묶음·바뀐 FR 재실행 (AC-2)" "$_p1c" \
  '`mode: 일괄` 이 아니면(`--step`·`/start-all-auto`) 건너뛴다' 'BLOCKING · ASSUMED' '많아야 4개를 한 메시지로 묻는다' '3. 답이 추측과 같으면 그 블록의 `status` 를 `RESOLVED` 로 바꾼다' '4. 다르면 **그 FR 만** 다시 돈다' 'Phase 2 에 들어가지 않고' '`## 1c`' 'HELD 로 바꾸지 않고 queue 상태와 FID 칸을 그대로 두며' '머리줄의 ` · ASSUMED` 도 뗀다'
# 재실행 사슬 순서 — 4번 줄 하나 안에서 clarifications 갱신 < planning < decomposing < PHASE1-DONE < dev-decision
_r=$(printf '%s\n' "$_p1c" | grep -F '4. 다르면 **그 FR 만** 다시 돈다'); _prev=-1; _bad=""
for _k in 'clarifications 블록을 답·`RESOLVED` 로 고침' '`devfsd:planning-ko` 를 그 FID 로 호출' '→ decomposing →' '`BATCH-PHASE1-DONE`' 'dev-decision.sh add <FID> order'; do
  _rest=${_r#*"$_k"}; [ "$_rest" = "$_r" ] && { _bad="$_bad [없음:$_k]"; continue; }; _pos=$(( ${#_r} - ${#_rest} ))
  [ "$_pos" -gt "$_prev" ] || _bad="$_bad [순서:$_k]"; _prev=$_pos; done
{ [ "$(printf '%s\n' "$_p1c" | grep -cF '4. 다르면 **그 FR 만** 다시 돈다')" = 1 ] && [ -z "$_bad" ]; } && ok "O10.d2 1c 재실행 사슬 순서 (AC-2)" || nope "O10.d2" "$_bad"
_p2=$(_sec "$SA" '^### Phase 2 — ' '^### Phase 2\.5 ')
_has "O10.e Phase 2 게이트 생략·Critical cap 보존 (AC-3·AC-R-1)" "$_p2" '2.6. **[§일괄 모드]**: 아래 3 을 묻지 않고' 'Critical cap 정지는 그대로' 'Important 만 남은 cap 은 §auto 와 같이 지나가고' 'Phase 2.5 로 간다' 'D·E 를 생략하는 batch 도 E 4 의 승인 묶음은 생략하지 않고' '3. 단일 게이트: **"화면·인터페이스 설계 후 구현 진행? [y/n]"**'
_l1=$(printf '%s\n' "$_p2" | grep -nF '2.6. **[§일괄 모드]**' | head -1 | cut -d: -f1); _l2=$(printf '%s\n' "$_p2" | grep -nF '3. 단일 게이트' | head -1 | cut -d: -f1)
{ [ -n "$_l1" ] && [ -n "$_l2" ] && [ "$_l1" -lt "$_l2" ]; } && ok "O10.f Phase 2 §일괄 문단이 게이트 앞 (AC-3)" || nope "O10.f" "l1=$_l1 l2=$_l2"
_has "O10.g 2.5-A §일괄 (AC-4)" "$(_sec "$SA" '^#### A\. ' '^#### A2\. ')" '6. **[§일괄 모드]**: §auto 와 같이 대화 승인 없이 반영' 'E 승인 묶음에 싣는다'
_has "O10.h 2.5-B §일괄 · memory 부재 생성 (AC-4)" "$(_sec "$SA" '^#### B\. ' '^#### C\. ')" '5. **[§일괄 모드]**: 대화 승인 없이 반영한다' 'templates/data-model.md' '으로 만들고 E 승인 묶음에 싣는다' '§auto 의 생성 금지와 다르다'
_e=$(_sec "$SA" '^#### E\. ' '^#### F\. '); _e4=$(printf '%s\n' "$_e" | grep -F '4. **[§일괄 모드] — 유일한 승인 묶음**')
_has "O10.i 2.5-E 유일한 승인 묶음 — 4번 줄 안 (AC-4)" "$_e4" \
  'questions.md' '머리줄 `· ASSUMED` 또는 `status: ASSUMED` 인 블록과 spec `**자동 결정' 'IMPL_DONE FID 만 집계해 이 시점에는 0건' '승인 뒤 자동 진행' '그래도 멈추는 곳' '한 메시지에 싣고 2 의 질문으로 묻는다' 'batch 승인 묶음 승인' '3 을 적용하지 않는다 — 판정은 queue.md 의 `mode:` 줄이다' 'D 가 SKIP 이어도(A·B 모두 SKIP) 이 묶음은 묻는다'
_has "O10.i2 2.5-E --step 게이트 줄 보존 (AC-R-1)" "$_e" '2. 대화형: **"이 설계로 구현 진행? [y/n]"**'
# 부재 단언 + 양성 대조: 4번 줄에 '자동 통과' 가 없고, 같은 검사가 3번 줄에서는 잡는다
_e3=$(printf '%s\n' "$_e" | grep -F '3. **[§auto 모드]**')
{ [ "$(printf '%s\n' "$_e4" | grep -c .)" = 1 ] && ! printf '%s' "$_e4" | grep -qF '자동 통과' && printf '%s' "$_e3" | grep -qF '자동 통과'; } \
  && ok "O10.i3 E 4번 줄 1개·자동 통과 없음(양성 대조 3번 줄) (AC-4)" || nope "O10.i3"
[ "$(grep -cF '[§auto 모드]' "$SA")" = 4 ] && ok "O10.j start-all [§auto 모드] 4곳 보존 (AC-R-1)" || nope "O10.j" "$(grep -cF '[§auto 모드]' "$SA")"
[ "$(grep -cF '[§일괄 모드]' "$SA")" = 5 ] && ok "O10.j2 start-all [§일괄 모드] 정확히 5곳 (2.6·A6·B5·D5·E4)" || nope "O10.j2" "$(grep -cF '[§일괄 모드]' "$SA")"
# Phase 머리 순서·유일성: 0 < 1a < 1 < 1c < 2 < 2.5
_prev=0; _bad=""
for _h in '### Phase 0 ' '### Phase 1a ' '### Phase 1 — ' '### Phase 1c ' '### Phase 2 — ' '### Phase 2\.5 '; do
  _c=$(grep -c "^${_h}" "$SA"); _n=$(grep -n "^${_h}" "$SA" | head -1 | cut -d: -f1)
  { [ "$_c" = 1 ] && [ "${_n:-0}" -gt "$_prev" ]; } || _bad="$_bad [$_h c=$_c n=$_n]"; _prev=${_n:-0}; done
[ -z "$_bad" ] && ok "O10.m Phase 머리 순서 0<1a<1<1c<2<2.5 · 각 1개 (AC-2)" || nope "O10.m" "$_bad"
_has "O10.o 2.5-D §일괄 Important-only cap (AC-3·AC-4)" "$(_sec "$SA" '^#### D\. ' '^#### E\. ')" '5. **[§일괄 모드]**: Critical=0 · Important 만 남은 cap 은 §auto 와 같이 지나가고'
_has "O10.q D·E 생략 경로도 §일괄 승인 (AC-4)" "$(cat "$SA")" '(`§일괄` 은 E 4 의 승인 묶음만은 묻는다)'
[ "$(grep -cF '(`§일괄` 은 E 4 의 승인 묶음만은 묻는다)' "$SA")" = 2 ] && ok "O10.q2 생략 경로 문장 정확히 2곳 (AC-4)" || nope "O10.q2" "$(grep -cF '(`§일괄` 은 E 4 의 승인 묶음만은 묻는다)' "$SA")"
_has "O10.p Phase 2 스텝 1 이 2.6 을 가리킴 (AC-3)" "$_p2" '대화형은 HARD GATE(§일괄 은 아래 2.6)'
# 쓰는 쪽(clarifying 형식)과 읽는 쪽(1c 수집 키)이 같은 문자열
grep -qF '· BLOCKING · ASSUMED' "$SK/clarifying-ko/SKILL.md" && ok "O10.n 1c 수집 키 = clarifying Q-block 머리줄 형식 (AC-2)" || nope "O10.n"
_has "O10.k once-approval 적용 범위에 /start-all (AC-5)" "$(head -8 "$SK/specifying-ko/once-approval.md")" '`/start-all` 은 `commands/start-all.md`' '질문 묶음 = Phase 1a·1c · 승인 묶음 = Phase 2.5-E'
_has "O10.l README 기본 동작에 /start-all (AC-5)" "$(_sec "$PLUGIN/README.md" '^## 진입로' '^## ')" '`/start-all` 도 같다 — 질문은 체인 전·Phase 1 끝 묶음 2회, 승인은 설계 승인(2.5-E) 1회'
finish
