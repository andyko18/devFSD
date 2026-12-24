// ui-probe-flow.cjs — 핵심 동작 확인: 화면을 여는 데서 그치지 않고 1~3개를 실제로 눌러 본다 (20261224-ui-flow)
//   왜: 기본 경로의 화면 점검은 화면을 **여는 데까지만** 봤다. 버튼이 아무 일도 하지 않거나 저장 뒤 목록이 그대로인 결함은
//   여는 것만으로는 드러나지 않는다. 시나리오 게이트(browser-e2e.md)는 기본이 꺼져 있고 무겁다 — 이것은 그 앞의 가벼운 확인이다.
// 관찰 모드다 — 결과는 경고 줄과 기록(.specops/e2e-observe.jsonl · kind=flow)으로만 남고 판정(PASS·FAIL)에 들어가지 않는다.
//   막는 게이트로 올릴지는 기록이 쌓인 뒤 사용자가 정한다.
// 안전: 내 컴퓨터에서 도는 화면(localhost·file)만 누른다. 바깥 서버로 가는 쓰기 요청(GET·HEAD·OPTIONS 밖)과 바깥 페이지로의 이동은 끊는다.
//   누른 뒤에 끊은 것이 있으면 `못 봄` 이다. 서비스워커는 켜지 않는다(그 요청은 끊을 수 없다 — 서비스워커로 API 를 흉내 내는 앱은 경고가 잘못 날 수 있다).
//   끊지 못하는 것: 로컬 서버가 307·308 로 바깥에 넘긴 쓰기 — 이미 나간 뒤라 `못 봄` 과 함께 알리기만 한다.
//
// 파일(--flow <json>): [{ "name": "할 일 추가", "url": "/todos", "steps": [
//     {"fill": "#title", "value": "우유"}, {"click": "role=button[name=\"추가\"]"}, {"see": "text=우유"} ] }]
//   동작: click · fill(value) · select(value) · press(key)     확인: see · gone · url(경로)
//   url 은 전체 주소이거나, 점검하는 첫 화면과 같은 서버의 경로다. 선택자는 Playwright 형식이다.
'use strict';
const fs = require('fs');
const path = require('path');

const MAX_FLOWS = 3, MAX_STEPS = 12, STEP_MS = 5000, OPEN_MS = 20000, IDLE_MS = 3000, QUIET_MS = 500, TAIL_MS = 1000;
const ACTIONS = ['click', 'fill', 'select', 'press'];
const CHECKS = ['see', 'gone', 'url'];
const VALUE_OF = { fill: 'value', select: 'value', press: 'key' };
const READ_METHODS = ['GET', 'HEAD', 'OPTIONS'];
const FID_RE = /^\d{8}-[a-z0-9-]+$/;

const kindOf = (s) => [...ACTIONS, ...CHECKS].filter((k) => s && typeof s === 'object' && k in s);
// 입력한 값은 출력·기록에 적지 않는다(비밀번호일 수 있다) — 확인 선택자·오류 문구에 다시 나온 것도 가린다
const hide = (text, f) => f.all.filter((s) => s.fill && s.value.length > 1).flatMap((s) => [s.value, encodeURIComponent(s.value)]).reduce((t, v) => t.split(v).join('***'), text);
const label = (s, f) => { const k = kindOf(s)[0]; return hide(`${k} ${s[k]}`, f).slice(0, 80); };

function isLocal(u) {
  let p; try { p = new URL(u); } catch (_) { return false; }
  if (p.protocol === 'file:') return true;
  return ['localhost', '127.0.0.1', '[::1]'].includes(p.hostname) || p.hostname.endsWith('.localhost');
}

// 읽고 모양을 본다 → { flows } 또는 { error }. 확인으로 끝나지 않는 동작은 "오류가 안 났다" 뿐이라 받지 않는다
function load(file, firstUrl) {
  let raw;
  try { raw = JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) { return { error: `파일을 읽지 못했다: ${file} (${e.code || 'JSON 형식 오류'})` }; }   // 파서의 문구에는 원문(입력값)이 섞인다
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > MAX_FLOWS) return { error: `동작은 1~${MAX_FLOWS}개를 배열로 적는다` };
  const flows = [];
  for (const f of raw) {
    const name = f && typeof f.name === 'string' ? f.name.replace(/\s+/g, ' ').trim().slice(0, 60) : '';
    const steps = f && Array.isArray(f.steps) ? f.steps : [];
    if (!name || !steps.length || steps.length > MAX_STEPS) return { error: `동작마다 name 과 steps(1~${MAX_STEPS}개)가 있어야 한다` };
    for (const s of steps) {
      const k = kindOf(s);
      if (k.length !== 1 || typeof s[k[0]] !== 'string' || !s[k[0]]) return { error: `"${name}" 의 단계 모양이 틀렸다 — ${[...ACTIONS, ...CHECKS].join('·')} 가운데 하나에 글자 값` };
      if (VALUE_OF[k[0]] && typeof s[VALUE_OF[k[0]]] !== 'string') return { error: `"${name}" 의 ${k[0]} 에 ${VALUE_OF[k[0]]} 가 없다` };
    }
    if (!steps.some((s) => ACTIONS.includes(kindOf(s)[0]))) return { error: `"${name}" 에 누르거나 입력하는 단계가 없다` };
    if (!CHECKS.includes(kindOf(steps[steps.length - 1])[0])) return { error: `"${name}" 이 확인(see·gone·url)으로 끝나지 않는다` };
    let url; try { url = new URL(String(f.url || ''), firstUrl).href; } catch (_) { return { error: `"${name}" 의 url 을 읽지 못했다` }; }
    flows.push({ name, url, steps });
  }
  const all = flows.flatMap((f) => f.steps);   // 다른 동작에서 입력한 값도 가린다
  return { flows: flows.map((f) => ({ ...f, all })) };
}

const shown = async (page, sel) => { try { return await page.locator(sel).first().isVisible(); } catch (_) { return false; } };

async function doStep(page, s, here) {
  const k = kindOf(s)[0];
  if (k === 'url') { await page.waitForURL((u) => isLocal(u.href) && (u.pathname + u.search === s.url || u.pathname === s.url), { timeout: STEP_MS }); return; }
  const at = page.locator(s[k]).first();
  if (ACTIONS.includes(k)) { await at.waitFor({ state: 'visible', timeout: STEP_MS }); here(); }   // 기다리는 사이 바깥 페이지로 넘어갔으면 누르거나 입력하지 않는다
  if (k === 'click') await at.click({ timeout: STEP_MS });
  else if (k === 'fill') await at.fill(s.value, { timeout: STEP_MS });
  else if (k === 'select') await at.selectOption(s.value, { timeout: STEP_MS });
  else if (k === 'press') await at.press(s.key, { timeout: STEP_MS });
  else await at.waitFor({ state: k === 'see' ? 'visible' : 'hidden', timeout: STEP_MS });
}

// 마지막 동작 **앞에서** 끝 확인이 이미 참이면 눌러서 바뀐 것을 본 게 아니다 — 통과로 적지 않는다
async function alreadyTrue(page, s) {
  const k = kindOf(s)[0];
  if (k === 'url') { const u = new URL(page.url()); return u.pathname + u.search === s.url || u.pathname === s.url; }
  const v = await shown(page, s[k]);
  return k === 'see' ? v : !v;
}

// 진행 중인 요청이 없는 채로 quiet ms 가 지날 때까지 — 늦게 그려지는 목록을 "눌러서 생긴 것" 으로 읽지 않고, 확인 뒤에 나가는 저장도 본다.
//   waitForLoadState('networkidle') 은 한 번 잦아든 문서에서는 바로 끝나 쓸 수 없다. 계속 요청하는 화면은 상한(IDLE_MS)에서 그만 기다린다
async function settle(net, quiet) {
  const until = Date.now() + IDLE_MS;
  let since = Date.now();
  while (Date.now() < until && Date.now() - since < quiet) {
    await new Promise((done) => setTimeout(done, 50));
    if (net.open.size || net.last > since) since = Date.now();
  }
}
// 주소창을 바꾸는 이동인가 — 막 열린 새 창은 frame() 이 던진다(그것도 최상위 이동이다)
const topNav = (q) => { if (!q.isNavigationRequest()) return false; try { return !q.frame().parentFrame(); } catch (_) { return true; } };

async function runOne(browser, flow, opt) {
  const r = { name: flow.name, state: 'ok', detail: '', png: '' };
  if (!isLocal(flow.url)) return { ...r, state: 'unmeasured', detail: '내 컴퓨터에서 도는 화면이 아니다 — 누르지 않았다' };
  const cut = [];   // 끊은 것 { what, acted } — acted: 첫 동작 뒤에 끊겼다
  const sent = [];  // 로컬 서버의 307·308 을 타고 이미 나간 쓰기 — 가로챌 수 없어 알리기만 한다
  const net = { open: new Set(), last: 0 };
  let ctx, page, at = '', acted = false, away = false;
  const stop = (what) => { cut.push({ what, acted }); };
  const here = () => { if (!isLocal(page.url())) { away = true; throw new Error('바깥 페이지로 넘어갔다'); } };
  try {
    at = '브라우저 준비';
    // 서비스워커가 보내는 요청은 route 에 잡히지 않는다 — 켜 두면 바깥 쓰기를 끊지 못한다
    ctx = await browser.newContext({ viewport: { width: opt.width, height: 900 }, serviceWorkers: 'block', ...(opt.storageState ? { storageState: opt.storageState } : {}) });
    await ctx.route('**/*', (route) => {
      const q = route.request();
      if (isLocal(q.url())) return route.continue();
      if (!READ_METHODS.includes(q.method())) { stop('쓰기 요청'); return route.abort(); }
      if (topNav(q) && /^https?:/.test(q.url())) { stop('페이지 이동'); return route.abort(); }   // GET 폼은 입력값을 주소에 싣는다
      return route.continue();
    });
    // 바깥 웹소켓은 잇지 않고 보내려던 것만 센다(옛 Playwright 에는 이 함수가 없다)
    if (ctx.routeWebSocket) await ctx.routeWebSocket((u) => !isLocal(String(u)), (ws) => { ws.onMessage(() => stop('쓰기 요청')); });
    ctx.on('request', (q) => { if (q.redirectedFrom() && !isLocal(q.url()) && !READ_METHODS.includes(q.method())) sent.push(q.method()); });
    ctx.on('request', (q) => { net.open.add(q); net.last = Date.now(); });
    for (const ev of ['requestfinished', 'requestfailed']) ctx.on(ev, (q) => { net.open.delete(q); net.last = Date.now(); });
    page = await ctx.newPage();
    at = '화면 열기';
    await page.goto(flow.url, { waitUntil: 'load', timeout: OPEN_MS });
    await settle(net, QUIET_MS);
    const lastAct = flow.steps.map((s) => ACTIONS.includes(kindOf(s)[0])).lastIndexOf(true);
    const end = flow.steps[flow.steps.length - 1];
    let stale = false;
    for (let i = 0; i < flow.steps.length; i++) {
      at = `${i + 1}번째 단계(${label(flow.steps[i], flow)})`;
      if (i === lastAct) { await settle(net, QUIET_MS); stale = await alreadyTrue(page, end); }
      here();
      if (ACTIONS.includes(kindOf(flow.steps[i])[0])) acted = true;
      await doStep(page, flow.steps[i], here);
    }
    at = '끝 확인 뒤';
    await settle(net, TAIL_MS);   // 화면이 먼저 바뀌고 저장이 늦게 나가는 앱
    here();
    if (stale) { r.state = 'unmeasured'; r.detail = `끝 확인(${label(end, flow)})이 누르기 전부터 참이다 — 바뀐 것을 가리키게 고친다`; }
  } catch (e) {
    r.state = away || !acted ? 'unmeasured' : 'fail';   // 누르기 전에 멈췄으면 동작을 본 적이 없다
    r.detail = `${at}에서 멈췄다: ${hide(String(e.message || e).split('\n')[0], flow).replace(/^[a-zA-Z.]+: /, '').slice(0, 120)}`;
  }
  // 누른 뒤에 끊은 것이 있으면 됨도 실패도 아니다 — 저장이 끊겼는데 화면만 먼저 바뀌었거나, 끊어서 멈춘 것일 수 있다
  if (cut.some((c) => c.acted) || sent.length) r.state = 'unmeasured';
  const notes = ['쓰기 요청', '페이지 이동'].map((w) => [w, cut.filter((c) => c.what === w).length]).filter(([, n]) => n).map(([w, n]) => `바깥으로 가는 ${w} ${n}건을 끊었다`);
  if (sent.length) notes.push(`로컬 서버가 쓰기 요청 ${sent.length}건을 바깥으로 넘겼다(끊지 못했다)`);
  r.detail = [r.detail, ...notes].filter(Boolean).join(' · ');
  if (page) { try { r.png = path.join(opt.out, `flow-${opt.index + 1}.png`); await page.screenshot({ path: r.png, fullPage: true }); } catch (_) { r.png = ''; } }
  if (ctx) await ctx.close().catch(() => {});
  return r;
}

// opt: { file, firstUrl, width, out, storageState }
async function run(browser, opt) {
  const l = load(opt.file, opt.firstUrl);
  if (l.error) return { error: l.error, results: [] };
  const results = [];
  for (const [index, f] of l.flows.entries()) results.push(await runOne(browser, f, { ...opt, index }));
  return { error: '', results };
}

const WORD = { ok: '핵심 동작 됨', fail: '핵심 동작 경고', unmeasured: '핵심 동작 못 봄' };
function summarize(f) {
  if (f.error) return { note: ' · 핵심 동작 못 봄', lines: [`핵심 동작 못 봄: ${f.error}`] };
  const n = (s) => f.results.filter((r) => r.state === s).length;
  return {
    note: ` · 핵심 동작 ${n('ok')}/${f.results.length}${n('unmeasured') ? `(못 봄 ${n('unmeasured')})` : ''}`,
    lines: f.results.map((r) => `${WORD[r.state]}: ${r.name}${r.detail ? ` — ${r.detail}` : ''}${r.png ? ` (${r.png})` : ''}`),
  };
}

// 관찰 기록 — `<.specops>/<FID>/ui` 로 찍을 때만. e2e-mode.sh 의 e2e_observe_record 와 같은 칸. 쓰지 못해도 점검은 그대로다
function record(out, f) {
  const fidDir = path.dirname(path.resolve(out));
  const fid = path.basename(fidDir);
  if (!FID_RE.test(fid) || f.error || process.env.DEVFSD_E2E_NO_OBSERVE_LOG) return;
  const ts = new Date().toISOString().replace(/\.\d+Z$/, 'Z');
  const rows = f.results.map((r) => JSON.stringify({ ts, fid, kind: 'flow', would_block: r.state === 'fail', detail: `${WORD[r.state]}: ${r.name}${r.detail ? ` — ${r.detail}` : ''}` }));
  try { fs.appendFileSync(path.join(path.dirname(fidDir), 'e2e-observe.jsonl'), `${rows.join('\n')}\n`); } catch (_) { /* 기록 실패는 판정과 무관하다 */ }
}

module.exports = { load, isLocal, run, summarize, record };
