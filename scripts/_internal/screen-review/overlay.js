// screen-review overlay — 화면 목업 위에 댓글을 다는 도구 (20261218)
// 서버(review.py)가 html 응답에만 덧붙인다. 원본 파일에는 들어가지 않는다.
// 화면의 스타일과 섞이지 않게 shadow DOM 안에만 그린다. 댓글 글자는 textContent 로만 넣는다.
// 모양과 동작은 Claude Artifact 댓글을 따른다 — 어두운 카드·아바타 핀·⌥C·클릭 또는 드래그·"Claude에 대기열로 보내기".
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
    *{box-sizing:border-box;font:13px/1.45 -apple-system,"Apple SD Gothic Neo","Noto Sans KR",sans-serif;letter-spacing:0}
    button{font:inherit;color:inherit}
    button:focus-visible,textarea:focus-visible,input:focus-visible{outline:2px solid #2c84db;outline-offset:1px}
    .hl{position:fixed;border:2px solid #2c84db;border-radius:4px;background:rgba(44,132,219,.06);pointer-events:none;display:none}
    .drag{position:fixed;border:1.5px dashed #2c84db;background:rgba(44,132,219,.10);border-radius:4px;pointer-events:none;display:none}
    .area{position:fixed;border:1.5px dashed #e8a33d;background:rgba(232,163,61,.08);border-radius:4px;pointer-events:none}
    .pin{position:fixed;width:26px;height:26px;margin:-13px 0 0 -13px;padding:0;border-radius:50%;border:2px solid #1f1e1d;background:#f5b83d;color:#1f1e1d;font-weight:700;font-size:11px;display:flex;align-items:center;justify-content:center;pointer-events:auto;cursor:pointer;box-shadow:0 2px 6px rgba(0,0,0,.28);transition:transform .12s}
    .pin:hover,.pin.on{transform:scale(1.12)}
    .pin.res{background:#c2c0b6;opacity:.85}
    .pin .dot{position:absolute;top:-3px;right:-3px;width:9px;height:9px;border-radius:50%;background:#d97757;border:1.5px solid #1f1e1d}
    .card{position:fixed;width:320px;max-height:min(72vh,560px);display:flex;flex-direction:column;background:#1f1e1d;color:#faf9f5;border:1px solid #3d3d3a;border-radius:12px;box-shadow:0 14px 40px rgba(0,0,0,.38);pointer-events:auto;overflow:hidden}
    .scroll{overflow:auto;padding:10px 12px 4px}
    .msg{padding:4px 0 10px}
    .head{display:flex;align-items:center;gap:7px;min-height:24px}
    .av{flex:none;width:20px;height:20px;border-radius:50%;background:#f5b83d;color:#1f1e1d;font-size:10px;font-weight:700;display:flex;align-items:center;justify-content:center}
    .av.claude{background:#d97757;color:#fff}
    .name{font-weight:600}
    .time{color:#a6a39a;font-size:12px}
    .tools{margin-left:auto;display:flex;gap:2px}
    .ib{width:26px;height:26px;border:0;border-radius:6px;background:transparent;color:#c2c0b6;cursor:pointer;display:flex;align-items:center;justify-content:center;padding:0}
    .ib:hover{background:#3d3d3a;color:#faf9f5}
    .ib svg{width:15px;height:15px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
    .text{margin:3px 0 0 27px;white-space:pre-wrap;word-break:break-word}
    .where{margin:2px 0 0 27px;color:#a6a39a;font-size:12px}
    .note{margin:0 12px 8px;padding:7px 9px;border-radius:8px;background:#30302e;color:#c2c0b6;font-size:12px}
    .note.pend{color:#f0c9b8}
    .foot{padding:8px 12px 12px;border-top:1px solid #30302e}
    textarea{display:block;width:100%;min-height:36px;max-height:160px;resize:none;border:1px solid transparent;border-radius:8px;background:#30302e;color:#faf9f5;padding:8px 10px}
    textarea::placeholder{color:#8a877e}
    textarea:focus{border-color:#4a4a46;outline:0}
    .send{display:none;align-items:center;gap:8px;margin-top:8px}
    .send.on{display:flex}
    .send label{display:flex;align-items:center;gap:6px;color:#c2c0b6;font-size:12px;cursor:pointer;user-select:none}
    .send input{accent-color:#d97757;width:14px;height:14px;margin:0}
    .add{margin-left:auto;height:28px;padding:0 12px;border:0;border-radius:7px;background:#faf9f5;color:#1f1e1d;font-weight:600;cursor:pointer}
    .add:disabled{opacity:.35;cursor:default}
    .menu{position:fixed;min-width:180px;padding:4px;background:#262624;color:#faf9f5;border:1px solid #3d3d3a;border-radius:10px;box-shadow:0 12px 32px rgba(0,0,0,.35);pointer-events:auto}
    .menu button{display:block;width:100%;padding:7px 10px;border:0;border-radius:6px;background:transparent;text-align:left;cursor:pointer}
    .menu button:hover{background:#3d3d3a}
    .menu .danger{color:#f2a49a}
    .panel{position:fixed;top:12px;right:12px;bottom:12px;width:320px;max-width:calc(100vw - 24px);display:flex;flex-direction:column;background:#1f1e1d;color:#faf9f5;border:1px solid #3d3d3a;border-radius:12px;box-shadow:0 14px 40px rgba(0,0,0,.38);pointer-events:auto;overflow:hidden}
    .ptop{display:flex;align-items:center;padding:10px 8px 8px 14px;border-bottom:1px solid #30302e;font-weight:600}
    .plist{flex:1;overflow:auto;padding:6px}
    .item{display:block;width:100%;border:0;background:transparent;text-align:left;padding:9px 8px;border-radius:8px;cursor:pointer}
    .item:hover{background:#30302e}
    .item .text{margin-left:27px;color:#e8e6dc;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
    .tag{font-size:11px;border-radius:5px;padding:1px 6px;background:#3d3d3a;color:#c2c0b6}
    .tag.pend{background:#5a3a2c;color:#f0c9b8}
    .empty{color:#a6a39a;padding:14px 10px}
    .pfoot{padding:8px 14px 12px;border-top:1px solid #30302e;color:#a6a39a;font-size:12px}
    .pfoot a{color:#c2c0b6}
    .pfoot details{margin-top:6px}
    .mini{position:fixed;right:16px;bottom:16px;display:flex;gap:2px;padding:4px;background:#1f1e1d;border:1px solid #3d3d3a;border-radius:12px;pointer-events:auto;box-shadow:0 8px 24px rgba(0,0,0,.3)}
    .mini .ib{width:32px;height:32px;color:#faf9f5}
    .mini .ib[aria-pressed=true]{color:#2c84db}
    .mini .ib svg{width:18px;height:18px}
    .toast{position:fixed;left:50%;top:12px;transform:translateX(-50%);padding:6px 12px;border-radius:8px;background:#1f1e1d;color:#faf9f5;font-size:12px;pointer-events:none;box-shadow:0 6px 18px rgba(0,0,0,.3)}`;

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
    bubble: 'M10 3.2c3.9 0 7 2.7 7 6.1s-3.1 6.1-7 6.1c-.9 0-1.8-.1-2.6-.4L3.8 16.6l1-3.1C3.7 12.4 3 11 3 9.3 3 5.9 6.1 3.2 10 3.2z',
    list: 'M7 5.5h9|M7 10h9|M7 14.5h9|M4 5.5h.01|M4 10h.01|M4 14.5h.01',
  };
  const ib = (name, label, fn) => el('button', { class: 'ib', type: 'button', title: label, 'aria-label': label,
    on: { click: (e) => { e.stopPropagation(); fn(e); } } }, icon(I[name]));

  // 마크업 문자열을 쓰지 않고 요소로만 짓는다 (innerHTML 없음).
  root.append(css, el('div', { class: 'hl' }), el('div', { class: 'drag' }), el('div', { class: 'areas' }),
    el('div', { class: 'pins' }), el('div', { class: 'float' }));
  const $ = (s) => root.querySelector(s);
  const hl = $('.hl'), dragBox = $('.drag'), areas = $('.areas'), pins = $('.pins'), float = $('.float');
  let state = { threads: [], history: [], version: null, user: '나' };
  let mode = false, openN = null, panel = false, showResolved = false, draft = null, menuFor = null;

  if (!shell) {
    root.append(el('div', { class: 'mini', role: 'toolbar', 'aria-label': '화면 댓글' },
      ib('bubble', '댓글 달기 ⌥C — 클릭하거나 드래그하여 댓글 달기', () => toggleMode()),
      ib('list', '댓글 목록', () => togglePanel())));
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
        save();
        location.reload();
        return;
      }
      const changed = force || JSON.stringify(next.threads) !== JSON.stringify(state.threads) ||
        next.history.length !== state.history.length;
      state = next;
      if (force || (changed && !typing())) render();
      else if (changed) { place(); notify(); }
    } catch (_) { /* 서버가 꺼졌으면 다음 주기에 다시 본다 */ }
  }
  function save() {
    try { sessionStorage.setItem(KEY, JSON.stringify({ mode, openN, panel, showResolved })); } catch (_) {}
  }
  function restore() {
    try {
      const s = JSON.parse(sessionStorage.getItem(KEY) || '{}');
      mode = !!s.mode; openN = s.openN ?? null; panel = !!s.panel; showResolved = !!s.showResolved;
    } catch (_) {}
  }
  // 입력칸에 있는 동안은 카드를 다시 짓지 않는다 (쓰던 글과 포커스를 지킨다).
  const typing = () => { const a = root.activeElement; return !!a && a.tagName === 'TEXTAREA'; };
  function toast(msg) {
    const t = el('div', { class: 'toast', role: 'status', text: msg });
    root.append(t);
    setTimeout(() => t.remove(), 2400);
  }

  // ── 요소 위치 ────────────────────────────────────────
  function cssPath(node) {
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
  function target(t) {
    try { return document.querySelector(t.anchor.selector); } catch (_) { return null; }
  }
  function rectOf(t) {
    const node = target(t);
    if (!node) return null;
    const r = node.getBoundingClientRect(), a = t.anchor;
    const x = r.left + r.width * (a.x || 0), y = r.top + r.height * (a.y || 0);
    return { x, y, w: a.w ? r.width * a.w : 0, h: a.h ? r.height * a.h : 0 };
  }
  const visible = () => state.threads.filter((t) => showResolved || t.status !== 'resolved');
  const openCount = () => state.threads.filter((t) => t.status !== 'resolved').length;
  const initial = (name) => (name || '?').trim().charAt(0).toUpperCase();
  const who = (c) => (c.by === 'claude' ? 'Claude' : state.user || '나');
  function ago(iso) {
    const s = Math.max(0, (Date.now() - Date.parse(iso)) / 1000);
    if (!isFinite(s)) return '';
    if (s < 60) return '방금';
    if (s < 3600) return Math.floor(s / 60) + '분';
    if (s < 86400) return Math.floor(s / 3600) + '시간';
    return Math.floor(s / 86400) + '일';
  }

  // ── 그리기 ───────────────────────────────────────────
  function notify() {
    if (shell) shell.update({ mode, showResolved, open: openCount(), openN,
      threads: state.threads, history: state.history, user: state.user });
    const b = root.querySelector('.mini .ib');
    if (b) b.setAttribute('aria-pressed', String(mode));
  }
  function render() {
    document.documentElement.style.cursor = mode ? 'crosshair' : '';
    place();
    float.replaceChildren();
    if (panel && !shell) float.append(listPanel());   // 위쪽 막대가 있으면 목록은 막대 오른쪽 사이드바가 그린다
    if (draft && draft.anchor.w) {
      const a = el('div', { class: 'drag' });
      Object.assign(a.style, { display: 'block', left: draft.box.x + 'px', top: draft.box.y + 'px',
        width: draft.box.w + 'px', height: draft.box.h + 'px' });
      float.append(a);
    }
    const t = state.threads.find((x) => x.n === openN);
    if (draft) float.append(composer(draft));
    else if (t) float.append(threadCard(t));
    if (menuFor) float.append(menuFor);
    notify();
  }
  function place() {
    pins.replaceChildren();
    areas.replaceChildren();
    if (!mode && openN === null && !panel) return;   // 댓글 모드가 아니면 화면을 가리지 않는다
    for (const t of visible()) {
      const p = rectOf(t);
      if (!p) continue;
      if (p.w && p.h && (openN === t.n || mode)) {
        const a = el('div', { class: 'area' });
        Object.assign(a.style, { left: p.x + 'px', top: p.y + 'px', width: p.w + 'px', height: p.h + 'px' });
        areas.append(a);
      }
      const first = t.comments[0] || {};
      const pin = el('button', {
        type: 'button', class: 'pin' + (t.status === 'resolved' ? ' res' : '') + (openN === t.n ? ' on' : ''),
        'aria-label': who(first) + '님의 댓글: ' + (first.text || '').slice(0, 40),
        on: { click: (e) => { e.stopPropagation(); draft = null; menuFor = null; openN = t.n; save(); render(); } },
      }, initial(who(first)), t.pending ? el('span', { class: 'dot', title: 'Claude 대기열' }) : null);
      pin.style.left = p.x + 'px';
      pin.style.top = p.y + 'px';
      pins.append(pin);
    }
  }
  function cardAt(card, x, y) {
    // 핀 오른쪽 → 왼쪽 → (좁은 화면) 핀 아래 순으로 자리를 찾는다. 카드가 집은 곳을 덮지 않게.
    const w = Math.min(320, innerWidth - 16);
    card.style.width = w + 'px';
    if (x + 20 + w <= innerWidth - 8) { card.style.left = (x + 20) + 'px'; }
    else if (x - 20 - w >= 8) { card.style.left = (x - 20 - w) + 'px'; }
    else {
      card.style.left = Math.max(8, Math.min(x - w / 2, innerWidth - w - 8)) + 'px';
      card.style.top = Math.max(8, Math.min(y + 22, innerHeight - 220)) + 'px';
      return card;
    }
    card.style.top = Math.max(8, Math.min(y - 14, innerHeight - 260)) + 'px';
    return card;
  }
  function msg(c, tools) {
    return el('div', { class: 'msg' },
      el('div', { class: 'head' },
        el('span', { class: 'av' + (c.by === 'claude' ? ' claude' : ''), 'aria-hidden': 'true', text: c.by === 'claude' ? '✳' : initial(who(c)) }),
        el('span', { class: 'name', text: who(c) }),
        el('span', { class: 'time', title: (c.at || '').replace('T', ' ').slice(0, 16), text: ago(c.at) }),
        tools),
      el('div', { class: 'text', text: c.text }));
  }
  // 아래 입력칸: 글을 쓰면 "Claude에 대기열로 보내기"와 "댓글 추가"가 나온다. Enter 보내기 · Shift+Enter 줄바꿈.
  function footer(placeholder, submit) {
    const box = el('textarea', { placeholder, 'aria-label': placeholder, rows: '1' });
    const q = el('input', { type: 'checkbox' });
    q.checked = localStorage.getItem('screen-review:queue') !== '0';
    q.addEventListener('change', () => localStorage.setItem('screen-review:queue', q.checked ? '1' : '0'));
    const add = el('button', { class: 'add', type: 'button', text: '댓글 추가', disabled: true });
    const row = el('div', { class: 'send' }, el('label', {}, q, 'Claude에 대기열로 보내기'), add);
    const sync = () => {
      add.disabled = !box.value.trim();
      row.classList.toggle('on', box.value.trim() !== '' || root.activeElement === box);
      box.style.height = 'auto';
      box.style.height = Math.min(160, box.scrollHeight + 2) + 'px';
    };
    let busy = false;
    const go = async () => {
      if (busy || !box.value.trim()) return;
      busy = true;
      try { await submit(box.value, q.checked); } catch (e) { toast('저장 못 함: ' + e.message); } finally { busy = false; }
    };
    box.addEventListener('input', sync);
    box.addEventListener('focus', sync);
    box.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); go(); }
      if (e.key === 'Escape') { e.preventDefault(); close(); }
    });
    add.addEventListener('click', go);
    return { node: el('div', { class: 'foot' }, box, row), box };
  }
  function close() { draft = null; openN = null; menuFor = null; save(); render(); }

  function threadCard(t) {
    const p = rectOf(t) || { x: innerWidth / 2 - 160, y: 80 };
    const resolved = t.status === 'resolved';
    const tools = el('span', { class: 'tools' },
      resolved
        ? ib('undo', '다시 열기', () => act(() => post('status', { n: t.n, status: 'open' })))
        : ib('check', '해결', () => act(async () => { await post('status', { n: t.n, status: 'resolved' }); if (!showResolved) close(); })),
      ib('more', '댓글 옵션', (e) => openMenu(t, e.currentTarget)),
      ib('close', '닫기', close));
    const [first, ...rest] = t.comments;
    const where = !target(t) ? el('div', { class: 'where', text: '화면이 바뀌어 위치를 못 찾았어요' }) : null;
    const f = footer('답글 달기', (text, send) => post('comment', { n: t.n, text, send }));
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '댓글 스레드' },
      el('div', { class: 'scroll' }, msg(first, tools), where, ...rest.map((c) => msg(c, null))),
      t.pending ? el('div', { class: 'note pend', role: 'status', text: 'Claude 대기열에 있어요. Claude가 고치고 답글을 달면 화면이 새로 고쳐집니다.' }) : null,
      resolved ? el('div', { class: 'note', text: '해결된 댓글이에요.' }) : null,
      f.node);
    requestAnimationFrame(() => { const s = card.querySelector('.scroll'); s.scrollTop = s.scrollHeight; });
    return cardAt(card, p.x, p.y);
  }
  async function act(fn) { try { await fn(); } catch (e) { toast('저장 못 함: ' + e.message); } }
  function openMenu(t, btn) {
    const r = btn.getBoundingClientRect();
    const item = (text, fn, cls) => el('button', { type: 'button', class: cls || null, text,
      on: { click: (e) => { e.stopPropagation(); menuFor = null; fn(); } } });
    const m = el('div', { class: 'menu', role: 'menu' },
      t.pending || t.status === 'resolved' ? null : item('Claude에 보내기', () => act(() => post('send', { n: t.n }))),
      t.status === 'resolved' ? item('다시 열기', () => act(() => post('status', { n: t.n, status: 'open' }))) : null,
      item('스레드 삭제', () => confirm('이 댓글 스레드를 지울까요?') && act(async () => { await post('delete', { n: t.n }); close(); }), 'danger'));
    m.style.left = Math.max(8, Math.min(r.right - 180, innerWidth - 188)) + 'px';
    m.style.top = (r.bottom + 4) + 'px';
    menuFor = m;
    render();
  }

  function composer(d) {
    const head = el('div', { class: 'head' },
      el('span', { class: 'av', 'aria-hidden': 'true', text: initial(state.user) }),
      el('span', { class: 'name', text: state.user || '나' }),
      el('span', { class: 'tools' }, ib('close', '취소', close)));
    const f = footer('댓글 추가', async (text, send) => {
      const res = await post('thread', { anchor: d.anchor, text, send });
      draft = null; openN = res.n; save(); render();
    });
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '새 댓글' },
      el('div', { class: 'scroll' }, head,
        el('div', { class: 'where', text: (d.anchor.w ? '영역 · ' : '') + d.anchor.tag + (d.anchor.text ? ' «' + d.anchor.text.slice(0, 40) + '»' : '') })),
      f.node);
    requestAnimationFrame(() => f.box.focus());
    return cardAt(card, d.x, d.y);
  }

  function listPanel() {
    const items = visible().map((t) => {
      const c = t.comments[t.comments.length - 1], first = t.comments[0];
      return el('button', { type: 'button', class: 'item', on: { click: () => openThread(t.n) } },
      el('div', { class: 'head' },
        el('span', { class: 'av' + (first.by === 'claude' ? ' claude' : ''), 'aria-hidden': 'true', text: initial(who(first)) }),
        el('span', { class: 'name', text: who(first) }),
        el('span', { class: 'time', text: ago(c.at) }),
        el('span', { class: 'tools' },
          t.pending ? el('span', { class: 'tag pend', text: 'Claude 대기열' }) : null,
          t.status === 'resolved' ? el('span', { class: 'tag', text: '해결' }) : null,
          t.comments.length > 1 ? el('span', { class: 'tag', text: '답글 ' + (t.comments.length - 1) }) : null)),
      el('div', { class: 'text', text: first.text }));
    });
    const cb = el('input', { type: 'checkbox', on: { change: (e) => { showResolved = e.target.checked; save(); render(); } } });
    cb.checked = showResolved;
    const hist = state.history.length
      ? el('details', {}, el('summary', { text: '이전 버전 ' + state.history.length + '개' }),
        ...state.history.map((f) => el('div', {}, el('a', {
          href: '/__review/history/' + encodeURIComponent(SCREEN) + '/' + encodeURIComponent(f),
          target: '_blank', rel: 'noopener', text: f.replace('.html', '') }))))
      : null;
    return el('div', { class: 'panel', role: 'region', 'aria-label': '댓글 목록' },
      el('div', { class: 'ptop' }, el('span', { text: '댓글 ' + openCount() }),
        el('span', { class: 'tools' }, ib('close', '목록 닫기', () => togglePanel()))),
      el('div', { class: 'plist' }, ...(items.length ? items
        : [el('div', { class: 'empty', text: '아직 댓글이 없어요. ⌥C 로 댓글 모드를 켜고 바꿀 곳을 클릭하거나 드래그하세요.' })])),
      el('div', { class: 'pfoot' }, el('label', {}, cb, ' 해결된 댓글 보기'), hist));
  }

  // ── 조종 (위쪽 막대가 부른다) ─────────────────────────
  function toggleMode() { mode = !mode; if (!mode) draft = null; hl.style.display = 'none'; save(); render(); }
  function togglePanel() { panel = !panel; save(); render(); }
  function toggleResolved() { showResolved = !showResolved; save(); render(); }
  function openThread(n) {
    const t = state.threads.find((x) => x.n === n);
    if (!t) return;
    const node = target(t);
    if (node) node.scrollIntoView({ block: 'center', behavior: 'smooth' });
    draft = null; menuFor = null; openN = n; save();
    setTimeout(render, 280);
  }
  window.__screenReview = { toggleMode, togglePanel, toggleResolved, openThread, sync: notify };

  // ── 입력: 클릭 = 요소 댓글 · 드래그 = 영역 댓글 ─────────
  const ours = (e) => e.composedPath().includes(host);
  let down = null;
  document.addEventListener('mousemove', (e) => {
    if (!mode || ours(e)) { hl.style.display = 'none'; return; }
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
    if (!mode || ours(e) || e.button !== 0) return;
    e.preventDefault();
    down = { x: e.clientX, y: e.clientY, node: e.target, moved: false };
  }, true);
  const swallow = (e) => { if (mode && !ours(e)) { e.preventDefault(); e.stopPropagation(); } };
  document.addEventListener('click', swallow, true);
  document.addEventListener('mouseup', (e) => {
    if (!down) return;
    const d = down;
    down = null;
    dragBox.style.display = 'none';
    hl.style.display = 'none';
    menuFor = null;
    openN = null;
    draft = d.moved ? regionDraft(d, e) : pointDraft(d.node, e.clientX, e.clientY);
    render();
  }, true);
  function anchorFor(node, x, y, w, h) {
    const r = node.getBoundingClientRect();
    const a = {
      selector: cssPath(node),
      text: (node.innerText || node.value || node.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' ').slice(0, 200),
      tag: node.tagName.toLowerCase(),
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
    return { anchor: anchorFor(node || document.body, x, y, w, h), x: x + w, y, box: { x, y, w, h } };
  }
  function keydown(e) {
    if (e.altKey && e.code === 'KeyC') { e.preventDefault(); toggleMode(); return; }
    if (e.key === 'Escape' && !ours(e)) {
      if (draft || openN !== null || menuFor) close();
      else if (mode) toggleMode();
    }
  }
  document.addEventListener('keydown', keydown);
  root.addEventListener('click', () => { if (menuFor) { menuFor = null; render(); } });
  let raf = 0;
  const later = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(place); };
  addEventListener('scroll', later, true);
  addEventListener('resize', later);

  restore();
  refresh(true);
  setInterval(() => refresh(false), 2000);
  setInterval(() => { if (!typing()) place(); }, 60000);   // "n분" 표시와 핀 위치를 가끔 다시 맞춘다
})();
