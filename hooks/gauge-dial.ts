// devFSD 계기판의 단계 자료 — 눈금(단계)과 한도의 자료형, 지금 단계·색 판정. 순수 함수뿐이다(상태·엔진 호출 없음).
//   그림은 gauge-road.ts(전기차 모드)와 gauge-cluster.ts(내연기관 모드)가 그린다.

const MUTED = '#8A94A0' // 양쪽 테마에서 읽히는 중간 톤
const ALERT = '#E5534B'
// 단계 묶음의 색 — 정하는 단계는 파랑, 만드는 단계는 청록, 확인하는 단계는 초록. 한 번에 한 색만 쓴다.
const PHASE_COLORS = ['#4F95F0', '#2FB7A3', '#4CC38A'] as const
const PHASE_OF: Record<string, number> = {
  analyze: 0,
  specify: 0,
  clarify: 0,
  approve: 0,
  plan: 0,
  tasks: 0,
  implement: 1,
  review: 1,
  verify: 2,
  gate: 2,
  pr: 2,
}

export type DialTickState = 'done' | 'now' | 'todo' | 'skip' | 'fail' | 'warn'
/** 눈금 하나 — `key` 는 단계 묶음을 아는 이름일 때만 준다(없으면 자리 비율로 색을 정한다). */
export type DialTick = { label: string; state: DialTickState; key?: string }
export type DialLimit = { name: string; pct: number; reset: string }
export type DialModel = {
  /** 계기 아래 이름 — 도는 명령(앞의 `/` 없이) 또는 `대기`. */
  command: string
  ticks: readonly DialTick[]
  /** 내 차례·실패 — 바늘과 지나온 호를 빨강으로. */
  isAlert: boolean
  limits: readonly DialLimit[]
}

/** 바늘이 가리킬 눈금 — 지금·실패 단계, 없으면 다 끝났을 때 마지막, 아니면 -1(바늘은 처음 자리). */
export function dialNow(ticks: readonly DialTick[]): number {
  const live = ticks.findIndex(t => t.state === 'now' || t.state === 'fail')
  if (live >= 0) return live

  return ticks.length > 0 && ticks.every(t => t.state === 'done' || t.state === 'skip' || t.state === 'warn') ? ticks.length - 1 : -1
}

/** 단계의 색 — 내 차례·실패는 빨강, 아니면 그 단계가 속한 묶음의 색(모르는 단계는 자리 비율로 셋에 나눈다). */
export function dialHue(ticks: readonly DialTick[], now: number, isAlert: boolean): string {
  const tick = ticks[now]
  if (!tick) return MUTED
  if (isAlert || tick.state === 'fail') return ALERT
  const known = tick.key === undefined ? undefined : PHASE_OF[tick.key]
  const phase = known ?? Math.min(PHASE_COLORS.length - 1, Math.floor((now * PHASE_COLORS.length) / Math.max(1, ticks.length)))

  return PHASE_COLORS[phase] ?? PHASE_COLORS[0]
}
