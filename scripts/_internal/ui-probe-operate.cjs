// ui-probe-operate.cjs — 조작·구조 계측(터치 대상 크기·포커스 표시·제목 순서) (20261213-ui-probe-operate)
// ui-probe.cjs 가 화면을 연 폭마다 measureOperate 를 브라우저 안에서 돌린다. 결과는 경고다 — 판정(PASS·FAIL)에 들어가지 않는다.
// 왜: axe 태그(wcag2a·2aa·21aa)는 터치 대상 크기(WCAG 2.2)를 보지 않고, 포커스 표시가 지워진 화면은 어떤 규칙에도 걸리지 않았다.
//   배치 규칙(ui-probe-layout.cjs 의 L-*)과 이름·줄을 나눈다 — 배치 경고 0건을 잠근 기존 대조가 이 규칙 때문에 흔들리지 않게.
'use strict';

// 규칙 정의는 여기 한 곳이다 — 에이전트 본문과 테스트는 이 ID 를 가리킨다 (`node ui-probe.cjs --rules`)
const RULES = {
  'A-TAP-SIZE': { label: '터치 대상 작음', def: '폭 768px 미만 화면에서 누르는 요소(링크·버튼·입력·선택·역할이 버튼·링크·탭·메뉴 항목인 요소)의 가로나 세로가 24px 미만이다(WCAG 2.2 대상 크기 최소). 문장 안의 글자 링크, 브라우저 기본 모양 그대로인 체크박스·라디오, 낭독기 전용 숨김, 숨긴 요소는 뺀다. 이웃과 24px 넘게 떨어진 경우의 예외는 재지 않는다(그렇다고 적는다).' },
  'A-FOCUS-RING': { label: '포커스 표시 없음', def: 'Tab 으로 갈 수 있는 요소(앞 40개)에 포커스를 줘도 외곽선·그림자·테두리·배경·글자색·밑줄이 하나도 바뀌지 않아, 키보드 사용자가 지금 어디 있는지 볼 수 없다. 스크립트 포커스로 잰다 — 마우스로 누른 뒤에만 지우는 꾸밈(:focus-visible 만 살린 경우)은 걸리지 않는다.' },
  'A-HEADING': { label: '제목 단계 건너뜀', def: '보이는 제목(h1~h6, role heading 의 aria-level)이 앞 제목보다 두 단계 이상 깊어진다(h2 다음 h4). 낮아지는 것(h4 다음 h2)은 정상이다. 숨긴 제목은 뺀다.' },
};
const MAX_LINES = 5;
const KEYS = [['A-TAP-SIZE', 'tap'], ['A-FOCUS-RING', 'focus'], ['A-HEADING', 'heading']];

// 브라우저 안에서 돈다(Playwright 가 직렬화) — 바깥 변수를 참조하지 않는다
function measureOperate() {
  const MIN = 24, NARROW = 768, FOCUS_MAX = 40;
  const name = (el) => {
    const val = /^(checkbox|radio)$/.test(el.type) ? '' : el.value;   // 체크박스 value 'on' 은 이름이 아니다
    const t = (el.innerText || val || el.getAttribute('aria-label') || '').replace(/\s+/g, ' ').trim().slice(0, 24);
    const c = typeof el.className === 'string' && el.className.trim() ? `.${el.className.trim().split(/\s+/)[0]}` : (el.id ? `#${el.id}` : '');
    return `<${el.tagName.toLowerCase()}${c}>${t ? ` "${t}"` : ''}`;
  };
  const shown = (el) => {
    if (el.checkVisibility) return el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true });
    const cs = getComputedStyle(el); return cs.display !== 'none' && cs.visibility === 'visible' && cs.opacity !== '0';
  };
  const SEL = 'a[href],button,input:not([type=hidden]),select,textarea,summary,[role=button],[role=link],[role=tab],[role=menuitem],[role=checkbox],[role=switch]';

  // 터치 대상: 좁은 폭에서만 본다(손가락 화면)
  const tap = [];
  if (window.innerWidth < NARROW) {
    for (const el of document.querySelectorAll(SEL)) {
      if (!shown(el) || el.closest('[aria-hidden="true"]')) continue;
      const r = el.getBoundingClientRect();
      if (r.width <= 1 || r.height <= 1) continue;   // 낭독기 전용 숨김
      if (r.width >= MIN && r.height >= MIN) continue;
      const cs = getComputedStyle(el);
      if (el.tagName === 'INPUT' && /^(checkbox|radio)$/.test(el.type) && cs.appearance !== 'none') continue;   // 브라우저 기본 모양은 WCAG 예외
      if (el.tagName === 'A' && cs.display === 'inline') {   // 문장 안 글자 링크는 예외 — 바로 앞이나 뒤에 글자가 붙어 있다
        const txt = (n) => Boolean(n && n.nodeType === 3 && n.nodeValue.trim());
        if (txt(el.previousSibling) || txt(el.nextSibling)) continue;
      }
      tap.push(`${name(el)} — ${Math.round(r.width)}×${Math.round(r.height)}px (최소 ${MIN}×${MIN})`);
    }
  }

  // 포커스 표시: 포커스 전후의 계산된 꾸밈을 비교한다
  const focus = [];
  const look = (el) => { const s = getComputedStyle(el); return [s.outlineStyle, s.outlineWidth, s.outlineColor, s.boxShadow, s.borderColor, s.borderWidth, s.backgroundColor, s.color, s.textDecorationLine].join('|'); };
  const tabbable = [...document.querySelectorAll(`${SEL},[tabindex]`)].filter((el) => el.tabIndex >= 0 && !el.disabled && shown(el) && !el.closest('[aria-hidden="true"],[inert]')).slice(0, FOCUS_MAX);
  const prev = document.activeElement;
  const sx = window.scrollX, sy = window.scrollY;
  for (const el of tabbable) {
    const before = look(el);
    el.focus({ preventScroll: true });
    if (document.activeElement !== el) continue;   // 포커스를 받지 않은 요소는 재지 않는다
    const after = look(el);
    el.blur();
    if (before === after) focus.push(`${name(el)} — 포커스를 줘도 외곽선·그림자·테두리·배경·글자색이 그대로다`);
  }
  if (prev && prev.focus) prev.focus({ preventScroll: true });
  window.scrollTo(sx, sy);

  // 제목 순서
  const heading = [];
  let last = 0;
  for (const h of document.querySelectorAll('h1,h2,h3,h4,h5,h6,[role=heading]')) {
    if (!shown(h)) continue;
    const lv = h.getAttribute('role') === 'heading' ? Number(h.getAttribute('aria-level')) || 2 : Number(h.tagName[1]);
    if (last && lv > last + 1) heading.push(`${name(h)} — h${last} 다음에 h${lv}(h${last + 1} 건너뜀)`);
    last = lv;
  }
  return { tap, focus, heading };
}

const unmeasured = (reason) => ({ state: 'unmeasured', reason });

// 브라우저가 돌려준 값을 믿지 않는다 — 모양이 아니면 0건이 아니라 '계측 못 함'
function normalize(m) {
  const strs = (a) => Array.isArray(a) && a.every((x) => typeof x === 'string');
  if (!m || typeof m !== 'object' || !KEYS.every(([, k]) => strs(m[k]))) return unmeasured('계측 결과를 읽지 못함');
  return { state: 'ok', tap: m.tap, focus: m.focus, heading: m.heading };
}

// 한 화면을 잰다 — 예외는 그 화면·폭의 '계측 못 함' 이 되고 호출자로 번지지 않는다
async function run(page) {
  try { return normalize(await page.evaluate(measureOperate)); }
  catch (e) { return unmeasured(`계측 중 오류: ${String(e.message || e).split('\n')[0].slice(0, 120)}`); }
}

// rows: [{ tag, operate }] → 경고 줄들과 요약 줄 끝에 덧붙일 말(경고·못 잰 것이 모두 0 이면 '')
// 포커스·제목은 폭과 무관해 같은 화면의 같은 적중이 폭마다 되풀이된다 — 화면마다 처음 나온 폭에서 한 번만 센다
function summarize(rows) {
  const lines = []; const n = { tap: 0, focus: 0, heading: 0 }; let miss = 0; const seen = new Set();
  for (const { tag, operate } of rows) {
    if (!operate || operate.state !== 'ok') { miss++; lines.push(`${tag} 조작 계측 못 함: ${(operate && operate.reason) || '계측하지 않음'}`); continue; }
    const screen = tag.replace(/@[^@]*$/, '');
    for (const [id, k] of KEYS) {
      const head = `${tag} 조작 경고 ${id}(${RULES[id].label}): `;
      const list = k === 'tap' ? operate[k] : operate[k].filter((d) => { const key = `${screen}|${id}|${d}`; if (seen.has(key)) return false; seen.add(key); return true; });
      for (const d of list.slice(0, MAX_LINES)) lines.push(head + d);
      if (list.length > MAX_LINES) lines.push(`${head}외 ${list.length - MAX_LINES}건`);
      n[k] += list.length;
    }
  }
  const total = n.tap + n.focus + n.heading;
  return { lines, note: `${total ? ` · 조작 경고 ${total}(터치 ${n.tap} · 포커스 ${n.focus} · 제목 ${n.heading})` : ''}${miss ? ` · 조작 계측 못 함 ${miss}` : ''}` };
}

function rulesTable() {
  return Object.entries(RULES).map(([id, r]) => `| ${id} | ${r.label} — ${r.def} |`);
}

module.exports = { RULES, measureOperate, run, unmeasured, summarize, rulesTable };
