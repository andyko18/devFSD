// devFSD 계기판 리얼리티 장면의 배경 네 가지 — ① 해안도로 · ② 숲길 · ③ 들판과 먼 산 · ④ 별 하늘 사막길.
//   기본은 날마다 하나씩 돌아가며(sceneAt — 현지 날짜) 고정 설정이 있으면 그것을 쓴다(/devfsd-gauge scene …).
//   그림은 하루에 한 번만 바뀐다 — 그림 문자열이 바뀌면 애니메이션이 처음부터 다시 돌기 때문이다(하루의 때와 같은 이유).
//   양옆은 낮게 트이게 그린다 — 종전 도심 건물 줄은 답답하다는 사용자 의견으로 걷어냈다(20261221). 순수 함수뿐이다.
import type { DayPhase } from './gauge-sky'
import { at, baseDefs, CURB_L, CURB_R, LH, lamps, n1, nightSky, roadLayer, SKIES, skyLayer, sunOf, VY, yAt } from './gauge-sky'

/** 해안도로 — 왼쪽은 바다(수평선까지 트임), 오른쪽은 낮은 언덕과 먼 산. 건물·신호등·횡단보도 없음. */
const COAST: Record<DayPhase, { sea: [string, string]; glint: string; land: [string, string]; mount: [string, string]; sand: string; island: string }> = {
  morning: { sea: ['#E0A894', '#35557A'], glint: '#FFE6C2', land: ['#8A9670', '#4C5A40'], mount: ['#A592AA', '#86789A'], sand: '#CDB79C', island: '#8F7F98' },
  noon: { sea: ['#8CC4E6', '#1B6497'], glint: '#FFFFFF', land: ['#93BC7E', '#4B7642'], mount: ['#B5C8DC', '#8EA8C0'], sand: '#DCCDB0', island: '#8DA6BE' },
  evening: { sea: ['#F09670', '#3A2D58'], glint: '#FFC890', land: ['#5E5A48', '#2A2A26'], mount: ['#8A5878', '#5E3C62'], sand: '#7C6658', island: '#6A4468' },
  night: { sea: ['#22386A', '#060C1C'], glint: '#E8EEFF', land: ['#1C282C', '#0A1114'], mount: ['#1E2A48', '#16203A'], sand: '#262C36', island: '#18223A' },
}

function coastBackdrop(lw: number, vx: number, phase: DayPhase): string {
  const s = SKIES[phase]
  const c = COAST[phase]
  const T = 1.35
  const SHORE = CURB_L - 150 // 모래와 바다의 경계(왼쪽)
  // 해·달은 바다 위로 — 물 위에 빛 기둥이 비친다.
  const sunDx = s.sun ? -Math.abs(s.sun.dx) - 40 : -140
  const sun = s.sun ? { ...s.sun, dx: sunDx } : undefined
  const sky2 = { ...s, sun }
  const glints = Array.from({ length: 70 }, (_, i) => {
    const t = ((i * 0.618) % 1) ** 1.6 * 0.95 + 0.01
    const y = yAt(t)
    const leftEdge = vx + SHORE * t
    const x = leftEdge - ((i * 97) % 1000) / 1000 * (leftEdge + 20)
    const w = 2 + 10 * t
    return x < leftEdge - 4 ? `<rect x="${n1(x)}" y="${n1(y)}" width="${n1(w)}" height="${n1(0.5 + t * 0.8)}" rx=".4"/>` : ''
  }).join('')
  const refX = vx + sunDx
  const reflect = Array.from({ length: 14 }, (_, i) => {
    const t = 0.03 + i * 0.045
    const y = yAt(t)
    const w = (6 + i * 3.2) * (0.6 + ((i * 7) % 5) / 8)
    return `<rect x="${n1(refX - w / 2 + ((i * 13) % 7) - 3)}" y="${n1(y)}" width="${n1(w)}" height="${n1(1 + t * 2)}" rx="1"/>`
  }).join('')
  const posts = [0.06, 0.1, 0.15, 0.22, 0.31, 0.43, 0.58, 0.77, 1.0, 1.28]
    .map(t => `<line x1="${n1(vx + (CURB_L - 30) * t)}" y1="${n1(yAt(t))}" x2="${n1(vx + (CURB_L - 30) * t)}" y2="${n1(yAt(t) - 12 * t)}"/>`)
    .join('')
  const mount =
    `<path d="M${vx + 30} ${VY + 1} L${vx + 70} ${VY - 9} L${vx + 110} ${VY - 5} L${vx + 165} ${VY - 22} L${vx + 230} ${VY - 12} L${vx + 300} ${VY - 30} L${vx + 380} ${VY - 16} L${lw} ${VY - 24} L${lw} ${VY + 1} Z" fill="${c.mount[0]}"/>` +
    `<path d="M${vx + 12} ${VY + 1} L${vx + 90} ${VY - 4} L${vx + 150} ${VY - 10} L${vx + 260} ${VY - 3} L${vx + 340} ${VY - 14} L${lw} ${VY - 6} L${lw} ${VY + 1} Z" fill="${c.mount[1]}"/>`
  const islands = `<path d="M${vx - 210} ${VY + .5} Q${vx - 190} ${VY - 7} ${vx - 168} ${VY + .5} Z M${vx - 330} ${VY + .5} Q${vx - 318} ${VY - 4} ${vx - 300} ${VY + .5} Z" fill="${c.island}"/>`
  const grad = (id: string, [a, b]: readonly [string, string]) =>
    `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="0" y1="${VY}" x2="0" y2="${LH}"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`
  return (
    baseDefs(s, grad('rsea', c.sea) + grad('rland', c.land)) +
    skyLayer(sky2, lw, vx) +
    mount +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="url(#rsea)"/>` +
    islands +
    `<g fill="${c.glint}" opacity="${s.isNight ? '.35' : '.55'}">${glints}</g>` +
    `<g fill="${c.glint}" opacity="${s.isNight ? '.55' : '.7'}" filter="url(#rbl)">${reflect}</g>` +
    `<path d="M${vx} ${VY} L${lw} ${VY} L${lw} ${LH} L${at(vx, CURB_R, T)} Z" fill="url(#rland)"/>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L, T)} L${at(vx, SHORE, T)} Z" fill="${c.sand}"/>` +
    `<path d="M${vx} ${VY} L${at(vx, SHORE, T)}" stroke="#FFFFFF" stroke-opacity="${s.isNight ? '.2' : '.55'}" stroke-width="2"/>` +
    roadLayer(vx, T) +
    // 바다 쪽 가드레일
    `<g stroke="#9AA3AE" stroke-width="1.2">${posts}</g>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L - 30, T, 10)}" stroke="#C8CED6" stroke-width="2.2" stroke-opacity=".85"/>` +
    `<ellipse cx="${vx}" cy="${VY - 4}" rx="${Math.round(lw * 0.3)}" ry="40" fill="url(#rhz)"/>` +
    lamps(s, vx)
  )
}

const GREEN: Record<DayPhase, { land: [string, string]; tree: [string, string, string]; trunk: string; mount: [string, string]; hill: [string, string]; verge: string }> = {
  morning: { land: ['#8E9A6E', '#4A5A3C'], tree: ['#3F5A3A', '#4E6B44', '#5C7A4E'], trunk: '#4A3A30', mount: ['#A592AA', '#86789A'], hill: ['#7E8D62', '#6A7A54'], verge: '#9A9A70' },
  noon: { land: ['#9CC383', '#4A7A40'], tree: ['#2E6A36', '#3C7E40', '#4E9150'], trunk: '#5A4332', mount: ['#B5C8DC', '#8EA8C0'], hill: ['#86B06C', '#6E9A58'], verge: '#B9C79A' },
  evening: { land: ['#5E5E44', '#26281E'], tree: ['#2A3326', '#33402C', '#3E4A32'], trunk: '#2A221C', mount: ['#8A5878', '#5E3C62'], hill: ['#4E4A3E', '#3E3C32'], verge: '#6A6250' },
  night: { land: ['#16222A', '#090F12'], tree: ['#0E1C1C', '#122422', '#162A26'], trunk: '#0C1010', mount: ['#1E2A48', '#16203A'], hill: ['#121C26', '#0E161E'], verge: '#1C2630' },
}

// 나무 크기 배율 — 사용자 요청으로 조금 키웠다(20261221 · 1.0 → 1.25).
const TREE_SCALE = 1.25

/** 나무 한 그루 — 깊이 t · 옆 L · 키 H. 뾰족한 침엽수와 둥근 활엽수를 섞는다. */
function tree(vx: number, L: number, t: number, H: number, kind: number, g: (typeof GREEN)[DayPhase]): string {
  const x = vx + L * t
  const y = yAt(t)
  const h = H * t * TREE_SCALE
  const w = h * 0.32
  const col = g.tree[kind % 3]
  const trunk = `<rect x="${n1(x - w * 0.08)}" y="${n1(y - h * 0.22)}" width="${n1(w * 0.16)}" height="${n1(h * 0.22)}" fill="${g.trunk}"/>`
  const shadow = `<ellipse cx="${n1(x)}" cy="${n1(y)}" rx="${n1(w * 0.9)}" ry="${n1(w * 0.18)}" fill="#000" opacity=".25"/>`
  if (kind % 2 === 0) {
    const tier = (a: number, b: number, ww: number) => `<path d="M${n1(x)} ${n1(y - h * b)} L${n1(x - w * ww)} ${n1(y - h * a)} L${n1(x + w * ww)} ${n1(y - h * a)} Z" fill="${col}"/>`
    return shadow + trunk + tier(0.18, 0.7, 1) + tier(0.42, 0.88, 0.78) + tier(0.62, 1, 0.55) + `<path d="M${n1(x)} ${n1(y - h)} L${n1(x + w * 0.55)} ${n1(y - h * 0.62)} L${n1(x)} ${n1(y - h * 0.62)} Z" fill="#000" opacity=".18"/>`
  }
  return (
    shadow + trunk +
    `<ellipse cx="${n1(x)}" cy="${n1(y - h * 0.58)}" rx="${n1(w * 1.05)}" ry="${n1(h * 0.42)}" fill="${col}"/>` +
    `<ellipse cx="${n1(x + w * 0.35)}" cy="${n1(y - h * 0.5)}" rx="${n1(w * 0.6)}" ry="${n1(h * 0.3)}" fill="#000" opacity=".16"/>` +
    `<ellipse cx="${n1(x - w * 0.3)}" cy="${n1(y - h * 0.72)}" rx="${n1(w * 0.45)}" ry="${n1(h * 0.18)}" fill="#FFFFFF" opacity=".08"/>`
  )
}

/** ② 숲길 — 양옆 나무 줄, 길 끝은 하늘이 트여 있다. */
function forestBackdrop(lw: number, vx: number, phase: DayPhase): string {
  const s = SKIES[phase]
  const g = GREEN[phase]
  const T = 1.35
  const defs = baseDefs(s, `<linearGradient id="rland" gradientUnits="userSpaceOnUse" x1="0" y1="${VY}" x2="0" y2="${LH}"><stop offset="0" stop-color="${g.land[0]}"/><stop offset="1" stop-color="${g.land[1]}"/></linearGradient>`)
  // 먼 숲 띠 — 수평선 위 낮은 나무 지붕선
  const far = `<path d="M0 ${VY + 1} ${Array.from({ length: Math.ceil(lw / 14) + 1 }, (_, i) => `L${i * 14} ${VY - 6 - ((i * 7) % 5) - (Math.abs(i * 14 - vx) < 40 ? -6 : 0)}`).join(' ')} L${lw} ${VY + 1} Z" fill="${g.tree[0]}" opacity=".75"/>`
  const ts = [0.05, 0.07, 0.09, 0.115, 0.14, 0.17, 0.2, 0.24, 0.29, 0.35, 0.42, 0.5, 0.6, 0.72, 0.86, 1.02]
  const rows: string[] = []
  ts.forEach((t, i) => {
    for (const side of [-1, 1]) {
      const base = side < 0 ? CURB_L - 90 : CURB_R + 90
      for (let j = 0; j < 3; j++) {
        const L = base + side * (j * 170 + ((i * 37 + j * 53) % 60))
        const H = 300 + ((i * 41 + j * 29 + (side > 0 ? 17 : 0)) % 160)
        rows.push(tree(vx, L, t, H, i + j + (side > 0 ? 1 : 0), g))
      }
    }
  })
  return (
    defs +
    skyLayer(s, lw, vx) +
    far +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="url(#rland)"/>` +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L - 50, T)} L${at(vx, CURB_L, T)} Z M${vx} ${VY} L${at(vx, CURB_R, T)} L${at(vx, CURB_R + 50, T)} Z" fill="${g.verge}"/>` +
    roadLayer(vx, T) +
    `<ellipse cx="${vx}" cy="${VY - 4}" rx="${Math.round(lw * 0.18)}" ry="34" fill="url(#rhz)"/>` +
    rows.join('') +
    lamps(s, vx)
  )
}

/** ③ 들판과 먼 산 — 겹친 산 능선 · 완만한 언덕 · 드문드문 나무. */
function fieldBackdrop(lw: number, vx: number, phase: DayPhase): string {
  const s = SKIES[phase]
  const g = GREEN[phase]
  const T = 1.35
  const defs = baseDefs(s, `<linearGradient id="rland" gradientUnits="userSpaceOnUse" x1="0" y1="${VY}" x2="0" y2="${LH}"><stop offset="0" stop-color="${g.land[0]}"/><stop offset="1" stop-color="${g.land[1]}"/></linearGradient>`)
  const ridge = (pts: Array<[number, number]>, fill: string) =>
    `<path d="M0 ${VY + 1} ${pts.map(([x, y]) => `L${n1(x * lw)} ${VY - y}`).join(' ')} L${lw} ${VY + 1} Z" fill="${fill}"/>`
  const mounts =
    ridge([[0, 18], [0.08, 30], [0.16, 22], [0.25, 40], [0.34, 26], [0.42, 14], [0.5, 8], [0.58, 16], [0.66, 34], [0.75, 24], [0.84, 44], [0.93, 28], [1, 34]], g.mount[0]) +
    ridge([[0, 8], [0.1, 16], [0.2, 10], [0.3, 20], [0.4, 9], [0.5, 4], [0.6, 10], [0.7, 18], [0.8, 11], [0.9, 22], [1, 12]], g.mount[1])
  // 완만한 언덕 — 수평선 바로 아래 둥근 띠
  const hills =
    `<path d="M0 ${VY + 14} Q${lw * 0.12} ${VY - 2} ${lw * 0.26} ${VY + 8} T${lw * 0.46} ${VY + 4} L${vx} ${VY + 1} L0 ${VY + 1} Z" fill="${g.hill[0]}"/>` +
    `<path d="M${lw} ${VY + 16} Q${lw * 0.86} ${VY - 3} ${lw * 0.72} ${VY + 9} T${lw * 0.54} ${VY + 4} L${vx} ${VY + 1} L${lw} ${VY + 1} Z" fill="${g.hill[1]}"/>`
  // 밭 고랑 — 소실점으로 모이는 가는 줄(양옆)
  const furrows = [-1500, -1150, -850, -600, 600, 850, 1150, 1500]
    .map(L => `<path d="M${vx} ${VY} L${at(vx, L, T)}" stroke="#000" stroke-opacity=".1" stroke-width="1.2"/>`)
    .join('')
  const lone = ([[-700, 0.12, 360, 1], [-1100, 0.3, 420, 1], [820, 0.18, 380, 0], [1300, 0.45, 440, 1], [-1700, 0.08, 300, 0], [1800, 0.1, 320, 1]] as [number, number, number, number][])
    .map(([L, t, H, k]) => tree(vx, L, t, H, k, g))
    .join('')
  return (
    defs +
    skyLayer(s, lw, vx) +
    mounts +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="url(#rland)"/>` +
    hills +
    furrows +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L - 50, T)} L${at(vx, CURB_L, T)} Z M${vx} ${VY} L${at(vx, CURB_R, T)} L${at(vx, CURB_R + 50, T)} Z" fill="${g.verge}"/>` +
    roadLayer(vx, T) +
    `<ellipse cx="${vx}" cy="${VY - 4}" rx="${Math.round(lw * 0.3)}" ry="40" fill="url(#rhz)"/>` +
    lone +
    lamps(s, vx)
  )
}

const DUNE: Record<DayPhase, { sand: [string, string]; dune: [string, string]; mesa: [string, string]; cactus: string; shade: string }> = {
  morning: { sand: ['#E6B994', '#9C6E54'], dune: ['#D9A580', '#C08E6C'], mesa: ['#B87262', '#9A5E58'], cactus: '#5A6A44', shade: '#7A4E44' },
  noon: { sand: ['#EDD3A2', '#BE8F58'], dune: ['#E2C08A', '#D2AA72'], mesa: ['#C9845A', '#A86A48'], cactus: '#4E7A42', shade: '#9A6A40' },
  evening: { sand: ['#B87A60', '#4A2E36'], dune: ['#A06656', '#88564C'], mesa: ['#6E3C4E', '#562E44'], cactus: '#2E3326', shade: '#3A2230' },
  night: { sand: ['#2C2C42', '#0F1019'], dune: ['#26283C', '#202234'], mesa: ['#1C1E34', '#16182A'], cactus: '#10141A', shade: '#0C0D16' },
}

/** 선인장 — 깊이 t · 옆 L · 키 H. 둥근 기둥에 팔 둘. */
function cactus(vx: number, L: number, t: number, H: number, flip: boolean, col: string): string {
  const x = vx + L * t
  const y = yAt(t)
  const h = H * t
  const w = h * 0.12
  const d = flip ? -1 : 1
  const arm = (side: number, a: number, b: number) =>
    `<path d="M${n1(x + side * w * 0.5)} ${n1(y - h * a)} h${n1(side * w * 1.2)} v${n1(-h * b)}" stroke="${col}" stroke-width="${n1(w * 0.8)}" stroke-linecap="round" fill="none"/>`
  return (
    `<ellipse cx="${n1(x)}" cy="${n1(y)}" rx="${n1(w * 2.4)}" ry="${n1(w * 0.4)}" fill="#000" opacity=".2"/>` +
    `<rect x="${n1(x - w / 2)}" y="${n1(y - h)}" width="${n1(w)}" height="${n1(h)}" rx="${n1(w / 2)}" fill="${col}"/>` +
    arm(d, 0.45, 0.22) +
    arm(-d, 0.62, 0.16)
  )
}

/** ④ 별 하늘 사막길 — 모래 언덕 · 먼 바위산(메사) · 드문드문 선인장. 밤에는 별이 더 많고 은하수가 지난다. */
function desertBackdrop(lw: number, vx: number, phase: DayPhase): string {
  const s = SKIES[phase]
  const c = DUNE[phase]
  const T = 1.35
  const defs = baseDefs(
    s,
    `<linearGradient id="rland" gradientUnits="userSpaceOnUse" x1="0" y1="${VY}" x2="0" y2="${LH}"><stop offset="0" stop-color="${c.sand[0]}"/><stop offset="1" stop-color="${c.sand[1]}"/></linearGradient>` +
      '<linearGradient id="rmw" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#C8D4FF" stop-opacity="0"/><stop offset=".5" stop-color="#C8D4FF" stop-opacity=".22"/><stop offset="1" stop-color="#C8D4FF" stop-opacity="0"/></linearGradient>',
  )
  const extraStars = s.isNight
    ? `<g fill="#FFFFFF">${Array.from({ length: 90 }, (_, i) => `<circle cx="${n1((i * 211.3) % lw)}" cy="${n1((i * 29.7) % (VY - 6)) + 2}" r="${i % 7 ? 0.5 : 1}" opacity="${(0.25 + (i % 4) * 0.15).toFixed(2)}"/>`).join('')}</g>` +
      `<path d="M${vx - lw * 0.45} ${VY - 4} Q${vx - lw * 0.1} ${-10} ${vx + lw * 0.42} 6 L${vx + lw * 0.42} 26 Q${vx - lw * 0.1} 12 ${vx - lw * 0.45} ${VY + 4} Z" fill="url(#rmw)"/>`
    : ''
  // 메사 — 위가 평평한 바위산. 양옆 먼 곳에 몇 개.
  const mesa = (x0: number, w: number, h: number, fill: string) =>
    `<path d="M${n1(x0)} ${VY + 1} L${n1(x0 + w * 0.12)} ${VY - h} L${n1(x0 + w * 0.88)} ${VY - h} L${n1(x0 + w)} ${VY + 1} Z" fill="${fill}"/><path d="M${n1(x0 + w * 0.6)} ${VY - h} L${n1(x0 + w * 0.88)} ${VY - h} L${n1(x0 + w)} ${VY + 1} L${n1(x0 + w * 0.7)} ${VY + 1} Z" fill="#000" opacity=".15"/>`
  const mesas =
    mesa(vx - 380, 90, 22, c.mesa[0]) + mesa(vx - 250, 60, 14, c.mesa[1]) + mesa(vx + 170, 120, 28, c.mesa[0]) + mesa(vx + 320, 70, 16, c.mesa[1]) + mesa(vx - lw * 0.5, 80, 18, c.mesa[1])
  // 모래 언덕 — 수평선 아래 겹친 물결 두 줄(양옆)
  const dunes =
    `<path d="M0 ${VY + 12} Q${lw * 0.1} ${VY + 2} ${lw * 0.22} ${VY + 10} T${lw * 0.44} ${VY + 4} L${vx} ${VY + 1} L0 ${VY + 1} Z" fill="${c.dune[0]}"/>` +
    `<path d="M${lw} ${VY + 14} Q${lw * 0.88} ${VY + 1} ${lw * 0.76} ${VY + 9} T${lw * 0.56} ${VY + 4} L${vx} ${VY + 1} L${lw} ${VY + 1} Z" fill="${c.dune[1]}"/>` +
    `<path d="M0 ${VY + 34} Q${lw * 0.08} ${VY + 18} ${lw * 0.18} ${VY + 30} T${lw * 0.34} ${VY + 22} L${lw * 0.3} ${VY + 40} L0 ${VY + 48} Z" fill="${c.shade}" opacity=".35"/>` +
    `<path d="M${lw} ${VY + 38} Q${lw * 0.9} ${VY + 20} ${lw * 0.8} ${VY + 32} T${lw * 0.66} ${VY + 24} L${lw * 0.7} ${VY + 44} L${lw} ${VY + 52} Z" fill="${c.shade}" opacity=".35"/>`
  const cacti = [[-900, 0.1, 120, false], [-1300, 0.22, 140, true], [760, 0.14, 130, true], [1150, 0.3, 150, false], [-650, 0.42, 110, false], [1700, 0.5, 140, true]]
    .map(([L, t, H, f]) => cactus(vx, L as number, t as number, H as number, f as boolean, c.cactus))
    .join('')
  return (
    defs +
    skyLayer(s, lw, vx) +
    extraStars +
    mesas +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="url(#rland)"/>` +
    dunes +
    `<path d="M${vx} ${VY} L${at(vx, CURB_L - 50, T)} L${at(vx, CURB_L, T)} Z M${vx} ${VY} L${at(vx, CURB_R, T)} L${at(vx, CURB_R + 50, T)} Z" fill="${c.dune[1]}" opacity=".8"/>` +
    roadLayer(vx, T) +
    `<ellipse cx="${vx}" cy="${VY - 4}" rx="${Math.round(lw * 0.3)}" ry="40" fill="url(#rhz)"/>` +
    cacti
  )
}


export type SceneName = 'coast' | 'forest' | 'field' | 'desert'
/** 날마다 돌아가는 순서 — 이 순서대로 하루씩. */
export const SCENE_NAMES: readonly SceneName[] = ['coast', 'forest', 'field', 'desert']
export const SCENE_LABEL: Record<SceneName, string> = { coast: '해안도로', forest: '숲길', field: '들판과 먼 산', desert: '별 하늘 사막길' }
/** 사용자 설정 — `auto` 는 날마다 바뀜, 이름이면 그 장면에 고정. */
export type SceneSetting = SceneName | 'auto'

// `/devfsd-gauge scene <낱말>` 이 받는 낱말 — 영문 이름 · 한글 이름 · 번호(추천 목록의 ①~④).
const SCENE_WORDS: Record<string, SceneSetting> = {
  auto: 'auto', 자동: 'auto', 매일: 'auto',
  coast: 'coast', 해안: 'coast', 해안도로: 'coast', '1': 'coast',
  forest: 'forest', 숲: 'forest', 숲길: 'forest', '2': 'forest',
  field: 'field', 들판: 'field', '3': 'field',
  desert: 'desert', 사막: 'desert', 사막길: 'desert', '4': 'desert',
}

/** 낱말 → 설정. 모르는 낱말은 undefined(설정을 바꾸지 않는다). */
export function sceneWordOf(word: string): SceneSetting | undefined {
  return SCENE_WORDS[word.trim().toLowerCase()]
}

/** 저장된 값 → 설정. 모르는 값·없음은 `auto`. */
export function sceneSettingOf(stored: unknown): SceneSetting {
  return stored === 'auto' || SCENE_NAMES.includes(stored as SceneName) ? (stored as SceneSetting) : 'auto'
}

/** 오늘의 장면 — 고정 설정이면 그것, 아니면 현지 날짜로 하루에 하나씩 돈다. 시각을 아직 모르면(0·NaN) 해안도로. */
export function sceneAt(ms: number, setting: SceneSetting = 'auto'): SceneName {
  if (setting !== 'auto') return setting
  if (!Number.isFinite(ms) || ms <= 0) return 'coast'
  const d = new Date(ms)
  const day = Math.floor(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86_400_000)
  return SCENE_NAMES[day % SCENE_NAMES.length] ?? 'coast'
}

/** 장면 배경 — 하늘 · 땅 · 길 · 가로등. 차·경로 띠는 gauge-reality.ts 가 위에 얹는다. */
export function backdropOf(scene: SceneName, lw: number, vx: number, phase: DayPhase): string {
  if (scene === 'forest') return forestBackdrop(lw, vx, phase)
  if (scene === 'field') return fieldBackdrop(lw, vx, phase)
  if (scene === 'desert') return desertBackdrop(lw, vx, phase)
  return coastBackdrop(lw, vx, phase)
}
