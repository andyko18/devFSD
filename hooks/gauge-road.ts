// devFSD 계기판 — 전기차 모드의 도로 보기. 차 뒤 위에서 앞길을 내려다본 그림 한 장(SVG)이다. 순수 함수뿐이다(상태·엔진 호출 없음).
//   경로 띠 = devFSD 가 갈 길(무지개 — 빨강 없이 초록 · 노랑 · 청록 · 파랑 · 보라가 달리는 중에는 아래로 흐른다, 양옆 파란 선) · 띠 위의 점 = 남은 단계(가까울수록 크다) · 톨게이트 = 사람이 서는 곳(승인 · 머지).
//   길 양옆의 회색 차들은 분위기용 정지 그림이다(상태와 무관).
//   그림 안에는 시각처럼 자주 바뀌는 값을 넣지 않는다 — 그림 문자열이 바뀌면 애니메이션이 처음부터 다시 돈다.
//   장면은 어두운 고정 색이다(앱 테마와 무관한 화면 한 장). 움직임은 달리는 중에만, 동작 줄이기 설정이면 멈춘다.
import type { DialTick } from './gauge-dial'
import { dialNow } from './gauge-dial'

export const ROAD_W = 300
export const ROAD_H = 96
const VX = 150 // 소실점
const VY = 14
const AHEAD_MAX = 3 // 띠 위에 보이는 남은 단계 수
const AHEAD_Y = [54, 38, 26] as const // 가까운 것부터 — 멀수록 위(소실점 쪽)
const AHEAD_R = [3.6, 2.8, 2.2] as const

const PATH = '#3DD68C' // devFSD 경로 — 무지개 띠의 먼 끝(초록 = 자율주행)
const EDGE = '#3B6FD8' // 경로 띠 양옆 선
// 무지개 띠 — 빨강은 쓰지 않는다(빨강은 사람이 설 때만 — 승인 · 실패). 한 바퀴 60 이 반복되고, 달리는 중에는 60 만큼 아래로 흘러 이음매 없이 돈다.
const RAINBOW_PERIOD = 60
const RAINBOW =
  `<defs><linearGradient id="rb" gradientUnits="userSpaceOnUse" spreadMethod="repeat" x1="0" y1="${VY}" x2="0" y2="${VY + RAINBOW_PERIOD}">` +
  '<stop offset="0" stop-color="#3DD68C"/><stop offset=".22" stop-color="#E4DC4A"/><stop offset=".45" stop-color="#35C9D8"/>' +
  '<stop offset=".7" stop-color="#5B8CFF"/><stop offset=".88" stop-color="#9B6BFF"/><stop offset="1" stop-color="#3DD68C"/></linearGradient></defs>'
const FREE = '#5EA2FF' // 일반(수동) 작업 — 파랑은 devFSD 경로에 쓰지 않는다
const RED = '#FF5A4E'
const INK = '#EEF2F6'

export type RoadModel = {
  ticks: readonly DialTick[]
  /** 사람 차례 · 실패 — 차가 서고 경로가 빨강. */
  isAlert: boolean
  /** 달리는 중 — 차선 흐름 · 차 흔들림 · 다가오는 점. 아니면 정지 화면. */
  isMoving: boolean
  /** 일반(수동) 작업 — 경로·단계·톨게이트 없이 파란 차선만 흐른다. */
  isFree?: boolean
}

const esc = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')

const STYLE =
  '<style>' +
  // 앞으로 달리기 — 차선 점선과 길가 기둥이 소실점에서 다가와 아래로 지나간다(종전 점선은 멀어지는 쪽으로 흘러 후진처럼 보였다).
  '@keyframes d{0%{transform:translate(0,0) scale(.12);opacity:0}15%{opacity:1}100%{transform:translate(0,80px) scale(1.5);opacity:1}}.dash{animation:d 1.1s cubic-bezier(.55,.05,1,.55) infinite}' +
  '@keyframes pl{0%{transform:translate(0,0) scale(.1);opacity:0}15%{opacity:1}100%{transform:translate(-118px,80px) scale(1.4);opacity:1}}.pl{animation:pl 1.1s cubic-bezier(.55,.05,1,.55) infinite}' +
  '@keyframes pr{0%{transform:translate(0,0) scale(.1);opacity:0}15%{opacity:1}100%{transform:translate(118px,80px) scale(1.4);opacity:1}}.pr{animation:pr 1.1s cubic-bezier(.55,.05,1,.55) infinite}' +
  '@keyframes b{0%,100%{transform:translateY(0)}50%{transform:translateY(-1px)}}.bob{animation:b 1.6s ease-in-out infinite}' +
  '@keyframes k{0%,100%{opacity:1}50%{opacity:.3}}.blink{animation:k 1.2s ease-in-out infinite}' +
  // 다가오는 점 — 시작부터 보인다(정지 화면·첫 장면에서도 점이 있어야 한다).
  '@keyframes c{0%,20%{transform:translate(0,0) scale(1);opacity:1}100%{transform:translate(8px,18px) scale(1.6);opacity:0}}' +
  '.near{transform-box:fill-box;transform-origin:center;animation:c 2.8s cubic-bezier(.5,0,.9,.5) infinite}' +
  '@keyframes rf{from{transform:translateY(0)}to{transform:translateY(60px)}}.rbf{animation:rf 1.6s linear infinite}' +
  '@media (prefers-reduced-motion:reduce){.dash,.pl,.pr,.bob,.blink,.near,.rbf{animation:none}}' +
  '</style>'

/** 뒤에서 본 차 — (0,0) 이 차 가운데, 폭 약 44. `brake` 면 미등이 밝은 빨강. */
function car(brake: boolean, dim: boolean): string {
  return (
    `<g${dim ? ' opacity=".55"' : ''}>` +
    '<path d="M-22 17 Q-23 6 -16 3 L-11 -3 Q-9 -6 -5 -6 L5 -6 Q9 -6 11 -3 L16 3 Q23 6 22 17 Z" fill="#DCE3EA"/>' +
    '<path d="M-9 -1 L-6 -4 L6 -4 L9 -1 Z" fill="#2A323D"/>' +
    // 서 있는(흐린) 차도 미등 자리와 바퀴가 보여야 차로 읽힌다 — 어두운 바퀴색은 흐리게 하면 배경에 묻혔다.
    (dim
      ? '<rect x="-20" y="6" width="40" height="2" rx="1" fill="#5B6675"/>'
      : `<rect x="-20" y="6" width="40" height="2" rx="1" fill="${brake ? '#FF3B30' : '#E5534B'}"${brake ? '' : ' fill-opacity=".75"'}/>`) +
    [-13, 7].map(x => `<rect x="${x}" y="17" width="6" height="3.5" rx="1" fill="${dim ? '#C7D0DA' : '#1A1F26'}"/>`).join('') +
    '</g>'
  )
}

/** 톨게이트 — 위 간판 · 양쪽 부스와 등 · 내려진 차단봉. `s` 는 크기(1 = 가까이). */
function tollgate(cx: number, top: number, s: number, label: string, blink: boolean): string {
  const half = 52 * s
  const h = 30 * s
  return (
    `<rect x="${cx - half}" y="${top}" width="${half * 2}" height="${7 * s}" rx="1" fill="#2E3743" stroke="#4A5566" stroke-width=".6"/>` +
    `<text x="${cx}" y="${top + 5.3 * s}" text-anchor="middle" font-size="${Math.max(5, 6 * s)}" font-weight="600" fill="#FF8A7E" letter-spacing=".08em">${esc(label)}</text>` +
    `<rect x="${cx - half + 5 * s}" y="${top + 7 * s}" width="${3 * s}" height="${h}" fill="#4A5566"/>` +
    `<rect x="${cx + half - 8 * s}" y="${top + 7 * s}" width="${3 * s}" height="${h}" fill="#4A5566"/>` +
    `<rect x="${cx - half + 9 * s}" y="${top + 19 * s}" width="${11 * s}" height="${18 * s}" rx="1" fill="#2E3743" stroke="#4A5566" stroke-width=".5"/>` +
    `<rect x="${cx + half - 20 * s}" y="${top + 19 * s}" width="${11 * s}" height="${18 * s}" rx="1" fill="#2E3743" stroke="#4A5566" stroke-width=".5"/>` +
    `<circle${blink ? ' class="blink"' : ''} cx="${cx - half + 14.5 * s}" cy="${top + 13 * s}" r="${2 * s}" fill="#FF3B30"/>` +
    `<circle${blink ? ' class="blink"' : ''} cx="${cx + half - 14.5 * s}" cy="${top + 13 * s}" r="${2 * s}" fill="#FF3B30"/>` +
    `<rect x="${cx - half + 20 * s}" y="${top + 34 * s}" width="${(half - 20 * s) * 2}" height="${3 * s}" rx="${1.5 * s}" fill="${INK}"/>` +
    [0.25, 0.5, 0.75]
      .map(f => `<rect x="${cx - half + 20 * s + (half - 20 * s) * 2 * f - 4 * s}" y="${top + 34 * s}" width="${8 * s}" height="${3 * s}" fill="#E5534B"/>`)
      .join('')
  )
}

/** 길 양옆의 회색 차들 — 분위기용 정지 그림(상태와 무관, 애니메이션 없음). 경로 띠 밖에만 둔다. */
function traffic(): string {
  const at = ([x, y, k]: readonly [number, number, number]) =>
    `<g transform="translate(${VX + x},${y}) scale(${k})"><rect x="-7" y="-6" width="14" height="9" rx="2" fill="#5B6675"/><rect x="-5" y="-4.5" width="10" height="3" rx="1" fill="#3A4452"/></g>`

  return ([[-44, 60, 0.8], [-34, 42, 0.55], [-26, 30, 0.4], [40, 52, 0.7], [30, 36, 0.5], [24, 26, 0.35]] as const).map(at).join('')
}

/** 사람이 서는 단계 — 승인 · 머지. 그 단계에서 멈췄으면 톨게이트로 그린다. */
const isHumanGate = (t: DialTick | undefined) => t?.key === 'approve' || t?.key === 'merge'

/** 다가오는 차선 점선 셋과 길가 기둥 — 앞으로 달리는 느낌. */
function driving(color: string): string {
  const at = (cls: string, x: number, y: number, w: number, h: number, fill: string, delay: number) =>
    `<rect class="${cls}" style="animation-delay:-${delay}s" x="${x}" y="${y}" width="${w}" height="${h}" rx="1" fill="${fill}"/>`
  const dashes = [0, 0.37, 0.74].map(d => at('dash', -2.2, 0, 4.4, 13, color, d)).join('')
  const left = [0, 0.55].map(d => at('pl', -1.8, -10, 2.2, 10, '#6B7789', d)).join('')
  const right = [0, 0.55].map(d => at('pr', -0.4, -10, 2.2, 10, '#6B7789', d)).join('')

  return `<g transform="translate(${VX},${VY})">${dashes}</g><g transform="translate(${VX - 5},${VY})">${left}</g><g transform="translate(${VX + 5},${VY})">${right}</g>`
}

function roadBody(m: RoadModel): string {
  const isIdle = m.ticks.length === 0 && m.isFree !== true && !m.isMoving
  const now = dialNow(m.ticks)
  const cur = m.ticks[now]
  const isGateStop = m.isAlert && isHumanGate(cur)
  const tone = m.isAlert ? RED : PATH
  const head =
    `<path d="M24 ${ROAD_H} L${VX - 5} ${VY} L${VX + 5} ${VY} L${ROAD_W - 24} ${ROAD_H} Z" fill="${isIdle ? '#191F27' : '#1C232C'}"/>` +
    `<path d="M24 ${ROAD_H} L${VX - 5} ${VY} M${ROAD_W - 24} ${ROAD_H} L${VX + 5} ${VY}" stroke="${isIdle ? '#2C3440' : '#3A4452'}" stroke-width="1"/>` +
    (m.isMoving
      ? ''
      : `<path d="M${VX} ${ROAD_H} L${VX} ${VY}" stroke="${isIdle ? '#3A4350' : '#5B6675'}" stroke-width="1.4" stroke-dasharray="6 12"/>`)
  const withTraffic = isIdle ? head : head + traffic()
  if (isIdle) return head + `<g transform="translate(${VX},${ROAD_H - 22})">${car(false, true)}</g>`

  // 일반 작업 — 정해진 길이 없다: 흐르는 파란 차선과 달리는 차만.
  //   단계 기록이 아직 없는 자율주행도 길은 없지만 달린다(차선은 흰색).
  if (m.isFree === true || m.ticks.length === 0) return withTraffic + (m.isMoving ? driving(m.isFree === true ? FREE : '#FFFFFF') : '') + `<g transform="translate(${VX},${ROAD_H - 24})"><g class="bob">${car(false, false)}</g></g>`

  // 경로 띠 — 사람 앞에서 멈췄으면 톨게이트 앞에서 끊긴다.
  const stopY = 52
  const ribbon = isGateStop
    ? `<path d="M${VX - 40} ${ROAD_H} L${VX - 26} ${stopY} L${VX + 26} ${stopY} L${VX + 40} ${ROAD_H} Z" fill="${RED}" fill-opacity=".16"/><path d="M${VX} ${ROAD_H} L${VX} ${stopY}" stroke="${RED}" stroke-width="1.8"/>`
    : m.isAlert
      ? `<path d="M${VX - 40} ${ROAD_H} L${VX - 2} ${VY + 2} L${VX + 2} ${VY + 2} L${VX + 40} ${ROAD_H} Z" fill="${tone}" fill-opacity=".2"/>${m.isMoving ? '' : `<path d="M${VX} ${ROAD_H} L${VX} ${VY + 4}" stroke="${tone}" stroke-width="1.8"/>`}`
      : // 무지개 — 띠 모양으로 오려 낸 곳에 긴 그라데이션을 깔고, 달리는 중에는 아래로 흘린다(그림 문자열은 같아 애니메이션이 다시 시작하지 않는다).
        `<clipPath id="rc"><path d="M${VX - 40} ${ROAD_H} L${VX - 2} ${VY + 2} L${VX + 2} ${VY + 2} L${VX + 40} ${ROAD_H} Z"/></clipPath>` +
        `<g clip-path="url(#rc)" fill-opacity=".9"><g${m.isMoving ? ' class="rbf"' : ''}><rect x="0" y="${VY - RAINBOW_PERIOD}" width="${ROAD_W}" height="${ROAD_H - VY + RAINBOW_PERIOD}" fill="url(#rb)"/></g></g>` +
        `<path d="M${VX - 40} ${ROAD_H} L${VX - 2} ${VY + 2} M${VX + 40} ${ROAD_H} L${VX + 2} ${VY + 2}" stroke="${EDGE}" stroke-width="1.4"/>`

  // 길 끝의 머지 톨게이트 — 마지막에 사람이 한 번 더 선다.
  //   눈앞에 톨게이트가 있으면 그 뒤에 가려 그리지 않는다.
  const far = isGateStop ? '' : `<g opacity=".75">${tollgate(VX, VY - 6, 0.22, '머지', false)}</g>`

  const scene = isGateStop
    ? tollgate(VX, 12, 0.82, cur?.label ?? '승인', true)
    : m.ticks
        .slice(now + 1)
        .filter(t => t.key !== 'merge')
        .slice(0, AHEAD_MAX)
        .map((t, i) => {
          const y = AHEAD_Y[i] ?? VY
          const r = AHEAD_R[i] ?? 2
          const pin =
            `<circle cx="${VX}" cy="${y}" r="${r}" fill="${INK}" stroke="${SCENE_BG}" stroke-width=".6"${i === 0 ? '' : ` fill-opacity="${i === 1 ? 1 : 0.8}"`}/>` +
            `<text x="${VX + r + 4}" y="${y + 3}" font-size="${i === 0 ? 7.5 : 6.5}" fill="${i === 0 ? INK : '#E3E9F0'}" stroke="${SCENE_BG}" stroke-width="1.6" paint-order="stroke">${esc(t.label)}</text>`
          return i === 0 && m.isMoving ? `<g class="near">${pin}</g>` : pin
        })
        .reverse()
        .join('')

  // 사람 차례(답변 대기)·실패는 지금 단계 이름을 차 앞에 빨간 글자로 — 톨게이트가 아닌 멈춤.
  const halt =
    m.isAlert && !isGateStop && cur
      ? `<path d="M${VX - 24} 60 L${VX + 24} 60" stroke="${RED}" stroke-width="2.4" stroke-linecap="round"/><text x="${VX}" y="55" text-anchor="middle" font-size="7.5" font-weight="600" fill="#FF8A7E">${esc(cur.label)}${cur.state === 'fail' ? ' 실패' : ''}</text>`
      : ''

  // 지나왔지만 다시 해야 하는 단계(검증 STALE 등) — 길가에 호박색 표지로 남긴다.
  const redo = m.ticks.filter((t, i) => i !== now && t.state === 'warn').map(t => t.label)
  const back = redo.length > 0 ? `<text x="14" y="${ROAD_H - 8}" font-size="7.5" font-weight="600" fill="#E0A030">↺ ${esc(redo.join(' · '))} 다시</text>` : ''

  const carY = ROAD_H - 24
  const theCar = m.isMoving
    ? `<g transform="translate(${VX},${carY})"><g class="bob">${car(false, false)}</g></g>`
    : `<g transform="translate(${VX},${carY})">${car(m.isAlert, false)}</g>`

  const moving = m.isMoving ? driving(m.isAlert ? tone : '#FFFFFF') : ''

  return RAINBOW + withTraffic + far + ribbon + moving + scene + halt + back + theCar
}

const FONT = "-apple-system, 'Apple SD Gothic Neo', 'Malgun Gothic', sans-serif"
export const SCENE_BG = '#12171E'

/** 작은 그림 한 장(좁은 칸) — 300×96, 둥근 모서리. */
export function roadSvg(m: RoadModel): string {
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${ROAD_W}" height="${ROAD_H}" viewBox="0 0 ${ROAD_W} ${ROAD_H}" font-family="${FONT}">` +
    STYLE +
    `<rect width="${ROAD_W}" height="${ROAD_H}" rx="10" fill="${SCENE_BG}"/>` +
    roadBody(m) +
    '</svg>'
  )
}

/**
 * 칸 전체 장면(넓은 칸) — 배경은 칸 끝까지, 길과 차는 칸 가운데에 둔다.
 * 글자와 버튼은 네 귀퉁이에 겹쳐 올린다.
 */
export function roadBand(m: RoadModel, w: number, h: number): string {
  const s = h / ROAD_H
  const dx = Math.round(w / 2 - VX * s)

  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" font-family="${FONT}">` +
    STYLE +
    // 하늘 띠를 두지 않는다 — 폭 어림이 칸과 조금만 어긋나도 띠가 중간에서 끊긴 자국으로 보였다.
    `<rect width="${w}" height="${h}" fill="${SCENE_BG}"/>` +
    `<g transform="translate(${dx},0) scale(${s.toFixed(4)})">${roadBody(m)}</g>` +
    '</svg>'
  )
}

/** 그림을 못 보는 독자를 위한 설명. */
export function roadAlt(m: RoadModel): string {
  if (m.isFree === true) return '도로 보기 — 수동 작업 중, 경로 없이 달린다'
  if (m.ticks.length === 0) return m.isMoving ? '도로 보기 — 자율주행 중, 단계 기록 전' : '도로 보기 — 대기, 출발 전'
  const now = dialNow(m.ticks)
  const cur = m.ticks[now]
  const ahead = m.ticks
    .slice(now + 1)
    .filter(t => t.key !== 'merge')
    .slice(0, AHEAD_MAX)
    .map(t => t.label)
  const where = cur ? `지금 ${cur.label}${cur.state === 'fail' ? ' 실패' : ''}` : '출발 전'
  const stop = m.isAlert ? (isHumanGate(cur) ? `, ${cur?.label ?? '승인'} 톨게이트 앞에서 정지` : ', 멈춤') : ''

  const redo = m.ticks.filter((t, i) => i !== now && t.state === 'warn').map(t => `${t.label} 다시 필요`)

  return [`도로 보기 — ${where}${stop}`, ...(ahead.length > 0 ? [`앞에 ${ahead.join(' · ')}`] : []), ...redo, '길 끝에 머지 톨게이트'].join(', ')
}
