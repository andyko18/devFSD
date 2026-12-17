// screen-review overlay — 화면 목업 위에 댓글을 다는 도구 (20261218)
// 서버(review.py)가 html 응답에만 덧붙인다. 원본 파일에는 들어가지 않는다.
// 화면의 스타일과 섞이지 않게 shadow DOM 안에만 그린다. 댓글 글자는 textContent 로만 넣는다.
(() => {
  'use strict';
  const me = document.currentScript;
  const SCREEN = me && me.dataset.screen;
  if (!SCREEN || window.__screenReview) return;
  window.__screenReview = true;
  const KEY = 'screen-review:' + SCREEN;

  const host = document.createElement('div');
  host.id = 'devfsd-screen-review';
  host.style.cssText = 'position:fixed;inset:0;pointer-events:none;z-index:2147483646';
  const root = host.attachShadow({ mode: 'open' });
  const css = document.createElement('style');
  css.textContent = `
    :host{all:initial}
    *{box-sizing:border-box;font:13px/1.45 -apple-system,"Apple SD Gothic Neo","Noto Sans KR",sans-serif}
    .bar{position:fixed;right:16px;bottom:16px;display:flex;gap:6px;pointer-events:auto;background:#1c2330;border-radius:22px;padding:5px;box-shadow:0 6px 24px rgba(0,0,0,.25)}
    .bar button{border:0;border-radius:18px;padding:7px 13px;background:transparent;color:#fff;cursor:pointer;font-weight:600}
    .bar button[aria-pressed=true]{background:#f2994a;color:#1c2330}
    .bar .count{background:#fff;color:#1c2330;border-radius:9px;padding:0 6px;margin-left:4px;font-size:11px}
    .hl{position:fixed;border:2px solid #f2994a;background:rgba(242,153,74,.08);border-radius:3px;pointer-events:none;display:none}
    .pin{position:fixed;width:24px;height:24px;margin:-12px 0 0 -12px;border-radius:12px 12px 12px 2px;background:#f2994a;color:#1c2330;font-weight:700;font-size:12px;display:flex;align-items:center;justify-content:center;pointer-events:auto;cursor:pointer;border:2px solid #fff;box-shadow:0 2px 6px rgba(0,0,0,.3)}
    .pin.res{background:#9aa3b2;color:#fff}.pin.pend{background:#5b47d6;color:#fff}
    .card{position:fixed;width:300px;max-height:70vh;overflow:auto;background:#fff;color:#1c2330;border-radius:10px;box-shadow:0 10px 32px rgba(0,0,0,.28);pointer-events:auto;padding:12px}
    .card h4{margin:0 0 8px;font-weight:700;font-size:13px;color:#667085}
    .c{padding:6px 0;border-top:1px solid #eef0f4;white-space:pre-wrap;word-break:break-word}
    .c b{display:block;font-size:12px;color:#667085}.c.claude b{color:#5b47d6}
    textarea{width:100%;min-height:64px;border:1px solid #d9dde5;border-radius:6px;padding:7px;resize:vertical;margin-top:8px}
    textarea:focus,button:focus-visible{outline:2px solid #5b47d6;outline-offset:1px}
    .row{display:flex;flex-wrap:wrap;gap:6px;margin-top:8px}
    .row button{border:1px solid #d9dde5;background:#fff;border-radius:6px;padding:6px 10px;cursor:pointer}
    .row button.main{background:#5b47d6;border-color:#5b47d6;color:#fff}
    .panel{position:fixed;right:16px;bottom:66px;width:320px;max-height:70vh;overflow:auto;background:#fff;color:#1c2330;border-radius:10px;box-shadow:0 10px 32px rgba(0,0,0,.28);pointer-events:auto;padding:10px}
    .item{padding:8px;border-radius:6px;cursor:pointer}.item:hover{background:#f5f6f8}
    .muted{color:#667085;font-size:12px}.tag{font-size:11px;border-radius:4px;padding:0 5px;margin-left:4px;background:#eef0f4}
    .tag.pend{background:#5b47d6;color:#fff}
    a{color:#5b47d6}`;

  const el = (tag, attrs = {}, ...kids) => {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === 'on') for (const [ev, fn] of Object.entries(v)) e.addEventListener(ev, fn);
      else if (k === 'text') e.textContent = v;
      else e.setAttribute(k, v);
    }
    kids.forEach((k) => k && e.append(k));
    return e;
  };
  // 마크업 문자열을 쓰지 않고 요소로만 짓는다 (innerHTML 없음).
  root.append(css,
    el('div', { class: 'hl' }), el('div', { class: 'pins' }), el('div', { class: 'float' }),
    el('div', { class: 'bar' },
      el('button', { class: 'mode', 'aria-pressed': 'false', title: '댓글 모드 (C)', text: '댓글' }),
      el('button', { class: 'list', title: '댓글 목록' }, '목록', el('span', { class: 'count', text: '0' }))));
  document.body.appendChild(host);

  const $ = (s) => root.querySelector(s);
  const hl = $('.hl'), pins = $('.pins'), float = $('.float');
  let state = { threads: [], history: [], version: null };
  let mode = false, openN = null, panel = false, showResolved = false;

  // ── 서버 ─────────────────────────────────────────────
  async function post(action, body) {
    const r = await fetch('/__review/' + action, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Screen-Review': '1' },
      body: JSON.stringify({ screen: SCREEN, ...body }),
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data.error || r.status);
    await refresh();
    return data;
  }
  async function refresh() {
    try {
      const r = await fetch('/__review/state?screen=' + encodeURIComponent(SCREEN), { cache: 'no-store' });
      if (!r.ok) return;
      const next = await r.json();
      if (state.version !== null && next.version !== state.version) {
        save();
        location.reload();
        return;
      }
      const changed = JSON.stringify(next.threads) !== JSON.stringify(state.threads) ||
        next.history.length !== state.history.length;
      state = next;
      if (changed) render();
    } catch (_) { /* 서버가 꺼졌으면 다음 주기에 다시 본다 */ }
  }
  function save() {
    try { sessionStorage.setItem(KEY, JSON.stringify({ mode, openN, panel, showResolved })); } catch (_) {}
  }
  function restore() {
    try { const s = JSON.parse(sessionStorage.getItem(KEY) || '{}');
      mode = !!s.mode; openN = s.openN ?? null; panel = !!s.panel; showResolved = !!s.showResolved; } catch (_) {}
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
  function pinPoint(t) {
    const node = target(t);
    if (!node) return null;
    const r = node.getBoundingClientRect();
    return { x: r.left + r.width * (t.anchor.x || 0), y: r.top + r.height * (t.anchor.y || 0) };
  }
  const visible = () => state.threads.filter((t) => showResolved || t.status !== 'resolved');

  // ── 그리기 ───────────────────────────────────────────
  function render() {
    $('.mode').setAttribute('aria-pressed', String(mode));
    $('.count').textContent = String(state.threads.filter((t) => t.status !== 'resolved').length);
    document.documentElement.style.cursor = mode ? 'crosshair' : '';
    place();
    float.replaceChildren();
    if (panel) float.appendChild(listPanel());
    const t = state.threads.find((x) => x.n === openN);
    if (t) float.appendChild(threadCard(t));
  }
  function place() {
    pins.replaceChildren();
    for (const t of visible()) {
      const p = pinPoint(t);
      if (!p) continue;
      const cls = 'pin' + (t.status === 'resolved' ? ' res' : t.pending ? ' pend' : '');
      const pin = el('div', { class: cls, title: '#' + t.n, text: String(t.n),
        on: { click: (e) => { e.stopPropagation(); openN = t.n; render(); } } });
      pin.style.left = p.x + 'px';
      pin.style.top = p.y + 'px';
      pins.appendChild(pin);
    }
  }
  function cardAt(card, x, y) {
    const w = 300, left = Math.min(Math.max(8, x + 16), innerWidth - w - 8);
    card.style.left = left + 'px';
    card.style.top = Math.min(Math.max(8, y), innerHeight - 200) + 'px';
    return card;
  }
  function who(c) { return c.by === 'claude' ? 'Claude' : '나'; }

  function threadCard(t) {
    const p = pinPoint(t) || { x: innerWidth / 2 - 150, y: 80 };
    const box = el('textarea', { placeholder: '답글…', 'aria-label': '답글' });
    const act = async (fn) => { try { await fn(); } catch (e) { alert('저장 못 함: ' + e.message); } };
    const reply = (send) => act(async () => {
      if (!box.value.trim()) return;
      await post('comment', { n: t.n, text: box.value, send });
    });
    const head = '#' + t.n + (t.status === 'resolved' ? ' · 해결됨' : t.pending ? ' · Claude 에게 보냄' : '') +
      (target(t) ? '' : ' · 위치를 못 찾음');
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '댓글 #' + t.n },
      el('h4', { text: head }),
      ...t.comments.map((c) => el('div', { class: 'c' + (c.by === 'claude' ? ' claude' : '') },
        el('b', { text: who(c) + ' · ' + (c.at || '').slice(5, 16).replace('T', ' ') }),
        el('span', { text: c.text }))),
      box,
      el('div', { class: 'row' },
        el('button', { class: 'main', text: '답글 + Claude 에게 보내기', on: { click: () => reply(true) } }),
        el('button', { text: '답글', on: { click: () => reply(false) } })),
      el('div', { class: 'row' },
        t.status === 'resolved'
          ? el('button', { text: '다시 열기', on: { click: () => act(() => post('status', { n: t.n, status: 'open' })) } })
          : el('button', { text: '해결', on: { click: () => act(() => post('status', { n: t.n, status: 'resolved' })) } }),
        t.pending || t.status === 'resolved' ? null
          : el('button', { text: 'Claude 에게 보내기', on: { click: () => act(() => post('send', { n: t.n })) } }),
        el('button', { text: '삭제', on: { click: () => confirm('#' + t.n + ' 댓글을 지울까요?') &&
          act(async () => { await post('delete', { n: t.n }); openN = null; render(); }) } }),
        el('button', { text: '닫기', on: { click: () => { openN = null; render(); } } })));
    return cardAt(card, p.x, p.y);
  }

  function composer(node, x, y) {
    const r = node.getBoundingClientRect();
    const anchor = {
      selector: cssPath(node),
      text: (node.innerText || node.value || node.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' ').slice(0, 200),
      tag: node.tagName.toLowerCase(),
      x: r.width ? (x - r.left) / r.width : 0,
      y: r.height ? (y - r.top) / r.height : 0,
    };
    const box = el('textarea', { placeholder: '이 부분을 어떻게 바꿀까요?', 'aria-label': '새 댓글' });
    const submit = async (send) => {
      if (!box.value.trim()) return;
      try {
        const res = await post('thread', { anchor, text: box.value, send });
        openN = res.n;
        render();
      } catch (e) { alert('저장 못 함: ' + e.message); }
    };
    box.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) submit(true);
      if (e.key === 'Escape') { float.replaceChildren(); render(); }
    });
    const card = el('div', { class: 'card', role: 'dialog', 'aria-label': '새 댓글' },
      el('h4', { text: '새 댓글 · ' + anchor.tag + (anchor.text ? ' «' + anchor.text.slice(0, 30) + '»' : '') }),
      box,
      el('div', { class: 'row' },
        el('button', { class: 'main', text: 'Claude 에게 보내기', on: { click: () => submit(true) } }),
        el('button', { text: '저장만', on: { click: () => submit(false) } }),
        el('button', { text: '취소', on: { click: () => render() } })));
    float.replaceChildren(cardAt(card, x, y));
    box.focus();
  }

  function listPanel() {
    const items = visible().map((t) => el('div', {
      class: 'item', on: { click: () => {
        const node = target(t);
        if (node) node.scrollIntoView({ block: 'center', behavior: 'smooth' });
        openN = t.n; setTimeout(render, 300);
      } } },
      el('div', {}, el('b', { text: '#' + t.n + ' ' }), el('span', { text: t.comments[0].text.slice(0, 60) }),
        t.pending ? el('span', { class: 'tag pend', text: '보냄' }) : null,
        t.status === 'resolved' ? el('span', { class: 'tag', text: '해결' }) : null,
        t.comments.some((c) => c.by === 'claude') ? el('span', { class: 'tag', text: 'Claude 답글' }) : null),
      el('div', { class: 'muted', text: t.anchor.text ? '«' + t.anchor.text.slice(0, 40) + '»' : t.anchor.selector })));
    const toggle = el('label', { class: 'muted' });
    const cb = el('input', { type: 'checkbox', on: { change: (e) => { showResolved = e.target.checked; render(); } } });
    cb.checked = showResolved;
    toggle.append(cb, ' 해결된 댓글도 보기');
    const hist = state.history.length
      ? el('details', {}, el('summary', { class: 'muted', text: '이전 버전 ' + state.history.length + '개' }),
        ...state.history.map((f) => el('div', {}, el('a', {
          href: '/__review/history/' + encodeURIComponent(SCREEN) + '/' + encodeURIComponent(f),
          target: '_blank', rel: 'noopener', text: f.replace('.html', '') }))))
      : null;
    return el('div', { class: 'panel', role: 'region', 'aria-label': '댓글 목록' },
      el('div', { class: 'muted', text: '댓글 모드(C)에서 바꿀 곳을 클릭하세요. "Claude 에게 보내기"를 누르면 Claude 가 반영합니다.' }),
      ...(items.length ? items : [el('div', { class: 'muted', text: '아직 댓글이 없습니다.' })]),
      toggle, hist);
  }

  // ── 입력 ─────────────────────────────────────────────
  const ours = (e) => e.composedPath().includes(host);
  document.addEventListener('mousemove', (e) => {
    if (!mode || ours(e)) { hl.style.display = 'none'; return; }
    const r = e.target.getBoundingClientRect();
    Object.assign(hl.style, { display: 'block', left: r.left + 'px', top: r.top + 'px', width: r.width + 'px', height: r.height + 'px' });
  }, true);
  document.addEventListener('click', (e) => {
    if (!mode || ours(e)) return;
    e.preventDefault();
    e.stopPropagation();
    hl.style.display = 'none';
    openN = null;
    composer(e.target, e.clientX, e.clientY);
  }, true);
  document.addEventListener('keydown', (e) => {
    const typing = ours(e) || /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName) || e.target.isContentEditable;
    if (!typing && (e.key === 'c' || e.key === 'C') && !e.metaKey && !e.ctrlKey) { mode = !mode; save(); render(); }
    if (e.key === 'Escape' && !typing) { mode = false; openN = null; save(); render(); }
  });
  $('.mode').addEventListener('click', () => { mode = !mode; save(); render(); });
  $('.list').addEventListener('click', () => { panel = !panel; save(); render(); });
  let raf = 0;
  const later = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(place); };
  addEventListener('scroll', later, true);
  addEventListener('resize', later);

  restore();
  refresh().then(render);
  setInterval(refresh, 2000);
})();
