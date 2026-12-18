// screen-review overlay — 화면 목업 위에 댓글을 다는 도구 (20261218)
// 서버(review.py)가 html 응답에만 덧붙인다. 원본 파일에는 들어가지 않는다.
// 화면의 스타일과 섞이지 않게 shadow DOM 안에만 그린다. 댓글 글자는 textContent 로만 넣는다.
// 모양과 동작은 Claude Artifact 댓글을 따른다(실물 관찰 20261218): 물방울 핀(왼쪽 아래 끝이 집은 곳) · 마우스를 올리면
// 미리보기 · 어두운 카드 · "@Claude" 칩 · "Claude에게 보내기" 체크와 ↑ 보내기 · ⋯ 편집·핀 이동·스레드 삭제 · 답글 작업.
// 위쪽 막대(shell.html) 안 iframe 에서 돌면 막대가 모드·목록을 조종하고, 화면을 직접 열면 오른쪽 아래 작은 막대를 띄운다.
(() => {
  'use strict';
  const me = document.currentScript;
  const SCREEN = me && me.dataset.screen;
  if (!SCREEN || window.__screenReview) return;
  const KEY = 'screen-review:' + SCREEN;
  const shell = (() => { try { return window.parent !== window && window.parent.__reviewShell; } catch (_) { return null; } })();

  const host = document.createElement('div');
  host.id = 'devfsd-screen-review';
  host.style.cssText = 'position:fixed;inset:0;pointer-events:none;z-index:2147483646';
  const root = host.attachShadow({ mode: 'open' });
  const css = document.createElement('style');
  css.textContent = `
    :host{all:initial}
    *{box-sizing:border-box;font:14px/1.5 -apple-system,"Apple SD Gothic Neo","Noto Sans KR",sans-serif;letter-spacing:0}
    button{font:inherit;color:inherit}
    button:focus-visible,input:focus-visible{outline:2px solid #2c84db;outline-offset:1px}
    textarea:focus,textarea:focus-visible{outline:0}
    .hl{position:fixed;border:2px solid #2c84db;border-radius:4px;background:rgba(44,132,219,.06);pointer-events:none;display:none}
    .drag{position:fixed;border:1.5px dashed #2c84db;background:rgba(44,132,219,.10);border-radius:4px;pointer-events:none;display:none}
    .area{position:fixed;border:1.5px dashed #e8a33d;background:rgba(232,163,61,.08);border-radius:4px;pointer-events:none}
    .pin{position:fixed;width:30px;height:30px;margin:-30px 0 0 0;padding:0;border:2px solid transparent;border-radius:15px 15px 15px 3px;background:#f2b33d;color:#1f1e1d;font-weight:700;font-size:12px;display:flex;align-items:center;justify-content:center;pointer-events:auto;cursor:pointer;box-shadow:0 2px 6px rgba(0,0,0,.25)}
    .pin:hover{filter:brightness(1.05)}
    .pin.on{border-color:#2c84db;box-shadow:0 0 0 2px rgba(44,132,219,.35),0 2px 6px rgba(0,0,0,.25)}
    .pin.res{background:#c2c0b6}
    .pin.draft{opacity:.9}
    .pin .dot{position:absolute;top:-3px;right:-3px;width:10px;height:10px;border-radius:50%;background:#fff;border:2px solid #d97757}
    .peek{position:fixed;width:280px;padding:10px 12px;background:#1f1e1d;color:#faf9f5;border:1px solid #3d3d3a;border-radius:12px;box-shadow:0 10px 30px rgba(0,0,0,.35);pointer-events:none}
    .peek .text{display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}
    .peek .count{margin:4px 0 0 30px;color:#a6a39a;font-size:12px}
    .card{position:fixed;width:340px;max-height:min(74vh,580px);display:flex;flex-direction:column;background:#1f1e1d;color:#faf9f5;border:1px solid #3d3d3a;border-radius:16px;box-shadow:0 14px 40px rgba(0,0,0,.38);pointer-events:auto;overflow:hidden}
    .scroll{overflow:auto;padding:12px 14px 2px}
    .msg{position:relative;padding:2px 0 12px}
    .head{display:flex;align-items:center;gap:8px;min-height:28px}
    .av{flex:none;width:22px;height:22px;border-radius:50%;background:#f2b33d;color:#1f1e1d;font-size:10px;font-weight:700;display:flex;align-items:center;justify-content:center}
    .av.claude{background:#d97757;color:#fff;font-size:13px}
    .name{font-weight:500}
    .time{color:#8a877e;font-size:13px}
    .tools{margin-left:auto;display:flex;gap:2px}
    .ib{width:30px;height:30px;border:0;border-radius:8px;background:transparent;color:#c2c0b6;cursor:pointer;display:flex;align-items:center;justify-content:center;padding:0}
    .ib:hover,.ib[aria-expanded=true]{background:#3d3d3a;color:#faf9f5}
    .ib:disabled{opacity:.35;cursor:default;background:transparent}
    .ib svg{width:17px;height:17px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
    .rtools{position:absolute;top:0;right:0;opacity:0}
    .msg:hover .rtools,.rtools:focus-within,.rtools.open{opacity:1}
    .text{margin:2px 0 0 30px;white-space:pre-wrap;word-break:break-word}
    .edited{color:#8a877e;font-size:12px}
    .mention{color:#6aa8ee}
    .where{color:#a6a39a;font-size:13px;margin-bottom:10px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
    .gone{margin:2px 0 0 30px;color:#a6a39a;font-size:12px}
    .unsent{display:flex;align-items:center;gap:8px;margin:0 14px 8px;color:#a6a39a;font-size:13px}
    .unsent button{border:0;background:none;color:#6aa8ee;font:inherit;cursor:pointer;padding:0}
    .stale{position:fixed;left:50%;top:12px;transform:translateX(-50%);display:flex;gap:10px;align-items:center;padding:8px 12px;border-radius:10px;background:#1f1e1d;color:#faf9f5;font-size:13px;box-shadow:0 6px 18px rgba(0,0,0,.3);z-index:3}
    .stale{max-width:calc(100vw - 24px);box-sizing:border-box}
    .stale button{white-space:nowrap;border:0;border-radius:6px;background:#faf9f5;color:#1f1e1d;font:inherit;padding:3px 9px;cursor:pointer}
    .busy{display:flex;align-items:center;gap:7px;margin:0 14px 8px;color:#a6a39a;font-size:13px}
    .busy i{width:7px;height:7px;border-radius:50%;background:#d97757;animation:pulse 1.2s infinite}
    @keyframes pulse{50%{opacity:.3}}
    .foot{padding:8px 14px 14px}
    .box{display:flex;flex-wrap:wrap;align-items:center;gap:6px;min-height:44px;padding:8px 10px;border-radius:10px;background:#30302e;cursor:text}
    .box.bare{background:transparent;padding:4px 0}
    .chip{flex:none;padding:2px 8px;border-radius:8px;background:#22344a;color:#6aa8ee}
    textarea{flex:1;min-width:120px;min-height:22px;max-height:160px;resize:none;border:0;background:transparent;color:#faf9f5;padding:0;outline:0}
    textarea::placeholder{color:#8a877e}
    .send{display:none;align-items:center;gap:8px;margin-top:10px}
    .send.on{display:flex}
    .send label{display:flex;align-items:center;gap:8px;color:#e8e6dc;cursor:pointer;user-select:none}
    .send input{accent-color:#2c84db;width:17px;height:17px;margin:0}
    .send .ib{margin-left:auto}
    .edit{margin:4px 0 0 30px}
    .edit .row{display:flex;justify-content:flex-end;gap:6px;margin-top:6px}
    .btn{height:28px;padding:0 12px;border:1px solid #4a4a46;border-radius:8px;background:transparent;cursor:pointer}
    .btn.main{background:#faf9f5;color:#1f1e1d;border-color:#faf9f5;font-weight:600}
    .menu{position:fixed;min-width:170px;padding:5px;background:#262624;color:#faf9f5;border:1px solid #3d3d3a;border-radius:12px;box-shadow:0 12px 32px rgba(0,0,0,.35);pointer-events:auto}
    .menu button{display:flex;align-items:center;gap:10px;width:100%;padding:7px 10px;border:0;border-radius:8px;background:transparent;text-align:left;cursor:pointer}
    .menu button:hover{background:#3d3d3a}
    .menu svg{width:17px;height:17px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}
    .menu .danger{color:#f08a7e}
    .panel{position:fixed;top:12px;right:12px;bottom:12px;width:320px;max-width:calc(100vw - 24px);display:flex;flex-direction:column;background:#1f1e1d;color:#faf9f5;border:1px solid #3d3d3a;border-radius:12px;box-shadow:0 14px 40px rgba(0,0,0,.38);pointer-events:auto;overflow:hidden}
    .ptop{display:flex;align-items:center;padding:10px 8px 8px 14px;border-bottom:1px solid #30302e;font-weight:600}
    .plist{flex:1;overflow:auto;padding:6px}
    .item{display:block;width:100%;border:0;background:transparent;text-align:left;padding:9px 8px;border-radius:8px;cursor:pointer}
    .item:hover{background:#30302e}
    .item .text{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
    .tag{font-size:11px;border-radius:5px;padding:1px 6px;background:#3d3d3a;color:#c2c0b6}
    .empty{color:#a6a39a;padding:14px 10px}
    .pfoot{padding:8px 14px 12px;border-top:1px solid #30302e;color:#a6a39a;font-size:12px}
    .pfoot a{color:#c2c0b6}
    .mini{position:fixed;right:16px;bottom:16px;display:flex;gap:2px;padding:4px;background:#1f1e1d;border:1px solid #3d3d3a;border-radius:12px;pointer-events:auto;box-shadow:0 8px 24px rgba(0,0,0,.3)}
    .mini .ib{color:#faf9f5}
    .mini .ib[aria-pressed=true]{color:#2c84db}
    .toast{position:fixed;left:50%;top:12px;transform:translateX(-50%);padding:7px 12px;border-radius:8px;background:#1f1e1d;color:#faf9f5;font-size:13px;pointer-events:none;box-shadow:0 6px 18px rgba(0,0,0,.3)}`;

  const el = (tag, attrs = {}, ...kids) => {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === 'on') for (const [ev, fn] of Object.entries(v)) e.addEventListener(ev, fn);
      else if (k === 'text') e.textContent = v;
      else if (v !== null && v !== undefined && v !== false) e.setAttribute(k, v === true ? '' : v);
    }
    kids.forEach((k) => k && e.append(k));
    return e;
  };
  const SVG = 'http://www.w3.org/2000/svg';
  const icon = (d) => {
    const s = document.createElementNS(SVG, 'svg');
    s.setAttribute('viewBox', '0 0 20 20');
    for (const one of d.split('|')) {
      const p = document.createElementNS(SVG, 'path');
      p.setAttribute('d', one);
      s.append(p);
    }
    return s;
  };
  const I = {
    check: 'm4.5 10.5 3.5 3.5 7.5-8', undo: 'M5 8h7a4 4 0 1 1 0 8H8|m8 5-3 3 3 3',
    more: 'M5 10h.01|M10 10h.01|M15 10h.01', close: 'm5.5 5.5 9 9|m14.5 5.5-9 9',
    up: 'M10 16V4.5|m5 9.5 5-5 5 5',
    pencil: 'm12.5 4.5 3 3L7 16H4v-3z|m11 6 3 3',
    pin: 'M10 17.5s5-4.6 5-8.5a5 5 0 0 0-10 0c0 3.9 5 8.5 5 8.5z|M10 10.5a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3z',
    trash: 'M4 6h12|M8 6V4h4v2|m5.5 6 .8 10h7.4l.8-10|M8.5 9v4.5|M11.5 9v4.5',
    bubble: 'M10 3.2c3.9 0 7 2.7 7 6.1s-3.1 6.1-7 6.1c-.9 0-1.8-.1-2.6-.4L3.8 16.6l1-3.1C3.7 12.4 3 11 3 9.3 3 5.9 6.1 3.2 10 3.2z',
    list: 'M7 5.5h9|M7 10h9|M7 14.5h9|M4 5.5h.01|M4 10h.01|M4 14.5h.01',
  };
  const ib = (name, label, fn, extra = {}) => el('button', { class: 'ib', type: 'button', title: label, 'aria-label': label, ...extra,
    on: { click: (e) => { e.stopPropagation(); fn(e); } } }, icon(I[name]));

  // 마크업 문자열을 쓰지 않고 요소로만 짓는다 (innerHTML 없음).
  root.append(css, el('div', { class: 'hl' }), el('div', { class: 'drag' }), el('div', { class: 'areas' }),
    el('div', { class: 'pins' }), el('div', { class: 'float' }), el('div', { class: 'peeks' }));
  const $ = (s) => root.querySelector(s);
  const hl = $('.hl'), dragBox = $('.drag'), areas = $('.areas'), pins = $('.pins'), float = $('.float'), peeks = $('.peeks');
  let state = { threads: [], history: [], version: null, user: '나' };
  let mode = false, openN = null, panel = false, showResolved = false;
  let draft = null, menu = null, editing = null, moving = null, focusNext = null;
  // 쓰던 글 — 입력칸 열쇠('new'·'reply:n'·'edit:n:i') → 글. 카드를 다시 그리거나 페이지를 새로고침해도 남는다.
  let drafts = {};
  let noSend = new Set();   // "Claude에게 보내기" 체크를 끈 입력칸 열쇠
  const setDraft = (key, text) => { drafts = { ...drafts, [key]: text }; save(); };
  const dropDraft = (key) => { const { [key]: _, ...rest } = drafts; drafts = rest; save(); };
  // 지금 화면에 열린 입력칸에 글이 있는가 (닫힌 칸의 글은 sessionStorage 에 남아 새로고침 뒤에도 돌아온다)
  const hasUnsent = () => Object.entries(drafts).some(([k, v]) => typeof v === 'string' && v.trim() !== '' &&
    ((k === 'new' && !!draft) || (k === 'reply:' + openN && !draft) ||
     (!!editing && k === 'edit:' + editing.n + ':' + editing.i)));

  if (!shell) {
    root.append(el('div', { class: 'mini', role: 'toolbar', 'aria-label': '화면 댓글' },
      ib('bubble', '댓글 달기 ⌥C — 클릭하거나 드래그하여 댓글 달기', () => toggleMode()),
      ib('list', '모든 댓글 보기', () => togglePanel())));
  }
  document.body.appendChild(host);

  // ── 서버 ─────────────────────────────────────────────
  async function post(action, body) {
    const r = await fetch('/__review/' + action, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Screen-Review': '1' },
      body: JSON.stringify({ screen: SCREEN, ...body }),
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data.error || String(r.status));
    await refresh(true);
    return data;
  }
  async function refresh(force) {
    try {
      const r = await fetch('/__review/state?screen=' + encodeURIComponent(SCREEN), { cache: 'no-store' });
      if (!r.ok) return;
      const next = await r.json();
      if (state.version !== null && next.version !== state.version) {
        // 쓰던 글이 있으면 새로고침을 미루고 알림만 띄운다 — 보내고 나면 다음 주기에 새로고침한다
        if (!hasUnsent()) { save(); location.reload(); return; }
        showStale();
        next.version = state.version;
      }
      const changed = JSON.stringify(next.threads) !== JSON.stringify(state.threads) ||
        next.history.length !== state.history.length;
      state = next;
      if (force || (changed && !typing())) render();
      else if (changed) { place(); notify(); }
    } catch (_) { /* 서버가 꺼졌으면 다음 주기에 다시 본다 */ }
  }
  function save() {
    try {
      sessionStorage.setItem(KEY, JSON.stringify({ mode, openN, panel, showResolved, drafts, editing,
        draft: draft && { anchor: draft.anchor, x: draft.x, y: draft.y, box: draft.box || null } }));
    } catch (_) {}
  }
  function restore() {
    try {
      const s = JSON.parse(sessionStorage.getItem(KEY) || '{}');
      mode = !!s.mode; openN = s.openN ?? null; panel = !!s.panel; showResolved = !!s.showResolved;
      drafts = s.drafts && typeof s.drafts === 'object' ? s.drafts : {};
      editing = s.editing || null;
      draft = s.draft && s.draft.anchor ? s.draft : null;
    } catch (_) {}
  }
  function showStale() {
    if (root.querySelector('.stale')) return;
    root.append(el('div', { class: 'stale', role: 'status' }, '화면이 바뀌었어요 — 쓰던 글을 보내면 새로고침돼요',
      el('button', { type: 'button', text: '지금 새로고침', on: { click: () => { save(); location.reload(); } } })));
  }
  // 입력칸에 있는 동안은 카드를 다시 짓지 않는다 (쓰던 글과 포커스를 지킨다).
  const typing = () => { const a = root.activeElement; return !!a && a.tagName === 'TEXTAREA'; };
  function toast(msg) {
    const t = el('div', { class: 'toast', role: 'status', text: msg });
    root.append(t);
    setTimeout(() => t.remove(), 2600);
  }
  async function act(fn) { try { await fn(); } catch (e) { toast('저장 못 함: ' + e.message); } }

  // ── 요소 위치 ────────────────────────────────────────
  function cssPath(node) {
    if (node === document.documentElement) return 'html';   // 본문 아래 빈 곳을 클릭한 경우
    if (node.id && document.querySelectorAll('#' + CSS.escape(node.id)).length === 1) return '#' + CSS.escape(node.id);
    const parts = [];
    for (let n = node; n && n.nodeType === 1 && n !== document.documentElement; n = n.parentElement) {
      if (n.id && document.querySelectorAll('#' + CSS.escape(n.id)).length === 1) { parts.unshift('#' + CSS.escape(n.id)); break; }
      let i = 1;
      for (let s = n.previousElementSibling; s; s = s.previousElementSibling) if (s.tagName === n.tagName) i++;
      parts.unshift(n.tagName.toLowerCase() + ':nth-of-type(' + i + ')');
    }
    return parts.join(' > ');
  }
  const ROLES = { a: 'link', button: 'button', td: 'cell', th: 'columnheader', tr: 'row', table: 'table', img: 'image',
    input: 'textbox', textarea: 'textbox', select: 'combobox', h1: 'heading', h2: 'heading', h3: 'heading', h4: 'heading',
    nav: 'navigation', header: 'banner', footer: 'contentinfo', main: 'main', form: 'form', ul: 'list', ol: 'list', li: 'listitem' };
  const short = (s, n) => (s.length > n ? s.slice(0, n - 1) + '…' : s);
  // Artifact 처럼 「화면 제목 › 역할 "글자"」로 집은 곳을 보여 준다.
  function labelFor(node, text) {
    const role = node.getAttribute('role') || ROLES[node.tagName.toLowerCase()] || node.tagName.toLowerCase();
    const title = (document.querySelector('h1') || {}).innerText || document.title || SCREEN;
    return short(title.trim(), 30) + ' › ' + role + (text ? ' "' + short(text, 40) + '"' : '');
  }
  const norm = (s) => (s || '').trim().replace(/\s+/g, ' ');
  const textOf = (n) => norm(n.innerText || n.value || n.getAttribute('aria-label') || '');
  // 집은 요소 찾기 — Claude 가 위에 요소를 끼워 넣으면 같은 선택자가 다른 요소를 가리킨다.
  // 그래서 담아 둔 글자로 맞는지 보고, 어긋나면 같은 태그·같은 글자의 요소를 찾아 옮긴다.
  // 못 찾으면 선택자 자리를 쓰되 sure=false 로 "위치가 달라졌을 수 있음"을 알린다.
  function locate(anchor) {
    let node = null;
    try { node = document.querySelector(anchor.selector); } catch (_) { node = null; }
    const want = norm(anchor.text).slice(0, 40);
    if (!want || (node && textOf(node).startsWith(want))) return { node, sure: true };
    let hits = [];
    try { hits = [...document.querySelectorAll(anchor.tag || '*')].filter((n) => textOf(n).startsWith(want)); } catch (_) {}
    if (hits.length === 1) return { node: hits[0], sure: true };
    return { node, sure: false };
  }
  function target(t) { return locate(t.anchor).node; }
  function rectOf(anchor) {
    const node = locate(anchor).node;
    if (!node) return null;
    const r = node.getBoundingClientRect();
    const x = r.left + r.width * (anchor.x || 0), y = r.top + r.height * (anchor.y || 0);
    return { x, y, w: anchor.w ? r.width * anchor.w : 0, h: anchor.h ? r.height * anchor.h : 0 };
  }
  const visible = () => state.threads.filter((t) => showResolved || t.status !== 'resolved');
  const openCount = () => state.threads.filter((t) => t.status !== 'resolved').length;
  const initial = (name) => (name || '?').trim().charAt(0).toUpperCase();
  const who = (c) => (c.by === 'claude' ? 'Claude' : state.user || '나');
  const claudeBusy = () => state.threads.some((t) => t.pending && t.status !== 'resolved');
  function ago(iso) {
    const s = Math.max(0, (Date.now() - Date.parse(iso)) / 1000);
    if (!isFinite(s)) return '';
    if (s < 60) return '방금';
    if (s < 3600) return Math.floor(s / 60) + '분';
    if (s < 86400) return Math.floor(s / 3600) + '시간';
    return Math.floor(s / 86400) + '일';
  }
  const avatar = (c) => el('span', { class: 'av' + (c.by === 'claude' ? ' claude' : ''), 'aria-hidden': 'true',
    text: c.by === 'claude' ? '✳' : initial(who(c)) });

  // ── 그리기 ───────────────────────────────────────────
  function notify() {
    if (shell) shell.update({ mode, showResolved, open: openCount(), openN,
      threads: state.threads, history: state.history, user: state.user });
    const b = root.querySelector('.mini .ib');
    if (b) b.setAttribute('aria-pressed', String(mode));
  }
  function render() {
    document.documentElement.style.cursor = mode || moving ? 'crosshair' : '';
    place();
    float.replaceChildren();
    if (panel && !shell) float.append(listPanel());   // 위쪽 막대가 있으면 목록은 막대 오른쪽 사이드바가 그린다
    if (draft && draft.box) {
      const a = el('div', { class: 'drag' });
      Object.assign(a.style, { display: 'block', left: draft.box.x + 'px', top: draft.box.y + 'px',
        width: draft.box.w + 'px', height: draft.box.h + 'px' });
      float.append(a);
    }
    const t = state.threads.find((x) => x.n === openN);
    if (draft) float.append(composer(draft));
    else if (t) float.append(threadCard(t));
    if (menu) float.append(menu.node);
    // 새로 그린 입력칸에 바로 초점을 준다(다음 프레임으로 미루면 곧바로 친 글자가 샌다).
    // 댓글 모드의 mousedown 은 preventDefault 라 막대 화면(shell) 안 iframe 이 키보드 초점을 못 받는다 — 창 초점부터 가져온다.
    if (focusNext && focusNext.isConnected) {
      const box = focusNext;
      window.focus();
      box.focus();
      box.setSelectionRange(box.value.length, box.value.length);
    }
    focusNext = null;
    notify();
  }
  function pinNode(cls, label, text, onClick, dot) {
    return el('button', { type: 'button', class: 'pin ' + cls, 'aria-label': label,
      on: { click: (e) => { e.stopPropagation(); onClick(); } } }, text, dot ? el('span', { class: 'dot', title: 'Claude 작업 대기' }) : null);
  }
  function place() {
    pins.replaceChildren();
    areas.replaceChildren();
    peeks.replaceChildren();
    if (!mode && openN === null && !panel && !draft) return;   // 댓글 모드가 아니면 화면을 가리지 않는다
    for (const t of visible()) {
      const p = rectOf(t.anchor);
      if (!p) continue;
      if (p.w && p.h && (openN === t.n || mode)) {
        const a = el('div', { class: 'area' });
        Object.assign(a.style, { left: p.x + 'px', top: p.y + 'px', width: p.w + 'px', height: p.h + 'px' });
        areas.append(a);
      }
      const first = t.comments[0] || {};
      const pin = pinNode((t.status === 'resolved' ? 'res' : '') + (openN === t.n ? ' on' : ''),
        who(first) + '님의 댓글' + (t.pending ? ', Claude 작업 대기' : '') + ': ' + short(first.text || '', 40),
        initial(who(first)), () => { draft = null; menu = null; editing = null; openN = t.n; save(); render(); }, t.pending);
      pin.style.left = p.x + 'px';
      pin.style.top = p.y + 'px';
      pin.addEventListener('mouseenter', () => { if (openN !== t.n) showPeek(t, p); });
      pin.addEventListener('mouseleave', () => peeks.replaceChildren());
      pins.append(pin);
    }
    if (draft) {
      const pin = pinNode('draft on', '새 댓글 자리', initial(state.user), () => {});
      pin.style.left = draft.x + 'px';
      pin.style.top = draft.y + 'px';
      pins.append(pin);
    }
  }
  // 핀에 마우스를 올리면 첫 댓글과 답글 수를 미리 보여 준다.
  function showPeek(t, p) {
    const first = t.comments[0];
    const card = el('div', { class: 'peek', role: 'tooltip' },
      el('div', { class: 'head' }, avatar(first), el('span', { class: 'name', text: who(first) }),
        el('span', { class: 'time', text: ago(first.at) })),
      textNode(first),
      t.comments.length > 1 ? el('div', { class: 'count', text: '답글 ' + (t.comments.length - 1) + '개' }) : null);
    peeks.replaceChildren(position(card, p.x + 18, p.y - 30, 280));
  }
  // 집은 곳 오른쪽 → 왼쪽 → (좁은 화면) 아래 순으로 자리를 찾는다. 카드가 집은 곳을 덮지 않게.
  function position(card, x, y, want = 340) {
    const w = Math.min(want, innerWidth - 16);
    card.style.width = w + 'px';
    if (x + 16 + w <= innerWidth - 8) card.style.left = (x + 16) + 'px';
    else if (x - 48 - w >= 8) card.style.left = (x - 48 - w) + 'px';
    else {
      card.style.left = Math.max(8, Math.min(x - w / 2, innerWidth - w - 8)) + 'px';
      card.style.top = Math.max(8, Math.min(y + 40, innerHeight - 220)) + 'px';
      return card;
    }
    card.style.top = Math.max(8, Math.min(y, innerHeight - 260)) + 'px';
    return card;
  }
  function textNode(c) {
    return el('div', { class: 'text' },
      c.to_claude ? el('span', { class: 'mention', text: '@Claude ' }) : null,
      c.text,
      c.edited_at ? el('span', { class: 'edited', text: ' (수정됨)' }) : null);
  }
  function msg(t, c, i, tools) {
    if (editing && editing.n === t.n && editing.i === i) return editBox(t, c, i);
    let rtools = null;
    if (!tools && i > 0) {
      rtools = el('span', { class: 'tools rtools' });
      rtools.append(ib('more', '답글 작업', (e) => openMenu(replyMenu(t, c, i), e.currentTarget)));
    }
    return el('div', { class: 'msg' },
      el('div', { class: 'head' }, avatar(c), el('span', { class: 'name', text: who(c) }),
        el('span', { class: 'time', title: (c.at || '').replace('T', ' ').slice(0, 16), text: ago(c.at) }),
        tools || rtools),
      textNode(c));
  }
  function editBox(t, c, i) {
    const key = 'edit:' + t.n + ':' + i;
    const box = el('textarea', { 'aria-label': '댓글 편집', rows: '2' });
    box.value = drafts[key] ?? c.text;
    const cancel = () => { dropDraft(key); editing = null; save(); render(); };
    const save_ = () => act(async () => {
      const text = box.value;
      if (!text.trim()) return;
      dropDraft(key);
      try { await post('edit', { n: t.n, i, text }); } catch (e) { setDraft(key, text); throw e; }
      editing = null; save(); render();
    });
    box.addEventListener('input', () => setDraft(key, box.value));
    box.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); save_(); }
      if (e.key === 'Escape') { e.preventDefault(); cancel(); }
    });
    focusNext = box;
    return el('div', { class: 'msg' },
      el('div', { class: 'head' }, avatar(c), el('span', { class: 'name', text: who(c) })),
      el('div', { class: 'edit' }, el('div', { class: 'box' }, box),
        el('div', { class: 'row' },
          el('button', { class: 'btn', type: 'button', text: '취소', on: { click: cancel } }),
          el('button', { class: 'btn main', type: 'button', text: '저장', on: { click: save_ } }))));
  }
  // 아래 입력칸: "@Claude" 칩 + 글. 쓰기 시작하면 "Claude에게 보내기" 체크와 ↑ 보내기가 나온다. Enter 보내기 · Shift+Enter 줄바꿈.
  function footer(placeholder, submit, opts = {}) {
    const key = opts.key;
    const box = el('textarea', { placeholder, 'aria-label': placeholder, rows: '1' });
    box.value = drafts[key] || '';
    // 기본은 늘 보낸다 — 한 번 끈 체크가 다음 댓글까지 남으면 Claude 가 영영 깨지 않는다
    // 이 입력칸에서 끈 체크는 다시 그려도 유지한다 (보내고 나면 다시 켠다)
    const q = el('input', { type: 'checkbox' });
    q.checked = !noSend.has(key);
    const chip = el('span', { class: 'chip', text: '@Claude' });
    const sendBtn = ib('up', '보내기', () => go(), { disabled: true });
    const label = claudeBusy() ? 'Claude에 대기열로 보내기' : 'Claude에게 보내기';
    const row = el('div', { class: 'send' + (opts.always ? ' on' : '') }, el('label', {}, q, label), sendBtn);
    const field = el('div', { class: 'box' + (opts.bare ? ' bare' : ''), on: { click: () => box.focus() } }, chip, box);
    const sync = () => {
      sendBtn.disabled = !box.value.trim();
      chip.style.display = q.checked ? '' : 'none';
      row.classList.toggle('on', !!opts.always || box.value.trim() !== '' || root.activeElement === box);
      box.style.height = 'auto';
      box.style.height = Math.min(160, box.scrollHeight) + 'px';
    };
    let busy = false;
    const go = async () => {
      if (busy || !box.value.trim()) return;
      busy = true;
      const text = box.value;
      dropDraft(key);   // 보내는 동안 카드가 다시 그려져도 같은 글이 되살아나지 않게 먼저 비운다
      const send = q.checked;
      noSend = new Set([...noSend].filter((k) => k !== key));   // 보낸 뒤 다시 그린 칸은 기본(켬)으로
      try {
        await submit(text, send);
      } catch (e) {
        if (!send) noSend = new Set([...noSend, key]);
        setDraft(key, text);
        render();
        toast('저장 못 함: ' + e.message);
      } finally { busy = false; }
    };
    q.addEventListener('change', (e) => {
      e.stopPropagation();
      noSend = new Set(noSend);
      if (q.checked) noSend.delete(key); else noSend.add(key);
      sync(); box.focus();
    });
    box.addEventListener('input', () => { setDraft(key, box.value); sync(); });
    box.addEventListener('focus', sync);
    box.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); go(); }
      if (e.key === 'Escape') {
        e.preventDefault();
        if (box.value.trim() && !confirm('쓰던 글을 버릴까요?')) return;
        dropDraft(key);
        close();
      }
    });
    sync();
    return { node: el('div', { class: 'foot' }, field, row), box };
  }
  function close() { draft = null; openN = null; menu = null; editing = null; save(); render(); }

  function threadCard(t) {
    const p = rectOf(t.anchor) || { x: innerWidth / 2 - 170, y: 110 };
    const resolved = t.status === 'resolved';
    const more = ib('more', '댓글 옵션', (e) => openMenu(threadMenu(t), e.currentTarget),
      { 'aria-expanded': String(!!menu && menu.n === t.n && menu.i === null) });
    const tools = el('span', { class: 'tools' },
      resolved
        ? ib('undo', '다시 열기', () => act(() => post('status', { n: t.n, status: 'open' })))
        : ib('check', '해결', () => act(async () => { await post('status', { n: t.n, status: 'resolved' }); if (!showResolved) close(); })),
      more, ib('close', '닫기', close));
    const f = footer('답글 달기', (text, send) => post('comment', { n: t.n, text, send }), { key: 'reply:' + t.n });
    const where = locate(t.anchor);
    const gone = !where.node ? '화면이 바뀌어 위치를 못 찾았어요. ⋯ › 핀 이동으로 옮길 수 있어요.'
      : !where.sure ? '화면이 바뀌어 위치가 달라졌을 수 있어요. ⋯ › 핀 이동으로 옮길 수 있어요.' : '';
    const last = t.comments[t.comments.length - 1] || {};
    const unsent = !t.pending && !resolved && last.by === 'user' && !last.to_claude;
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '댓글 스레드' },
      el('div', { class: 'scroll' },
        ...t.comments.map((c, i) => msg(t, c, i, i === 0 ? tools : null)),
        gone ? el('div', { class: 'gone', text: gone }) : null),
      t.pending ? el('div', { class: 'busy', role: 'status' }, el('i'), 'Claude가 작업 중입니다') : null,
      unsent ? el('div', { class: 'unsent' }, '보내지 않은 댓글이에요',
        el('button', { type: 'button', text: 'Claude에게 보내기', on: { click: () => act(() => post('send', { n: t.n })) } })) : null,
      f.node);
    requestAnimationFrame(() => { const s = card.querySelector('.scroll'); s.scrollTop = s.scrollHeight; });
    return position(card, p.x + 30, p.y - 30);
  }
  function menuItem(name, text, fn, cls) {
    return el('button', { type: 'button', role: 'menuitem', class: cls || null,
      on: { click: (e) => { e.stopPropagation(); menu = null; fn(); } } }, icon(I[name]), text);
  }
  function threadMenu(t) {
    return { n: t.n, i: null, items: [
      !t.pending && t.status !== 'resolved'
        ? menuItem('up', 'Claude에게 보내기', () => act(() => post('send', { n: t.n }))) : null,
      menuItem('pencil', '편집', () => { editing = { n: t.n, i: 0 }; save(); render(); }),
      menuItem('pin', '핀 이동', () => { moving = t.n; openN = null; render(); toast('핀을 옮길 곳을 클릭하세요 (Esc 취소)'); }),
      menuItem('trash', '스레드 삭제', () => confirm('이 댓글 스레드를 지울까요?') &&
        act(async () => { await post('delete', { n: t.n }); close(); }), 'danger'),
    ].filter(Boolean) };
  }
  function replyMenu(t, c, i) {
    return { n: t.n, i, items: [
      c.by === 'user' ? menuItem('pencil', '편집', () => { editing = { n: t.n, i }; render(); }) : null,
      menuItem('trash', '삭제', () => confirm('이 답글을 지울까요?') &&
        act(() => post('remove', { n: t.n, i })), 'danger'),
    ].filter(Boolean) };
  }
  function openMenu(m, btn) {
    const r = btn.getBoundingClientRect();
    const node = el('div', { class: 'menu', role: 'menu' }, ...m.items);
    node.style.left = Math.max(8, Math.min(r.left - 60, innerWidth - 180)) + 'px';
    node.style.top = (r.bottom + 4) + 'px';
    menu = { ...m, node };
    render();
  }

  function composer(d) {
    const f = footer('댓글 추가', async (text, send) => {
      const res = await post('thread', { anchor: d.anchor, text, send });
      draft = null; openN = res.n; save(); render();
    }, { always: true, bare: true, key: 'new' });
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '새 댓글' },
      el('div', { class: 'scroll' }, el('div', { class: 'where', text: d.anchor.label })),
      f.node);
    focusNext = f.box;
    return position(card, d.x + 30, d.y - 30);
  }

  function listPanel() {
    const items = visible().map((t) => {
      const first = t.comments[0], last = t.comments[t.comments.length - 1];
      return el('button', { type: 'button', class: 'item', on: { click: () => openThread(t.n) } },
        el('div', { class: 'head' }, avatar(first), el('span', { class: 'name', text: who(first) }),
          el('span', { class: 'time', text: ago(last.at) }),
          el('span', { class: 'tools' },
            t.status === 'resolved' ? el('span', { class: 'tag', text: '해결' }) : null,
            t.comments.length > 1 ? el('span', { class: 'tag', text: '답글 ' + (t.comments.length - 1) }) : null)),
        textNode(first));
    });
    const cb = el('input', { type: 'checkbox', on: { change: (e) => { showResolved = e.target.checked; save(); render(); } } });
    cb.checked = showResolved;
    return el('div', { class: 'panel', role: 'region', 'aria-label': '모든 댓글' },
      el('div', { class: 'ptop' }, el('span', { text: '댓글 ' + openCount() }),
        el('span', { class: 'tools' }, ib('close', '목록 닫기', () => togglePanel()))),
      el('div', { class: 'plist' }, ...(items.length ? items
        : [el('div', { class: 'empty', text: '아직 댓글이 없어요. ⌥C 로 댓글 모드를 켜고 바꿀 곳을 클릭하거나 드래그하세요.' })])),
      el('div', { class: 'pfoot' }, el('label', {}, cb, ' 해결된 댓글 보기')));
  }

  // ── 조종 (위쪽 막대가 부른다) ─────────────────────────
  function setMode(on) { mode = !!on; if (!mode) { draft = null; moving = null; } hl.style.display = 'none'; save(); render(); }
  function toggleMode() { setMode(!mode); }
  function togglePanel() { panel = !panel; save(); render(); }
  function toggleResolved() { showResolved = !showResolved; save(); render(); }
  function openThread(n) {
    const t = state.threads.find((x) => x.n === n);
    if (!t) return;
    const node = target(t);
    if (node) node.scrollIntoView({ block: 'center', behavior: 'smooth' });
    draft = null; menu = null; editing = null; openN = n; save();
    setTimeout(render, 280);
  }
  function resolveAll() { return post('resolve-all', {}).then(() => close()); }
  window.__screenReview = { toggleMode, setMode, togglePanel, toggleResolved, openThread, resolveAll, sync: notify };

  // ── 입력: 클릭 = 요소 댓글 · 드래그 = 영역 댓글 · 핀 이동 중이면 새 자리 ─────────
  const ours = (e) => e.composedPath().includes(host);
  const active = () => mode || moving !== null;
  let down = null;
  document.addEventListener('mousemove', (e) => {
    if (!active() || ours(e)) { hl.style.display = 'none'; return; }
    if (down) {
      const x = Math.min(down.x, e.clientX), y = Math.min(down.y, e.clientY);
      const w = Math.abs(e.clientX - down.x), h = Math.abs(e.clientY - down.y);
      if (w > 6 || h > 6) down.moved = true;
      if (down.moved) {
        hl.style.display = 'none';
        Object.assign(dragBox.style, { display: 'block', left: x + 'px', top: y + 'px', width: w + 'px', height: h + 'px' });
      }
      return;
    }
    const r = e.target.getBoundingClientRect();
    Object.assign(hl.style, { display: 'block', left: r.left + 'px', top: r.top + 'px', width: r.width + 'px', height: r.height + 'px' });
  }, true);
  document.addEventListener('mousedown', (e) => {
    if (!active() || ours(e) || e.button !== 0) return;
    e.preventDefault();
    down = { x: e.clientX, y: e.clientY, node: e.target, moved: false };
  }, true);
  const swallow = (e) => { if (active() && !ours(e)) { e.preventDefault(); e.stopPropagation(); } };
  document.addEventListener('click', swallow, true);
  document.addEventListener('mouseup', (e) => {
    if (!down) return;
    const d = down;
    down = null;
    dragBox.style.display = 'none';
    hl.style.display = 'none';
    menu = null;
    const next = d.moved ? regionDraft(d, e) : pointDraft(d.node, e.clientX, e.clientY);
    if (moving !== null) {
      const n = moving;
      moving = null;
      act(async () => { await post('move', { n, anchor: next.anchor }); openN = n; save(); render(); });
      return;
    }
    openN = null;
    draft = next;
    render();
  }, true);
  function anchorFor(node, x, y, w, h) {
    const r = node.getBoundingClientRect();
    const text = (node.innerText || node.value || node.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' ').slice(0, 200);
    const a = {
      selector: cssPath(node), text, tag: node.tagName.toLowerCase(), label: labelFor(node, text),
      x: r.width ? +((x - r.left) / r.width).toFixed(4) : 0,
      y: r.height ? +((y - r.top) / r.height).toFixed(4) : 0,
    };
    if (w && h) { a.w = r.width ? +(w / r.width).toFixed(4) : 0; a.h = r.height ? +(h / r.height).toFixed(4) : 0; }
    return a;
  }
  function pointDraft(node, x, y) { return { anchor: anchorFor(node, x, y), x, y }; }
  function regionDraft(d, e) {
    const x = Math.min(d.x, e.clientX), y = Math.min(d.y, e.clientY);
    const w = Math.abs(e.clientX - d.x), h = Math.abs(e.clientY - d.y);
    // 영역을 통째로 담는 가장 가까운 요소에 붙인다 — 화면이 스크롤·리사이즈돼도 따라간다.
    host.style.display = 'none';
    let node = document.elementFromPoint(x + w / 2, y + h / 2) || document.body;
    host.style.display = '';
    for (; node && node !== document.body; node = node.parentElement) {
      const r = node.getBoundingClientRect();
      if (r.left <= x && r.top <= y && r.right >= x + w && r.bottom >= y + h) break;
    }
    return { anchor: anchorFor(node || document.body, x, y, w, h), x, y, box: { x, y, w, h } };
  }
  function keydown(e) {
    if (e.altKey && e.code === 'KeyC') { e.preventDefault(); toggleMode(); return; }
    if (e.key === 'Escape' && !ours(e)) {
      if (moving !== null) { moving = null; render(); }
      else if (menu) { menu = null; render(); }   // 메뉴만 닫고 카드는 둔다
      else if (draft || openN !== null || menu || editing) close();
      else if (mode) toggleMode();
    }
  }
  document.addEventListener('keydown', keydown);
  root.addEventListener('click', () => { if (menu) { menu = null; render(); } });
  let raf = 0;
  const later = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(place); };
  addEventListener('scroll', later, true);
  addEventListener('resize', later);

  restore();
  refresh(true);
  setInterval(() => refresh(false), 2000);
  setInterval(() => { if (!typing()) place(); }, 60000);   // "n분" 표시와 핀 위치를 가끔 다시 맞춘다
})();
