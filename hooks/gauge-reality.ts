// devFSD 계기판 — 리얼리티 모드. 차 바로 뒤 낮은 시점에서 본 다리 위 도로(하늘 · 바다 · 다리 탑 · 가드레일 · 주변 차)와 파란 경로 띠.
//   도로 보기(gauge-road.ts)와 같은 모델을 읽는다: 경로 띠 = devFSD 가 갈 길 · 띠 위의 점 = 남은 단계 · 톨게이트 = 사람이 서는 곳(승인 · 머지).
//   빨강은 사람 차례·실패에만 쓴다. 수동 작업은 경로 없이 달린다. 순수 함수뿐이다(상태·엔진 호출 없음).
//   그림 안에는 시각처럼 자주 바뀌는 값을 넣지 않는다 — 그림 문자열이 바뀌면 애니메이션이 처음부터 다시 돈다.
//   장면은 높이 190 의 논리 좌표로 그리고, 폭은 칸 비율에 맞춰 늘린다(하늘·바다·갓길이 칸 끝까지 이어진다).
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
  '@media (prefers-reduced-motion:reduce){.rz,.rbob,.rblink,.rglow{animation:none}}' +
  '</style>'

/** 뒤에서 본 차 — (x, y) 가 차 아래 가운데. `brake` 면 미등이 밝은 빨강으로 깜빡인다. */
function car(x: number, y: number, s: number, body: string, brake = false, dim = false): string {
  const lamp = brake ? '#FF3B30' : '#A8322B'
  const blink = brake ? ' class="rblink"' : ''

  return (
    `<g transform="translate(${x},${y}) scale(${s})"${dim ? ' opacity=".55"' : ''}>` +
    '<ellipse cx="0" cy="3" rx="30" ry="5" fill="#000" opacity=".35"/>' +
    `<path d="M-26 0 Q-27 -14 -19 -18 L-13 -27 Q-10 -31 -5 -31 L5 -31 Q10 -31 13 -27 L19 -18 Q27 -14 26 0 Z" fill="${body}"/>` +
    '<path d="M-11 -20 L-8 -27 L8 -27 L11 -20 Z" fill="#1B2330" opacity=".9"/>' +
    `<rect x="-23" y="-13" width="12" height="4" rx="1.5" fill="${lamp}"${blink}/><rect x="11" y="-13" width="12" height="4" rx="1.5" fill="${lamp}"${blink}/>` +
    '<rect x="-24" y="-3" width="9" height="5" rx="1.5" fill="#10151C"/><rect x="15" y="-3" width="9" height="5" rx="1.5" fill="#10151C"/>' +
    '</g>'
  )
}

/** 하늘 · 구름 · 바다 · 다리 탑과 케이블 · 도로면 · 갓길 · 가드레일 · 중앙선 — 상태와 무관한 배경. */
function backdrop(lw: number, vx: number): string {
  const edge = 235 // 도로 아래 끝의 반폭
  return (
    '<defs>' +
    '<linearGradient id="rs" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0A2A5C"/><stop offset=".55" stop-color="#5B9BD5"/><stop offset="1" stop-color="#CFE3F3"/></linearGradient>' +
    '<linearGradient id="rw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3F7FB0"/><stop offset="1" stop-color="#1C4A73"/></linearGradient>' +
    '<linearGradient id="rr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6B7480"/><stop offset="1" stop-color="#2A3038"/></linearGradient>' +
    '</defs>' +
    `<rect width="${lw}" height="${VY + 4}" fill="url(#rs)"/>` +
    `<g fill="#FFFFFF" opacity=".7"><ellipse cx="${vx + 190}" cy="30" rx="50" ry="8"/><ellipse cx="${vx + 230}" cy="24" rx="30" ry="6"/><ellipse cx="${vx - 240}" cy="38" rx="44" ry="7"/></g>` +
    `<rect y="${VY}" width="${lw}" height="${LH - VY}" fill="url(#rw)"/>` +
    `<g stroke="#B5423A" stroke-width="3" fill="none"><path d="M${vx - 70} ${VY} L${vx - 70} 14 M${vx - 56} ${VY} L${vx - 56} 14 M${vx - 72} 30 L${vx - 54} 30 M${vx - 72} 48 L${vx - 54} 48"/>` +
    `<path d="M${vx + 56} ${VY} L${vx + 56} 14 M${vx + 70} ${VY} L${vx + 70} 14 M${vx + 54} 30 L${vx + 72} 30 M${vx + 54} 48 L${vx + 72} 48"/></g>` +
    `<g stroke="#9A3A33" stroke-width=".8" fill="none" opacity=".85"><path d="M${vx - 63} 14 Q${vx} 52 ${vx + 63} 14"/><path d="M${vx - 63} 14 L${vx - 200} ${VY} M${vx + 63} 14 L${vx + 200} ${VY}"/></g>` +
    `<path d="M${vx - 4} ${VY} L${vx + 4} ${VY} L${vx + edge} ${LH} L${vx - edge} ${LH} Z" fill="url(#rr)"/>` +
    `<path d="M${vx - 6} ${VY} L${vx - edge} ${LH} L0 ${LH} L0 ${VY + 14} Z" fill="#46505C"/><path d="M${vx + 6} ${VY} L${vx + edge} ${LH} L${lw} ${LH} L${lw} ${VY + 14} Z" fill="#46505C"/>` +
    `<path d="M${vx - 5} ${VY} L${vx - edge + 3} ${LH}" stroke="#C0453D" stroke-width="3"/><path d="M${vx + 5} ${VY} L${vx + edge - 3} ${LH}" stroke="#C0453D" stroke-width="3"/>` +
    `<path d="M${vx - 3} ${VY} L${vx - 190} ${LH}" stroke="#E8C14A" stroke-width="1.2" opacity=".8"/>`
  )
}

/** 다가오는 차선 점선과 가드레일 기둥 — 앞으로 달리는 느낌. */
function driving(vx: number): string {
  // 좌표는 소실점 기준 — 묶음을 소실점으로 옮겨 두면 scale 이 늘 소실점에서 커진다.
  const at = (dx: number, y: number, w: number, h: number, fill: string, delay: number) =>
    `<rect class="rz" style="animation-delay:-${delay}s" x="${dx - w / 2}" y="${y - VY}" width="${w}" height="${h}" rx="1.5" fill="${fill}"/>`
  const lanes = [-125, 125].map((dx, i) => [0, 0.37, 0.74].map(d => at(dx, LH - 26, 5, 22, INK, d + i * 0.18)).join('')).join('')
  const posts = [-252, 252].map(dx => [0, 0.27, 0.54, 0.81].map(d => at(dx, LH - 60, 5, 56, '#8C2F2A', d)).join('')).join('')

  return `<g transform="translate(${vx},${VY})">${lanes}${posts}</g>`
}

/** 주변 차 — 분위기용(상태와 무관). */
const traffic = (vx: number) =>
  car(vx + 4, VY + 40, 0.28, '#D9DEE5') + car(vx - 78, VY + 62, 0.5, '#E9EDF2') + car(vx - 120, VY + 88, 0.78, '#C9CFD8') + car(vx + 92, VY + 74, 0.62, '#2B323B')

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
  const tip = 3 + 31 * Math.max(0, k)
  const fill = isRed ? RED : 'url(#rp)'
  const grad = isRed
    ? ''
    : `<defs><linearGradient id="rp" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="${BLUE}" stop-opacity=".95"/><stop offset="1" stop-color="${BLUE_FAR}" stop-opacity=".35"/></linearGradient></defs>`

  return (
    grad +
    `<g${isMoving && !isRed ? ' class="rglow"' : ''}><path d="M${vx - 34} ${LH - 38} L${vx - tip} ${endY} L${vx + tip} ${endY} L${vx + 34} ${LH - 38} Z" fill="${fill}"${isRed ? ' fill-opacity=".45"' : ''}/>` +
    `<path d="M${vx - 34} ${LH - 38} L${vx - tip} ${endY} M${vx + 34} ${LH - 38} L${vx + tip} ${endY}" stroke="${isRed ? '#FF8A7E' : '#BFE4FF'}" stroke-width="1.3" opacity=".9"/></g>`
  )
}

function body(m: RoadModel, lw: number): string {
  const vx = lw / 2
  const back = backdrop(lw, vx)
  const isIdle = m.ticks.length === 0 && m.isFree !== true
  if (isIdle) return back + traffic(vx) + car(vx, LH - 8, 1.2, '#C7D0DA', false, true)

  const ego = (brake: boolean) => (m.isMoving ? `<g class="rbob">${car(vx, LH - 8, 1.2, '#EEF1F5')}</g>` : car(vx, LH - 8, 1.2, '#EEF1F5', brake))
  if (m.isFree === true) return back + (m.isMoving ? driving(vx) : '') + traffic(vx) + ego(false)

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

  return back + far + (m.isMoving ? driving(vx) : '') + road + traffic(vx) + scene + halt + back2 + ego(m.isAlert)
}

const FONT = "-apple-system, 'Apple SD Gothic Neo', 'Malgun Gothic', sans-serif"

const SCRIM = '#06101C'
const SCRIM_REACH = 0.45 // 양옆에서 가운데 쪽으로 덮는 폭의 비율 — 다리와 차는 남긴다

/** 글자 바탕 — 칸 전체 장면은 네 귀퉁이에 글자가 얹힌다. 밝은 하늘·구름 위에서도 읽히게 양옆을 어둡게 하고 가운데로 갈수록 지운다. */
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
function svgOf(m: RoadModel, w: number, h: number, isBand: boolean): string {
  const lw = Math.max(480, Math.round((w * LH) / h))
  // 너무 좁은 칸이면 가운데를 오려 보인다(도로와 차가 늘 보이게).
  const view = Math.round((w * LH) / h) < 480 ? `${Math.round((lw - (w * LH) / h) / 2)} 0 ${Math.round((w * LH) / h)} ${LH}` : `0 0 ${lw} ${LH}`

  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${view}" preserveAspectRatio="xMidYMid slice" font-family="${FONT}">` +
    STYLE +
    (isBand ? '<g>' : `<clipPath id="rclip"><rect width="${lw}" height="${LH}" rx="22"/></clipPath><g clip-path="url(#rclip)">`) +
    body(m, lw) +
    (isBand ? scrim(lw) : '') +
    '</g></svg>'
  )
}

/** 작은 그림(좁은 칸) — 300×96, 둥근 모서리. */
export function realitySvg(m: RoadModel): string {
  return svgOf(m, REAL_W, REAL_H, false)
}

/** 칸 전체 장면(넓은 칸) — 하늘·바다·갓길은 칸 끝까지, 도로와 차는 가운데. 글자와 버튼은 네 귀퉁이에 겹쳐 올린다. */
export function realityBand(m: RoadModel, w: number, h: number): string {
  return svgOf(m, w, h, true)
}

/** 그림을 못 보는 독자를 위한 설명 — 도로 보기와 같은 내용. */
export function realityAlt(m: RoadModel): string {
  return roadAlt(m).replace(/^도로 보기/, '리얼리티 보기')
}
