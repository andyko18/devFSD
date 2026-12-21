// devFSD 계기판 리얼리티 장면의 공용 바탕 — 원근 좌표 · 하루의 때(하늘·빛 색) · 해·달·별 · 가로등 · 공용 defs · 길.
//   배경 장면(gauge-scenes.ts)과 차·경로 띠(gauge-reality.ts)가 함께 쓴다. 순수 함수뿐이다.
//   장면은 높이 190 의 논리 좌표로 그리고, 원근은 소실점(가운데 · 높이 VY)에서 퍼지는 깊이 t(0=소실점, 1=그림 아래)로 잡는다.

export const LH = 190 // 논리 높이
export const VY = 62 // 수평선 · 소실점 높이
export const CURB_L = -330 // 왼쪽 길 가장자리 — 3차선(차선 폭 220) · 내 차는 가운데 차선이라 길이 좌우 대칭이다
export const CURB_R = 330

export const n1 = (v: number) => (Math.round(v * 10) / 10).toString()
export const yAt = (t: number) => VY + (LH - VY) * t
/** 깊이 t · 옆 위치 L · 땅에서 높이 h(그림 아래 줄 기준 단위) → 그림 좌표. */
export const at = (vx: number, L: number, t: number, h = 0) => `${n1(vx + L * t)} ${n1(yAt(t) - h * t)}`
export const quad = (vx: number, a: readonly [number, number, number], b: readonly [number, number, number], c: readonly [number, number, number], d: readonly [number, number, number]) =>
  `M${at(vx, ...a)} L${at(vx, ...b)} L${at(vx, ...c)} L${at(vx, ...d)}Z`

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

export type Sky = {
  sky: readonly [string, string, string]
  mid: string // 하늘 가운데 색의 위치 — 낮은 위쪽부터 밝다
  road: readonly [string, string]
  cloud: string
  cloudOpacity: string
  haze: string // 먼 곳 공기 색 · 진하기 — 낮은 희뿌연 하늘빛, 밤은 땅 불빛에 물든 주황
  hazeOpacity: string
  sun?: { dx: number; y: number; r: number; core: string; halo: string }
  isLit: boolean // 가로등 · 미등 빛
  isNight: boolean // 별 · 달
}

/** 때마다 다른 것은 하늘·빛뿐이다(땅 색은 장면마다 gauge-scenes.ts) — 경로 띠·단계·톨게이트·경고 빨강은 그대로. */
export const SKIES: Record<DayPhase, Sky> = {
  morning: {
    sky: ['#2E3E78', '#E79A7A', '#FFE2B0'],
    mid: '.3',
    road: ['#8E919A', '#474B53'],
    cloud: '#FFD7C4',
    cloudOpacity: '.85',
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
    cloud: '#FFFFFF',
    cloudOpacity: '.7',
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
    cloud: '#E08A8A',
    cloudOpacity: '.7',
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
    cloud: '#2A3A5A',
    cloudOpacity: '.5',
    haze: '#C88A5A',
    hazeOpacity: '.35',
    isLit: true,
    isNight: true,
  },
}

export const LAMP = '#FFE2A0'

/** 해. 건물 사이로 보이게 가운데 가까이 둔다. */
export function sunOf(s: Sky, vx: number): string {
  const u = s.sun
  if (!u) return ''
  return `<g class="rsun"><circle cx="${vx + u.dx}" cy="${u.y}" r="${u.r * 2.2}" fill="${u.halo}" opacity=".35"/><circle cx="${vx + u.dx}" cy="${u.y}" r="${u.r}" fill="${u.core}"/></g>`
}

/** 별 · 초승달 — 밤에만. 별 위치는 폭에서 정해져 같은 칸이면 같은 그림이다. */
export function nightSky(s: Sky, lw: number, vx: number): string {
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

/** 가로등과 도로 위 빛 — 저녁·밤. 인도 위 기둥. */
export function lamps(s: Sky, vx: number): string {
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

/** 장면 공용 — 하늘 · 길(아스팔트 결 · 바퀴 자국 · 가장자리 선). */
export function baseDefs(s: Sky, extra: string): string {
  return (
    '<defs>' +
    `<linearGradient id="rs" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.sky[0]}"/><stop offset="${s.mid}" stop-color="${s.sky[1]}"/><stop offset="1" stop-color="${s.sky[2]}"/></linearGradient>` +
    `<linearGradient id="rr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.road[0]}"/><stop offset="1" stop-color="${s.road[1]}"/></linearGradient>` +
    '<filter id="rbl" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="1.6"/></filter>' +
    '<filter id="rbl2" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="4"/></filter>' +
    '<linearGradient id="rcl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity=".35"/><stop offset=".45" stop-color="#FFFFFF" stop-opacity="0"/><stop offset="1" stop-color="#000000" stop-opacity=".45"/></linearGradient>' +
    `<linearGradient id="rgl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${s.sky[2]}" stop-opacity=".55"/><stop offset=".5" stop-color="#141B26"/><stop offset="1" stop-color="#0A0E15"/></linearGradient>` +
    `<radialGradient id="rhz" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${s.haze}" stop-opacity="${s.hazeOpacity}"/><stop offset="1" stop-color="${s.haze}" stop-opacity="0"/></radialGradient>` +
    '<filter id="rgr" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="1.1" numOctaves="1" seed="7"/><feColorMatrix values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 .5 -.18"/><feComposite in2="SourceGraphic" operator="in"/></filter>' +
    extra +
    '</defs>'
  )
}
export function roadLayer(vx: number, T: number): string {
  return (
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} L${at(vx, CURB_R, T)} Z" fill="url(#rr)"/>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} L${at(vx, CURB_R, T)} Z" fill="#000" filter="url(#rgr)"/>` +
    `<g fill="#000" opacity=".12">${[-55, 55, -275, -165, 165, 275].map(L => `<path d="${quad(vx, [L - 9, 0.02, 0], [L + 9, 0.02, 0], [L + 9, T, 0], [L - 9, T, 0])}"/>`).join('')}</g>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} M${vx} ${VY} L${at(vx, CURB_R, T)}" stroke="#E6E9EE" stroke-opacity=".6" stroke-width="1.4"/>`
  )
}
export function skyLayer(s: Sky, lw: number, vx: number): string {
  return (
    `<rect width="${lw}" height="${VY + 4}" fill="url(#rs)"/>` +
    nightSky(s, lw, vx) +
    sunOf(s, vx) +
    `<g fill="${s.cloud}" opacity="${s.cloudOpacity}"><ellipse cx="${vx + 120}" cy="22" rx="46" ry="7"/><ellipse cx="${vx + 150}" cy="17" rx="26" ry="5"/><ellipse cx="${vx - 110}" cy="34" rx="40" ry="6"/><ellipse cx="${vx - 260}" cy="18" rx="54" ry="6"/></g>`
  )
}
