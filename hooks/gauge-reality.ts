// devFSD 계기판 — 리얼리티 모드. 차 뒤 조금 높은 시점에서 본 길(배경 장면 · 주변 차)과 파란 경로 띠.
//   도로 보기(gauge-road.ts)와 같은 모델을 읽는다: 경로 띠 = devFSD 가 갈 길 · 띠 위의 점 = 남은 단계 · 톨게이트 = 사람이 서는 곳(승인 · 머지).
//   빨강은 사람 차례·실패에만 쓴다(배경에는 빨강을 쓰지 않는다). 수동 작업은 경로 없이 달린다. 순수 함수뿐이다(상태·엔진 호출 없음).
//   그림 안에는 시각처럼 자주 바뀌는 값을 넣지 않는다 — 그림 문자열이 바뀌면 애니메이션이 처음부터 다시 돈다.
//   예외는 하루의 때(아침·낮·저녁·밤 — `phaseAt`)와 배경 장면(날마다 — `sceneAt`, gauge-scenes.ts)이다: 하루에 네 번 · 한 번만 바뀐다.
//   장면은 높이 190 의 논리 좌표로 그리고, 폭은 칸 비율에 맞춰 늘린다. 원근은 소실점(가운데 · 높이 VY)에서 퍼지는 깊이 t(0=소실점, 1=그림 아래)로 잡는다.
import { dialNow } from './gauge-dial'
import type { DialTick } from './gauge-dial'
import type { RoadModel } from './gauge-road'
import { roadAlt } from './gauge-road'
import type { SceneName } from './gauge-scenes'
import { backdropOf } from './gauge-scenes'
import type { DayPhase } from './gauge-sky'
import { at, LH, n1, quad, SKIES, VY, yAt } from './gauge-sky'

export type { DayPhase } from './gauge-sky'
export { phaseAt } from './gauge-sky'

export const REAL_W = 300 // 좁은 칸의 작은 그림
export const REAL_H = 96
const AHEAD_MAX = 3
const AHEAD_Y = [128, 104, 86] as const // 가까운 것부터
const AHEAD_R = [3.4, 2.7, 2.1] as const

const BLUE = '#4AA8FF' // devFSD 경로
const BLUE_FAR = '#8FD0FF'
const RED = '#FF5A4E'
const INK = '#EEF2F6'
const OUTLINE = '#0A1626' // 글자 윤곽 — 하늘·띠 위에서도 읽히게

// 길의 옆 위치(그림 아래 줄에서 가운데로부터의 거리) — 내 차선은 가운데, 왼쪽은 맞은편 두 차선.
const LANE_R = 110 // 내 차선 오른쪽 점선
const LANE_M = -110 // 내 차선 왼쪽 점선 — 한 방향 길이라 중앙선이 없다(모든 차가 같은 방향으로 간다)

const esc = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const isHumanGate = (t: DialTick | undefined) => t?.key === 'approve' || t?.key === 'merge'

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

/** 서 있을 때 보이는 차선 점선(달릴 때는 `driving` 의 다가오는 점선이 대신한다). */
function staticLanes(vx: number): string {
  const segs: Array<[number, number]> = [[0.05, 0.08], [0.12, 0.17], [0.32, 0.42], [0.52, 0.66], [0.78, 0.98]]
  return `<g fill="${INK}" opacity=".7">${[LANE_R, LANE_M].map(L => segs.map(([a, b]) => `<path d="${quad(vx, [L - 2.5, a, 0], [L + 2.5, a, 0], [L + 2.5, b, 0], [L - 2.5, b, 0])}"/>`).join('')).join('')}</g>`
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

function body(m: RoadModel, lw: number, phase: DayPhase, place: SceneName): string {
  const vx = lw / 2
  const back = backdropOf(place, lw, vx, phase)
  const lit = SKIES[phase].isLit
  const isPathless = m.isFree === true || (m.isMoving && m.ticks.length === 0) // 정해진 길이 없다 — 일반 작업이거나 아직 단계 기록이 없는 자율주행
  const isIdle = m.ticks.length === 0 && !isPathless
  const lanes = (isMoving: boolean) => (isMoving ? driving(vx) : staticLanes(vx))
  if (isIdle) return back + lanes(false) + traffic(vx, lit) + car(vx, EGO_Y, EGO_S, '#C7D0DA', false, true, lit, PLATE)

  const ego = (brake: boolean) =>
    m.isMoving ? `<g class="rbob">${car(vx, EGO_Y, EGO_S, '#EEF1F5', false, false, lit, PLATE)}</g>` : car(vx, EGO_Y, EGO_S, '#EEF1F5', brake, false, lit, PLATE)
  if (isPathless) return back + lanes(m.isMoving) + traffic(vx, lit) + ego(false)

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
function svgOf(m: RoadModel, w: number, h: number, isBand: boolean, phase: DayPhase, scene: SceneName): string {
  const lw = Math.max(480, Math.round((w * LH) / h))
  // 너무 좁은 칸이면 가운데를 오려 보인다(도로와 차가 늘 보이게).
  const view = Math.round((w * LH) / h) < 480 ? `${Math.round((lw - (w * LH) / h) / 2)} 0 ${Math.round((w * LH) / h)} ${LH}` : `0 0 ${lw} ${LH}`

  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${view}" preserveAspectRatio="xMidYMid slice" font-family="${FONT}">` +
    STYLE +
    (isBand ? '<g>' : `<clipPath id="rclip"><rect width="${lw}" height="${LH}" rx="22"/></clipPath><g clip-path="url(#rclip)">`) +
    body(m, lw, phase, scene) +
    (isBand ? scrim(lw) : '') +
    '</g></svg>'
  )
}

/** 작은 그림(좁은 칸) — 300×96, 둥근 모서리. `phase` 는 하루의 때(기본 낮 — `phaseAt`) · `scene` 은 배경 장면(기본 해안도로 — `sceneAt`). */
export function realitySvg(m: RoadModel, phase: DayPhase = 'noon', scene: SceneName = 'coast'): string {
  return svgOf(m, REAL_W, REAL_H, false, phase, scene)
}

/** 칸 전체 장면(넓은 칸) — 하늘·땅은 칸 끝까지, 도로와 차는 가운데. 글자와 버튼은 네 귀퉁이에 겹쳐 올린다. */
export function realityBand(m: RoadModel, w: number, h: number, phase: DayPhase = 'noon', scene: SceneName = 'coast'): string {
  return svgOf(m, w, h, true, phase, scene)
}

/** 그림을 못 보는 독자를 위한 설명 — 도로 보기와 같은 내용. */
export function realityAlt(m: RoadModel): string {
  return roadAlt(m).replace(/^도로 보기/, '리얼리티 보기')
}
