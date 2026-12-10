// ui-probe-vitals.cjs — 화면 속도(LCP·CLS) 측정과 판정 (20261210-ui-probe-vitals)
//   왜: ui-probe 는 콘솔 오류·요청 실패·넘침·접근성은 보지만 화면 속도 수치는 남는 곳이 없었다
//   (performance-test-ko 의 Web Vitals 임계값은 "하류 스택이 잰다" 로 비어 있었다). 의존성을 늘리지 않으려고
//   Lighthouse 대신 ui-probe 가 이미 연 페이지에서 브라우저 내장 PerformanceObserver 로 읽는다.
// 한계(출력·문서에 적는다): 로컬·헤드리스 측정이라 배포 환경 수치가 아니다 · 입력이 없으므로 INP 는 재지 않는다 ·
//   CLS 는 세션 창 최대가 아니라 입력 직후가 아닌 밀림의 합계다(공식 CLS 이상 — 기준 판정에는 보수적).
'use strict';

const KEYS = { lcp: 'ms', cls: '' };

// 문서 시작 전에 심는다 — buffered:true 라 심기 전 항목도 받지만, 문서가 바뀌면 다시 심어야 해서 init script 로 둔다
const INIT_SCRIPT = `(() => {
  const v = { lcp: null, cls: null };
  window.__devfsdVitals = v;
  // 관측기마다 따로 감싼다 — 하나를 못 열어도 다른 지표는 잰다(못 연 지표는 null = 못 잼)
  try { new PerformanceObserver((l) => { for (const e of l.getEntries()) v.lcp = e.startTime; }).observe({ type: 'largest-contentful-paint', buffered: true }); } catch (_) { /* LCP 못 잼 */ }
  try { v.cls = 0; new PerformanceObserver((l) => { for (const e of l.getEntries()) if (!e.hadRecentInput) v.cls += e.value; }).observe({ type: 'layout-shift', buffered: true }); } catch (_) { v.cls = null; }
})();`;

// "lcp=2500,cls=0.1" → { lcp: 2500, cls: 0.1 } · 잘못된 꼴은 { error }
//   lcp 는 정수 ms, cls 는 소수 3자리까지 — 측정값을 그 자리로 반올림해 비교하므로 더 잘게 주면 경계가 흐려진다.
//   빈 값·중복 키도 거부한다 — 셸 변수가 비어 게이트가 조용히 꺼지거나, 뒤 값이 앞 기준을 덮지 않게.
function parseMax(s) {
  const out = {};
  const err = { error: `--vitals-max 는 "lcp=<정수 ms>,cls=<소수 3자리까지>" 꼴의 양수이고 키는 한 번씩이다(예: lcp=2500,cls=0.1): "${s}"` };
  for (const part of String(s).split(',')) {
    const m = /^(?:(lcp)=([0-9]+)|(cls)=([0-9]+(?:\.[0-9]{1,3})?))$/.exec(part.trim());
    if (!m) return err;
    const k = m[1] || m[3]; const n = Number(m[2] || m[4]);
    if (!(n > 0) || k in out) return err;
    out[k] = n;
  }
  return { max: out };
}

async function install(page) {
  if (typeof page.addInitScript === 'function') await page.addInitScript(INIT_SCRIPT);
}

// 함수 이름(readVitals)은 테스트의 가짜 Playwright 가 이 호출을 알아보는 데 쓴다
async function read(page) {
  let raw = null;
  try {
    raw = await page.evaluate(function readVitals() {
      // eslint-disable-next-line no-undef
      const v = window.__devfsdVitals;
      return v ? { lcp: v.lcp, cls: v.cls } : null;
    });
  } catch (_) { raw = null; }
  if (!raw || typeof raw !== 'object') return null;
  const lcp = typeof raw.lcp === 'number' ? Math.round(raw.lcp) : null;
  const cls = typeof raw.cls === 'number' ? Math.round(raw.cls * 1000) / 1000 : null;
  return { lcp, cls };
}

const fmt = (k, v) => (k === 'cls' ? v.toFixed(3) : `${v}${KEYS[k]}`);

// 화면·폭 하나의 출력 줄과 건수. max 가 없으면(--vitals 만) 수치 줄만 낸다
function judge(tag, vitals, max) {
  const lines = []; let over = 0, unmeasured = 0;
  if (!vitals) {
    unmeasured += max ? Object.keys(max).length : 1;
    lines.push(`${tag} 화면 속도 못 잼: 측정값 없음`);
    return { lines, over, unmeasured };
  }
  const shown = Object.keys(KEYS).map((k) => `${k.toUpperCase()} ${vitals[k] === null ? '못 잼' : fmt(k, vitals[k])}`);
  lines.push(`${tag} 화면 속도: ${shown.join(' · ')}`);
  for (const k of Object.keys(max || {})) {
    if (vitals[k] === null) { unmeasured++; lines.push(`${tag} 화면 속도 못 잼: ${k.toUpperCase()} (기준 ${max[k]}${KEYS[k]} — 판정에서 뺐다)`); }
    else if (vitals[k] > max[k]) { over++; lines.push(`${tag} 화면 속도 초과: ${k.toUpperCase()} ${fmt(k, vitals[k])} > ${max[k]}${KEYS[k]}`); }
  }
  return { lines, over, unmeasured };
}

module.exports = { INIT_SCRIPT, parseMax, install, read, judge };
