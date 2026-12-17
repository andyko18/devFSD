// devFSD 계기판 — 리얼리티 모드. 차 뒤 조금 높은 시점에서 본 도심 거리(양옆 건물과 창 불빛 · 인도 · 횡단보도 · 신호등 · 주변 차)와 파란 경로 띠.
//   도로 보기(gauge-road.ts)와 같은 모델을 읽는다: 경로 띠 = devFSD 가 갈 길 · 띠 위의 점 = 남은 단계 · 톨게이트 = 사람이 서는 곳(승인 · 머지).
//   빨강은 사람 차례·실패에만 쓴다(신호등은 초록·호박색만, 간판에도 빨강 없음). 수동 작업은 경로 없이 달린다. 순수 함수뿐이다(상태·엔진 호출 없음).
//   그림 안에는 시각처럼 자주 바뀌는 값을 넣지 않는다 — 그림 문자열이 바뀌면 애니메이션이 처음부터 다시 돈다.
//   예외는 하루의 때(아침·낮·저녁·밤 — `phaseAt`)다: 하늘·건물·창·빛만 바꾸고 하루에 네 번만 바뀐다.
//   장면은 높이 190 의 논리 좌표로 그리고, 폭은 칸 비율에 맞춰 늘린다. 원근은 소실점(가운데 · 높이 VY)에서 퍼지는 깊이 t(0=소실점, 1=그림 아래)로 잡는다.
import { dialNow } from './gauge-dial'
import type { DialTick } from './gauge-dial'
import type { RoadModel } from './gauge-road'
import { roadAlt } from './gauge-road'

export const REAL_W = 300 // 좁은 칸의 작은 그림
export const REAL_H = 96
const LH = 190 // 논리 높이
const VY = 62 // 수평선 · 소실점 높이
const AHEAD_MAX = 3
const AHEAD_Y = [128, 104, 86] as const // 가까운 것부터
const AHEAD_R = [3.4, 2.7, 2.1] as const

const BLUE = '#4AA8FF' // devFSD 경로
const BLUE_FAR = '#8FD0FF'
const RED = '#FF5A4E'
const INK = '#EEF2F6'
const OUTLINE = '#0A1626' // 글자 윤곽 — 하늘·띠 위에서도 읽히게

// 거리의 옆 위치(그림 아래 줄에서 가운데로부터의 거리) — 내 차선은 가운데, 왼쪽은 맞은편 두 차선.
const CURB_L = -330 // 왼쪽 연석 — 3차선(차선 폭 220) · 내 차는 가운데 차선이라 길이 좌우 대칭이다
const CURB_R = 330
const BASE_L = -425 // 왼쪽 건물 벽 밑
const BASE_R = 425
const LANE_R = 110 // 내 차선 오른쪽 점선
const LANE_M = -110 // 내 차선 왼쪽 점선 — 한 방향 길이라 중앙선이 없다(모든 차가 같은 방향으로 간다)
const CROSS = [0.2, 0.26] as const // 가로지르는 길(건물이 끊긴다)
const WALK = [0.275, 0.31] as const // 횡단보도

const esc = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const isHumanGate = (t: DialTick | undefined) => t?.key === 'approve' || t?.key === 'merge'
const n1 = (v: number) => (Math.round(v * 10) / 10).toString()
const yAt = (t: number) => VY + (LH - VY) * t
/** 깊이 t · 옆 위치 L · 땅에서 높이 h(그림 아래 줄 기준 단위) → 그림 좌표. */
const at = (vx: number, L: number, t: number, h = 0) => `${n1(vx + L * t)} ${n1(yAt(t) - h * t)}`
const quad = (vx: number, a: readonly [number, number, number], b: readonly [number, number, number], c: readonly [number, number, number], d: readonly [number, number, number]) =>
  `M${at(vx, ...a)} L${at(vx, ...b)} L${at(vx, ...c)} L${at(vx, ...d)}Z`

/**
 * 움직임 — 클래스·키프레임 이름은 이 그림 전용(r 접두)이고, 소실점 같은 그림마다 다른 값은 넣지 않는다:
 * 한 문서에 그림이 여러 장이면 `<style>` 이 문서 전체에 걸려, 마지막 그림의 값이 다른 그림까지 덮었다(넓은 칸에서 점선이 왼쪽에서 내려오던 것).
 * 다가오는 것은 소실점으로 옮긴 묶음 안에서 (0,0) 기준으로 커진다. 동작 줄이기 설정이면 멈춘다.
 */
const STYLE =
  '<style>' +
  '@keyframes rz{0%{transform:scale(.05);opacity:0}12%{opacity:1}100%{transform:scale(1.05);opacity:1}}.rz{animation:rz 1.1s cubic-bezier(.5,.05,1,.5) infinite}' +
  '@keyframes rbob{0%,100%{transform:translateY(0)}50%{transform:translateY(-1.5px)}}.rbob{animation:rbob 1.5s ease-in-out infinite}' +
  '@keyframes rblink{0%,100%{opacity:1}50%{opacity:.25}}.rblink{animation:rblink 1.1s ease-in-out infinite}' +
  '@keyframes rglow{0%,100%{opacity:.6}50%{opacity:.95}}.rglow{animation:rglow 2.2s ease-in-out infinite}' +
  '@keyframes rtw{0%,100%{opacity:1}50%{opacity:.3}}.rtw{animation:rtw 2.4s ease-in-out infinite}' +
  '@media (prefers-reduced-motion:reduce){.rz,.rbob,.rblink,.rglow,.rtw{animation:none}}' +
  '</style>'

/**
 * 뒤에서 조금 위로 본 차 — (x, y) 가 차 아래 가운데. 지붕과 뒷유리가 보이고 미등은 가로 띠다.
 * `brake` 면 미등이 밝은 빨강으로 깜빡인다. `lit`(저녁·밤)이면 미등 둘레가 은은히 번진다.
 */
function car(x: number, y: number, s: number, body: string, brake = false, dim = false, lit = false, plate = ""): string {
  const lamp = brake ? '#FF3B30' : '#A8322B'
  const blink = brake ? ' class="rblink"' : ''
  // 빛 번짐(rbl)은 저녁·밤에만 — 낮에는 미등이 번지지 않는다. 길 위 미등 반사(젖은 노면)도 밤 빛과 함께.
  const glow = lit
    ? `<ellipse cx="0" cy="-13" rx="32" ry="8" fill="${lamp}" opacity=".45" filter="url(#rbl)"/>` +
      `<ellipse cx="-20" cy="10" rx="4" ry="14" fill="${lamp}" opacity=".3" filter="url(#rbl)"/><ellipse cx="20" cy="10" rx="4" ry="14" fill="${lamp}" opacity=".3" filter="url(#rbl)"/>`
    : ''
  const lower = 'M-27 -2 Q-28 -16 -22 -20 L22 -20 Q28 -16 27 -2 Z'
  const cabin = 'M-21 -20 L-17 -36 Q-16 -40 -11 -40 L11 -40 Q16 -40 17 -36 L21 -20 Z'

  return (
    `<g transform="translate(${n1(x)},${n1(y)}) scale(${s})"${dim ? ' opacity=".55"' : ''}>` +
    '<ellipse cx="0" cy="2" rx="34" ry="7" fill="#000" opacity=".55" filter="url(#rbl)"/>' + // 바닥 그림자(부드럽게)
    '<ellipse cx="0" cy="1" rx="27" ry="3" fill="#000" opacity=".6"/>' + // 바퀴 닿는 곳의 짙은 그림자
    '<rect x="-25" y="-6" width="9" height="7" rx="2" fill="#0C1016"/><rect x="16" y="-6" width="9" height="7" rx="2" fill="#0C1016"/>' +
    `<path d="${lower}" fill="${body}"/><path d="${lower}" fill="url(#rcl)"/>` + // 차체 + 위 밝고 아래 어두운 명암
    `<path d="${cabin}" fill="${body}"/><path d="${cabin}" fill="url(#rcl)"/>` +
    '<path d="M-18 -21 L-15 -33 L15 -33 L18 -21 Z" fill="url(#rgl)"/>' + // 뒷유리 — 위쪽에 하늘 반사
    '<path d="M-13 -31 L-6 -31 L-12 -22 L-17 -22 Z" fill="#FFFFFF" opacity=".08"/>' + // 유리 사선 반사
    '<path d="M-12 -38.5 L12 -38.5 L13 -34.5 L-13 -34.5 Z" fill="#FFFFFF" opacity=".28"/>' + // 지붕 광택
    '<path d="M-25 -17 Q0 -19.5 25 -17" stroke="#FFFFFF" stroke-opacity=".22" stroke-width=".8" fill="none"/>' + // 트렁크 모서리 빛
    '<rect x="-29" y="-21" width="5" height="3" rx="1.2" fill="#0C1016"/><rect x="24" y="-21" width="5" height="3" rx="1.2" fill="#0C1016"/>' + // 사이드미러
    glow +
    `<rect x="-24" y="-15" width="48" height="2.4" rx="1.2" fill="${lamp}" opacity=".75"${blink}/>` +
    `<rect x="-25" y="-16" width="10" height="4.5" rx="1.5" fill="${lamp}"${blink}/><rect x="15" y="-16" width="10" height="4.5" rx="1.5" fill="${lamp}"${blink}/>` +
    (plate
      ? `<rect x="-11" y="-10" width="22" height="6" rx="1" fill="#F2F4F7" stroke="#9AA3AE" stroke-width=".4"/><text x="0" y="-5.4" text-anchor="middle" font-size="4.6" font-weight="800" letter-spacing=".2" fill="#1A2230">${esc(plate)}</text>`
      : '<rect x="-7" y="-9" width="14" height="4" rx=".8" fill="#E6E9EE" opacity=".75"/>') + // 번호판 — 내 차(FSD 차)만 글자가 있다
    '</g>'
  )
}

/** 하루의 때 — 이 컴퓨터의 현지 시각으로 정한다. 그림은 하루에 네 번만 바뀐다(바뀔 때 애니메이션이 한 번 처음부터 돈다). */
export type DayPhase = 'morning' | 'noon' | 'evening' | 'night'

/** 시각(ms) → 때. 아침 05~10시 · 낮 10~17시 · 저녁 17~20시 · 밤 20~05시. 시각을 아직 모르면(0·NaN) 낮. */
export function phaseAt(ms: number): DayPhase {
  if (!Number.isFinite(ms) || ms <= 0) return 'noon'
  const h = new Date(ms).getHours()
  if (h >= 5 && h < 10) return 'morning'
  if (h >= 10 && h < 17) return 'noon'
  if (h >= 17 && h < 20) return 'evening'
  return 'night'
}

type Sky = {
  sky: readonly [string, string, string]
  mid: string // 하늘 가운데 색의 위치 — 낮은 위쪽부터 밝다(건물 사이로 보이는 하늘이 좁아 밤처럼 보이지 않게)
  road: readonly [string, string]
  walk: string // 인도
  cloud: string
  cloudOpacity: string
  bld: readonly [string, string, string] // 건물 벽
  win: string // 창 — 낮은 하늘 반사, 저녁·밤은 켜진 불빛
  winOff: string // 꺼진 창
  winOn: number // 켜진 창 비율(0~1) — 낮·아침은 1(모두 반사)
  haze: string // 먼 곳 공기 색 · 진하기 — 낮은 희뿌연 하늘빛, 밤은 도시 불빛에 물든 주황
  hazeOpacity: string
  sun?: { dx: number; y: number; r: number; core: string; halo: string }
  isLit: boolean // 가로등 · 미등 · 간판 빛
  isNight: boolean // 별 · 달
}

/** 때마다 다른 것은 하늘·건물·창·빛뿐이다 — 경로 띠·단계·톨게이트·경고 빨강은 그대로. */
const SKIES: Record<DayPhase, Sky> = {
  morning: {
    sky: ['#2E3E78', '#E79A7A', '#FFE2B0'],
    mid: '.3',
    road: ['#8E919A', '#474B53'],
    walk: '#A8A3A8',
    cloud: '#FFD7C4',
    cloudOpacity: '.85',
    bld: ['#8C7F86', '#6F6A7A', '#A08C80'],
    win: '#FFD9A8',
    winOff: '#4A4655',
    winOn: 1,
    haze: '#FFD9B0',
    hazeOpacity: '.6',
    sun: { dx: -150, y: 44, r: 12, core: '#FFD27A', halo: '#FFE9B8' },
    isLit: false,
    isNight: false,
  },
  noon: {
    sky: ['#0A2A5C', '#5B9BD5', '#CFE3F3'],
    mid: '.18',
    road: ['#8F96A0', '#4E555F'],
    walk: '#BFC4CA',
    cloud: '#FFFFFF',
    cloudOpacity: '.7',
    bld: ['#B7AFA3', '#8F9AA6', '#C9BBA6'],
    win: '#9FC3E6',
    winOff: '#5D6B7A',
    winOn: 1,
    haze: '#DCE8F2',
    hazeOpacity: '.6',
    sun: { dx: 160, y: 16, r: 8, core: '#FFF6D8', halo: '#FFFFFF' },
    isLit: false,
    isNight: false,
  },
  evening: {
    sky: ['#1E1B4B', '#B0466E', '#FF9A4D'],
    mid: '.45',
    road: ['#4C4D5A', '#1E1F27'],
    walk: '#4E4A58',
    cloud: '#E08A8A',
    cloudOpacity: '.7',
    bld: ['#4A3A55', '#3A3348', '#5A4650'],
    win: '#FFC27A',
    winOff: '#2A2433',
    winOn: 0.5,
    haze: '#FF9E6A',
    hazeOpacity: '.5',
    sun: { dx: 120, y: 50, r: 15, core: '#FF7A2E', halo: '#FFB070' },
    isLit: true,
    isNight: false,
  },
  night: {
    sky: ['#03081A', '#0B1A3A', '#1B2D55'],
    mid: '.55',
    road: ['#3A404B', '#171B22'],
    walk: '#2A3140',
    cloud: '#2A3A5A',
    cloudOpacity: '.5',
    bld: ['#1F2838', '#273145', '#2E3747'],
    win: '#FFD58A',
    winOff: '#0E1420',
    winOn: 0.6,
    haze: '#C88A5A',
    hazeOpacity: '.35',
    isLit: true,
    isNight: true,
  },
}

const LAMP = '#FFE2A0'
const NEON = ['#FF4FD8', '#3FE0FF', '#FFB13B', '#7CFF6B'] as const // 간판 — 빨강은 쓰지 않는다

/** 해. 건물 사이로 보이게 가운데 가까이 둔다. */
function sunOf(s: Sky, vx: number): string {
  const u = s.sun
  if (!u) return ''
  return `<g class="rsun"><circle cx="${vx + u.dx}" cy="${u.y}" r="${u.r * 2.2}" fill="${u.halo}" opacity=".35"/><circle cx="${vx + u.dx}" cy="${u.y}" r="${u.r}" fill="${u.core}"/></g>`
}

/** 별 · 초승달 — 밤에만. 별 위치는 폭에서 정해져 같은 칸이면 같은 그림이다. */
function nightSky(s: Sky, lw: number, vx: number): string {
  if (!s.isNight) return ''
  const stars = Array.from({ length: 60 }, (_, i) => {
    const x = ((i * 137.5) % lw).toFixed(1)
    const y = ((i * 53) % (VY - 8)) + 3
    const tw = i % 4 === 0 ? ` class="rtw" style="animation-delay:-${(i % 7) * 0.3}s"` : ''
    return `<circle${tw} cx="${x}" cy="${y}" r="${i % 5 ? 0.7 : 1.2}" opacity="${(0.3 + (i % 3) * 0.15).toFixed(2)}"/>`
  }).join('')
  const moon = `<g class="rmoon"><circle cx="${vx - 140}" cy="22" r="14" fill="#E8EEFF" opacity=".15"/><circle cx="${vx - 140}" cy="22" r="7" fill="#F2F4FF"/><circle cx="${vx - 136}" cy="20" r="6" fill="${s.sky[0]}"/></g>`
  return `<g class="rstar" fill="#FFFFFF">${stars}</g>` + moon
}

/** 길 끝 먼 건물들 — 소실점 둘레를 채운다. */
function skyline(s: Sky, vx: number): string {
  const cols: Array<[number, number, number]> = [
    [-58, 14, 26], [-44, 12, 38], [-30, 10, 20], [-20, 8, 30], [12, 9, 34], [21, 12, 22], [33, 13, 42], [46, 14, 28],
  ]
  const blocks = cols.map(([dx, w, h], i) => `<rect x="${vx + dx}" y="${VY + 2 - h}" width="${w}" height="${h}" fill="${s.bld[i % 3]}" opacity=".9"/>`).join('')
  const dots = s.winOn < 1
    ? `<g fill="${s.win}" opacity=".7">${cols.map(([dx, w, h], i) => (i % 2 ? '' : `<rect x="${vx + dx + 2}" y="${VY - h + 6}" width="${n1(w / 3)}" height="1.2"/><rect x="${vx + dx + w / 2}" y="${VY - h / 2}" width="${n1(w / 3)}" height="1.2"/>`)).join('')}</g>`
    : ''
  return blocks + dots
}

/** 건물 한 채의 길쪽 벽 — 깊이 t1~t2, 높이 H. 창은 격자이고 켜짐은 자리로 정해진다(같은 칸이면 같은 그림). */
function building(s: Sky, vx: number, base: number, t1: number, t2: number, H: number, k: number): { wall: string; on: string; off: string; neon: string } {
  const face = quad(vx, [base, t1, 0], [base, t2, 0], [base, t2, H], [base, t1, H])
  const foot = quad(vx, [base, t1, 0], [base, t2, 0], [base, t2, H * 0.07], [base, t1, H * 0.07])
  // 층 띠 — 몇 층마다 가는 선(벽이 평면 색으로만 보이지 않게).
  const floors = [0.25, 0.5, 0.75].map(f => `M${at(vx, base, t1, H * f)} L${at(vx, base, t2, H * f)}`).join(' ')
  const wall =
    `<path d="${face}" fill="${s.bld[k % 3]}"/>` +
    `<path d="${face}" fill="url(#rbw)"/>` + // 위 밝고 아래 어두운 명암 — 하늘빛은 위에서 온다
    `<path d="${floors}" stroke="#000000" stroke-opacity=".18" stroke-width=".7"/>` +
    `<path d="${foot}" fill="#000000" opacity=".35"/>` + // 길과 닿는 밑동의 그늘
    `<path d="M${at(vx, base, t1, H)} L${at(vx, base, t2, H)}" stroke="#FFFFFF" stroke-opacity=".14" stroke-width="1"/>`
  const cols = Math.max(2, Math.round((t2 - t1) * 26))
  const rows = Math.max(3, Math.round(H / 40))
  let on = ''
  let off = ''
  for (let c = 0; c < cols; c++) {
    const ta = t1 + ((t2 - t1) * (c + 0.22)) / cols
    const tb = t1 + ((t2 - t1) * (c + 0.78)) / cols
    for (let r = 1; r < rows; r++) {
      const ha = (H * (r + 0.28)) / rows
      const hb = (H * (r + 0.78)) / rows
      if ((hb - ha) * ta < 0.9) continue // 너무 작은 창은 그리지 않는다
      const p = quad(vx, [base, ta, ha], [base, tb, ha], [base, tb, hb], [base, ta, hb])
      const lit = ((c * 7 + r * 13 + k * 5) % 20) / 20 < s.winOn
      if (lit) on += p
      else off += p
    }
  }
  // 1층 가게 불빛과 세로 간판 — 저녁·밤, 가까운 건물만.
  let neon = ''
  if (s.isLit && t1 > 0.3) {
    // 1층 쇼윈도 — 통유리 하나가 아니라 기둥으로 나뉜 세 칸(평면 띠는 그림처럼 보였다).
    const pane = (a: number, b: number) => quad(vx, [base, t1 + (t2 - t1) * a, H * 0.035], [base, t1 + (t2 - t1) * b, H * 0.035], [base, t1 + (t2 - t1) * b, H * 0.11], [base, t1 + (t2 - t1) * a, H * 0.11])
    const shop = pane(0.1, 0.36) + pane(0.4, 0.66) + pane(0.7, 0.9)
    const sign = quad(vx, [base, t1 + (t2 - t1) * 0.55, H * 0.22], [base, t1 + (t2 - t1) * 0.62, H * 0.22], [base, t1 + (t2 - t1) * 0.62, H * 0.5], [base, t1 + (t2 - t1) * 0.55, H * 0.5])
    const c = NEON[k % NEON.length]
    neon =
      `<path d="${shop}" fill="${s.win}" opacity=".35" filter="url(#rbl2)"/><path d="${shop}" fill="${s.win}" opacity=".6"/>` +
      `<path d="${sign}" fill="${c}" opacity=".7" filter="url(#rbl2)"/><path class="rglow" d="${sign}" fill="${c}"/>`
  }
  return { wall, on, off, neon }
}

/** 양옆 건물 줄 — 가로지르는 길에서 끊긴다. */
function streets(s: Sky, vx: number): string {
  const spans: Array<[number, number, number]> = [
    [0.02, 0.06, 420], [0.06, 0.11, 330], [0.11, 0.16, 460], [0.16, CROSS[0], 360],
    [CROSS[1], 0.36, 400], [0.36, 0.5, 300], [0.5, 0.7, 440], [0.7, 0.95, 340], [0.95, 1.35, 400],
  ]
  let walls = ''
  let on = ''
  let off = ''
  let neon = ''
  for (const [side, base] of [[-1, BASE_L], [1, BASE_R]] as const) {
    spans.forEach(([t1, t2, H], i) => {
      const b = building(s, vx, base, t1, t2, side < 0 ? H : H * 0.9 + 30, i + (side < 0 ? 0 : 1))
      walls += b.wall
      on += b.on
      off += b.off
      neon += b.neon
    })
    // 가로지르는 길 너머 — 한 블록 뒤의 건물(어둡게).
    walls += `<path d="${quad(vx, [base * 1.6, CROSS[0], 0], [base * 1.6, CROSS[1], 0], [base * 1.6, CROSS[1], 300], [base * 1.6, CROSS[0], 300])}" fill="${s.bld[1]}" opacity=".7"/>`
  }
  // 켜진 창은 빛이 번진다(저녁·밤) · 낮 창은 하늘 반사(위가 밝다).
  const lit = s.isLit ? `<path d="${on}" fill="${s.win}" opacity=".55" filter="url(#rbl)"/>` : ''
  const sheen = s.isLit ? '' : `<path d="${on}" fill="url(#rwd)"/>`
  return walls + `<path d="${off}" fill="${s.winOff}"/>` + lit + `<path d="${on}" fill="${s.win}" opacity="${s.isLit ? '.92' : '.55'}"/>` + sheen + neon
}

/** 신호등 — 가로지르는 길 앞 양쪽 인도. 초록 불(멈춤 신호가 아니다 — 빨강은 사람 차례 전용). */
function signals(vx: number): string {
  const t = CROSS[1] + 0.01
  return [CURB_L - 20, CURB_R + 20]
    .map(L => {
      const x = vx + L * t
      const y = yAt(t)
      const top = y - 95 * t
      const arm = vx + (L < 0 ? -230 : 230) * t // 팔은 차도 가장자리까지만 — 길을 가로지르면 틀처럼 보인다
      return (
        `<line x1="${n1(x)}" y1="${n1(y)}" x2="${n1(x)}" y2="${n1(top)}" stroke="#3A4250" stroke-width="1.3"/>` +
        `<line x1="${n1(x)}" y1="${n1(top)}" x2="${n1(arm)}" y2="${n1(top)}" stroke="#3A4250" stroke-width="1.1"/>` +
        `<rect x="${n1(arm - 2)}" y="${n1(top)}" width="4" height="9" rx="1" fill="#1A1F27"/><circle cx="${n1(arm)}" cy="${n1(top + 6.5)}" r="1.5" fill="#3BE07A"/>`
      )
    })
    .join('')
}

/** 가로등과 도로 위 빛 — 저녁·밤. 인도 위 기둥. */
function lamps(s: Sky, vx: number): string {
  if (!s.isLit) return ''
  const wash = `<path d="M${vx - 4} ${VY + 10} L${vx + 4} ${VY + 10} L${vx + 140} ${LH} L${vx - 140} ${LH} Z" fill="#FFE6A8" opacity="${s.isNight ? '.16' : '.07'}"/>`
  const posts = [0.38, 0.6, 0.85]
    .map(t =>
      [CURB_L - 25, CURB_R + 25]
        .map(L => {
          const x = n1(vx + L * t)
          const y = yAt(t)
          const top = n1(y - 80 * t)
          // 젖은 노면에 비친 가로등 — 기둥 밑에서 아래로 길게(밤에 더 진하다).
          const rx = n1(vx + (L < 0 ? L + 60 : L - 60) * t)
          return (
            `<ellipse cx="${rx}" cy="${n1(y + 12 * t)}" rx="${n1(3 + 4 * t)}" ry="${n1(10 + 26 * t)}" fill="${LAMP}" opacity="${s.isNight ? '.22' : '.12'}" filter="url(#rbl2)"/>` +
            `<line x1="${x}" y1="${n1(y)}" x2="${x}" y2="${top}" stroke="#4A5566" stroke-width="${n1(1 + t)}"/>` +
            `<circle cx="${x}" cy="${top}" r="${n1(7 + 12 * t)}" fill="${LAMP}" opacity=".35" filter="url(#rbl2)"/><circle cx="${x}" cy="${top}" r="${n1(1.4 + 2 * t)}" fill="#FFF8E6"/>`
          )
        })
        .join(''),
    )
    .join('')
  return `<g class="rlamp">${wash}${posts}</g>`
}

/** 서 있을 때 보이는 차선 점선(달릴 때는 `driving` 의 다가오는 점선이 대신한다). */
function staticLanes(vx: number): string {
  const segs: Array<[number, number]> = [[0.05, 0.08], [0.12, 0.17], [0.32, 0.42], [0.52, 0.66], [0.78, 0.98]]
  return `<g fill="${INK}" opacity=".7">${[LANE_R, LANE_M].map(L => segs.map(([a, b]) => `<path d="${quad(vx, [L - 2.5, a, 0], [L + 2.5, a, 0], [L + 2.5, b, 0], [L - 2.5, b, 0])}"/>`).join('')).join('')}</g>`
}

/** 하늘 · 길 끝 건물 · 양옆 건물과 창 · 인도 · 도로면 · 횡단보도 · 신호등 — 상태와 무관한 배경. 색과 빛은 하루의 때를 따른다. */
function backdrop(lw: number, vx: number, phase: DayPhase): string {
  const s = SKIES[phase]
  const T = 1.35 // 그림 아래보다 조금 더 — 길이 칸 끝까지 이어진다
  const crossing = (L1: number, L2: number) => quad(vx, [L1, CROSS[0], 0], [L2, CROSS[0], 0], [L2, CROSS[1], 0], [L1, CROSS[1], 0])
  const stripes = Array.from({ length: 19 }, (_, i) => CURB_L + 8 + i * 36)
    .filter(L => L + 20 < CURB_R)
    .map(L => `<path d="${quad(vx, [L, WALK[0], 0], [L + 20, WALK[0], 0], [L + 20, WALK[1], 0], [L, WALK[1], 0])}"/>`)
    .join('')
  return (
    '<defs>' +
    `<linearGradient id="rs" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.sky[0]}"/><stop offset="${s.mid}" stop-color="${s.sky[1]}"/><stop offset="1" stop-color="${s.sky[2]}"/></linearGradient>` +
    `<linearGradient id="rr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.road[0]}"/><stop offset="1" stop-color="${s.road[1]}"/></linearGradient>` +
    // 실사 느낌 — 빛 번짐 두 단계 · 건물 벽 명암 · 차체 명암 · 유리 반사 · 낮 창 반사 · 먼 곳 공기(안개) · 아스팔트 결
    '<filter id="rbl" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="1.6"/></filter>' +
    '<filter id="rbl2" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="4"/></filter>' +
    '<linearGradient id="rbw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity=".1"/><stop offset=".6" stop-color="#000000" stop-opacity=".08"/><stop offset="1" stop-color="#000000" stop-opacity=".42"/></linearGradient>' +
    '<linearGradient id="rcl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity=".35"/><stop offset=".45" stop-color="#FFFFFF" stop-opacity="0"/><stop offset="1" stop-color="#000000" stop-opacity=".45"/></linearGradient>' +
    `<linearGradient id="rgl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.sky[2]}" stop-opacity=".55"/><stop offset=".5" stop-color="#141B26"/><stop offset="1" stop-color="#0A0E15"/></linearGradient>` +
    '<linearGradient id="rwd" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity=".35"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>' +
    `<radialGradient id="rhz" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${s.haze}" stop-opacity="${s.hazeOpacity}"/><stop offset="1" stop-color="${s.haze}" stop-opacity="0"/></radialGradient>` +
    '<filter id="rgr" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="1.1" numOctaves="1" seed="7"/><feColorMatrix values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 .5 -.18"/><feComposite in2="SourceGraphic" operator="in"/></filter>' +
    '</defs>' +
    `<rect width="${lw}" height="${VY + 4}" fill="url(#rs)"/>` +
    nightSky(s, lw, vx) +
    sunOf(s, vx) +
    `<g fill="${s.cloud}" opacity="${s.cloudOpacity}"><ellipse cx="${vx + 120}" cy="22" rx="46" ry="7"/><ellipse cx="${vx + 150}" cy="17" rx="26" ry="5"/><ellipse cx="${vx - 110}" cy="34" rx="40" ry="6"/></g>` +
    skyline(s, vx) +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="${s.walk}"/>` +
    `<path d="${crossing(BASE_L * 1.6, BASE_R * 1.6)}" fill="url(#rr)"/>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} L${at(vx, CURB_R, T)} Z" fill="url(#rr)"/>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} L${at(vx, CURB_R, T)} Z" fill="#000" filter="url(#rgr)"/>` + // 아스팔트 결
    // 바퀴 자국 — 차선마다 두 줄의 조금 어두운 띠
    `<g fill="#000" opacity=".12">${[-55, 55, -275, -165, 165, 275].map(L => `<path d="${quad(vx, [L - 9, 0.02, 0], [L + 9, 0.02, 0], [L + 9, T, 0], [L - 9, T, 0])}"/>`).join('')}</g>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} M${vx} ${VY} L${at(vx, CURB_R, T)}" stroke="#C9CED6" stroke-opacity=".35" stroke-width="1.2"/>` +
    `<g fill="${INK}" opacity=".55">${stripes}</g>` +
    streets(s, vx) +
    signals(vx) +
    // 먼 곳일수록 공기에 묻힌다 — 소실점 둘레를 지평선 빛으로 덮는다(밤은 도시 불빛이 하늘을 물들인다).
    `<ellipse cx="${vx}" cy="${VY - 6}" rx="${Math.round(lw * 0.32)}" ry="70" fill="url(#rhz)"/>` +
    lamps(s, vx)
  )
}

/** 다가오는 차선 점선 — 앞으로 달리는 느낌. */
function driving(vx: number): string {
  // 좌표는 소실점 기준 — 묶음을 소실점으로 옮겨 두면 scale 이 늘 소실점에서 커진다.
  const dash = (dx: number, y: number, w: number, h: number, fill: string, delay: number) =>
    `<rect class="rz" style="animation-delay:-${delay}s" x="${dx - w / 2}" y="${y - VY}" width="${w}" height="${h}" rx="1.5" fill="${fill}"/>`
  const lanes = [LANE_M, LANE_R].map((dx, i) => [0, 0.37, 0.74].map(d => dash(dx, LH - 26, 5, 22, INK, d + i * 0.18)).join('')).join('')

  return `<g transform="translate(${vx},${VY})">${lanes}</g>`
}

/** 주변 차 — 분위기용(상태와 무관). 모두 같은 방향 — 앞차 · 왼쪽 두 차선 · 오른쪽 차선. */
const traffic = (vx: number, lit: boolean) =>
  car(vx - 220 * 0.24, yAt(0.24), 0.24, '#D9DEE5', false, false, lit) +
  car(vx + 2, yAt(0.3), 0.3, '#B8C0CA', false, false, lit) +
  car(vx - 220 * 0.55, yAt(0.55), 0.55, '#3A4452', false, false, lit) +
  car(vx + 220 * 0.48, yAt(0.48), 0.5, '#E9EDF2', false, false, lit) +
  car(vx - 220 * 0.9, yAt(0.9), 0.9, '#C9CFD8', false, false, lit) +
  car(vx + 220 * 0.82, yAt(0.82), 0.84, '#2B323B', false, false, lit)

/** 톨게이트 — 위 간판 · 양쪽 기둥과 등 · 내려진 차단봉. */
function tollgate(vx: number, top: number, s: number, label: string, blink: boolean): string {
  const half = 62 * s
  const cls = blink ? ' class="rblink"' : ''

  return (
    `<rect x="${vx - half}" y="${top}" width="${half * 2}" height="${11 * s}" rx="2" fill="#2E3743" stroke="#4A5566" stroke-width="${s}"/>` +
    `<text x="${vx}" y="${top + 8.6 * s}" text-anchor="middle" font-size="${Math.max(5, 9 * s)}" font-weight="700" fill="#FF8A7E">${esc(label)}</text>` +
    `<rect x="${vx - half + 4 * s}" y="${top + 11 * s}" width="${4 * s}" height="${34 * s}" fill="#4A5566"/><rect x="${vx + half - 8 * s}" y="${top + 11 * s}" width="${4 * s}" height="${34 * s}" fill="#4A5566"/>` +
    `<circle${cls} cx="${vx - half + 14 * s}" cy="${top + 6 * s}" r="${2.6 * s}" fill="#FF3B30"/><circle${cls} cx="${vx + half - 14 * s}" cy="${top + 6 * s}" r="${2.6 * s}" fill="#FF3B30"/>` +
    `<rect x="${vx - half + 8 * s}" y="${top + 40 * s}" width="${(half - 8 * s) * 2}" height="${4 * s}" rx="${2 * s}" fill="${INK}"/>` +
    [0.25, 0.5, 0.75].map(f => `<rect x="${vx - half + 8 * s + (half - 8 * s) * 2 * f - 6 * s}" y="${top + 40 * s}" width="${12 * s}" height="${4 * s}" fill="#E5534B"/>`).join('')
  )
}

/** 경로 띠 — 차 앞에서 `endY` 까지. 빨강(멈춤)이 아니면 파랑이고 달리는 중에는 은은히 빛난다. */
function ribbon(vx: number, endY: number, isRed: boolean, isMoving: boolean): string {
  const k = (endY - VY) / (LH - 38 - VY) // 소실점 쪽에서 얼마나 떨어져 끝나는가
  const tip = 3 + 27 * Math.max(0, k)
  const fill = isRed ? RED : 'url(#rp)'
  const grad = isRed
    ? ''
    : `<defs><linearGradient id="rp" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="${BLUE}" stop-opacity=".95"/><stop offset="1" stop-color="${BLUE_FAR}" stop-opacity=".35"/></linearGradient></defs>`

  return (
    grad +
    `<g${isMoving && !isRed ? ' class="rglow"' : ''}><path d="M${vx - 30} ${LH - 38} L${vx - tip} ${endY} L${vx + tip} ${endY} L${vx + 30} ${LH - 38} Z" fill="${fill}"${isRed ? ' fill-opacity=".45"' : ''}/>` +
    `<path d="M${vx - 30} ${LH - 38} L${vx - tip} ${endY} M${vx + 30} ${LH - 38} L${vx + tip} ${endY}" stroke="${isRed ? '#FF8A7E' : '#BFE4FF'}" stroke-width="1.3" opacity=".9"/></g>`
  )
}

const EGO_Y = LH - 5
const EGO_S = 1.05
const PLATE = 'devFSD' // 내 차 번호판

function body(m: RoadModel, lw: number, phase: DayPhase): string {
  const vx = lw / 2
  const back = backdrop(lw, vx, phase)
  const lit = SKIES[phase].isLit
  const isIdle = m.ticks.length === 0 && m.isFree !== true
  const lanes = (isMoving: boolean) => (isMoving ? driving(vx) : staticLanes(vx))
  if (isIdle) return back + lanes(false) + traffic(vx, lit) + car(vx, EGO_Y, EGO_S, '#C7D0DA', false, true, lit, PLATE)

  const ego = (brake: boolean) =>
    m.isMoving ? `<g class="rbob">${car(vx, EGO_Y, EGO_S, '#EEF1F5', false, false, lit, PLATE)}</g>` : car(vx, EGO_Y, EGO_S, '#EEF1F5', brake, false, lit, PLATE)
  if (m.isFree === true) return back + lanes(m.isMoving) + traffic(vx, lit) + ego(false)

  const now = dialNow(m.ticks)
  const cur = m.ticks[now]
  const isGateStop = m.isAlert && isHumanGate(cur)
  const road = isGateStop ? ribbon(vx, 112, true, false) : ribbon(vx, VY + 6, m.isAlert, m.isMoving)
  const far = isGateStop ? '' : `<g opacity=".8">${tollgate(vx, VY - 9, 0.2, '머지', false)}</g>`

  const scene = isGateStop
    ? tollgate(vx, 66, 1, cur?.label ?? '승인', true)
    : m.ticks
        .slice(now + 1)
        .filter(t => t.key !== 'merge')
        .slice(0, AHEAD_MAX)
        .map((t, i) => {
          const y = AHEAD_Y[i] ?? VY
          const r = AHEAD_R[i] ?? 2
          return (
            `<circle cx="${vx}" cy="${y}" r="${r}" fill="${INK}" stroke="${OUTLINE}" stroke-width=".8"/>` +
            `<text x="${vx + r + 5}" y="${y + 3}" font-size="${i === 0 ? 10 : 9}" fill="${INK}" stroke="${OUTLINE}" stroke-width="2.4" paint-order="stroke">${esc(t.label)}</text>`
          )
        })
        .reverse()
        .join('')

  // 사람 차례(답변 대기)·실패 — 지금 단계 이름을 차 앞에 빨간 글자로.
  const halt =
    m.isAlert && !isGateStop && cur
      ? `<path d="M${vx - 30} 124 L${vx + 30} 124" stroke="${RED}" stroke-width="3" stroke-linecap="round"/><text x="${vx}" y="117" text-anchor="middle" font-size="10" font-weight="700" fill="#FF8A7E" stroke="${OUTLINE}" stroke-width="2.4" paint-order="stroke">${esc(cur.label)}${cur.state === 'fail' ? ' 실패' : ''}</text>`
      : ''

  // 다시 해야 하는 단계 — 길가 호박색 표지.
  const redo = m.ticks.filter((t, i) => i !== now && t.state === 'warn').map(t => t.label)
  const back2 = redo.length > 0 ? `<text x="${vx + 60}" y="${LH - 50}" font-size="10" font-weight="700" fill="#E0A030" stroke="${OUTLINE}" stroke-width="2.4" paint-order="stroke">↺ ${esc(redo.join(' · '))} 다시</text>` : ''

  return back + far + lanes(m.isMoving) + traffic(vx, lit) + road + scene + halt + back2 + ego(m.isAlert)
}

const FONT = "-apple-system, 'Apple SD Gothic Neo', 'Malgun Gothic', sans-serif"

const SCRIM = '#06101C'
const SCRIM_REACH = 0.45 // 양옆에서 가운데 쪽으로 덮는 폭의 비율 — 길과 차는 남긴다

/** 글자 바탕 — 칸 전체 장면은 네 귀퉁이에 글자가 얹힌다. 밝은 하늘·건물 위에서도 읽히게 양옆을 어둡게 하고 가운데로 갈수록 지운다. */
function scrim(lw: number): string {
  const side = Math.round(lw * SCRIM_REACH)
  const fade = (id: string, from: number, to: number) =>
    `<linearGradient id="${id}" x1="${from}" y1="0" x2="${to}" y2="0"><stop offset="0" stop-color="${SCRIM}" stop-opacity=".84"/><stop offset=".68" stop-color="${SCRIM}" stop-opacity=".76"/><stop offset="1" stop-color="${SCRIM}" stop-opacity="0"/></linearGradient>`

  return (
    `<defs>${fade('rtl', 0, 1)}${fade('rtr', 1, 0)}</defs>` +
    `<rect width="${side}" height="${LH}" fill="url(#rtl)"/><rect x="${lw - side}" width="${side}" height="${LH}" fill="url(#rtr)"/>`
  )
}

/** 그림 한 장 — 폭 w · 높이 h. 높이를 논리 190 에 맞추고 폭은 칸 비율대로 늘린다(장면은 가운데). `isBand` 면 글자 바탕을 깐다. */
function svgOf(m: RoadModel, w: number, h: number, isBand: boolean, phase: DayPhase): string {
  const lw = Math.max(480, Math.round((w * LH) / h))
  // 너무 좁은 칸이면 가운데를 오려 보인다(도로와 차가 늘 보이게).
  const view = Math.round((w * LH) / h) < 480 ? `${Math.round((lw - (w * LH) / h) / 2)} 0 ${Math.round((w * LH) / h)} ${LH}` : `0 0 ${lw} ${LH}`

  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${view}" preserveAspectRatio="xMidYMid slice" font-family="${FONT}">` +
    STYLE +
    (isBand ? '<g>' : `<clipPath id="rclip"><rect width="${lw}" height="${LH}" rx="22"/></clipPath><g clip-path="url(#rclip)">`) +
    body(m, lw, phase) +
    (isBand ? scrim(lw) : '') +
    '</g></svg>'
  )
}

/** 작은 그림(좁은 칸) — 300×96, 둥근 모서리. `phase` 는 하루의 때(기본 낮 — `phaseAt`). */
export function realitySvg(m: RoadModel, phase: DayPhase = 'noon'): string {
  return svgOf(m, REAL_W, REAL_H, false, phase)
}

/** 칸 전체 장면(넓은 칸) — 하늘·거리는 칸 끝까지, 도로와 차는 가운데. 글자와 버튼은 네 귀퉁이에 겹쳐 올린다. */
export function realityBand(m: RoadModel, w: number, h: number, phase: DayPhase = 'noon'): string {
  return svgOf(m, w, h, true, phase)
}

/** 그림을 못 보는 독자를 위한 설명 — 도로 보기와 같은 내용. */
export function realityAlt(m: RoadModel): string {
  return roadAlt(m).replace(/^도로 보기/, '리얼리티 보기')
}
