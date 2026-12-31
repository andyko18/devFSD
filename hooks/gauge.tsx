// devFSD 계기판 — 입력창 바로 위 띠. 자료 수집(progress-pane.tsx)이 채운 상태를 읽어 그리기만 한다(차단·수정 없음).
//   그림을 그리는 화면(데스크톱 앱 등): 어두운 장면 하나 — 넓으면 그림을 칸에 깔고 글자·버튼을 겹치고, 좁으면 세로로 쌓는다. 모드 둘을 버튼으로 바꾼다:
//     전기차 모드(기본) = 리얼리티 장면(gauge-reality.ts — 날마다 바뀌는 배경(gauge-scenes.ts)의 길을 차 뒤 조금 높은 시점에서 · 파란 경로 띠 · 남은 단계 · 톨게이트) · 내연기관 모드 = 계기반(gauge-cluster.ts). 한도는 모두 글자.
//   터미널: 그림 요소가 없어 글자 세 줄로 그린다(상태+버튼 · 단계 점 · 모델·한도·비용).
import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Board, CmdBoard, CmdStep, GaugeMode, GaugeScene, GaugeView, Main, StageMark, Usage } from '../types'
import { DEFAULT_MAIN, DEFAULT_TURN, DEFAULT_USAGE, fmtDuration, fmtResetIn, fmtUsd, limitLabel, prettyModel } from './core'
import type { DialModel, DialTick, DialTickState } from './gauge-dial'
import { activeJobs, workJobs } from './bg-tasks'
import { CLUSTER_H, CLUSTER_W, clusterAlt, clusterBand, clusterSvg } from './gauge-cluster'
import { SCENE_BG } from './gauge-road'
import { phaseAt, REAL_H, REAL_W, realityAlt, realityBand, realitySvg } from './gauge-reality'
import { SCENE_LABEL, sceneAt, sceneSettingOf, sceneWordOf } from './gauge-scenes'
import { HELP_SECTIONS } from './gauge-help'
import { DIRECT_LANE, isGoverned } from './progress-pane'

const HELP_PANE = 'devfsd-help'
const HELP_TITLE = 'devFSD 도움말'
const CONSOLE_PANE = 'devfsd-console'
const CONSOLE_TITLE = 'devFSD 관제판'
const COMMAND = 'devfsd-gauge'
const USAGE = '켜기 /devfsd-gauge on · 끄기 /devfsd-gauge off · 배경 /devfsd-gauge scene 자동|해안|숲|들판|사막 · 모드는 계기판의 버튼으로 바꾼다'
const MODE_KEY = 'gaugeMode' // $.store — 세션을 넘겨 기억한다
const SCENE_KEY = 'gaugeScene' // $.store — 배경 고정 설정(없으면 날마다 바뀜)
const WHEEL_PX = 28

/** 핸들 그림 — `spin` 이면 좌우로 돈다(자율주행). 동작 줄이기 설정이면 멈춘다. */
export function wheelSvg(color: string, spin: boolean): string {
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="-14 -14 28 28">` +
    (spin ? '<style>@keyframes s{0%,100%{transform:rotate(-24deg)}50%{transform:rotate(24deg)}}.w{animation:s 2.4s ease-in-out infinite}@media (prefers-reduced-motion:reduce){.w{animation:none}}</style>' : '') +
    `<g${spin ? ' class="w"' : ''}><circle r="11" fill="none" stroke="${color}" stroke-width="2.6"/><path d="M-10 0 H10 M0 0 V10" stroke="${color}" stroke-width="2.2"/><circle r="2.8" fill="${color}"/></g></svg>`
  )
}

const MODE_SHORT: Record<GaugeMode, string> = { ev: '⚡ 전기차', ice: '⛽ 내연기관' }
const MODES: readonly GaugeMode[] = ['ev', 'ice']
// 칸 전체 장면 — 이만큼 넓으면 장면을 칸에 깔고 글자·버튼을 겹쳐 올린다. 좁으면 글자 아래 작은 그림.
const WIDE_MIN = 60 // 이 폭부터 장면을 칸에 깔고 그림을 가운데 둔다 — 장면 높이는 고정이라 칸 높이 어림에 기대지 않는다
// 좁은 칸에서 칸 높이가 이만큼(줄)은 돼야 그림을 넣는다 — 모자라면 그림 없이 글자와 버튼만.
const PICTURE_MIN_ROWS = 15
const SMALL_PICTURE_H = 96
const BAND_PX = 150
// 어두운 장면 위 글자색 — 앱 테마와 무관하게 읽혀야 한다.
const ON = { ink: '#EEF2F6', soft: '#C7D0DA', dim: '#8B96A5', run: '#4CC38A', alert: '#FF6B5E', hold: '#E0A030', done: '#5EA2FF', ev: '#8FC0FF', ice: '#FFB27A' }

// 리얼리티 넓은 칸 — 글자가 밝은 그림 위에 얹혀 흐린 두 색을 한 단계씩 올린다(바탕은 gauge-reality.ts 의 scrim).
const ON_PICTURE = { dim: '#E2E8F0', soft: '#FFFFFF' }

/** 장면 위 상태 글자색. */
export function sceneTint(note: TurnNote): string {
  if (note.tone === 'free') return ON.done
  if (note.tone === 'run') return note.text.includes('재검증') ? ON.hold : ON.run
  if (note.tone === 'me' || note.tone === 'bad') return ON.alert
  if (note.tone === 'hold') return ON.hold

  return note.text.startsWith('완료') ? ON.done : ON.dim
}

/** 큰 글자 아래 안내 한 줄 — 지금 무엇을 하면 되는가. */
export function guideOf(note: TurnNote, ticks: readonly DialTick[], agents: number, cost: number | null): string {
  const now = ticks.findIndex(t => t.state === 'now' || t.state === 'fail')
  const next = now >= 0 ? ticks[now + 1]?.label : undefined
  if (note.tone === 'run') {
    if (note.text.includes('재검증')) return '검증 결과가 낡았다 — 다시 돌린다'

    return [next ? `다음 ${next}` : undefined, agents > 0 ? `에이전트 ${agents}` : undefined, cost !== null ? fmtUsd(cost) : undefined].filter(Boolean).join(' · ')
  }
  if (note.tone === 'me') return note.text.includes('승인') ? '명세를 읽고 "승인"이라고 답한다' : '질문에 답한다 — 모르겠으면 "추천대로"'
  if (note.tone === 'bad') return '대화창의 설명을 읽는다 — 모르겠으면 "어떻게 하면 돼?"'
  if (note.text === HALT_TEXT.limit) return '한도가 풀린 뒤 "이어서 해줘" 라고 말한다'
  if (note.text === HALT_TEXT.error) return '"이어서 해줘" 라고 말한다 — 또 멈추면 대화창의 오류를 읽는다'
  if (note.tone === 'hold') return note.text.includes('재검증') ? '검증 결과가 낡았다 — 다시 돌린다' : '대화창에 질문이 있으면 답한다'

  return note.text.startsWith('완료') ? 'PR 을 읽고 직접 병합한다' : '/start "만들 것" 으로 출발'
}

/** 저장된 값 → 모드. 모르는 값·없음은 기본(전기차). */
export function modeOf(stored: unknown): GaugeMode {
  return stored === 'ice' ? 'ice' : 'ev' // 옛 `real`(리얼리티 모드)은 전기차가 됐다 — 전기차 화면이 곧 리얼리티 장면이다
}
// 강조색 하나 — 이름 · 지금 단계 · 버튼 기호에만 쓴다. 초록은 '달리는 중' 상태 점의 뜻이라 이름에는 쓰지 않는다.
const ACCENT = 'suggestion'
const COMMENT_GUIDE = '화면에 댓글을 남기고 보낸다 — 다 봤으면 "끝"'
const BAR_WIDTH = 5
const HOT_PCT = 80 // 이 아래로는 막대에 색을 쓰지 않는다 — 평소엔 무채색
const LIMITS_SHOWN = 2
// 글자 한 칸의 픽셀 폭 어림(좁게 잡는다) — 띠가 계기 그림보다 좁을 때 그림을 줄이는 데만 쓴다.
const CELL_PX = 7
// 칸 전체 장면은 칸 폭에 닿아야 오른쪽 계기가 제자리에 온다 — 7 로 어림하면 장면이 칸의 79% 만 채웠다(데스크톱 실측 한 칸 약 8.8).
//   좁은 칸의 작은 그림은 잘리지 않는 것이 먼저라 CELL_PX 를 그대로 쓴다.
const SCENE_CELL_PX = 8.7
// 보안·통합·성능·데모는 계기판에서 한 점(게이트)으로 묶는다 — 상세는 관제판이 보여 준다.
const GATE_KEYS: readonly string[] = ['security', 'integration', 'performance', 'demo']
// 승인은 기록에 단계로 남지 않는다 — 이 단계 바로 뒤에 끼워 앞뒤 단계로 상태를 추정한다.
const APPROVAL_AFTER: readonly string[] = ['clarify', 'specify']

const board = atom({ plugin: 'devfsd', key: 'board' } as const, { running: [], recent: [] } as Board, { shape: 'board-4' })
const nowTick = atom({ plugin: 'devfsd', key: 'now' } as const, 0, { shape: 'now-1' })
const main = atom({ plugin: 'devfsd', key: 'main' } as const, DEFAULT_MAIN)
const usage = atom({ plugin: 'devfsd', key: 'usage' } as const, DEFAULT_USAGE)
const turn = atom({ plugin: 'devfsd', key: 'turn' } as const, DEFAULT_TURN)
const DEFAULT_GAUGE: GaugeView = { isGoverned: false, isHidden: false }
// Change the tag when the value's fields change: it declines what an earlier version stored.
const gaugeView = atom({ plugin: 'devfsd', key: 'gauge' } as const, DEFAULT_GAUGE, { shape: 'gauge-1' })

export type StopState = 'done' | 'now' | 'todo' | 'skip' | 'fail' | 'warn'
export type Stop = { key: string; label: string; state: StopState }
// hold: 명령은 진행 중인데 지금은 멈춰 있다(질문을 기다릴 수 있다) — 계기는 그대로 두되 빨강은 켜지 않는다.
// run: devFSD 작업이 도는 중(자율주행) · free: devFSD 작업이 아닌 일을 AI 가 하는 중(수동 작업).
export type TurnTone = 'idle' | 'run' | 'free' | 'hold' | 'me' | 'bad'
export type TurnNote = { tone: TurnTone; text: string }

const STATE_OF: Record<StageMark['mark'], StopState> = {
  '✓': 'done',
  '–': 'skip',
  '✗': 'fail',
  // `!` 는 검증 STALE·PARTIAL 이다 — 실패가 아니라 코드가 바뀌어 다시 돌려야 한다는 뜻(관제판은 호박색). 따로 둔다:
  //   `지금` 으로 읽으면 바늘이 다른 단계로 갈 때 `지남` 으로 덮여 통과처럼 보였다.
  '!': 'warn',
  '●': 'now',
  '○': 'todo',
}

/** 묶인 단계들의 상태 하나 — 실패 > 진행 > 남음 > 완료 > 생략 순으로 센 쪽이 이긴다. */
function mergedState(states: readonly StopState[]): StopState {
  for (const s of ['fail', 'now', 'todo', 'done'] as const) {
    if (states.includes(s)) return s === 'todo' && states.includes('done') ? 'now' : s
  }

  return 'skip'
}

/**
 * 승인 점의 상태 — 뒤 단계가 시작됐으면 지남, 앞 단계가 끝났으면 지금, 아니면 남음.
 * 기본 경로(`/basic`)는 명세 단계가 승인까지 품는다 — `/basic 시작`(●)은 spec 을 쓰고 승인을 기다리는 동안이고
 * `/approve 완료`(✓)가 곧 승인이다. 그래서 명세가 끝났으면 승인도 지났다(구현 기록은 구현이 끝나야 남아, 그 사이를 승인 대기로 읽었다).
 */
function approvalState(before: Stop, after: readonly Stop[], isBasic: boolean): StopState {
  if (after.some(s => s.state === 'done' || s.state === 'now' || s.state === 'fail' || s.state === 'warn')) return 'done'
  if (isBasic) return before.state === 'done' ? 'done' : before.state === 'now' ? 'now' : 'todo'

  return before.state === 'done' ? 'now' : 'todo'
}

/** 자료 수집이 만든 단계 막대 → 계기판의 점 줄(게이트 묶음 · 승인 추가 — 끝은 관제판처럼 PR). 단계가 없으면 빈 배열. */
export function stopsOf(stages: readonly StageMark[] | undefined): Stop[] {
  if (!stages || stages.length === 0) return []
  const plain: Stop[] = []
  const gateStates: StopState[] = []
  for (const s of stages) {
    const state = STATE_OF[s.mark]
    if (GATE_KEYS.includes(s.key)) {
      if (gateStates.length === 0) plain.push({ key: 'gate', label: '게이트', state: 'todo' })
      gateStates.push(state)
    } else {
      plain.push({ key: s.key, label: s.label, state })
    }
  }
  const merged = plain.map(s => (s.key === 'gate' ? { ...s, state: mergedState(gateStates) } : s))
  const at = merged.reduce((found, s, i) => (APPROVAL_AFTER.includes(s.key) ? i : found), -1)
  const isBasic = stages.some(s => s.key === 'review')   // 리뷰 단계는 기본 경로에만 있다(progress-pane BASIC_STAGES)
  const before = merged[at]
  const withApproval =
    before === undefined
      ? merged
      : [
          ...merged.slice(0, at + 1),
          { key: 'approve', label: '승인', state: stages.some(s => s.isApproved) ? ('done' as const) : approvalState(before, merged.slice(at + 1), isBasic) },
          ...merged.slice(at + 1),
        ]

  // 앞 단계가 끝난 직후의 "다음 단계"는 기록이 아직 없어 표식이 ○ 이고 지금(isCurrent) 표시만 켜져 있다 — 관제판은 ▶ 로 그리는 그 단계를
  //   계기판도 지금으로 읽는다. 단 이미 진행·실패인 점(승인 대기 포함)이 있으면 그것이 지금이다 — 점 둘이 지금이 되지 않게.
  const currentKey = stages.find(s => s.isCurrent)?.key
  const current = currentKey !== undefined && GATE_KEYS.includes(currentKey) ? 'gate' : currentKey
  const isInFlight = withApproval.some(s => s.state === 'now' || s.state === 'fail')
  return isInFlight ? withApproval : withApproval.map(s => (s.key === current && s.state === 'todo' ? { ...s, state: 'now' as const } : s))
}

/** `20261116-plan-reflect` → `plan-reflect` — 날짜 접두는 사람에게 소음이다. */
export function shortFid(fid: string): string {
  return fid.replace(/^\d{8}-/, '')
}

/**
 * 상태 줄 알림 — 지금 누구 차례인가. 빨강(me·bad)은 이 세션에서 실제로 움직인 lifecycle 작업에만 낸다:
 * 단계가 없는 작업(직접 수정 기록)이나 이 세션이 건드리지 않은 지난 작업은 `대기` 다 — 새 세션마다 경보가 켜지면 무시하게 된다.
 */
/** 상태 이름의 색 — 진행 중 초록 · 내 차례와 실패 빨강 · 일시 멈춤 호박 · 완료 파랑 · 대기는 색 없이 흐리게. */
export function noteTint(note: TurnNote): string | undefined {
  if (note.tone === 'free') return ACCENT
  if (note.tone === 'run') return note.text.includes('재검증') ? 'warning' : 'success'
  if (note.tone === 'me' || note.tone === 'bad') return 'error'
  if (note.tone === 'hold') return 'warning'

  return note.text.startsWith('완료') ? ACCENT : undefined
}

const HALT_TEXT = { limit: '한도로 멈춤', error: '오류로 멈춤' } as const

/** 메인 턴이 한도·오류로 끝나 멈춰 있는가 — 두 화면이 함께 쓴다. 남은 백그라운드 작업이 있어도 멈춘 것이다. */
export function haltOf(b: Board, isRunning: boolean): Board['halt'] {
  return isRunning || b.working === true ? undefined : b.halt
}

/** 활성 기록이 지금 하던 일이 아니다(끝났거나 지난 작업 · 수동 작업) — 멈춤·댓글 대기 화면이 그 이름을 지금 작업으로 적지 않게 한다. */
export function isOldRecord(b: Board): boolean {
  return b.verify === '완료' || b.isPast === true || b.isUntouched === true || b.isStalled === true || b.isManual === true
}

/**
 * 지금 누구 차례인가 — 계기판과 관제판이 함께 쓰는 유일한 판정이다. 한도·오류로 멈췄으면 그 말을 먼저 한다.
 * 사용자를 기다리기만 하는 명령(화면 댓글 대기)뿐이면 사용자 차례다. 오래 조용한 명령(켜 둔 서버)뿐이면 도는 작업이 없을 때의 판정에 건수만 붙인다.
 */
export function turnOf(b: Board, isRunning: boolean, stops: readonly Stop[]): TurnNote {
  const halt = haltOf(b, isRunning)
  if (halt) return { tone: 'hold', text: HALT_TEXT[halt] }
  const active = activeJobs(b.running)
  const note = judge({ ...b, running: active }, isRunning, stops)
  if (isRunning || b.working === true || note.tone === 'run' || note.tone === 'free') return note
  const left = workJobs(b.running).length
  const isWait = active.length === 0 && left < b.running.length && note.tone !== 'me' && note.tone !== 'bad'
  const text = isWait ? '답변 대기' : note.text

  return { tone: isWait ? 'me' : note.tone, text: left > 0 ? `${text} · 백그라운드 ${left}건` : text }
}

function judge(b: Board, isRunning: boolean, stops: readonly Stop[]): TurnNote {
  const isBusy = isRunning || b.working === true || b.running.length > 0
  // 초기화(/init-project)는 작업(FID) 없이도 돈다. 진행 중인 단계가 있으면 멈춰 있어도(질문을 기다리는 동안) 계기를 남기되,
  //   빨강은 켜지 않는다 — 중단된 초기화의 표시 파일이 남은 저장소에서 새 세션마다 경보가 뜨지 않게.
  const flowCur = b.cmd && (!b.fid || b.cmd.kind === 'init') ? b.cmd.steps.find(st => st.mark === 'cur') : undefined
  if (flowCur) return isBusy ? { tone: 'run', text: '자율주행 중' } : { tone: 'hold', text: '일시 멈춤' }
  // devFSD 작업이 아닌 일 — 작업이 없거나, 지난 작업·끝난 작업·단계 없는 직접 수정 기록일 뿐인데 AI 가 일하고 있다.
  //   종전에는 `대기`(또는 끝난 작업의 `진행 중`)로 보여 지금 일하는 중인지 알 수 없었다.
  // 이번 턴이 devFSD 쪽이라고 기록돼 있으면(skill 호출 · 멈춘 작업 이어 가기) 작업 기록이 아직 없거나(단계 0개) 앞 작업이 끝나 있어도 자율주행이다 —
  //   `/start` 직후 첫 기록이 남기 전에 수동으로 보이던 것. 반대로 사용자가 새 일을 시키고 skill 을 안 불렀으면(isManual) 남아 있는 작업 기록과 무관하게 수동이다.
  // 작업이 끝났고(/lifecycle DONE) AI 본체는 쉬는데 띄워 둔 백그라운드 작업(데모·확인용 로컬 서버 등)만 남았다 — 끝났다고 말한다.
  //   종전에는 백그라운드 작업도 "일하는 중"으로 세어, 꺼지지 않는 서버가 있으면 완료된 작업이 계속 자율주행 중으로 보였다(20261218 하류 실주행).
  const isMainBusy = isRunning || b.working === true
  //   일괄 중이면 끝난 것은 FR 하나(또는 앞 작업)뿐이다 — 도는 에이전트가 다음 FR 을 하고 있다(20261222).
  //   에이전트는 켜 둔 서버가 아니라 일하는 중이다 — 하나라도 돌면 끝났다고 말하지 않는다(20261231).
  const isAgentBusy = b.running.some(j => j.kind === 'agent')
  if (!isMainBusy && !isAgentBusy && b.running.length > 0 && b.fid && !b.isPast && b.verify === '완료' && b.batchAt === undefined) {
    return { tone: 'idle', text: '완료' } // 건수는 turnOf 가 붙인다
  }
  // 직접 고치고 검증만 남긴 기록은 devFSD 흐름이 아니다 — 그 기록을 남긴 것만으로 자율주행이 되지 않는다(시작 명령·단계 skill·일괄이면 예외).
  const isDirect = b.lane === DIRECT_LANE && stops.length === 0 && b.starting === undefined && b.stage === undefined && b.batchAt === undefined
  if (isBusy && (b.isManual === true || isDirect)) return { tone: 'free', text: '수동 작업 중' }
  if (isBusy && b.isManual === false && !b.isPast && !b.isUntouched) {
    const isStaleRun = b.fid !== undefined && b.verify !== undefined && /STALE|PARTIAL/.test(b.verify)

    return { tone: 'run', text: isStaleRun ? '자율주행 중 · 재검증 필요' : '자율주행 중' }
  }
  if (isBusy && (!b.fid || b.isPast || b.isStalled || b.isUntouched || b.verify === '완료' || stops.length === 0)) return { tone: 'free', text: '수동 작업 중' }
  if (!b.fid || b.isPast || b.isStalled || b.isUntouched) return { tone: 'idle', text: b.verify === '완료' ? '완료' : '대기' }
  const isStale = b.verify !== undefined && /STALE|PARTIAL/.test(b.verify)
  if (isBusy) return { tone: 'run', text: isStale ? '자율주행 중 · 재검증 필요' : '자율주행 중' }
  const isLive = stops.length > 0 && b.activityAt !== undefined
  if (!isLive) return { tone: 'idle', text: b.verify === '완료' ? '완료' : '대기' }
  const failed = stops.find(s => s.state === 'fail')
  if (failed) return { tone: 'bad', text: `${failed.label} 실패` }
  if (b.verify !== undefined && /FAIL/.test(b.verify)) return { tone: 'bad', text: '검증 실패' }
  if (isStale) return { tone: 'hold', text: '재검증 필요' }
  if (b.verify === '완료') return { tone: 'idle', text: '완료' }
  const isApproval = stops.some(s => s.key === 'approve' && s.state === 'now')

  return { tone: 'me', text: isApproval ? '승인 대기' : '답변 대기' }
}

/**
 * `five_hour 53% (1시간 54분 뒤 초기화)` → `5h ■■■□□ 53% · 1h54m` 의 조각들.
 * 칸은 꽉 찬 것과 빈 것 두 글자뿐이다 — 부분 블록(▌)과 음영(░)은 앱 글꼴에서 칸 크기가 서로 달라 막대가 울퉁불퉁해진다.
 */
export function limitParts(l: Usage['limits'][number], now: number): { label: string; on: string; off: string; tail: string; isHot: boolean } {
  const filled = Math.max(0, Math.min(BAR_WIDTH, Math.round((l.pct * BAR_WIDTH) / 100)))
  const resetIn = fmtResetIn(l.resetsAt, now)

  return {
    label: limitLabel(l.kind),
    on: '■'.repeat(filled),
    off: '□'.repeat(BAR_WIDTH - filled),
    tail: `${Math.round(l.pct)}%${resetIn ? ` · ${resetIn}` : ''}`,
    isHot: l.pct >= HOT_PCT,
  }
}

const CMD_NAMES: Record<CmdBoard['kind'], string> = {
  init: 'init-project',
  foundation: 'start-foundation',
  batch: 'start-all',
  start: 'start',
  maintain: 'maintain',
  quick: 'quick-fix',
}
const TICK_OF_STEP: Record<CmdStep['mark'], DialTickState> = { done: 'done', cur: 'now', todo: 'todo', skip: 'skip', fail: 'fail', warn: 'now' }
const TICK_OF_STOP: Record<StopState, DialTickState> = { done: 'done', now: 'now', todo: 'todo', skip: 'skip', fail: 'fail', warn: 'warn' }

/** 지금 도는 명령의 이름(`/` 없이) — 판정할 수 없으면 undefined. */
export function commandOf(b: Board): string | undefined {
  return b.cmd ? CMD_NAMES[b.cmd.kind] : undefined
}

// 자기 흐름(STEP 줄)을 주는 명령 — board-mode.sh 가 STEP 을 내는 셋뿐이다. 나머지(start·maintain·foundation)는 작업의 단계 점을 쓴다.
const OWN_FLOW: readonly CmdBoard['kind'][] = ['init', 'batch', 'quick']

/**
 * 둥근 계기에 넘길 값 — 눈금은 **지금 도는 명령의 단계**다: 자기 흐름을 주는 명령(초기화·일괄·몇 줄 수정)은 그것을, 아니면 이 작업의 단계 점을 쓴다.
 * 대기일 때는 눈금 없이 빈 호만 그린다.
 */
/**
 * 바늘은 관제판과 같은 단계를 가리킨다 — 관제판이 ▶ 로 그리는 지금(isCurrent) 단계. 지금 단계가 눈금에 없으면 그대로 둔다.
 * 예외: `승인 대기` 로 멈춰 있으면 맞추지 않는다(dialModelOf) — 승인 점이 지금이고 차는 승인 톨게이트 앞에 선다.
 */
export function alignCurrent(ticks: readonly DialTick[], stages: readonly StageMark[] | undefined): DialTick[] {
  const key = stages?.find(s => s.isCurrent)?.key
  const target = key !== undefined && GATE_KEYS.includes(key) ? 'gate' : key
  const at = target === undefined ? -1 : ticks.findIndex(t => t.key === target)
  if (at < 0) return [...ticks]

  return ticks.map((t, i) => (i === at ? { ...t, state: t.state === 'fail' ? 'fail' : 'now' } : t.state === 'now' ? { ...t, state: 'done' } : t))
}

export function dialModelOf(b: Board, stops: readonly Stop[], note: TurnNote, limits: Usage['limits'], now: number): DialModel {
  const steps = b.cmd && OWN_FLOW.includes(b.cmd.kind) ? b.cmd.steps : []
  const isIdle = note.tone === 'idle' || note.tone === 'free' // 일반 작업에는 단계 눈금이 없다
  const ticks: DialTick[] = isIdle
    ? []
    : steps.length > 0
      ? steps.map(st => ({ label: st.label, state: TICK_OF_STEP[st.mark] }))
      : note.text.startsWith('승인 대기')
        ? stops.map(st => ({ label: st.label, state: TICK_OF_STOP[st.state], key: st.key }))
        : alignCurrent(
            stops.map(st => ({ label: st.label, state: TICK_OF_STOP[st.state], key: st.key })),
            b.stages,
          )

  return {
    command: isIdle ? (note.text.startsWith('완료') ? '완료' : '대기') : (commandOf(b) ?? 'devFSD'),
    ticks,
    isAlert: note.tone === 'me' || note.tone === 'bad',
    limits: limits.slice(0, LIMITS_SHOWN).map(l => {
      const reset = fmtResetIn(l.resetsAt, now)

      return { name: `Claude ${limitLabel(l.kind)}`, pct: l.pct, reset: reset ? `${reset} 뒤 초기화` : '' }
    }),
  }
}

type PaneArgs = { id: string; title: string; columns?: number; rows?: number }

/** 버튼 하나로 여닫는다 — 창이 떠 있으면 닫고, 없으면 연다(도움말·관제판 공통). 창이 안 열리는 환경이어도 계기판은 그대로 둔다. */
export async function togglePane($: EngineInterface, args: PaneArgs): Promise<void> {
  try {
    const isUp = (await $.ui.panes()).some(p => p.id === args.id)
    if (isUp) await $.ui.close({ id: args.id })
    else await $.ui.open(args)
  } catch {
    // 보이는 일이라 실패해도 알릴 곳이 없다 — 다시 누르면 된다.
  }
}

/** 도움말 맨 위 한 줄 — 지금 상태에 맞는 안내. */
export function helpLead(note: TurnNote): string {
  if (note.tone === 'free') return '지금은 할 일이 없다. 끝나면 대화창에 결과를 알려 준다.'
  if (note.tone === 'run') return '지금은 할 일이 없다. 끝나면 결과와 PR 을 보여 준다.'
  if (note.text === HALT_TEXT.limit) return '사용 한도에 닿아 멈췄다. 한도가 풀린 뒤 "이어서 해줘" 라고 말하면 이어 간다.'
  if (note.text === HALT_TEXT.error) return '오류로 멈췄다. "이어서 해줘" 라고 말하고, 또 멈추면 대화창의 오류를 읽는다.'
  if (note.tone === 'hold') return '대화창에 질문이 있으면 답한다. 모르겠으면 "추천대로" 라고 답한다.'
  if (note.tone === 'bad') return '문제가 생겼다. 대화창의 설명을 읽고, 모르겠으면 "어떻게 하면 돼?" 라고 묻는다.'
  if (note.tone === 'me') return note.text.includes('승인') ? '명세를 읽고 "승인" 이라고 답한다. 고칠 곳은 말로 고쳐 달라고 한다.' : '질문에 답한다. 모르겠으면 "추천대로" 라고 답한다.'

  return note.text.startsWith('완료') ? 'PR 을 읽고 직접 병합한다. 병합은 자동으로 하지 않는다.' : '만들 것을 /start 뒤에 한 줄로 적으면 출발한다.'
}

const DOT: Record<StopState, string> = { done: '●', now: '◉', todo: '○', skip: '–', fail: '✗', warn: '!' }

/** 세션 시작 때 한 번(관제판의 session.start 가 부른다 — 그 이벤트는 한 곳에서만 등록한다) — 관할 저장소인지 적어 두고, 숨김은 세션마다 풀어 준다(바로 보이게). */
export async function gaugeStart($: EngineInterface, cwd: string): Promise<void> {
  gaugeDir = cwd
  // 관할 판정을 명령 등록보다 먼저 한다 — 등록이 던지면 판정이 통째로 빠져 계기판이 안 떴다.
  try {
    const governed = await isGoverned($, cwd)
    const mode = modeOf(await $.store.get(MODE_KEY).catch(() => undefined))
    const scene = sceneSettingOf(await $.store.get(SCENE_KEY).catch(() => undefined))
    await update($, gaugeView, () => ({ isGoverned: governed, isHidden: false, mode, scene }))
    if (!governed) await gaugeRecheck($) // 프로젝트 폴더가 아니어도 지금 폴더가 관할일 수 있다(클라우드 작업 공간 등)
  } catch {
    // 관찰만 — 판정 못 하면 다음 도구 호출·턴 끝의 다시 보기(gaugeRecheck)가 잡는다.
  }
  await $.command
    .register({
      name: COMMAND,
      description: 'devFSD 계기판 — on 켜기 · off 끄기 · scene 배경',
      argumentHint: 'on | off | scene 자동|해안|숲|들판|사막',
    })
    .catch(() => undefined)
}

/** 계기판이 판정할 프로젝트 폴더 — 세션 시작 때 정한다(모듈 변수는 재로드 때 새로 시작하고, session.start 가 다시 채운다). */
let gaugeDir = ''

/**
 * 세션 도중 관할이 된 저장소를 따라잡는다 — 설치 직후 `.specops` 없는 폴더에서 연 세션이 /init-project·/start 로
 * `.specops` 를 만들어도, 판정을 세션 시작 때 한 번만 해서 새 세션까지 계기판이 안 떴다(20261217 제보).
 * 아직 관할이 아닐 때만 폴더를 본다(관할이면 상태 하나 읽고 끝 — 비용 없음). 숨김 선택은 그대로 둔다.
 */
export async function gaugeRecheck($: EngineInterface): Promise<void> {
  try {
    if ((await read($, gaugeView)).isGoverned) return
    // 세션 시작 때 본 폴더 하나만 다시 보면, 그 폴더가 저장소 바깥(클라우드 작업 공간 등)이었을 때 끝내 관할을 못 찾는다 —
    //   세션의 프로젝트 폴더와 지금 폴더까지 차례로 본다(20261218 클라우드 세션 제보).
    for (const dir of await gaugeDirs($)) {
      if (!(await isGoverned($, dir))) continue
      gaugeDir = dir
      await update($, gaugeView, v => ({ ...v, isGoverned: true }))
      return
    }
  } catch {
    // 관찰만 — 다음 호출에서 다시 본다.
  }
}

/** 관할을 찾아볼 폴더 — 세션 시작 때 정한 폴더, 세션의 프로젝트 폴더, 지금 폴더 순(겹치면 한 번). */
async function gaugeDirs($: EngineInterface): Promise<string[]> {
  const found = [gaugeDir, await $.session.root().catch(() => ''), await $.session.cwd().catch(() => '')]

  return [...new Set(found.filter(Boolean))]
}

/** 계기판이 마지막으로 그려 달라는 요청을 받은 화면과 시각 — 진단용(재로드 때 비워진다). */
let lastAsk: { surface: string; at: number } | undefined

/** `/devfsd-gauge` 가 함께 보이는 진단 — 안 보일 때 어느 조건 때문인지 사용자가 바로 알게 한다. */
async function gaugeDiagnosis($: EngineInterface): Promise<string> {
  const v = await read($, gaugeView)
  const dirs = await gaugeDirs($)
  const surfaces = await $.session.surfaces().catch(() => [] as readonly string[])
  const now = await $.clock.now().catch(() => 0)
  const ask = lastAsk ? `${lastAsk.surface} · ${Math.max(0, Math.round((now - lastAsk.at) / 1000))}초 전` : '없음'
  const why = !v.isGoverned
    ? `관할 밖이라 계기판을 그리지 않습니다 — 본 폴더(${dirs.join(', ') || '모름'}) 어디에도 .specops 가 없습니다.`
    : v.isHidden
      ? '숨김 상태라 그리지 않습니다 — /devfsd-gauge on 으로 켭니다.'
      : surfaces.length === 0
        ? '이 세션에 붙은 화면이 없어 그릴 곳이 없습니다.'
        : lastAsk === undefined
          ? '그릴 조건은 맞지만 화면이 아직 계기판 자리를 요청하지 않았습니다 — 이 화면이 플러그인의 입력창 위 띠를 그리지 않는 경우입니다.'
          : '그릴 조건이 맞고 화면도 요청했습니다.'

  return [`진단: ${why}`, `관할 ${v.isGoverned ? '예' : '아니오'} · 숨김 ${v.isHidden ? '예' : '아니오'} · 화면 ${surfaces.join(', ') || '없음'} · 마지막 그림 요청 ${ask}`].join('\n')
}

/** 모드를 바꾸고 다음 세션을 위해 기억한다. 기억에 실패해도 이 세션은 바뀐다. */
export async function setMode($: EngineInterface, mode: GaugeMode): Promise<void> {
  await update($, gaugeView, v => ({ ...v, mode, isHidden: false }))
  await $.store.set(MODE_KEY, mode).catch(() => undefined)
}

const SCENE_USAGE = '배경 바꾸기: /devfsd-gauge scene 자동(날마다 바뀜) · 해안 · 숲 · 들판 · 사막'

/** 배경 설정을 글로 — 자동이면 오늘 장면까지. */
function sceneText(setting: GaugeScene, now: number): string {
  return setting === 'auto' ? `날마다 바뀜(오늘은 ${SCENE_LABEL[sceneAt(now)]})` : `${SCENE_LABEL[setting]} 고정`
}

/** `/devfsd-gauge scene <낱말>` — 배경을 고정하거나 날마다 바뀌게 되돌린다. 낱말이 없거나 모르면 지금 설정만 알린다. 기억에 실패해도 이 세션은 바뀐다. */
export async function sceneCommand($: EngineInterface, word: string): Promise<string> {
  const now = await $.clock.now().catch(() => 0)
  const setting = sceneWordOf(word)
  if (setting === undefined) {
    const current = sceneSettingOf((await read($, gaugeView)).scene)
    const unknown = word.trim() ? `'${word.trim()}' 은(는) 모르는 배경입니다. ` : ''

    return `${unknown}계기판 배경은 지금 ${sceneText(current, now)} 입니다.\n${SCENE_USAGE}`
  }
  await update($, gaugeView, v => ({ ...v, scene: setting, isHidden: false }))
  await $.store.set(SCENE_KEY, setting).catch(() => undefined)

  return `계기판 배경을 ${sceneText(setting, now)} 으로 정했습니다.\n${SCENE_USAGE}`
}

export function registerGauge(on: Parameters<Register>[0]): void {
  on('command.run', { command: COMMAND }, async ($, e) => {
    const arg = String(e.args ?? '').trim()
    const sceneArg = arg.match(/^(?:scene|배경)(?:\s+(.*))?$/i)
    if (sceneArg) return { text: await sceneCommand($, sceneArg[1] ?? '') }
    if (arg === 'off') {
      await update($, gaugeView, v => ({ ...v, isHidden: true }))

      return { text: `devFSD 계기판을 숨겼습니다.\n${USAGE}` }
    }
    if (arg === 'on') {
      await update($, gaugeView, v => ({ ...v, isHidden: false }))
      await gaugeRecheck($)
      // 켤 수 없으면 켰다고 말하지 않는다 — 종전에는 관할 밖이어도 "켰습니다"라 사용자가 원인을 헤맸다(20261218).
      const head = (await read($, gaugeView)).isGoverned ? 'devFSD 계기판을 켰습니다.' : 'devFSD 계기판을 켜도 이 세션에는 보이지 않습니다.'

      return { text: `${head}\n${await gaugeDiagnosis($)}\n${USAGE}` }
    }
    // 인자 없음·모르는 인자: 상태를 바꾸지 않고 지금 상태·진단과 쓰는 법만 알린다(토글은 어느 쪽이 될지 몰라 헷갈렸다).
    await gaugeRecheck($)
    const { isHidden } = await read($, gaugeView)

    return { text: `devFSD 계기판은 지금 ${isHidden ? '숨김' : '켜짐'} 상태입니다.\n${await gaugeDiagnosis($)}\n${USAGE}` }
  }).catch(() => ({ text: 'devFSD 계기판 상태를 바꾸지 못했습니다.' }))

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    lastAsk = { surface: e.surface, at: await $.clock.now().catch(() => 0) }
    const v = await read($, gaugeView)
    if (e.props.hasSurvey || !v.isGoverned || v.isHidden) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const b = await read($, board)
    const m: Main = await read($, main)
    const u: Usage = await read($, usage)
    const at = await read($, nowTick)
    const stops = stopsOf(b.stages)
    const note = turnOf(b, m.isRunning, stops)
    const isAlert = note.tone === 'me' || note.tone === 'bad'
    const model = prettyModel(m.model || m.startModel || '')
    const tint = noteTint(note)
    const lead = tint ?? 'inactive'

    const isFree = note.tone === 'free'
    const jobs = activeJobs(b.running)
    const isCommentWait = note.tone === 'me' && b.running.some(j => j.isUserWait === true)
    // 댓글을 기다리거나 한도·오류로 멈춘 동안에도 활성 기록은 끝났거나 지난 작업일 수 있다 — 그 이름과 단계를 지금 작업으로 적지 않는다.
    const isOldHalt = haltOf(b, m.isRunning) !== undefined && isOldRecord(b)
    const isOldTask = isOldHalt || (isCommentWait && isOldRecord(b))
    const work = isFree || isOldTask ? '' : [b.cmd?.title, b.fid && note.tone !== 'idle' ? shortFid(b.fid) : undefined].filter(Boolean).join(' · ')
    const recent = b.fid && note.tone === 'idle' ? ` · 최근 ${shortFid(b.fid)}` : ''

    const buttons = (
      <Box flexDirection="row" gap={e.surface === 'terminal' ? 2 : 0}>
        <Button key="help" plain dimColor onPress={() => togglePane($, { id: HELP_PANE, title: HELP_TITLE })}>
          <Text color={ACCENT}>?</Text> 도움말
        </Button>
        <Button key="console" plain dimColor onPress={() => togglePane($, { id: CONSOLE_PANE, title: CONSOLE_TITLE, columns: 66, rows: 8 })}>
          <Text color={ACCENT}>↗</Text> 관제판
        </Button>
        <Button key="hide" plain dimColor onPress={() => update($, gaugeView, x => ({ ...x, isHidden: true }))}>
          <Text color={ACCENT}>×</Text> 계기판 숨기기
        </Button>
      </Box>
    )

    if (e.surface !== 'terminal') {
      const { Svg } = $.ui.resolve(e)
      const mode = v.mode ?? 'ev'
      const model0 = dialModelOf(b, stops, note, u.limits, at)
      const dial = isOldHalt ? { ...model0, ticks: [] } : model0
      const cmd = commandOf(b)
      // 일반 작업은 시작한 지 얼마나 됐는지를 곁에 적는다 — 대화 턴이 열려 있으면 그 턴의 시작, 턴이 끝났으면 큰 글자가 가리키는 백그라운드 작업(가장 최근에 시작한 것)의 시작.
      //   종전에는 가장 오래된 작업의 시작이라 큰 글자와 다른 작업을 셌고, 끊긴 작업이 남으면 몇 시간짜리 시계가 됐다(README 계기판 절).
      const turnNow = await read($, turn)
      const job = jobs[jobs.length - 1]
      const since = m.isRunning && turnNow.startedAt > 0 ? turnNow.startedAt : (job?.startedAt ?? Number.NaN)
      const spent = isFree && Number.isFinite(since) && at > since ? fmtDuration(at - since) : ''
      const doing = isFree
        ? spent
        : note.tone === 'idle' || isOldTask ? '' : [cmd ? `/${cmd}` : undefined, b.cmd?.title || undefined, b.fid ? shortFid(b.fid) : undefined].filter(Boolean).join(' · ')
      // 도로는 달리는 중에만 움직인다 — 사람 차례·일시 멈춤·대기는 정지 화면(그림 문자열도 같아 다시 그리지 않는다).
      const road = { ticks: dial.ticks, isAlert: dial.isAlert, isMoving: note.tone === 'run' || isFree, isFree }
      const cluster = road
      const cur = dial.ticks.find(t => t.state === 'now' || t.state === 'fail')
      // 대기·완료는 큰 글자를 두지 않는다(상태 줄과 같은 낱말이 되풀이된다) — 대신 안내 한 줄을 크게 쓴다.
      const isIdle = note.tone === 'idle'
      const agents = jobs.filter(j => j.kind === 'agent').length
      const freeBig = job === undefined ? 'AI 작업 중' : job.kind === 'agent' ? '에이전트 실행 중' : '백그라운드 명령 중'
      const big = isIdle ? undefined : isFree ? freeBig : isCommentWait ? '화면 댓글' : (cur?.label ?? (haltOf(b, m.isRunning) ? '멈춤' : note.text))
      const guide = isFree
        ? [job ? job.label.trim() || job.detail : '끝나면 알려 준다', jobs.length > 1 ? `백그라운드 ${jobs.length}건` : undefined].filter(Boolean).join(' · ')
        : isCommentWait ? COMMENT_GUIDE : guideOf(note, dial.ticks, agents, u.costUsd)
      // 핸들 — 달리는 중에만: devFSD 는 초록이 돌고(자율주행), 일반 작업은 파랑이 멈춰 있다(수동). 색을 못 가려도 움직임으로 읽힌다.
      const isDriving = note.tone === 'run' || isFree
      const wheel = isDriving ? wheelSvg(isFree ? ON.done : ON.run, !isFree) : undefined

      // 장면에 올리는 조각들 — 넓은 칸은 네 귀퉁이에 겹치고, 좁은 칸은 위에서 아래로 쌓는다.
      const isOnPicture = mode === 'ev' && e.props.bodyColumns >= WIDE_MIN
      const faint = isOnPicture ? ON_PICTURE.dim : ON.dim
      const soft = isOnPicture ? ON_PICTURE.soft : ON.soft
      // 대기의 상태 글자색은 흐린 색이다 — 그림 위에서는 함께 올린다.
      const noteColor = sceneTint(note) === ON.dim ? faint : sceneTint(note)
      const headline = (
        <Box flexDirection="row" gap={1} alignItems="flex-start">
          {wheel !== undefined ? <Svg source={wheel} width={WHEEL_PX} height={WHEEL_PX} alt={isFree ? '멈춘 핸들 — 수동 작업' : '도는 핸들 — 자율주행'} isInteractive /> : ''}
          <Box flexDirection="column">
          <Text color={faint} wrap="truncate-end">
            <Text color={noteColor} bold>
              {wheel !== undefined ? '' : '● '}
              {note.text}
            </Text>
            {doing ? ` · ${doing}` : isFree ? '' : recent}
          </Text>
          {big !== undefined ? (
            <Text size="title" bold color={ON.ink} wrap="truncate-end">
              {big}
            </Text>
          ) : ''}
          <Text size={isIdle ? 'heading' : 'body'} color={soft} wrap={big === undefined ? 'wrap' : 'truncate-end'}>
            {guide}
          </Text>
          </Box>
        </Box>
      )
      const modelText = (
        <Text color={faint}>
          {model}
          {m.effort ? ` · ${m.effort}` : ''}
        </Text>
      )
      const limitText = (l: DialModel['limits'][number]) => (
        <Text bold={l.pct >= HOT_PCT} color={l.pct >= HOT_PCT ? ON.hold : faint}>
          {`${l.name.replace(/^Claude /, '')} ${Math.round(l.pct)}%`}
        </Text>
      )
      const sceneButtons = (
        <Box flexDirection="row" flexWrap="wrap" gap={0}>
          <Button key="help" plain onPress={() => togglePane($, { id: HELP_PANE, title: HELP_TITLE })}>
            <Text color={faint}>? 도움말</Text>
          </Button>
          <Button key="console" plain onPress={() => togglePane($, { id: CONSOLE_PANE, title: CONSOLE_TITLE, columns: 66, rows: 8 })}>
            <Text color={faint}>↗ 관제판</Text>
          </Button>
          <Button key="hide" plain onPress={() => update($, gaugeView, x => ({ ...x, isHidden: true }))}>
            <Text color={faint}>× 숨기기</Text>
          </Button>
        </Box>
      )
      const sceneModes = (
        <Box flexDirection="row" gap={0}>
          {MODES.map(k => (
            <Button key={`mode-${k}`} plain onPress={() => (k === mode ? undefined : setMode($, k))}>
              <Text bold={k === mode} color={k === mode ? ON[k] : faint}>
                {MODE_SHORT[k]}
              </Text>
            </Button>
          ))}
        </Box>
      )

      if (e.props.bodyColumns >= WIDE_MIN) {
        // 칸 전체 장면 — 그림을 칸에 깔고(배경색도 같은 색이라 폭 어림이 모자라도 이어 보인다) 네 귀퉁이에 글자·버튼을 겹친다.
        const px = Math.round(e.props.bodyColumns * SCENE_CELL_PX)
        const scene =
          mode === 'ice'
            ? { source: clusterBand(cluster, px, BAND_PX), alt: clusterAlt(cluster) }
            : { source: realityBand(road, px, BAND_PX, phaseAt(at), sceneAt(at, v.scene)), alt: realityAlt(road) }

        return (
          <Box key="scene" backgroundColor={SCENE_BG} width="100%" overflow="hidden">
            <Svg source={scene.source} width={px} height={BAND_PX} alt={scene.alt} isInteractive />
            {/* 왼쪽 글자는 가운데 그림 앞에서 멈춘다 — 긴 작업 이름은 줄인다. */}
            <Box position="absolute" top={1} left={2} width={Math.floor(e.props.bodyColumns / 2) - 9} overflow="hidden" flexDirection="column">
              {headline}
            </Box>
            <Box position="absolute" top={1} right={2} flexDirection="column" alignItems="flex-end">
              {modelText}
              {dial.limits.length > 0 ? (
                <Text color={faint}>
                  {dial.limits.map((l, i) => (
                    <Text>
                      {i > 0 ? '  ·  ' : ''}
                      {limitText(l)}
                    </Text>
                  ))}
                </Text>
              ) : ''}
            </Box>
            <Box position="absolute" bottom={1} left={1}>
              {sceneButtons}
            </Box>
            <Box position="absolute" bottom={1} right={1}>
              {sceneModes}
            </Box>
          </Box>
        )
      }

      // 좁은 칸 — 같은 장면을 세로로 쌓는다. 칸 높이에는 한계가 있어 아래가 잘리므로 **버튼과 모드 스위치를 그림 위에** 둔다.
      //   그림은 작게 가운데 — 칸 높이가 모자라면 뺀다.
      const natural = mode === 'ice' ? { w: CLUSTER_W, h: CLUSTER_H } : { w: REAL_W, h: REAL_H }
      const width = Math.min(Math.round((natural.w * SMALL_PICTURE_H) / natural.h), Math.round(e.props.bodyColumns * CELL_PX))
      const picture =
        mode === 'ice'
          ? { source: clusterSvg(cluster), alt: clusterAlt(cluster) }
          : { source: realitySvg(road, phaseAt(at), sceneAt(at, v.scene)), alt: realityAlt(road) }

      return (
        <Box key="scene" flexDirection="column" backgroundColor={SCENE_BG} width="100%" overflow="hidden" paddingX={1}>
          {headline}
          {modelText}
          {dial.limits.length > 0 ? (
            <Text color={ON.dim}>
              {dial.limits.map((l, i) => (
                <Text>
                  {i > 0 ? '  ·  ' : ''}
                  {limitText(l)}
                  {l.reset ? ` (${l.reset.replace(/ 뒤 초기화$/, '')})` : ''}
                </Text>
              ))}
            </Text>
          ) : ''}
          <Box flexDirection="row" flexWrap="wrap" justifyContent="space-between" columnGap={2}>
            {sceneButtons}
            {sceneModes}
          </Box>
          {e.props.maxRows >= PICTURE_MIN_ROWS ? (
            <Box flexDirection="column" alignItems="center">
              <Svg source={picture.source} width={width} height={Math.round((width * natural.h) / natural.w)} alt={picture.alt} isInteractive />
            </Box>
          ) : ''}
        </Box>
      )
    }

    return (
      <Box flexDirection="column">
        <Box flexDirection="row" justifyContent="space-between" gap={2}>
          <Text>
            <Text color={lead}>●</Text>{' '}
            <Text bold color={ACCENT}>
              devFSD
            </Text>
            {work ? <Text dimColor> {work} ·</Text> : ''}{' '}
            <Text bold={tint !== undefined} dimColor={tint === undefined} color={tint}>
              {note.text}
            </Text>
            <Text dimColor>{recent}</Text>
          </Text>
          {buttons}
        </Box>
        {stops.length > 0 && note.tone !== 'idle' && !isFree && !isOldHalt && (
          <Text>
            {stops.map((s, i) => (
              <Text>
                {i > 0 ? <Text dimColor>{s.state === 'done' || s.state === 'now' || s.state === 'fail' || s.state === 'warn' ? ' ━ ' : ' ┄ '}</Text> : ''}
                <Text
                  bold={s.state === 'now'}
                  color={s.state === 'fail' ? 'error' : s.state === 'warn' ? 'warning' : s.state === 'now' ? (isAlert ? 'error' : ACCENT) : undefined}
                  dimColor={s.state === 'todo' || s.state === 'skip'}
                >
                  {DOT[s.state]} {s.label}
                </Text>
              </Text>
            ))}
          </Text>
        )}
        <Text dimColor>
          {model}
          {m.effort ? ` · ${m.effort}` : ''}
          {u.limits.slice(0, LIMITS_SHOWN).map(l => {
            const p = limitParts(l, at)

            return (
              <Text>
                {'   '}
                {p.label} <Text color={p.isHot ? 'warning' : undefined}>{p.on}</Text>
                {p.off} {p.tail}
              </Text>
            )
          })}
          {u.costUsd !== null ? `   ${fmtUsd(u.costUsd)}` : ''}
        </Text>
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: HELP_PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const b = await read($, board)
    const m: Main = await read($, main)
    const note = turnOf(b, m.isRunning, stopsOf(b.stages))

    return (
      <Box flexDirection="column">
        <Text bold>지금 — {helpLead(note)}</Text>
        {HELP_SECTIONS.map(sec => (
          <Box flexDirection="column">
            <Text> </Text>
            <Text bold>{sec.title}</Text>
            {sec.lines.map(line => (
              <Text>
                {'  '}
                {line}
              </Text>
            ))}
          </Box>
        ))}
      </Box>
    )
  })
}
