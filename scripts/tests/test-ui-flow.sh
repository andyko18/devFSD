#!/usr/bin/env bash
# test-ui-flow.sh — 핵심 동작 확인 `ui-probe.cjs --flow` (20261224-ui-flow)
#   ① 파일 모양 검사(브라우저 없이) ② 실제 브라우저: 됨 · 죽은 버튼 · 이미 참 · 바깥 쓰기 차단 · 로컬 아님 · 판정 불변 · 기록
#   ③ 문서가 같은 말을 한다
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
PASS=0; FAIL=0; SKIPPED=0
PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
P="$PLUGIN/scripts/_internal/ui-probe.cjs"; M="$PLUGIN/scripts/_internal/ui-probe-flow.cjs"
TMP=$(mktemp -d) || exit 1
SRV=""
trap 'if [ -n "$SRV" ]; then kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; fi; rm -rf "$TMP"' EXIT
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1 — $2"; }
has() { [[ "$1" == *"$2"* ]]; }
fin() { echo "── test-ui-flow: PASS=$PASS FAIL=$FAIL SKIP=$SKIPPED ──"; [ "$FAIL" -eq 0 ]; exit; }

# F3 — 문서
B="$PLUGIN/skills/specifying-ko/basic-ui.md"; I="$PLUGIN/skills/integration-test-ko/SKILL.md"
miss=""; for n in '--flow .specops/<FID>/ui-flow.json' '핵심 동작 확인' '눌러서 바뀐 것을 보는 확인으로 끝나야' '됨으로 바꿔 적지 않는다' '핵심 동작 <됨>/<전체>'; do grep -qF -- "$n" "$B" || miss="$miss [$n]"; done
[ -z "$miss" ] && grep -qF -- '--flow .specops/<FID>/ui-flow.json' "$I" && grep -qF '핵심 동작 <됨>/<전체>' "$I" && ok "F3 두 경로의 문서가 --flow 를 쓴다" || no "F3" "없음:$miss"

command -v node >/dev/null 2>&1 || { SKIPPED=1; echo "SKIP F1·F2 (node 없음)"; fin; }

# F1 — 파일 모양: 확인으로 끝나지 않거나 누르지 않는 동작 · 4개 이상 · 모르는 단계는 받지 않는다
cat > "$TMP/shape.cjs" <<'EOF'
const fs = require('fs'); const f = require(process.argv[2]); const file = process.argv[3];
const t = (v) => { fs.writeFileSync(file, typeof v === 'string' ? v : JSON.stringify(v)); return f.load(file, 'http://localhost:3000/a').error || ''; };
const ok = { name: 'n', url: '/x', steps: [{ click: '#a' }, { see: '#b' }] };
const bad = { 깨진파일: '{', 빈배열: [], 네개: [ok, ok, ok, ok], 확인없음: [{ ...ok, steps: [{ click: '#a' }] }], 동작없음: [{ ...ok, steps: [{ see: '#b' }] }],
  모르는단계: [{ ...ok, steps: [{ drag: '#a' }, { see: '#b' }] }], 값없는입력: [{ ...ok, steps: [{ fill: '#a' }, { see: '#b' }] }], 단계둘: [{ ...ok, steps: [{ click: '#a', fill: '#b', value: 'x' }, { see: '#b' }] }], 이름없음: [{ ...ok, name: '' }] };
const passed = Object.keys(bad).filter((k) => !t(bad[k]));
const good = t([ok]) === '' && f.load(file, 'http://localhost:3000/a').flows[0].url === 'http://localhost:3000/x';
const local = ['http://localhost:1/', 'http://127.0.0.1/', 'http://[::1]:3/', 'http://a.localhost/', 'file:///x'].every(f.isLocal) && !['https://example.com/', 'http://localhost.example.com/', 'http://10.0.0.1/', 'x'].some(f.isLocal);
console.log(passed.length ? `받아들임: ${passed}` : good && local ? 'OK' : `good=${good} local=${local}`);
EOF
out=$(node "$TMP/shape.cjs" "$M" "$TMP/s.json"); [ "$out" = OK ] && ok "F1 ★ 틀린 모양 9종 거부 · 로컬 주소만 로컬" || no "F1" "$out"

# F2 — 실제 브라우저
cat > "$TMP/srv.cjs" <<'EOF'
const http = require('http'); const fs = require('fs');
const html = `<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>할 일</title><style>input,button,a{min-height:44px;display:inline-block}</style></head><body><main><h1>할 일</h1>
<label for="t">제목</label><input id="t"><button type="button" id="add">추가</button><button type="button" id="dead">죽은 버튼</button><button type="button" id="ext">바깥 저장</button><button type="button" id="opt">먼저 그리기</button><button type="button" id="ws">소켓</button><button type="button" id="tail">늦은 저장</button><button type="button" id="tab">목록 열기</button><button type="button" id="r307">넘기는 저장</button><a id="next" href="/next">다음</a><a id="out" href="http://10.255.255.1/next">바깥</a><a id="r302" href="/r302">넘김</a><ul id="late"></ul><ul id="l"></ul></main>
<script>add.onclick=()=>{const i=document.createElement('li');i.textContent=t.value;l.append(i)};ext.onclick=()=>{fetch('http://10.255.255.1/x',{method:'POST'}).then(()=>{const i=document.createElement('li');i.textContent='보냄';l.append(i)},()=>{})};opt.onclick=()=>{const i=document.createElement('li');i.textContent='먼저';l.append(i);fetch('http://10.255.255.1/x',{method:'POST'}).catch(()=>{})};ws.onclick=()=>{const w=new WebSocket('ws://10.255.255.1/x');w.onopen=()=>{w.send('x');const i=document.createElement('li');i.textContent='소켓됨';l.append(i)}};const put=(s)=>{const i=document.createElement('li');i.textContent=s;l.append(i)};tail.onclick=()=>{put('늦음');setTimeout(()=>fetch('http://10.255.255.1/x',{method:'POST'}).catch(()=>{}),600)};tab.onclick=()=>fetch('/slow').then(()=>put('탭 목록'));r307.onclick=()=>{put('넘김');fetch('/r307',{method:'POST'}).catch(()=>{})};if(location.pathname==='/late')fetch('/slow').then(()=>{const i=document.createElement('li');i.textContent='원래 있던 것';late.append(i)});if(location.pathname==='/track')fetch('http://10.255.255.1/t',{method:'POST'}).catch(()=>{})</script></body></html>`;
const s = http.createServer((q, r) => { r.setHeader('content-type', 'text/html'); if (q.url === '/slow') return setTimeout(() => r.end('x'), 700); if (q.url === '/r302' || q.url === '/r307') { r.statusCode = Number(q.url.slice(2)); r.setHeader('location', `http://localhost.:${s.address().port}/next`); return r.end(); } r.end(q.url === '/favicon.ico' ? '' : html); }).listen(0, '127.0.0.1', () => fs.writeFileSync(process.argv[2], String(s.address().port)));
EOF
node "$TMP/srv.cjs" "$TMP/port" >/dev/null 2>&1 & SRV=$!
i=0; while [ ! -s "$TMP/port" ] && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i+1)); done
U="http://127.0.0.1:$(cat "$TMP/port" 2>/dev/null)"; O="$TMP/.specops/20261224-flow/ui"; J="$TMP/.specops/e2e-observe.jsonl"
run() { printf '%s' "$1" > "$TMP/f.json"; node "$P" --out "$O" --widths 1280 --flow "$TMP/f.json" "$U/todos" 2>&1; }

out=$(run '[{"name":"추가","url":"/todos","steps":[{"fill":"#t","value":"비밀값"},{"click":"role=button[name=\"추가\"]"},{"see":"#l >> text=비밀값"}]},{"name":"죽은 버튼","url":"/todos","steps":[{"click":"#dead"},{"see":"#l li"}]},{"name":"이동","url":"/todos","steps":[{"click":"#next"},{"url":"/next"}]}]'); rc=$?
if [ "$rc" -eq 3 ]; then SKIPPED=1; echo "SKIP F2 (Playwright·브라우저 없음)"; fin; fi
has "$out" '핵심 동작 됨: 추가' && has "$out" '핵심 동작 됨: 이동' && ok "F2a 눌러서 바뀐 것을 보면 됨" || no "F2a" "$out"
has "$out" '핵심 동작 경고: 죽은 버튼 — 2번째 단계(see #l li)' && has "$out" '핵심 동작 2/3' && ok "F2b ★ 아무 일도 하지 않는 버튼을 잡고 멈춘 단계를 댄다" || no "F2b" "$out"
[ "$rc" -eq 0 ] && has "$out" 'UI-PROBE: PASS' && ok "F2c ★ 경고가 있어도 판정은 그대로다(관찰)" || no "F2c" "rc=$rc"
[ "$(grep -c '"fid":"20261224-flow","kind":"flow"' "$J")" = 3 ] && [ "$(grep -c '"would_block":true' "$J")" = 1 ] && ok "F2d 관찰 기록에 동작마다 한 줄 · 막았을 것 1건" || no "F2d" "$(cat "$J" 2>/dev/null)"
out2=$(run '[{"name":"실패","url":"/todos","steps":[{"fill":"#t","value":"비밀값"},{"click":"#dead"},{"see":"#l >> text=비밀값"}]}]')
has "$out2" '핵심 동작 경고: 실패' && has "$out2" '***' && ! grep -q '비밀값' "$J" "$O/ui-probe.json" && ! has "$out$out2" '비밀값' && ok "F2e ★ 입력한 값은 확인 선택자·오류 문구에 다시 나와도 출력·기록에 적지 않는다" || no "F2e" "$out2"
out2=$(run '[{"steps":["비밀값",]}]'); has "$out2" 'JSON 형식 오류' && ! has "$out2" '비밀값' && ok "F2e2 깨진 파일의 원문을 옮기지 않는다" || no "F2e2" "$out2"
[ -s "$O/flow-2.png" ] && ok "F2f 누른 뒤 화면을 찍어 둔다" || no "F2f" "png 없음"

out=$(run '[{"name":"이미 참","url":"/todos","steps":[{"click":"#dead"},{"see":"#t"}]},{"name":"바깥 저장","url":"/todos","steps":[{"click":"#ext"},{"see":"text=보냄"}]},{"name":"원격","url":"https://example.com/","steps":[{"click":"a"},{"see":"h1"}]}]')
has "$out" '핵심 동작 못 봄: 이미 참' && ok "F2g ★ 누르기 전부터 참인 확인은 됨이 아니다" || no "F2g" "$out"
has "$out" '핵심 동작 못 봄: 바깥 저장' && has "$out" '쓰기 요청 1건을 끊었다' && ok "F2h ★ 바깥 서버로 가는 쓰기 요청을 끊고 됨으로 적지 않는다" || no "F2h" "$out"
has "$out" '핵심 동작 못 봄: 원격 — 내 컴퓨터에서 도는 화면이 아니다' && ok "F2i ★ 로컬이 아닌 화면은 누르지 않는다" || no "F2i" "$out"
out=$(run '[{"name":"먼저","url":"/todos","steps":[{"click":"#opt"},{"see":"#l >> text=먼저"}]},{"name":"소켓","url":"/todos","steps":[{"click":"#ws"},{"see":"#l >> text=소켓됨"}]},{"name":"늦은 목록","url":"/late","steps":[{"click":"#dead"},{"see":"#late li"}]}]')
has "$out" '핵심 동작 못 봄: 먼저 — 바깥으로 가는 쓰기 요청 1건을 끊었다' && ok "F2l ★ 화면만 먼저 바뀌고 저장이 끊긴 것은 됨이 아니다" || no "F2l" "$out"
! has "$out" '핵심 동작 됨: 소켓' && ok "F2m 바깥 웹소켓으로 보내는 것도 됨이 아니다" || no "F2m" "$out"
has "$out" '핵심 동작 못 봄: 늦은 목록 — 끝 확인' && ok "F2n ★ 늦게 그려진 목록을 눌러서 생긴 것으로 읽지 않는다" || no "F2n" "$out"
out=$(run '[{"name":"바깥 이동","url":"/todos","steps":[{"click":"#out"},{"url":"/next"}]},{"name":"넘김","url":"/todos","steps":[{"click":"#r302"},{"url":"/next"}]},{"name":"추적","url":"/track","steps":[{"click":"#dead"},{"see":"#l li"}]}]')
has "$out" '핵심 동작 못 봄: 바깥 이동' && has "$out" '페이지 이동 1건을 끊었다' && ! has "$out" '핵심 동작 됨' && ok "F2o ★ 바깥 페이지로 가는 이동을 끊고, 넘겨져 간 바깥 페이지는 됨이 아니다" || no "F2o" "$out"
has "$out" '핵심 동작 경고: 추적' && ok "F2p 누르기 전에 끊긴 추적 요청은 죽은 버튼을 가리지 않는다" || no "F2p" "$out"
out=$(run '[{"name":"늦은 저장","url":"/todos","steps":[{"click":"#tail"},{"see":"#l >> text=늦음"}]},{"name":"탭 뒤","url":"/todos","steps":[{"click":"#tab"},{"click":"#dead"},{"see":"#l li"}]},{"name":"307","url":"/todos","steps":[{"click":"#r307"},{"see":"#l >> text=넘김"}]}]')
has "$out" '핵심 동작 못 봄: 늦은 저장 — 바깥으로 가는 쓰기 요청 1건을 끊었다' && ok "F2r ★ 확인한 뒤에 나가는 저장이 끊겨도 됨이 아니다" || no "F2r" "$out"
has "$out" '핵심 동작 못 봄: 탭 뒤 — 끝 확인' && ok "F2s ★ 앞 단계가 불러오는 목록을 기다린 뒤 누른다" || no "F2s" "$out"
has "$out" '핵심 동작 못 봄: 307 — 로컬 서버가 쓰기 요청 1건을 바깥으로 넘겼다(끊지 못했다)' && ok "F2t ★ 로컬 서버가 307 로 넘긴 쓰기는 알리고 됨으로 적지 않는다" || no "F2t" "$out"
cat > "$TMP/die.cjs" <<'EOF'
const f = require(process.argv[2]);
f.run({ newContext: async () => { throw new Error('boom'); } }, { file: process.argv[3], firstUrl: 'http://localhost:1/', width: 1280, out: '/nonexistent' }).then((r) => console.log(r.results[0].state), () => console.log('던짐'));
EOF
[ "$(node "$TMP/die.cjs" "$M" "$TMP/f.json")" = unmeasured ] && ok "F2q ★ 누르는 중 브라우저가 죽어도 던지지 않는다(점검 결과를 지우지 않는다)" || no "F2q" ""
out=$(run '[]'); rc=$?; [ "$rc" -eq 0 ] && has "$out" ' · 핵심 동작 못 봄)' && ok "F2j 파일이 틀리면 못 봄으로 알리고 점검은 끝까지 한다" || no "F2j" "rc=$rc $out"
out=$(node "$P" --out "$O" --widths 1280 "$U/todos" 2>&1); ! has "$out" '핵심 동작' && ok "F2k --flow 가 없으면 출력이 종전과 같다" || no "F2k" "$out"
fin
