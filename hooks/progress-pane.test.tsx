import { expect, mock, test as engineTest } from 'claude-code/testing'

import type { Board } from '../types'

import { BATCH_GRACE_MS, BATCH_SEEN, batchAtNow, isBatchCommand, isBatchDoc } from './batch-flow'
import { isLifecycleCommand, isWorkCommand, personText, requestOf } from './session-request'
import { scriptFaultOf } from './defect-watch'
import { stopsOf, turnOf } from './gauge'
import { projectRoot, workTop } from './work-dir'
import { isCodeFile, isNoCodeStage, isOwnCode, isPlannedFile } from './talk-resume'
import {
  activeFid,
  batchOf,
  currentStageKey,
  fidOf,
  flowSignature,
  isBasicLane,
  isFlowSkill,
  isLifecycleDone,
  isNewer,
  isStalledRecord,
  isVerifiedLast,
  laneLabel,
  latestStamp,
  notificationOf,
  stageOf,
  stagesOf,
  verifyWord,
  withVerifyMark,
  cmdBoardOf,
  segsOf,
} from './progress-pane'

/** 관제판 패널 — 백그라운드 작업 배지(활동 신호) 시험이 그린다. */
const CONSOLE = {
  plugin: 'devfsd',
  component: 'Pane',
  requestId: 'devfsd-console',
  props: {
    title: 'devFSD 관제판',
    isFocused: false,
    bodyColumns: 86,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 30 },
    view: {},
  },
} as const

/** `3m12s` — 경과 시간 형식(자료 수집 시험의 읽기 보조). */
const elapsed = (ms: number): string => {
  const total = Math.max(0, Math.floor(ms / 1000))
  const minutes = Math.floor(total / 60)
  const seconds = total % 60

  return minutes > 0 ? `${minutes}m${String(seconds).padStart(2, '0')}s` : `${seconds}s`
}

/**
 * 자료 수집 결과(board·now)를 줄로 읽는다 — 진행 패널을 걷어내기 전에 패널이 그리던 줄 그대로다.
 * 화면 없이 상태에서 만들어, 수집 시험의 단언이 그대로 유지된다.
 */
const rowsFromBoard = (b: Board, at: number): string[] => [
  ['devFSD', b.fid, b.lane, b.stage].filter(Boolean).join(' · '),
  ...(b.stages ? [b.stages.map(st => `${st.label}${st.mark}`).join(' ')] : []),
  ...(b.verify ? [b.verify] : []),
  ' ',
  `▶ 실행 중 (${b.running.length})`,
  ...(b.running.length === 0 ? ['  없음'] : b.running.map(job => `  ${job.label} · ${job.detail} · ${elapsed(at - job.startedAt)}`)),
  ' ',
  '최근 완료',
  ...(b.recent.length === 0 ? ['  없음'] : b.recent.map(job => `  ${job.isFailed ? '✗' : '✓'} ${job.label} · ${elapsed((job.endedAt ?? at) - job.startedAt)}`)),
]

/**
 * 자료 수집이 상태(board·now)에 쓰는 값을 시험이 복사해 둔다 — 운영 화면 없이 수집 결과를 읽기 위해서다.
 * 상태를 쓰는 이벤트(`state.set`)는 값을 그대로 지나가게 두고(`next`) 복사만 한다.
 */
let written = new Map<string, unknown>()
const writtenValue = <T,>(key: string, fallback: T): T => {
  const stored = written.get(key) as { shape?: string; value?: T } | undefined

  return stored === undefined ? fallback : stored.shape !== undefined && 'value' in stored ? (stored.value as T) : (stored as unknown as T)
}

/** 모든 시험이 복사본을 새로 시작한다. */
const test = ((name: string, run: Parameters<typeof engineTest>[1]) =>
  engineTest(name, async ($, on) => {
    written = new Map()
    on('classic.Stop', () => ({ value: {} }) as never) // 엔진 자리 — 턴 끝 훅(계기판 수집부가 작업 목록을 읽는다)
    // devfsd 상태만, 저장에 성공한 쓰기만 복사한다 — `ifVersion` 에서 진 쓰기는 곧 재시도 쓰기가 오므로 실제 저장값과 어긋나지 않는다.
    on('state.set', { plugin: 'devfsd' }, async (_, e, next) => {
      const done = await next(e)
      if (done.value.isSet) written.set(`${e.plugin}.${e.key}`, e.value)

      return done
    })

    return run($, on)
  })) as typeof engineTest

test('helpers read stage, FID, notification and elapsed time', () => {
  expect(stageOf('devfsd:planning-ko')).toBe('설계 (planning-ko)')
  expect(stageOf('specops-ko:verifying-evidence-ko')).toBe('검증 (verifying-evidence-ko)')
  expect(stageOf('simplify')).toBe(undefined)
  expect(fidOf('# x\n\n## 20261030-foo · 설명\n- a')).toBe('20261030-foo')
  expect(notificationOf('<tool-use-id>toolu_1</tool-use-id><status>completed</status>')).toEqual({
    id: 'toolu_1',
    isFailed: false,
  })
  expect(notificationOf('<tool-use-id>toolu_2</tool-use-id><status>failed</status>')?.isFailed).toBe(true)
  expect(notificationOf('plain text')).toBe(undefined)
  expect(projectRoot('/repo/.worktrees/20261030-x')).toBe('/repo')
  expect(projectRoot('/repo/.claude/worktrees/wt')).toBe('/repo')
  expect(projectRoot('/repo')).toBe('/repo')
  expect(projectRoot('/a/.worktrees/x/.claude/worktrees/y')).toBe('/a')
  expect(projectRoot('/repo/.claude/worktrees')).toBe('/repo/.claude/worktrees')
})

test('nothing is running before any work', async ($, on) => {
  expect(await rowOf(/실행 중/)).toBe('▶ 실행 중 (0)')
})

test('a foreground agent runs, then lands in recent', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  let release: () => void = () => {}
  let entered: () => void = () => {}
  const gate = new Promise<void>(resolve => (release = resolve))
  const reached = new Promise<void>(resolve => (entered = resolve))
  on('tool.call', async () => {
    entered()
    await gate
    return { result: {}, text: 'review done' }
  })

  const call = $.tool.call({
    tool: 'Agent',
    tool_use_id: 'toolu_a',
    description: '리뷰 B',
    prompt: 'review',
    subagent_type: 'devfsd:spec-reviewer-ko',
  })
  await reached
  expect(await rowOf(/리뷰 B/)).toMatch(/리뷰 B · devfsd:spec-reviewer-ko/)

  release()
  await call
  expect(await rowOf(/실행 중/)).toBe('▶ 실행 중 (0)')
  expect(await rowOf(/리뷰 B/)).toMatch(/✓ 리뷰 B/)
})

test('a background command stays running until its notification', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background' }))

  await $.tool.call({
    tool: 'Bash',
    tool_use_id: 'toolu_b',
    command: 'bash scripts/tests/run-all.sh',
    description: 'run-all',
    run_in_background: true,
  })
  expect(await rowOf(/run-all/)).toMatch(/run-all · 백그라운드/)

  await $.session.append({
    door: 'delivery',
    origin: { kind: 'task-notification' },
    uuid: 'row-1',
    message: {
      type: 'user',
      content: [{ type: 'text', text: '<tool-use-id>toolu_b</tool-use-id><status>failed</status>' }],
    },
  })
  expect(await rowOf(/실행 중/)).toBe('▶ 실행 중 (0)')
  expect(await rowOf(/run-all/)).toMatch(/✗ run-all/)
})

test('a foreground command is not tracked', async ($, on) => {
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  await $.tool.call({ tool: 'Bash', tool_use_id: 'toolu_c', command: 'ls' })

  expect(await rowOf(/실행 중/)).toBe('▶ 실행 중 (0)')
  expect(await rowOf(/ls/)).toBe(undefined)
})

test('a devFSD skill call sets the stage', async ($, on) => {
  on('tool.call', () => ({ result: {}, text: 'loaded' }))
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_d', skill: 'devfsd:implementing-ko' })

  expect(await rowOf(/^devFSD/)).toMatch(/구현 \(implementing-ko\)/)
})

const opened = (on: Parameters<Parameters<typeof test>[1]>[1]) => {
  const calls: string[] = []
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: 1_000 }))
  on('fs.read', () => { throw new Error('ENOENT') })
  on('ui.open', (_, e) => { calls.push(e.id); return { value: { isPlaced: true } } })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  return calls
}

const START = { surface: 'desktop', isInteractive: true } as const

test('a governed repo opens the pane at session start', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' }))
  await $.session.start({ cwd: '/repo', ...START })
  expect(calls).toEqual(['devfsd-console'])
})

test('a worktree of a governed repo opens the pane', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' }))
  await $.session.start({ cwd: '/repo/.claude/worktrees/wt', ...START })
  expect(calls).toEqual(['devfsd-console'])
})

test('session start registers devfsd and devfsd-gauge and not devfsd-progress', async ($, on) => {
  const names: string[] = []
  on('command.register', (_, e) => {
    names.push(e.name)

    return { value: { command: e.name } }
  })
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: 1_000 }))
  on('fs.read', () => { throw new Error('ENOENT') })
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/repo', ...START })
  expect(names).toContain('devfsd')
  expect(names).toContain('devfsd-gauge')
  expect(names).not.toContain('devfsd-progress')
})

test('another repo does not open the pane, the command still does', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', () => ({ value: false }))
  await $.session.start({ cwd: '/other', ...START })
  expect(calls).toEqual([])
  await $.command.run({ command: 'devfsd', args: '' })
  expect(calls).toEqual(['devfsd-console'])
})

test('a worktree with its own .specops opens the pane', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.claude/worktrees/wt/.specops' }))
  await $.session.start({ cwd: '/repo/.claude/worktrees/wt', ...START })
  expect(calls).toEqual(['devfsd-console'])
})

test('a .worktrees worktree opens the pane, a look-alike folder does not', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' }))
  await $.session.start({ cwd: '/repo/.worktrees/20261030-x', ...START })
  expect(calls).toEqual(['devfsd-console'])
  await $.session.start({ cwd: '/repo/.worktrees-old/x', ...START })
  expect(calls).toEqual(['devfsd-console'])
})

test('a failing existence check keeps the pane closed without rejecting', async ($, on) => {
  const calls = opened(on)
  on('fs.exists', () => { throw new Error('EACCES') })
  await $.session.start({ cwd: '/repo', ...START })
  expect(calls).toEqual([])
})

// --- T5: 추적 분기 · 관찰 격리 · 시간 ----------------------------------------

type Pane$ = Parameters<Parameters<typeof test>[1]>[0]
type PaneOn = Parameters<Parameters<typeof test>[1]>[1]

/** 자료 수집 결과를 줄로 모두 읽는다(복사해 둔 board·now 에서). */
const rowsOf = async (): Promise<string[]> => rowsFromBoard(writtenValue<Board>('devfsd.board', { running: [], recent: [] }), writtenValue('devfsd.now', 0))

/** 정규식에 처음 맞는 줄. */
const rowOf = async (re: RegExp): Promise<string | undefined> => (await rowsOf()).find(row => re.test(row))

const agentCall = (id: string, extra: Record<string, unknown> = {}) =>
  ({ tool: 'Agent', tool_use_id: id, description: `작업 ${id}`, prompt: 'p', subagent_type: 'general-purpose', ...extra }) as never

const bgBash = (id: string, extra: Record<string, unknown> = {}) =>
  ({ tool: 'Bash', tool_use_id: id, command: 'bash run.sh', description: `명령 ${id}`, run_in_background: true, ...extra }) as never

const notify = ($: Pane$, id: string, status: string, extra: Record<string, unknown> = {}) =>
  $.session.append({
    door: 'delivery',
    origin: { kind: 'task-notification' },
    uuid: `row-${id}-${status}`,
    message: { type: 'user', content: [{ type: 'text', text: `<tool-use-id>${id}</tool-use-id><status>${status}</status>` }] },
    ...extra,
  } as never)

const running = (rows: string[]) => rows.find(row => row.startsWith('▶ 실행 중'))

test('a background agent stays running after launch, then lands in recent on its notification', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Async agent launched successfully' }))
  await $.tool.call(agentCall('toolu_bg'))

  const launched = await rowsOf()
  expect(running(launched)).toBe('▶ 실행 중 (1)')
  expect(launched.some(row => row.includes('✓ 작업 toolu_bg'))).toBe(false)

  await notify($, 'toolu_bg', 'completed')
  const done = await rowsOf()
  expect(running(done)).toBe('▶ 실행 중 (0)')
  expect(done.some(row => row.includes('✓ 작업 toolu_bg'))).toBe(true)
})

test('a foreground agent that errors or is denied lands as failed', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', (_, e) => (e.tool_use_id === 'toolu_deny' ? { deny: '막힘' } : { result: {}, isError: true, text: 'x' }))
  await $.tool.call(agentCall('toolu_err'))
  await $.tool.call(agentCall('toolu_deny'))

  const rows = await rowsOf()
  expect(running(rows)).toBe('▶ 실행 중 (0)')
  expect(rows.some(row => row.includes('✗ 작업 toolu_err'))).toBe(true)
  expect(rows.some(row => row.includes('✗ 작업 toolu_deny'))).toBe(true)
})

test('a background command that errors before launching lands as failed instead of running forever', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, isError: true, text: 'x' }))
  await $.tool.call(bgBash('toolu_be'))

  const rows = await rowsOf()
  expect(running(rows)).toBe('▶ 실행 중 (0)')
  expect(rows.some(row => row.includes('✗ 명령 toolu_be'))).toBe(true)
})

test('a denied background command lands as failed', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ deny: '막힘' }))
  await $.tool.call(bgBash('toolu_bd'))

  const rows = await rowsOf()
  expect(running(rows)).toBe('▶ 실행 중 (0)')
  expect(rows.some(row => row.includes('✗ 명령 toolu_bd'))).toBe(true)
})

test('a background command notified as completed lands as done', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background' }))
  await $.tool.call(bgBash('toolu_bok'))
  await notify($, 'toolu_bok', 'completed')

  const rows = await rowsOf()
  expect(rows.some(row => row.includes('✓ 명령 toolu_bok'))).toBe(true)
  expect(rows.some(row => row.includes('✗ 명령 toolu_bok'))).toBe(false)
})

test('calls and notifications from inside a subagent are ignored', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Async agent launched successfully' }))
  await $.tool.call(agentCall('toolu_sub', { agentId: 'sub1' }))
  await $.tool.call(bgBash('toolu_subb', { agentId: 'sub1' }))
  expect(running(await rowsOf())).toBe('▶ 실행 중 (0)')

  await $.tool.call(agentCall('toolu_top'))
  await notify($, 'toolu_top', 'completed', { agentId: 'sub1' })
  expect(running(await rowsOf())).toBe('▶ 실행 중 (1)')

  await notify($, 'toolu_top', 'completed')
  expect(running(await rowsOf())).toBe('▶ 실행 중 (0)')
})

test('recent keeps the latest five, newest on top', async ($, on) => {
  let t = 0
  on('clock.now', () => ({ value: (t += 1_000) }))
  on('tool.call', () => ({ result: {}, text: 'done' }))
  for (const n of [1, 2, 3, 4, 5, 6]) await $.tool.call(agentCall(`a${n}`))

  const done = (await rowsOf()).filter(row => row.includes('✓'))
  expect(done.length).toBe(5)
  expect(done.some(row => row.includes('작업 a1 '))).toBe(false)
  // 관제판 훅도 같은 시계를 읽으므로 소요 초는 고정하지 않고 순서만 본다.
  expect(done[0]).toMatch(/^  ✓ 작업 a6 · \d+s$/)
  expect(done[4]).toMatch(/^  ✓ 작업 a2 · \d+s$/)
})

test('the hooks hand back exactly what the tool returned', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  let calls = 0
  const answer = { result: {}, text: 'review done' }
  on('tool.call', () => { calls += 1; return answer })

  expect(await $.tool.call(agentCall('toolu_r1'))).toEqual(answer)
  expect(await $.tool.call(bgBash('toolu_r2'))).toEqual(answer)
  expect(await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_r3', skill: 'devfsd:implementing-ko' } as never)).toEqual(answer)
  expect(calls).toBe(3)
})

test('a clock that fails after the call ran never runs the call twice', async ($, on) => {
  let clockCalls = 0
  on('clock.now', () => {
    clockCalls += 1
    if (clockCalls >= 2) throw new Error('boom')

    return { value: 1_000 }
  })
  let calls = 0
  const answer = { result: {}, text: 'review done' }
  on('tool.call', () => { calls += 1; return answer })

  expect(await $.tool.call(agentCall('toolu_f1'))).toEqual(answer)
  expect(calls).toBe(1)
})

test('a clock that fails after a denied background command never runs it twice', async ($, on) => {
  let clockCalls = 0
  on('clock.now', () => {
    clockCalls += 1
    if (clockCalls >= 2) throw new Error('boom')

    return { value: 1_000 }
  })
  let calls = 0
  const answer = { deny: '막힘' }
  on('tool.call', () => { calls += 1; return answer })

  expect(await $.tool.call(bgBash('toolu_f2'))).toEqual(answer)
  expect(calls).toBe(1)
})

test('a failing clock does not break any observed call', async ($, on) => {
  on('clock.now', () => { throw new Error('boom') })
  let calls = 0
  const answer = { result: {}, text: 'review done' }
  on('tool.call', () => { calls += 1; return answer })

  expect(await $.tool.call(agentCall('toolu_g1'))).toEqual(answer)
  expect(await $.tool.call(bgBash('toolu_g2'))).toEqual(answer)
  expect(await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_g3', skill: 'devfsd:implementing-ko' } as never)).toEqual(answer)
  expect(calls).toBe(3)

  const stored = await notify($, 'toolu_g1', 'completed')
  expect(stored).toEqual({
    uuid: 'row-toolu_g1-completed',
    message: {
      type: 'user',
      content: [{ type: 'text', text: '<tool-use-id>toolu_g1</tool-use-id><status>completed</status>' }],
    },
  })
})

test('a skill call puts the FID and stage on the head line; others leave it alone', async ($, on) => {
  on('fs.read', () => ({ value: '# s\n\n## 20261030-x · 설명\n' }))
  on('tool.call', () => ({ result: {}, text: 'loaded' }))
  const head = async () => (await rowsOf()).find(row => row.startsWith('devFSD'))

  expect(await head()).toBe('devFSD')
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_s0', skill: 'simplify' } as never)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_s1', skill: 'devfsd:planning-ko', agentId: 'sub1' } as never)
  expect(await head()).toBe('devFSD')

  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_s2', skill: 'devfsd:implementing-ko' } as never)
  expect(await head()).toBe('devFSD · 20261030-x · 구현 (implementing-ko)')
})

type ToolHandler = Parameters<PaneOn>[1]

const startedClock = async ($: Pane$, clock: ReturnType<typeof mock.clock>) => {
  await $.session.start({ cwd: '/other', ...START })

  return clock
}

/** `$` 를 처음 부르기 전에 깔 바닥 hook — mock 시계 + session.start 가 필요로 하는 것. */
const clockWorld = (on: PaneOn, tool: ToolHandler, now = 1_000, onNow: () => void = () => {}) => {
  // clock.now 읽기 횟수를 센다 — mock.clock 이 그 hook 을 쥐고 있어 따로 못 건다.
  const counting = ((event: string, ...rest: unknown[]) => {
    const last = rest.length - 1
    const hook = rest[last] as (...args: unknown[]) => unknown
    if (event === 'clock.now') rest[last] = (...args: unknown[]) => { onNow(); return hook(...args) }

    return (on as (...args: unknown[]) => unknown)(event, ...rest)
  }) as PaneOn
  const clock = mock.clock(counting, { now })
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('fs.read', () => { throw new Error('ENOENT') })
  on('fs.exists', () => ({ value: false }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('tool.call', tool)

  return clock
}

test('the tick moves elapsed time of a running job, and an ended job keeps its own span', async ($, on) => {
  let release: () => void = () => {}
  let entered: () => void = () => {}
  const gate = new Promise<void>(resolve => (release = resolve))
  const reached = new Promise<void>(resolve => (entered = resolve))
  const clock = clockWorld(on, async () => { entered(); await gate; return { result: {}, text: 'ok' } })
  await startedClock($, clock)

  const call = $.tool.call(agentCall('toolu_t'))
  await reached
  expect((await rowsOf()).find(row => row.includes('작업 toolu_t'))).toBe('  작업 toolu_t · general-purpose · 0s')

  await clock.advance(3_000)
  release()
  await call
  expect((await rowsOf()).find(row => row.includes('작업 toolu_t'))).toBe('  ✓ 작업 toolu_t · 3s')

  await clock.advance(190_000)
  expect((await rowsOf()).find(row => row.includes('작업 toolu_t'))).toBe('  ✓ 작업 toolu_t · 3s')
})

test('the tick refreshes now while something runs', async ($, on) => {
  const clock = clockWorld(on, () => ({ result: {}, text: 'Async agent launched successfully' }))
  await startedClock($, clock)
  await $.tool.call(agentCall('toolu_u'))

  await clock.advance(190_000)
  expect((await rowsOf()).find(row => row.includes('작업 toolu_u'))).toBe('  작업 toolu_u · general-purpose · 3m10s')
})

test('the tick leaves the clock alone while nothing runs', async ($, on) => {
  let nowCalls = 0
  const clock = clockWorld(on, () => ({ result: {}, text: 'ok' }), 1_000, () => { nowCalls += 1 })
  await startedClock($, clock)

  const before = nowCalls
  await clock.advance(60_000)
  expect(nowCalls).toBe(before)
})

test('a second session start leaves one live ticker', async ($, on) => {
  let nowCalls = 0
  const clock = clockWorld(on, () => ({ result: {}, text: 'Async agent launched successfully' }), 1_000, () => { nowCalls += 1 })
  await startedClock($, clock)
  await $.session.start({ cwd: '/other', ...START })
  await $.tool.call(agentCall('toolu_v'))

  const before = nowCalls
  await clock.advance(5_000)
  expect(nowCalls - before).toBe(1)
})

test('a second session start asks for a second timer', async ($, on) => {
  let every = 0
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => { every += 1; return { value: undefined } })
  on('clock.now', () => ({ value: 1_000 }))
  on('fs.read', () => { throw new Error('ENOENT') })
  on('fs.exists', () => ({ value: false }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/other', ...START })
  await $.session.start({ cwd: '/other', ...START })
  expect(every).toBe(2)
})

test('a failing clock at session start still opens the pane of a governed repo', async ($, on) => {
  const opens: string[] = []
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => { throw new Error('boom') })
  on('fs.read', () => { throw new Error('ENOENT') })
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' }))
  on('ui.open', (_, e) => { opens.push(e.id); return { value: { isPlaced: true } } })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/repo', ...START })
  expect(opens).toEqual(['devfsd-console'])
})

const PROG = [
  '# p', '<!-- active-fid: 20261104-b -->', '',
  '## 20261104-b · 설명', '',
  '- 2026-11-04 10:05 /implement 진행 (T1)',
  '- 2026-11-04 10:04 /tasks 완료 (tasks.md)',
  '- 2026-11-04 10:03 /plan SKIP (lite)',
  '- 2026-11-04 10:02 /clarify SKIP (lite)',
  '- 2026-11-04 10:01 /specify 완료 (spec.md)',
  '- 2026-11-04 10:00 /analyze 완료 (x)',
  '', '## 20261104-a · 옛', '', '- 2026-11-03 09:00 /lifecycle DONE (PR #1)', '',
].join('\n')

test('activeFid prefers the marker, then the first FID-shaped heading', () => {
  expect(activeFid(PROG)).toBe('20261104-b')
  expect(activeFid('# p\n\n## 활용 방법\n\n## 20261104-c · x\n')).toBe('20261104-c')
  expect(activeFid('# p\n\n## 활용 방법\n')).toBe(undefined)
})

test('activeFid marker beats an earlier heading and bad shapes fall back', () => {
  expect(activeFid('<!-- active-fid: 20261104-b -->\n## 20261104-a · x\n## 20261104-b · y\n')).toBe('20261104-b')
  expect(activeFid('<!-- active-fid: 활용방법 -->\n## 20261104-a\n')).toBe('20261104-a')
  expect(activeFid('## 20261104-A\n')).toBe(undefined)
  expect(activeFid('## 2026110-a\n')).toBe(undefined)
  expect(activeFid('### 20261104-a\n')).toBe(undefined)
})

test('stagesOf reads the newest record of each stage', () => {
  const line = stagesOf(PROG, '20261104-b').map(s => s.label + s.mark).join(' ')
  expect(line).toBe('분석✓ 명세✓ 명확화– 설계– 분해✓ 구현● 검증○ 보안○ 통합○ 성능○ 데모○ PR○')
  const noAnalyze = PROG.replace('- 2026-11-04 10:00 /analyze 완료 (x)\n', '')
  expect(stagesOf(noAnalyze, '20261104-b')[0].label).toBe('명세')
  const failed = PROG.replace('/implement 진행 (T1)', '/verify FAIL (x)\n- 2026-11-04 10:05 /verify PASS (old)')
  expect(stagesOf(failed, '20261104-b').find(s => s.key === 'verify')?.mark).toBe('✗')
  const memo = PROG.replace('/tasks 완료 (tasks.md)', '/tasks 진행 (SKIP 아님)')
  expect(stagesOf(memo, '20261104-b').find(s => s.key === 'tasks')?.mark).toBe('●')
})

test('stagesOf maps all 12 stage commands and symbol words', () => {
  const full = [
    '## 20261104-f', '',
    '- d t /analyze 완료', '- d t /specify DONE', '- d t /clarify SKIP', '- d t /plan PASS',
    '- d t /tasks FAIL', '- d t /implement BLOCK', '- d t /verify PARTIAL', '- d t /security-review DONE',
    '- d t /integration-test SKIP', '- d t /performance-test 진행', '- d t /lifecycle DONE', '',
  ].join('\n')
  const line = stagesOf(full, '20261104-f').map(s => s.label + s.mark).join(' ')
  expect(line).toBe('분석✓ 명세✓ 명확화– 설계✓ 분해✗ 구현✗ 검증● 보안✓ 통합– 성능● 데모○ PR✓')
  expect(stagesOf('## 20261104-f\n\n- d t /pr 완료\n', '20261104-f').find(s => s.key === 'pr')?.mark).toBe('○')
  const dir = '## 20261104-f\n\n- d t /verify PASS\n- d t /verify FAIL\n'
  expect(stagesOf(dir, '20261104-f').find(s => s.key === 'verify')?.mark).toBe('✓')
  const memos = '## 20261104-f\n\n- d t /implement 진행 (FAIL 아님 DONE)\n- d t /verify PASS (FAIL 0건)\n'
  const got = stagesOf(memos, '20261104-f')
  expect(got.find(s => s.key === 'implement')?.mark).toBe('●')
  expect(got.find(s => s.key === 'verify')?.mark).toBe('✓')
})

test('isLifecycleDone when the newest stage record is /lifecycle DONE', () => {
  expect(isLifecycleDone(PROG, '20261104-a')).toBe(true)
  expect(isLifecycleDone(PROG, '20261104-b')).toBe(false)
  // 끝맺음 위에 쌓인 검증·자유작업 기록은 끝난 작업을 다시 열지 않는다(하류 실측 20261223: 끝난 작업 4건이 이렇게 진행 중으로 되돌아갔다)
  const DONE_LINE = '- 2026-11-03 09:00 /lifecycle DONE (PR #1)'
  const after = PROG.replace(DONE_LINE, `- 2026-11-03 09:20 /freework 완료 (x)\n- 2026-11-03 09:10 /verify PASS (x)\n${DONE_LINE}`)
  expect(isLifecycleDone(after, '20261104-a')).toBe(true)
  expect(currentStageKey(after, '20261104-a')).toBe(null)
  // 단계 기록이 위에 오면 다시 열린 작업이다
  expect(isLifecycleDone(PROG.replace(DONE_LINE, `- 2026-11-03 09:10 /implement 진행 (T9)\n${DONE_LINE}`), '20261104-a')).toBe(false)
  expect(isLifecycleDone(PROG.replace(DONE_LINE, `- 2026-11-03 09:10 /lifecycle BLOCK (x)\n${DONE_LINE}`), '20261104-a')).toBe(false)
})

test('verifyWord accepts only a known single word on exit 0', () => {
  expect(verifyWord({ exitCode: 0, stdout: 'STALE\n' })).toBe('검증 STALE')
  expect(verifyWord({ exitCode: 1, stdout: 'STALE\n' })).toBe('검증 ?')
  expect(verifyWord({ exitCode: 0, stdout: '' })).toBe('검증 ?')
  expect(verifyWord({ exitCode: 0, stdout: 'PASS\nPASS\n' })).toBe('검증 ?')
  expect(verifyWord({ exitCode: 0, stdout: 'GREEN\n' })).toBe('검증 ?')
})

test('verifyWord covers all six words with and without newline, and rejects bad input', () => {
  for (const w of ['PASS', 'STALE', 'FAIL', 'PARTIAL', 'NOT_RUN', 'WAIVED']) {
    expect(verifyWord({ exitCode: 0, stdout: w })).toBe(`검증 ${w}`)
    expect(verifyWord({ exitCode: 0, stdout: `${w}\n` })).toBe(`검증 ${w}`)
  }
  for (const bad of ['stale', 'PASS extra', 'NOT_RUN: x', ' ']) {
    expect(verifyWord({ exitCode: 0, stdout: bad })).toBe('검증 ?')
  }
  expect(verifyWord({ exitCode: 124, stdout: 'PASS' })).toBe('검증 ?')
  expect(verifyWord({ exitCode: 1, stdout: 'PASS' })).toBe('검증 ?')
})

// --- T2: 단계·verify 갱신 · 트리거 --------------------------------------------

/** void 로 도는 계산이 끝까지 흐르게 마이크로태스크를 비운다 — 시계·타이머에 기대지 않는다. */
const drain = async () => { for (let i = 0; i < 600; i++) await Promise.resolve() }

const VERIFY_SH = '/scripts/_internal/verification-state.sh'
const STALE_OUT = { exitCode: 0, stdout: 'STALE\n', stderr: '' }
const PROG_C = PROG.replace('active-fid: 20261104-b', 'active-fid: 20261104-c').replace('## 20261104-b ·', '## 20261104-c ·')
const PROG_DONE = '# p\n\n## 20261104-b · x\n\n- 2026-11-04 10:09 /lifecycle DONE (PR #2)\n- 2026-11-04 10:00 /verify PASS (x)\n'

type Run = { argv: string[]; init?: Record<string, unknown> }

const BOARD_MODE = '/scripts/_internal/board-mode.sh'

/** 관할 repo(`/repo`) 세계: progress 는 `/repo` 에만 있고, process.run 호출을 모두 기록한다. */
const verifyWorld = (on: PaneOn, hasOwnClock = false) => {
  const w = {
    progress: PROG,
    progressPath: '/repo/.specops/session-progress.md',
    fidDirs: undefined as string[] | undefined,
    dirOk: true,
    readable: true,
    git: { exitCode: 0, stdout: '/repo/.git/worktrees/wt\n', stderr: '' },
    answer: STALE_OUT as typeof STALE_OUT | 'reject',
    gate: undefined as Promise<void> | undefined,
    reply: { result: {}, text: 'ok' } as Record<string, unknown>,
    toolDone: false,
    runs: [] as Run[],
    seen: [] as boolean[],
    now: 1_000,
    commitAt: '', // `git log` 의 답(초) — 비어 있으면 커밋 없음
    spec: undefined as string | undefined, // 그 FID 의 spec.md 본문 — 없으면 ENOENT(일괄 판정이 돌지 않는다)
    tasks: undefined as string | undefined, // 그 FID 의 tasks.md 본문
    batch: { exitCode: 0, stdout: '', stderr: '' },
    mode: { exitCode: 0, stdout: '', stderr: '' }, // board-mode.sh 의 답 — 비어 있으면 명령별 구성이 없다(종전 표시)
    isBatchActive: false, // `.specops/batch-*/ACTIVE` 가 있는가
    modeRuns: [] as Run[], // board-mode.sh 호출은 따로 센다 — 표시용 읽기라 검증기 호출 수와 섞지 않는다
    reads: 0, // 진행 기록 파일을 읽은 횟수
  }
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  if (!hasOwnClock) {
    on('clock.every', () => ({ value: undefined }))
    on('clock.now', () => ({ value: w.now }))
  }
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('fs.read', (_, e) => {
    if (e.path === w.progressPath) w.reads += 1
    if (w.readable && e.path === w.progressPath) return { value: w.progress }
    if (w.spec !== undefined && e.path.endsWith('/spec.md')) return { value: w.spec }
    if (w.tasks !== undefined && e.path.endsWith('/tasks.md')) return { value: w.tasks }
    throw new Error('ENOENT')
  })
  on('fs.exists', (_, e) => ({
    value: e.path.endsWith('/ACTIVE') ? w.isBatchActive :
      e.path === '/repo/.specops' ||
      (w.fidDirs ? w.fidDirs.includes(e.path) : e.path.startsWith('/repo/.specops/') && w.dirOk),
  }))
  on('tool.call', async () => { await drain(); w.toolDone = true; return w.reply as never })
  on('process.run', async (_, e) => {
    const run = e as unknown as Run
    if (String(run.argv[1]).endsWith(BOARD_MODE)) {
      w.modeRuns.push({ argv: [...run.argv], init: run.init })

      return { value: w.mode }
    }
    if (run.argv[0] === 'git' && run.argv.includes('log')) return { value: { exitCode: 0, stdout: w.commitAt, stderr: '' } }
    w.runs.push({ argv: [...run.argv], init: run.init })
    if (run.argv[0] === 'git') return { value: w.git }
    if (String(run.argv[1]).endsWith('/scripts/_internal/batch-progress.sh')) return { value: w.batch }
    w.seen.push(w.toolDone)
    if (w.gate) await w.gate
    if (w.answer === 'reject') throw new Error('spawn failed')

    return { value: w.answer }
  })

  return w
}

type World = ReturnType<typeof verifyWorld>
const bash = (w: World) => w.runs.filter(r => r.argv[0] === 'bash')
const begin = async ($: Pane$, w: World, cwd = '/repo') => {
  await $.session.start({ cwd, ...START })
  await drain()

  return bash(w).length
}
const editCall = (id: string, extra: Record<string, unknown> = {}) =>
  ({ tool: 'Edit', tool_use_id: id, file_path: '/repo/a.ts', old_string: 'a', new_string: 'b', ...extra }) as never
const fgBash = (id: string, extra: Record<string, unknown> = {}) =>
  ({ tool: 'Bash', tool_use_id: id, command: 'ls', ...extra }) as never
const headOf = async () => (await rowsOf()).find(row => row.startsWith('devFSD'))

test('an edit in a governed session recomputes verify once, after the tool finished', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  expect(base).toBe(1)

  const ran = await $.tool.call(editCall('toolu_e1'))
  await drain()
  expect(ran).toEqual(w.reply)
  expect(bash(w).length - base).toBe(1)
  const argv = bash(w)[base]?.argv ?? []
  expect([argv[0], argv[2], argv[3]]).toEqual(['bash', 'current', '20261104-b'])
  expect(argv[1]?.endsWith(VERIFY_SH)).toBe(true)
  expect(w.seen.slice(base)).toEqual([true])
})

test('a verification that never finishes does not hold the tool call', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  let release: () => void = () => {}
  w.gate = new Promise<void>(resolve => (release = resolve))
  try {
    const ran = await $.tool.call(editCall('toolu_n1'))
    await drain()
    expect(ran).toEqual(w.reply)
    expect(bash(w).length - base).toBe(1)
  } finally {
    release()
  }
  await drain()
})

test('subagent edits do not recompute, the main thread does', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)

  await $.tool.call(editCall('toolu_s1', { agentId: 'sub1' }))
  await drain()
  expect(bash(w).length - base).toBe(0)
  await $.tool.call(editCall('toolu_s2'))
  await drain()
  expect(bash(w).length - base).toBe(1)
})

test('overlapping triggers collapse into one extra run that re-reads progress', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  let release: () => void = () => {}
  w.gate = new Promise<void>(resolve => (release = resolve))
  try {
    await $.tool.call(fgBash('toolu_o1'))
    await drain()
    expect(bash(w).length - base).toBe(1)
    await $.tool.call(fgBash('toolu_o2'))
    await $.tool.call(fgBash('toolu_o3'))
    await drain()
    expect(bash(w).length - base).toBe(1)
    w.progress = PROG_C
  } finally {
    release()
  }
  await drain()
  expect(bash(w).slice(base).map(r => r.argv[3])).toEqual(['20261104-b', '20261104-c'])
})

test('a worktree session runs git for the project folder and verifies with its own GIT_DIR', async ($, on) => {
  const w = verifyWorld(on)
  const wt = '/repo/.claude/worktrees/wt'
  const base = await begin($, w, wt)
  expect(base).toBe(1)

  const git = w.runs.find(r => r.argv[0] === 'git')
  expect(git?.argv).toEqual(['git', '-C', wt, 'rev-parse', '--absolute-git-dir'])
  expect(git?.init).toEqual({ timeoutMs: 10000 })
  expect(bash(w)[0]?.init).toEqual({
    cwd: '/repo',
    env: { GIT_DIR: '/repo/.git/worktrees/wt', GIT_WORK_TREE: wt },
    timeoutMs: 10000,
  })
})

test('a plain repo skips git and passes an empty env', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)

  expect(w.runs.filter(r => r.argv[0] === 'git').length).toBe(0)
  expect(bash(w)[0]?.init).toEqual({ cwd: '/repo', env: {}, timeoutMs: 10000 })
})

test('a failing git lookup in a worktree never starts the verifier', async ($, on) => {
  const w = verifyWorld(on)
  w.git = { exitCode: 128, stdout: '', stderr: 'fatal' }
  await begin($, w, '/repo/.claude/worktrees/wt')
  await $.tool.call(editCall('toolu_g1'))
  await drain()

  expect(w.runs.filter(r => r.argv[0] === 'git').length).toBe(2)
  expect(bash(w).length).toBe(0)
})

test('a worktree whose own .specops holds the FID verifies there, with an empty env and no git', async ($, on) => {
  const w = verifyWorld(on)
  const wt = '/repo/.claude/worktrees/wt'
  w.progressPath = `${wt}/.specops/session-progress.md`
  w.fidDirs = [`${wt}/.specops/20261104-b`]
  const base = await begin($, w, wt)

  expect(base).toBe(1)
  expect(w.runs.filter(r => r.argv[0] === 'git').length).toBe(0)
  expect(bash(w)[0]?.init).toEqual({ cwd: wt, env: {}, timeoutMs: 10000 })
  expect(await badgeOn()).toBe('검증 STALE')
})

test('a worktree with the FID folder in neither place shows a question mark and runs nothing', async ($, on) => {
  const w = verifyWorld(on)
  const wt = '/repo/.claude/worktrees/wt'
  w.progressPath = `${wt}/.specops/session-progress.md`
  w.fidDirs = []
  await begin($, w, wt)

  expect(w.runs.length).toBe(0)
  expect(await badgeOn()).toBe('검증 ?')
})

test('the worktree wins when both it and the project folder hold the FID', async ($, on) => {
  const w = verifyWorld(on)
  const wt = '/repo/.claude/worktrees/wt'
  w.progressPath = `${wt}/.specops/session-progress.md`
  w.fidDirs = [`${wt}/.specops/20261104-b`, '/repo/.specops/20261104-b']
  await begin($, w, wt)

  expect(w.runs.filter(r => r.argv[0] === 'git').length).toBe(0)
  expect(bash(w)[0]?.init).toEqual({ cwd: wt, env: {}, timeoutMs: 10000 })
})

test('a rejected verifier leaves the call untouched and the next trigger recovers', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)

  w.answer = 'reject'
  const ran = await $.tool.call(editCall('toolu_r1'))
  await drain()
  expect(ran).toEqual(w.reply)
  expect(bash(w).length - base).toBe(1)

  w.answer = STALE_OUT
  await $.tool.call(editCall('toolu_r2'))
  await drain()
  expect(bash(w).length - base).toBe(2)
})

test('a finished lifecycle skips the verifier until progress says otherwise', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = PROG_DONE
  const base = await begin($, w)
  expect(base).toBe(0)

  await $.tool.call(editCall('toolu_d1'))
  await drain()
  expect(bash(w).length).toBe(0)

  w.progress = PROG
  await $.tool.call(editCall('toolu_d2'))
  await drain()
  expect(bash(w).length).toBe(1)
})

test('no FID in progress means no verifier call and a bare head line', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  expect(await headOf()).toBe('devFSD · 20261104-b')

  w.progress = '# p\n\n## 활용 방법\n'
  await $.tool.call(editCall('toolu_f1'))
  await drain()
  expect(bash(w).length - base).toBe(0)
  expect(await headOf()).toBe('devFSD')

  w.progress = PROG
  await $.tool.call(editCall('toolu_f2'))
  await drain()
  expect(bash(w).length - base).toBe(1)
  expect(await headOf()).toBe('devFSD · 20261104-b')
})

test('an unreadable progress file means no verifier call', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = ''
  w.readable = false
  await begin($, w)
  await $.tool.call(editCall('toolu_u1'))
  await drain()

  expect(bash(w).length).toBe(0)
  expect(await headOf()).toBe('devFSD')
})

test('the FID is re-read on every trigger', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)

  await $.tool.call(editCall('toolu_h1'))
  await drain()
  w.progress = PROG_C
  await $.tool.call(editCall('toolu_h2'))
  await drain()

  expect(bash(w).slice(base).map(r => r.argv[3])).toEqual(['20261104-b', '20261104-c'])
  expect(await headOf()).toBe('devFSD · 20261104-c')
})

test('a marker FID without a section still verifies, a missing FID folder does not', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = '<!-- active-fid: 20261104-z -->\n## 20261104-a · x\n'
  const base = await begin($, w)
  expect(bash(w).map(r => r.argv[3])).toEqual(['20261104-z'])

  w.dirOk = false
  await $.tool.call(editCall('toolu_m1'))
  await drain()
  expect(bash(w).length - base).toBe(0)

  w.dirOk = true
  await $.tool.call(editCall('toolu_m2'))
  await drain()
  expect(bash(w).length - base).toBe(1)
})

test('every state-changing tool recomputes, observation tools and subagents do not', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)
  const cases: { label: string; call: Record<string, unknown>; text?: string; want: number }[] = [
    { label: 'Edit', call: { tool: 'Edit', file_path: '/repo/a', old_string: 'a', new_string: 'b' }, want: 1 },
    { label: 'Write', call: { tool: 'Write', file_path: '/repo/a', content: 'x' }, want: 1 },
    { label: 'NotebookEdit', call: { tool: 'NotebookEdit', notebook_path: '/repo/a.ipynb', new_source: 'x' }, want: 1 },
    { label: 'Agent fg', call: { tool: 'Agent', description: 'd', prompt: 'p', subagent_type: 'general-purpose' }, want: 1 },
    { label: 'Agent bg launch', call: { tool: 'Agent', description: 'd', prompt: 'p', subagent_type: 'general-purpose' }, text: 'Async agent launched successfully', want: 0 },
    { label: 'Bash fg', call: { tool: 'Bash', command: 'ls' }, want: 1 },
    { label: 'Bash bg', call: { tool: 'Bash', command: 'sleep 1', description: 'bg', run_in_background: true }, want: 1 },
    { label: 'Skill devfsd', call: { tool: 'Skill', skill: 'devfsd:implementing-ko' }, want: 1 },
    { label: 'Skill other', call: { tool: 'Skill', skill: 'simplify' }, want: 0 },
    { label: 'Read', call: { tool: 'Read', file_path: '/repo/a' }, want: 0 },
    { label: 'Grep', call: { tool: 'Grep', pattern: 'x' }, want: 0 },
    { label: 'Edit in subagent', call: { tool: 'Edit', file_path: '/repo/a', old_string: 'a', new_string: 'b', agentId: 's' }, want: 0 },
    { label: 'Bash in subagent', call: { tool: 'Bash', command: 'ls', agentId: 's' }, want: 0 },
    { label: 'Skill in subagent', call: { tool: 'Skill', skill: 'devfsd:planning-ko', agentId: 's' }, want: 0 },
    { label: 'Agent in subagent', call: { tool: 'Agent', description: 'd', prompt: 'p', agentId: 's' }, want: 0 },
  ]
  const got: [string, number][] = []
  let n = 0
  for (const c of cases) {
    w.reply = { result: {}, text: c.text ?? 'ok' }
    const before = bash(w).length
    n += 1
    await $.tool.call({ tool_use_id: `toolu_x${n}`, ...c.call } as never)
    await drain()
    got.push([c.label, bash(w).length - before])
  }
  expect(got).toEqual(cases.map(c => [c.label, c.want]))
})

test('session start and a background completion notice recompute, other messages do not', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  expect(base).toBe(1)
  w.reply = { result: {}, text: 'Async agent launched successfully' }
  await $.tool.call(agentCall('toolu_bgn'))
  await drain()
  expect(bash(w).length - base).toBe(0)

  await notify($, 'toolu_bgn', 'completed', { agentId: 'sub1' })
  await drain()
  expect(bash(w).length - base).toBe(0)
  await $.session.append({
    door: 'delivery',
    origin: { kind: 'task-notification' },
    uuid: 'row-plain',
    message: { type: 'user', content: [{ type: 'text', text: 'hello' }] },
  } as never)
  await drain()
  expect(bash(w).length - base).toBe(0)

  await notify($, 'toolu_bgn', 'completed')
  await drain()
  expect(bash(w).length - base).toBe(1)
})

test('every refreshing tool recomputes only after its own call returned', async ($, on) => {
  const w = verifyWorld(on)
  const base = await begin($, w)
  const calls = [
    { tool: 'Write', file_path: '/repo/a', content: 'x' },
    { tool: 'NotebookEdit', notebook_path: '/repo/a.ipynb', new_source: 'x' },
    { tool: 'Bash', command: 'ls' },
    { tool: 'Bash', command: 'sleep 1', description: 'bg', run_in_background: true },
    { tool: 'Agent', description: 'd', prompt: 'p', subagent_type: 'general-purpose' },
    { tool: 'Skill', skill: 'devfsd:implementing-ko' },
  ]
  let n = 0
  for (const c of calls) {
    w.toolDone = false
    n += 1
    await $.tool.call({ tool_use_id: `toolu_q${n}`, ...c } as never)
    await drain()
  }
  expect(bash(w).length - base).toBe(calls.length)
  expect(w.seen.slice(base)).toEqual(calls.map(() => true))
})

const BAR_B = '분석✓ 명세✓ 명확화– 설계– 분해✓ 구현● 검증○ 보안○ 통합○ 성능○ 데모○ PR○'
const BAR_NONE = '명세○ 명확화○ 설계○ 분해○ 구현○ 검증○ 보안○ 통합○ 성능○ 데모○ PR○'
const BAR_DONE = '명세○ 명확화○ 설계○ 분해○ 구현○ 검증✓ 보안○ 통합○ 성능○ 데모○ PR✓'

/** 비지 않은 줄을 trim 해 읽는다. */
const rowsOn = async (): Promise<string[]> => (await rowsOf()).map(row => row.trim()).filter(Boolean)
const badgeOn = async () => (await rowsOn()).find(row => row.startsWith('검증 ') || row === '완료')

test('the collected rows list head, stage bar, verify badge, running and recent in that order', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)

  expect(await rowsOn()).toEqual([
    'devFSD · 20261104-b', BAR_B, '검증 STALE', '▶ 실행 중 (0)', '없음', '최근 완료', '없음',
  ])
})

test('every verifier word reaches the badge line', async ($, on) => {
  const w = verifyWorld(on)
  w.answer = { exitCode: 0, stdout: 'NOT_RUN\n', stderr: '' }
  await begin($, w)
  expect(await badgeOn()).toBe('검증 NOT_RUN')

  w.answer = { exitCode: 0, stdout: 'PASS\n', stderr: '' }
  await $.tool.call(editCall('toolu_w1'))
  await drain()
  expect(await badgeOn()).toBe('검증 PASS')
})

test('a rejected verifier shows a question mark and the next trigger restores the value', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)

  w.answer = 'reject'
  await $.tool.call(editCall('toolu_q1'))
  await drain()
  expect(await badgeOn()).toBe('검증 ?')

  w.answer = { exitCode: 0, stdout: 'PASS\n', stderr: '' }
  await $.tool.call(editCall('toolu_q2'))
  await drain()
  expect(await badgeOn()).toBe('검증 PASS')
})

test('a finished lifecycle shows done on the badge line without calling the verifier', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = PROG_DONE
  await begin($, w)

  expect(bash(w).length).toBe(0)
  expect(await rowsOn()).toEqual([
    'devFSD · 20261104-b', BAR_DONE, '완료', '▶ 실행 중 (0)', '없음', '최근 완료', '없음',
  ])
})

test('a missing FID folder shows a question mark', async ($, on) => {
  const w = verifyWorld(on)
  w.dirOk = false
  await begin($, w)

  expect(bash(w).length).toBe(0)
  expect(await badgeOn()).toBe('검증 ?')
})

test('without an active FID neither the stage bar nor the badge is drawn', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = '# p\n\n## 활용 방법\n'
  await begin($, w)

  expect(bash(w).length).toBe(0)
  expect(await rowsOn()).toEqual(['devFSD', '▶ 실행 중 (0)', '없음', '최근 완료', '없음'])
})

test('a marker FID without a section draws an all-open bar with no analysis cell', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = '<!-- active-fid: 20261104-z -->\n## 20261104-a · x\n'
  await begin($, w)

  expect(await rowsOn()).toEqual([
    'devFSD · 20261104-z', BAR_NONE, '검증 STALE', '▶ 실행 중 (0)', '없음', '최근 완료', '없음',
  ])
})

test('devFSD: stagesOf puts 데모 between 성능 and PR, marked by its own /demo row only', () => {
  const prog = [
    '# p', '', '## 20261105-d · 데모', '',
    '- 2026-11-05 11:03 /demo DONE (screens)',
    '- 2026-11-05 11:02 /performance-test SKIP (x)',
    '- 2026-11-05 11:01 /verify PASS (x)', '',
  ].join('\n')
  const labels = stagesOf(prog, '20261105-d').map(s => s.label + s.mark)
  expect(labels.slice(-4)).toEqual(['통합○', '성능–', '데모✓', 'PR○'])
  // /demo 행이 없으면 ○ — 다른 단계 행(/lifecycle DONE 등)이 데모를 채우지 않는다
  const none = prog.replace('- 2026-11-05 11:03 /demo DONE (screens)\n', '')
  expect(stagesOf(none, '20261105-d').find(s => s.key === 'demo')).toEqual({ key: 'demo', label: '데모', mark: '○' })
  expect(stagesOf(none, '20261105-d').find(s => s.key === 'pr')?.mark).toBe('○')
})

test('devFSD: stageOf names the demo skill 데모 (demo-ko)', () => {
  expect(stageOf('devfsd:demo-ko')).toBe('데모 (demo-ko)')
  expect(stageOf('specops-ko:demo-ko')).toBe('데모 (demo-ko)')
  expect(stageOf('demolition-ko')).toBe(undefined) // 접두 일치로 번지지 않는다
})

const outOf = (id: string) => `/private/tmp/claude-501/-p/s1/tasks/${id}.output`
const launched = (id: string) => ({ result: {}, text: `Command running in background with ID: ${id}. Output is being written to: ${outOf(id)}.` })
/** 스캔 호출만 골라낸다 — verifyFor 의 `bash verification-state.sh …` 와 구별. */
const isScan = (argv: string[]) => argv[0] === 'bash' && argv[1] === '-c' && argv[3] === '_'

test('devFSD: each running background job gets its own output path, and an ended job leaves the scan', async ($, on) => {
  const scans: string[][] = []
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)))
  on('process.run', (_, e) => {
    const argv = (e as unknown as { argv: string[] }).argv
    if (isScan(argv)) scans.push(argv.slice(4))
    return { value: { exitCode: 0, stdout: '', stderr: '' } }
  })
  await startedClock($, clock)
  await $.tool.call(bgBash('b1'))
  await $.tool.call(bgBash('b2'))
  await clock.advance(5_000)
  expect(scans.at(-1)).toEqual([outOf('b1'), outOf('b2')])
  await notify($, 'b1', 'completed')
  await clock.advance(5_000)
  expect(scans.at(-1)).toEqual([outOf('b2')])
})

test('devFSD: no output path in the result means no scan', async ($, on) => {
  const clock = clockWorld(on, () => ({ result: {}, text: 'Command running in background' }))
  let scans = 0
  on('process.run', (_, e) => {
    if (isScan((e as unknown as { argv: string[] }).argv)) scans += 1
    return { value: { exitCode: 0, stdout: '', stderr: '' } }
  })
  await startedClock($, clock)
  await $.tool.call(bgBash('b3'))
  await clock.advance(10_000)
  expect(scans).toBe(0)
})

test('devFSD: a throwing scan is retried on the next tick and the job stays listed', async ($, on) => {
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)))
  let calls = 0
  on('process.run', (_, e) => {
    if (!isScan((e as unknown as { argv: string[] }).argv)) return { value: { exitCode: 0, stdout: '', stderr: '' } }
    calls += 1
    if (calls === 1) throw new Error('spawn failed')
    return { value: { exitCode: 0, stdout: '5\n', stderr: '' } }
  })
  await startedClock($, clock)
  await $.tool.call(bgBash('b1'))
  await clock.advance(5_000)
  expect(calls).toBeGreaterThanOrEqual(1) // 스캔이 시도됐다
  expect((await rowsOf()).find(row => row.startsWith('▶ 실행 중'))).toBe('▶ 실행 중 (1)')
  await clock.advance(5_000)
  expect(calls).toBeGreaterThanOrEqual(2) // 던진 뒤에도 시계가 살아 있다
})

// ---------------------------------------------------------------- activity badge on the console pane

const mainDone = (turnId: string) => ({ answer: '', durationMs: 1000, isAborted: false, turnId, reason: 'answer' as const })

test('devFSD: a fresh output-file mtime beats a 9m30s-old hook signal and clears the stall', async ($, on) => {
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)))
  let mtimeSec = 1
  on('process.run', (_, e) => {
    const argv = (e as unknown as { argv: string[] }).argv
    return { value: { exitCode: 0, stdout: isScan(argv) ? `${mtimeSec}\n` : '', stderr: '' } }
  })
  await startedClock($, clock)
  await $.tool.call(bgBash('b1'))
  await clock.advance(570_000)
  let ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /⚠ 정체 의심/ })).toBeDefined() // 양성 대조
  await ui.unmount()
  mtimeSec = 541 // 지금(571s)의 30초 전
  await clock.advance(5_000)
  ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /BG 1 · / }))?.text).toContain('BG 1 · 9분 경과 · 마지막 활동 35초 전')
  expect(await ui.find({ type: 'Text', text: /정체 의심/ })).toBeUndefined()
  await ui.unmount()
})

test('devFSD: a task notification counts as activity while another job still runs', async ($, on) => {
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)))
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '' } }))
  await startedClock($, clock)
  await $.tool.call(bgBash('b1')); await $.tool.call(bgBash('b2'))
  await clock.advance(290_000)
  await notify($, 'b1', 'completed')
  await clock.advance(290_000)
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /BG 1 · / }))?.text).toContain('BG 1 · 9분 경과 · 마지막 활동 4분 전')
  expect(await ui.find({ type: 'Text', text: /정체 의심/ })).toBeUndefined()
  await ui.unmount()
})

test('devFSD: the tick runs while the main turn is open and stops once it ends', async ($, on) => {
  let nowCalls = 0
  const clock = clockWorld(on, () => ({ result: {}, text: 'ok' }), 1_000, () => { nowCalls += 1 })
  on('ui.status', () => ({ value: undefined }))
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  await startedClock($, clock)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  let before = nowCalls
  await clock.advance(5_000)
  expect(nowCalls - before).toBeGreaterThanOrEqual(1) // BG 0 인데도 working 이라 시계가 돈다
  await $.turn.complete(mainDone('W1'))
  before = nowCalls
  await clock.advance(60_000)
  expect(nowCalls).toBe(before)
})

test('devFSD: a background agent without an output path falls back to hook signals only', async ($, on) => {
  const clock = clockWorld(on, () => ({ result: {}, text: 'Async agent launched successfully' }))
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '' } }))
  await startedClock($, clock)
  await $.tool.call(agentCall('a1'))
  await clock.advance(300_000)
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /⚠ 정체 의심/ })).toBeDefined() // 의도된 한계
  await ui.unmount()
})

test('devFSD: an old-shaped board (no new fields) renders without a badge, and gains one when a job runs', async ($, on) => {
  const clock = clockWorld(on, () => ({ result: {}, text: 'ok' }))
  await startedClock($, clock)
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /BG \d|정체 의심/ })).toBeUndefined()
  await ui.unmount()
  await $.tool.call(bgBash('o1')) // 양성 대조: 같은 경로에서 작업이 생기면 배지가 뜬다
  const after = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await after.find({ type: 'Text', text: /BG 1 · / })).toBeDefined()
  await after.unmount()
})

test('devFSD: a working turn with no jobs warns after five quiet minutes and clears when the turn ends', async ($, on) => {
  const clock = clockWorld(on, () => ({ result: {}, text: 'ok' }))
  on('ui.status', () => ({ value: undefined }))
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  on('process.run', () => ({ value: { exitCode: 1, stdout: '', stderr: '' } }))
  const shown = async (re: RegExp) => {
    const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
    const found = await ui.find({ type: 'Text', text: re })
    await ui.unmount()
    return found
  }
  await startedClock($, clock) // 틱 시작
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await clock.advance(299_000)
  expect(await shown(/정체 의심/)).toBeUndefined()
  expect(await shown(/● 수동 작업 중/)).toBeDefined()
  await clock.advance(1_000)
  expect((await shown(/⚠ 정체 의심/))?.text).toContain('⚠ 정체 의심 · 5분 전')
  expect(await shown(/BG \d/)).toBeUndefined()
  await $.turn.complete(mainDone('W1'))
  expect(await shown(/정체 의심/)).toBeUndefined()
  expect(await shown(/○ 대기/)).toBeDefined()
})

test('devFSD: a mounted console redraws its badge as the clock moves (nowTick subscription)', async ($, on) => {
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)))
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '' } }))
  await startedClock($, clock)
  await $.tool.call(bgBash('rd1'))
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /BG 1 · / }))?.text).toContain('BG 1 · 0초 경과 · 마지막 활동 방금')
  await clock.advance(65_000) // 같은 ui — 다시 마운트하지 않는다
  expect((await ui.find({ type: 'Text', text: /BG 1 · / }))?.text).toContain('BG 1 · 1분 경과 · 마지막 활동 1분 전')
  await ui.unmount()
})

const PROG_T2 = (lines: string[]) => `# p\n\n## 20261106-x · y\n\n${lines.join('\n')}\n`

test('devFSD: the current stage is the newest record, or the next open stage when that record is done', () => {
  // 최신이 위(prepend)
  const a = PROG_T2(['- 2026-11-06 10:05 /implement 진행 (T2)', '- 2026-11-06 10:04 /verify PASS (x)', '- 2026-11-06 10:03 /implement 진행 (T1)', '- 2026-11-06 10:02 /tasks 완료 (x)', '- 2026-11-06 10:00 /analyze 완료 (x)'])
  expect(currentStageKey(a, '20261106-x')).toBe('implement')
  const b = PROG_T2(['- 2026-11-06 10:02 /tasks 완료 (x)', '- 2026-11-06 10:01 /plan 완료 (x)', '- 2026-11-06 10:00 /analyze 완료 (x)'])
  expect(currentStageKey(b, '20261106-x')).toBe('implement')
  const c = PROG_T2(['- 2026-11-06 10:09 /lifecycle DONE (PR #1)', '- 2026-11-06 10:00 /analyze 완료 (x)'])
  expect(currentStageKey(c, '20261106-x')).toBeNull()
})

// --- 기본 경로(/basic) 단계 목록 ---------------------------------------------------------

const BASIC_LINES = [
  '- 2026-11-12 15:08 /lifecycle DONE (/basic — 요약)',
  '- 2026-11-12 15:02 /verify PASS (evidence.md, AC 4/4 (/basic))',
  '- 2026-11-12 14:58 /review 완료 (봉인 (/basic))',
  '- 2026-11-12 14:50 /review 진행 (스펙·코드 리뷰 + 보안 스캔 (/basic))',
  '- 2026-11-12 14:50 /implement 완료 (주 세션 직접 구현 (/basic))',
  '- 2026-11-12 14:41 /approve 완료 (spec 1장 승인 (/basic))',
  '- 2026-11-12 14:22 /basic 시작 (요청)',
]
const basicAt = (n: number) => PROG_T2(BASIC_LINES.slice(BASIC_LINES.length - n)) // 아래에서 n 줄 = 시간순 앞 n 개
const bar = (p: string) => stagesOf(p, '20261106-x').map(s => `${s.label}${s.mark}`).join(' ')

test('devFSD: a /basic FID shows its own five stages, each step of the path moving the current stage', () => {
  const steps: [number, string, string | null][] = [
    [1, '명세● 구현○ 리뷰○ 검증○ PR○', 'specify'],
    [2, '명세✓ 구현○ 리뷰○ 검증○ PR○', 'implement'],
    [4, '명세✓ 구현✓ 리뷰● 검증○ PR○', 'review'],
    [5, '명세✓ 구현✓ 리뷰✓ 검증○ PR○', 'verify'],
    [6, '명세✓ 구현✓ 리뷰✓ 검증✓ PR○', 'pr'],
    [7, '명세✓ 구현✓ 리뷰✓ 검증✓ PR✓', null],
  ]
  for (const [n, want, current] of steps) {
    expect(isBasicLane(basicAt(n), '20261106-x')).toBe(true)
    expect(bar(basicAt(n))).toBe(want)
    expect(currentStageKey(basicAt(n), '20261106-x')).toBe(current)
  }
})

test('devFSD: a /basic FID whose middle records are missing counts stages before the last recorded one as passed', () => {
  // v3.1.34 이전 기록(구현·리뷰 줄 없음) · 리뷰 시작 기록을 건너뛴 실행
  const old = PROG_T2(['- 2026-11-12 15:02 /verify PASS (x)', '- 2026-11-12 14:41 /approve 완료 (x)', '- 2026-11-12 14:22 /basic 시작 (x)'])
  expect(bar(old)).toBe('명세✓ 구현✓ 리뷰✓ 검증✓ PR○')
  expect(currentStageKey(old, '20261106-x')).toBe('pr')
  const failed = PROG_T2(['- 2026-11-12 15:02 /verify FAIL (x)', '- 2026-11-12 14:58 /review 완료 (x)', '- 2026-11-12 14:22 /basic 시작 (x)'])
  expect(bar(failed)).toBe('명세● 구현✓ 리뷰✓ 검증✗ PR○') // 기록이 있는 단계는 기록대로 — 추정은 기록 없는 단계만
  expect(currentStageKey(failed, '20261106-x')).toBe('verify')
})

test('devFSD: a /basic FID promoted to the full path switches to the full stage list', () => {
  // scripts/basic-path.sh promote 가 `/full 승격` 줄을 남긴다 — 그 뒤 기록은 풀 경로 단계로 읽는다
  const promoted = PROG_T2(['- 2026-11-12 15:10 /plan 완료 (x)', '- 2026-11-12 14:50 /full 승격 (위험 신호 — 기본 경로에서 올림)', '- 2026-11-12 14:41 /approve 완료 (x)', '- 2026-11-12 14:22 /basic 시작 (x)'])
  expect(isBasicLane(promoted, '20261106-x')).toBe(false)
  expect(stagesOf(promoted, '20261106-x').map(s => s.key)).toContain('plan')
  expect(currentStageKey(promoted, '20261106-x')).not.toBe('specify')
})

test('devFSD: the full path keeps its stage list — /basic records in another FID do not switch it', () => {
  const full = PROG_T2(['- 2026-11-06 10:02 /tasks 완료 (x)', '- 2026-11-06 10:01 /plan 완료 (x)', '- 2026-11-06 10:00 /specify 완료 (x)'])
  const both = `${full}\n## 20261112-other · 기본\n\n- 2026-11-12 14:22 /basic 시작 (x)\n`
  expect(isBasicLane(both, '20261106-x')).toBe(false)
  expect(isBasicLane(both, '20261112-other')).toBe(true)
  expect(bar(both)).toBe('명세✓ 명확화○ 설계✓ 분해✓ 구현○ 검증○ 보안○ 통합○ 성능○ 데모○ PR○') // 기록 없는 단계는 풀 경로에서 ○ 그대로
  expect(stagesOf(both, '20261112-other').map(s => s.key)).toEqual(['specify', 'implement', 'review', 'verify', 'pr'])
})

test('devFSD: a stale or partial verify marks the verify stage !, a failed one ✗, and an unrecorded verify stays open', () => {
  const st = stagesOf(PROG_T2(['- 2026-11-06 10:04 /verify PASS (x)', '- 2026-11-06 10:00 /analyze 완료 (x)']), '20261106-x')
  const v = (verify: string) => withVerifyMark(st, verify, null).find(s => s.key === 'verify')?.mark
  expect([v('검증 PASS'), v('검증 STALE'), v('검증 PARTIAL'), v('검증 FAIL'), v('완료')]).toEqual(['✓', '!', '!', '✗', '✓'])
  expect(withVerifyMark(st, '검증 PASS', 'implement').filter(s => s.isCurrent).map(s => s.key)).toEqual(['implement'])
  expect(st.find(s => s.key === 'verify')?.mark).toBe('✓') // 입력 배열 불변
  const none = stagesOf(PROG_T2(['- 2026-11-06 10:00 /analyze 완료 (x)']), '20261106-x')
  for (const verify of ['검증 STALE', '검증 FAIL', '검증 PARTIAL', '검증 ?', undefined]) {
    expect(withVerifyMark(none, verify, null).find(s => s.key === 'verify')?.mark).toBe('○') // 기록 없음은 그대로
  }
})

test('devFSD: the tick keeps running for a minute after a background job ends, then stops', async ($, on) => {
  let nowCalls = 0
  const clock = clockWorld(on, (_, e) => launched(String((e as { tool_use_id: string }).tool_use_id)), 1_000, () => { nowCalls += 1 })
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '' } }))
  await startedClock($, clock)
  await $.tool.call(bgBash('k1'))
  await notify($, 'k1', 'completed')
  let before = nowCalls
  await clock.advance(30_000)
  expect(nowCalls - before).toBeGreaterThanOrEqual(1) // BG 0·턴 닫힘인데도 끝난 작업이 1분 안이라 시계가 돈다
  await clock.advance(40_000)
  before = nowCalls
  await clock.advance(60_000)
  expect(nowCalls).toBe(before)                         // 61초를 지나면 멈춘다
})

test('devFSD: a stale verify with a PASS record shows 검증! in the stage bar', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = PROG.replace('- 2026-11-04 10:05 /implement', '- 2026-11-04 10:06 /verify PASS (x)\n- 2026-11-04 10:05 /implement')
  await begin($, w)
  expect((await rowsOn()).some(row => row.includes('검증!'))).toBe(true)
})

// --- 기록 위치 선택: 두 폴더 중 최신 기록 (FID 20261110-progress-pane-record-root) ---------

const REC_OLD = '# p\n<!-- active-fid: 20261106-old -->\n\n## 20261106-old · 옛\n\n- 2026-11-06 10:02 /lifecycle DONE (PR #1)\n- 2026-11-06 10:00 /verify PASS (x)\n'
const REC_NEW = '# p\n<!-- active-fid: 20261110-new -->\n\n## 20261110-new · 새\n\n- 2026-11-10 09:33 /implement 진행 (T1)\n'

test('latestStamp reads the newest record time of the active FID, isNewer compares two records', () => {
  expect(latestStamp(REC_OLD)).toBe('2026-11-06 10:02')
  expect(latestStamp(REC_NEW)).toBe('2026-11-10 09:33')
  expect(latestStamp('# p\n')).toBe(undefined)
  expect(latestStamp('# p\n## 20261110-x\n\n설명만 있다\n')).toBe(undefined)
  expect(isNewer(REC_NEW, REC_OLD)).toBe(true)
  expect(isNewer(REC_OLD, REC_NEW)).toBe(false)
  expect(isNewer(REC_NEW, REC_NEW)).toBe(false)
  expect(isNewer(REC_NEW, '# p\n')).toBe(false)
  expect(isNewer('# p\n', REC_OLD)).toBe(false)
})

const WT = '/repo/.claude/worktrees/wt'
const WT_PROGRESS = `${WT}/.specops/session-progress.md`
const ROOT_PROGRESS = '/repo/.specops/session-progress.md'

/** 파일 맵으로 읽기를 흉내 낸다 — 없는 경로는 ENOENT. */
const recordWorld = (on: PaneOn, files: Record<string, string>, fidDirs: string[] = []) => {
  const runs: Run[] = []
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 1_000 }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('fs.read', (_, e) => {
    const body = files[e.path]
    if (body !== undefined) return { value: body }
    throw new Error('ENOENT')
  })
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' || fidDirs.includes(e.path) }))
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  on('process.run', (_, e) => {
    const run = e as unknown as Run
    if (String(run.argv[1]).endsWith(BOARD_MODE)) return { value: { exitCode: 0, stdout: '', stderr: '' } }
    runs.push({ argv: [...run.argv], init: run.init })

    return { value: run.argv[0] === 'git' ? { exitCode: 0, stdout: '/repo/.git/worktrees/wt\n', stderr: '' } : STALE_OUT }
  })

  return runs
}

test('the newer of the worktree and project records wins', async ($, on) => {
  recordWorld(on, { [WT_PROGRESS]: REC_OLD, [ROOT_PROGRESS]: REC_NEW })
  await $.session.start({ cwd: WT, ...START })
  await drain()
  expect(await headOf()).toBe('devFSD · 20261110-new')
})

test('a worktree record that is at least as new keeps winning, as before', async ($, on) => {
  recordWorld(on, { [WT_PROGRESS]: REC_NEW, [ROOT_PROGRESS]: REC_OLD })
  await $.session.start({ cwd: WT, ...START })
  await drain()
  expect(await headOf()).toBe('devFSD · 20261110-new')
})

test('equal times and unreadable times keep the worktree record', async ($, on) => {
  const same = REC_NEW.replaceAll('20261110-new', '20261110-same')
  recordWorld(on, { [WT_PROGRESS]: same, [ROOT_PROGRESS]: REC_NEW })
  await $.session.start({ cwd: WT, ...START })
  await drain()
  expect(await headOf()).toBe('devFSD · 20261110-same')
})

test('unreadable record times keep the worktree record', async ($, on) => {
  const noStamp = '# p\n<!-- active-fid: 20261110-nostamp -->\n\n## 20261110-nostamp · x\n\n설명만\n'
  recordWorld(on, { [WT_PROGRESS]: noStamp, [ROOT_PROGRESS]: REC_NEW })
  await $.session.start({ cwd: WT, ...START })
  await drain()
  expect(await headOf()).toBe('devFSD · 20261110-nostamp')
})

test('a record in only one folder is used as before', async ($, on) => {
  recordWorld(on, { [ROOT_PROGRESS]: REC_NEW })
  await $.session.start({ cwd: WT, ...START })
  await drain()
  expect(await headOf()).toBe('devFSD · 20261110-new')
})

test('verify and stages follow the chosen record and look for the FID folder there first', async ($, on) => {
  const runs = recordWorld(on, { [WT_PROGRESS]: REC_OLD, [ROOT_PROGRESS]: REC_NEW }, ['/repo/.specops/20261110-new'])
  await $.session.start({ cwd: WT, ...START })
  await drain()
  await $.tool.call(editCall('toolu_rec1', { file_path: `${WT}/a.ts` }))
  await drain()

  const verify = runs.filter(r => r.argv[0] === 'bash')
  expect(verify.length).toBe(2) // 시작 1회 + 편집 1회
  for (const run of verify) {
    expect(run.argv[2]).toBe('current')
    expect(run.argv[3]).toBe('20261110-new')
    expect((run.init as { cwd?: string } | undefined)?.cwd).toBe('/repo')
  }
  expect(await headOf()).toBe('devFSD · 20261110-new')
})

test('verify looks in the chosen record folder first even when the worktree also has the FID folder', async ($, on) => {
  const runs = recordWorld(on, { [WT_PROGRESS]: REC_OLD, [ROOT_PROGRESS]: REC_NEW }, [`${WT}/.specops/20261110-new`, '/repo/.specops/20261110-new'])
  await $.session.start({ cwd: WT, ...START })
  await drain()
  await $.tool.call(editCall('toolu_rec2', { file_path: `${WT}/a.ts` }))
  await drain()

  const verify = runs.filter(r => r.argv[0] === 'bash')
  expect(verify.length).toBe(2)
  for (const run of verify) expect((run.init as { cwd?: string } | undefined)?.cwd).toBe('/repo')
})

// --- 경로별 단계 표시 (통합 절차 20261114) -----------------------------------------------

test('devFSD: a /basic FID grows 분석 and 계획 stages only when those steps were turned on', () => {
  const plain = basicAt(2)
  expect(laneLabel(plain, '20261106-x')).toBe('기본 경로')
  expect(stagesOf(plain, '20261106-x').map(s => s.key)).toEqual(['specify', 'implement', 'review', 'verify', 'pr'])
  const ext = PROG_T2([
    '- 2026-11-12 14:45 /plan 진행 (계획 2태스크 · 전문가 devfsd:security-designer-ko (/basic))',
    '- 2026-11-12 14:41 /approve 완료 (spec 1장 승인 (/basic))',
    '- 2026-11-12 14:41 /analyze 완료 (analysis.md (/basic))',
    '- 2026-11-12 14:22 /basic 시작 (요청)',
  ])
  expect(laneLabel(ext, '20261106-x')).toBe('기본 경로+')
  expect(isBasicLane(ext, '20261106-x')).toBe(true)
  expect(bar(ext)).toBe('분석✓ 명세✓ 계획● 구현○ 리뷰○ 검증○ PR○')
  expect(currentStageKey(ext, '20261106-x')).toBe('plan')
  const planDone = PROG_T2(['- 2026-11-12 14:55 /implement 완료 (x)', '- 2026-11-12 14:55 /plan 완료 (x)', '- 2026-11-12 14:45 /plan 진행 (x)', '- 2026-11-12 14:41 /approve 완료 (x)', '- 2026-11-12 14:22 /basic 시작 (요청)'])
  expect(bar(planDone)).toBe('명세✓ 계획✓ 구현✓ 리뷰○ 검증○ PR○') // 분석 기록이 없으면 분석 칸도 없다
})

test('devFSD: a full-path FID and a promoted one are labelled 풀 경로', () => {
  expect(laneLabel(PROG_T2(['- 2026-11-06 10:00 /specify 완료 (x)']), '20261106-x')).toBe('풀 경로')
  const promoted = PROG_T2(['- 2026-11-12 14:50 /full 승격 (x)', '- 2026-11-12 14:22 /basic 시작 (요청)'])
  expect(laneLabel(promoted, '20261106-x')).toBe('풀 경로')
})

test('devFSD: a batch FR shows the per-FR stages only, with the batch count as its lane', () => {
  expect(batchOf('batch-20260917-1649 3 14\n')).toEqual({ id: 'batch-20260917-1649', done: 3, total: 14 })
  for (const out of ['', 'batch-x 0 0', 'nope 1 2', 'batch-x a b']) expect(batchOf(out)).toBeUndefined()
  const batch = { id: 'batch-20260917-1649', done: 3, total: 14 }
  const fr = PROG_T2(['- 2026-11-06 10:20 /implement 진행 (T1)', '- 2026-11-06 10:10 /tasks 완료 (x)', '- 2026-11-06 10:05 /plan 완료 (x)', '- 2026-11-06 10:00 /specify 완료 (x)'])
  expect(laneLabel(fr, '20261106-x', batch)).toBe('일괄 3/14')
  expect(stagesOf(fr, '20261106-x', batch).map(s => `${s.label}${s.mark}`).join(' ')).toBe('명세✓ 명확화○ 설계✓ 분해✓ 구현● 검증○')
  expect(currentStageKey(fr, '20261106-x', batch)).toBe('implement')
  expect(stagesOf(fr, '20261106-x').map(s => s.key)).toContain('pr') // 일괄이 아니면 종전 12단계
})

test('devFSD: the head line names the lane for a /basic FID and stays bare for a full-path one', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)
  expect((await rowsOn())[0]).toBe('devFSD · 20261104-b') // 풀 경로는 종전 그대로

  w.progress = '# p\n\n## 20261104-b · y\n\n- 2026-11-12 14:45 /plan 진행 (x)\n- 2026-11-12 14:41 /approve 완료 (x)\n- 2026-11-12 14:22 /basic 시작 (요청)\n'
  await $.tool.call(editCall('toolu_lane1'))
  await drain()
  const rows = await rowsOn()
  expect(rows[0]).toBe('devFSD · 20261104-b · 기본 경로+')
  expect(rows[1]).toBe('명세✓ 계획● 구현○ 리뷰○ 검증○ PR○')
  expect(w.runs.filter(r => r.argv[0] === 'bash' && r.argv[1] === '-c').length).toBe(0) // §batch 라벨이 없으면 큐를 세지 않는다
})

test('devFSD: a batch FR (spec labelled §batch, queue counted by the script) shows 일괄 n/m and the per-FR stages', async ($, on) => {
  const w = verifyWorld(on)
  w.spec = '# s\n\n**§batch**: batch-20261114-0900\n'
  w.batch = { exitCode: 0, stdout: 'batch-20261114-0900 3 14\n', stderr: '' }
  await begin($, w)
  const rows = await rowsOn()
  expect(rows[0]).toBe('devFSD · 20261104-b · 일괄 3/14')
  expect(rows[1]?.split(' ').map(c => c.slice(0, -1))).toEqual(['분석', '명세', '명확화', '설계', '분해', '구현', '검증']) // FR 막대에 보안·통합·성능·데모·PR 이 없다
  const run = w.runs.find(r => String(r.argv[1]).endsWith('/scripts/_internal/batch-progress.sh'))
  expect(run?.argv[2]).toBe('20261104-b')

  w.batch = { exitCode: 0, stdout: '', stderr: '' } // 묶음이 끝났다(ACTIVE 없음) — 종전 풀 경로 표시로 돌아가고 경로 이름도 지워진다
  await $.tool.call(editCall('toolu_batch1'))
  await drain()
  const after = await rowsOn()
  expect(after[0]).toBe('devFSD · 20261104-b')
  expect(after[1]).toBe(BAR_B)
})

test('devFSD: 닫힌 일괄의 끝난 FR 은 끝맺음 기록이 없어도 완료다 — 다시 구현했으면 아니다', async ($, on) => {
  const w = verifyWorld(on)
  w.spec = '# s\n\n**§batch**: batch-20261114-0900\n'
  w.batch = { exitCode: 0, stdout: 'ENDED batch-20261114-0900\n', stderr: '' }
  const head = '# p\n\n## 20261104-b · y\n\n'
  const done = '- 2026-11-12 14:45 /verify PASS (x)\n- 2026-11-12 14:41 /implement 완료 (x)\n- 2026-11-12 14:22 /specify 완료 (x)\n'
  w.progress = head + done
  await begin($, w)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_own', skill: 'devfsd:implementing-ko' } as never)
  await drain()
  expect((await rowsOn()).join(' ')).toMatch(/검증✓/)
  expect((await rowsOn()).join(' ')).not.toMatch(/보안/) // 일괄 FR 의 막대 — 종전에는 `보안` 이 지금 단계였다
  expect(isVerifiedLast(w.progress, '20261104-b')).toBe(true)
  w.progress = `${head}- 2026-11-13 09:00 /implement 진행 (고치기)\n${done}`
  await $.tool.call(editCall('toolu_reopen'))
  await drain()
  expect(isVerifiedLast(w.progress, '20261104-b')).toBe(false)
  expect((await rowsOn()).join(' ')).toMatch(/구현●/)
  for (const rec of ['/specify 진행', '/plan 완료', '/tasks 완료']) expect(isVerifiedLast(`${head}- 2026-11-13 09:00 ${rec} (x)\n${done}`, '20261104-b')).toBe(false)
  for (const rec of ['/security-review 완료', '/integration-test SKIP', '/freework 완료']) expect(isVerifiedLast(`${head}- 2026-11-13 09:00 ${rec} (x)\n${done}`, '20261104-b')).toBe(true)
})

test('devFSD: 작업을 만들 때 남기는 첫 기록은 그 단계를 지금으로 보인다', () => {
  const at = (rec: string) => `# p\n\n## 20261104-b · y\n\n- 2026-11-12 14:22 ${rec} (x)\n`
  expect(currentStageKey(at('/specify 진행'), '20261104-b')).toBe('specify')
  expect(currentStageKey(at('/analyze 진행'), '20261104-b')).toBe('analyze')
  expect(isLifecycleDone(at('/specify 진행'), '20261104-b')).toBe(false)
})

// ---------------------------------------------------------------- devFSD: 명령별 구성 (20261118-console-command-board)

const MODE_INIT = ['MODE\tinit\t프로젝트 초기화', 'STEP\tdone\t준비', 'STEP\tcur\t답변', 'STEP\ttodo\t골격', 'ROW\t{d|준비 1분}\t', 'SINCE\t1700000000', ''].join('\n')

test('devFSD: board-mode 출력은 종류·흐름·FR·줄·시각으로 읽히고, 모르는 종류·MODE 없는 출력은 버린다', () => {
  expect(segsOf('{d|갈래} 기본 {k|●}{g|✓}')).toEqual([{ text: '갈래', tone: 'd' }, { text: ' 기본 ' }, { text: '●', tone: 'k' }, { text: '✓', tone: 'g' }])
  expect(segsOf('')).toEqual([])
  expect(cmdBoardOf(MODE_INIT)).toEqual({
    kind: 'init',
    title: '프로젝트 초기화',
    steps: [{ label: '준비', mark: 'done' }, { label: '답변', mark: 'cur' }, { label: '골격', mark: 'todo' }],
    frs: [],
    rows: [{ left: [{ text: '준비 1분', tone: 'd' }], right: [] }],
    since: 1_700_000_000_000,
  })
  const batch = cmdBoardOf('MODE\tbatch\t일괄 묶음 1/2\nFR\tdone\tFR-7\t목록\t\nFR\thold\tFR-9\t알림\t보류\nFR\twhat\tFR-1\tx\t\nSTEP\tzzz\tx\n')
  expect(batch?.frs).toEqual([{ mark: 'done', id: 'FR-7', text: '목록', note: '' }, { mark: 'hold', id: 'FR-9', text: '알림', note: '보류' }]) // 모르는 표시의 줄은 버린다
  expect(batch?.steps).toEqual([])
  expect(cmdBoardOf('')).toBeUndefined()
  expect(cmdBoardOf('STEP\tdone\tx\n')).toBeUndefined() // MODE 가 없다
  expect(cmdBoardOf('MODE\tsecret\tx\n')).toBeUndefined() // 모르는 종류
})

// 상태에 실린 모양은 관제판 그리기 테스트(console.test.ts 「명령별 구성」)가 본다 — 여기서는 스크립트를 어떻게 부르는지만 본다.
test('devFSD: 작업(FID)이 있으면 board-mode 를 그 FID 와 기록 폴더로 부른다 — 갱신 때마다 다시', async ($, on) => {
  const w = verifyWorld(on)
  w.mode = { exitCode: 0, stdout: 'MODE\tmaintain\t유지보수\n', stderr: '' }
  await begin($, w)
  expect(w.modeRuns.length).toBe(1)
  expect(w.modeRuns[0]?.argv[0]).toBe('bash')
  expect(w.modeRuns[0]?.argv.slice(2)).toEqual(['20261104-b'])
  expect(w.modeRuns[0]?.init?.cwd).toBe('/repo')
  expect(w.modeRuns[0]?.init?.timeoutMs).toBe(3_000)
  await $.tool.call(editCall('toolu_mode1'))
  await drain()
  expect(w.modeRuns.length).toBe(2)
})

test('devFSD: 작업(FID)이 없어도 board-mode 를 인자 없이 부른다 — /init-project 는 끝날 때까지 작업을 만들지 않는다', async ($, on) => {
  const w = verifyWorld(on)
  w.progress = '# p\n'
  w.mode = { exitCode: 0, stdout: MODE_INIT, stderr: '' }
  await begin($, w)
  expect(w.modeRuns.at(-1)?.argv.length).toBe(2) // bash + 스크립트 — FID 인자가 없다
  expect(w.modeRuns.at(-1)?.init?.cwd).toBe('/repo')
  expect(w.runs.length).toBe(0) // 검증기는 부르지 않는다
})

// fid-lane.sh(scripts/tests/governance/test-fid-lane.sh L1~L3)와 같은 사례 — 갈래 판정을 셸과 관제판이 같게 읽는지 잠근다.
test('the basic lane is read the same way as fid-lane.sh', () => {
  const progress = [
    '## 20261129-basic · 기본',
    '- 2026-11-29 10:05 /verify PASS (/basic)',
    '- 2026-11-29 10:00 /basic 시작 (x)',
    '',
    '## 20261129-promoted · 승격',
    '- 2026-11-29 10:30 /full 승격 (x)',
    '- 2026-11-29 10:00 /basic 시작 (x)',
    '',
    '## 20261129-full · 풀',
    '- 2026-11-29 10:00 /specify 완료 (x)',
    '- 2026-11-29 09:50 /basic-ish 시작 (x)',
    '',
  ].join('\n')
  expect(isBasicLane(progress, '20261129-basic')).toBe(true)
  expect(isBasicLane(progress, '20261129-promoted')).toBe(false)
  expect(isBasicLane(progress, '20261129-full')).toBe(false)
})

// ── 턴 끝의 실제 작업 목록(classic.Stop · background_tasks)과 맞춘다 (20261211) ─────────────────────────────
// 종료 알림을 못 받은 작업(턴 끝에 끊긴 명령 · 앱 재시작 · 놓친 알림)이 `실행 중` 에 남아 계기판이 `백그라운드 명령 중 · 15h58m` 으로 굳었고,
//   Agent 호출 없이 도는 에이전트(SendMessage 재개 · Workflow · 서브에이전트가 띄운 명령)는 목록에 없어 `대기` 로 보였다.
const stopWith = ($: Pane$, tasks: unknown[] | undefined) =>
  $.classic.Stop({
    session_id: 's1',
    transcript_path: '/t.jsonl',
    cwd: '/repo',
    hook_event_name: 'Stop',
    stop_hook_active: false,
    ...(tasks === undefined ? {} : { background_tasks: tasks }),
  } as never)

const shellTask = (id: string, description = `명령 ${id}`) => ({ id, type: 'shell', status: 'running', description, command: 'bash run.sh' })
const agentTask = (id: string, description: string) => ({ id, type: 'subagent', status: 'running', description, agent_type: 'general-purpose' })

test('a background command the engine no longer runs leaves running at the turn end', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background with ID: bx1. Output is being written to: /tmp/bx1.output.' }))
  await $.tool.call(bgBash('toolu_lost'))
  expect(running(await rowsOf())).toBe('▶ 실행 중 (1)')

  await stopWith($, [])
  expect(running(await rowsOf())).toBe('▶ 실행 중 (0)')
})

test('a command whose id was never read is matched by kind and count, newest kept', async ($, on) => {
  let t = 1_000
  on('clock.now', () => ({ value: t }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background' }))
  await $.tool.call(bgBash('toolu_old'))
  t = 2_000
  await $.tool.call(bgBash('toolu_new'))
  expect(running(await rowsOf())).toBe('▶ 실행 중 (2)')

  await stopWith($, [shellTask('bq9')])
  const rows = await rowsOf()
  expect(running(rows)).toBe('▶ 실행 중 (1)')
  expect(rows.some(row => row.includes('명령 toolu_new'))).toBe(true)
  expect(rows.some(row => row.includes('명령 toolu_old'))).toBe(false)
})

test('a tracked job the engine still runs stays, with its own start', async ($, on) => {
  let t = 1_000
  on('clock.now', () => ({ value: t }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background with ID: bk1. Output is being written to: /tmp/bk1.output.' }))
  await $.tool.call(bgBash('toolu_keep'))
  t = 61_000
  await stopWith($, [shellTask('bk1')])
  expect(writtenValue<Board>('devfsd.board', { running: [], recent: [] }).running.map(j => [j.id, j.startedAt])).toEqual([['toolu_keep', 1_000]])
})

test('work the engine runs without an Agent call joins running at the turn end', async ($, on) => {
  on('clock.now', () => ({ value: 5_000 }))
  await stopWith($, [agentTask('a9', '남은 변이 29개'), shellTask('bz2', '서브에이전트의 명령')])
  const b = writtenValue<Board>('devfsd.board', { running: [], recent: [] })
  expect(b.running.map(j => [j.kind, j.label, j.startedAt])).toEqual([
    ['agent', '남은 변이 29개', 5_000],
    ['bash', '서브에이전트의 명령', 5_000],
  ])

  // 다음 턴 끝에 엔진 목록에서 빠지면 함께 빠진다
  await stopWith($, [])
  expect(running(await rowsOf())).toBe('▶ 실행 중 (0)')
})

test('a Stop without a task list (older CLI) leaves running as it was', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Command running in background' }))
  await $.tool.call(bgBash('toolu_old_cli'))
  await stopWith($, undefined)
  expect(running(await rowsOf())).toBe('▶ 실행 중 (1)')
})

test('a command moved to the background by its timeout is tracked like a background one', async ($, on) => {
  on('clock.now', () => ({ value: 1_000 }))
  on('tool.call', () => ({ result: {}, text: 'Command did not complete within its 120s timeout and was moved to the background (ID: bm1). Output is being written to: /tmp/bm1.output.' }))
  await $.tool.call({ tool: 'Bash', tool_use_id: 'toolu_moved', command: 'bash slow.sh', description: '느린 명령' } as never)
  expect(running(await rowsOf())).toBe('▶ 실행 중 (1)')

  await notify($, 'toolu_moved', 'completed')
  expect(running(await rowsOf())).toBe('▶ 실행 중 (0)')
})

// ---------------------------------------------------------------- 커밋 뒤 중단된 작업

const AT = Date.parse('2026-12-15T10:53')
const STALL_PROG = (lines: string[]) => `# p\n\n## 20261215-x · y\n\n${lines.join('\n')}\n`
const OPEN = ['- 2026-12-15 10:53 /review 진행 (x)', '- 2026-12-15 10:53 /implement 완료 (x)', '- 2026-12-15 09:22 /basic 시작 (x)']

test('devFSD: a commit after the last stage record, with no verification, marks the task stalled', () => {
  const later = AT + 39 * 60_000
  const stalled = (lines: string[], commit = later, now = later + 10 * 60_000) => isStalledRecord(STALL_PROG(lines), '20261215-x', commit, now)
  expect(stalled(OPEN)).toBe(true)
  expect(stalled(OPEN, later, later + 60_000)).toBe(false) // 커밋 직후 — 기록이 아직 따라오는 중일 수 있다
  expect(stalled(OPEN, AT - 60_000)).toBe(false) // 기록보다 앞선 커밋
  // 검증 뒤 커밋 — 풀 경로는 게이트가 남아 정상 흐름이다. 닫기(데모·PR)만 남은 작업은 끝맺음을 커밋 전에 쓰므로, 끝맺음 없는 커밋은 흐름을 벗어난 것이다.
  const FULL = ['- 2026-12-15 10:53 /implement 완료 (x)', '- 2026-12-15 09:30 /tasks 완료 (x)', '- 2026-12-15 09:22 /specify 완료 (x)']
  const GATES = ['- 2026-12-15 10:53 /performance-test SKIP (x)', '- 2026-12-15 10:53 /integration-test SKIP (x)', '- 2026-12-15 10:53 /security-review PASS (x)']
  expect(stalled(['- 2026-12-15 10:53 /verify PASS (x)', ...FULL])).toBe(false)
  expect(stalled([...GATES, '- 2026-12-15 10:53 /verify PASS (x)', ...FULL])).toBe(true)
  expect(stalled(['- 2026-12-15 10:53 /verify PASS (x)', ...OPEN])).toBe(true) // 기본 경로 — 검증 다음이 닫기다
  expect(stalled([...GATES, '- 2026-12-15 10:53 /verify PASS (x)', ...FULL], AT - 60_000)).toBe(false) // 커밋이 기록보다 앞 — PR 게이트에서 답을 기다리는 중
  expect(stalled(['- 2026-12-15 10:53 /lifecycle DONE (PR #1)', ...OPEN])).toBe(false)
  expect(stalled(['- 2026-12-15 12:00 /freework 완료 (x)', ...OPEN])).toBe(true) // 자유작업 기록은 단계가 아니다
  expect(stalled(['- 2026-12-15 12:00 /implement 진행 (재개)', ...OPEN])).toBe(false) // 다시 이어 갔다
})

test('devFSD: the console says the task stalled after a commit and drops the current-stage highlight', async ($, on) => {
  const w = verifyWorld(on)
  w.now = Date.parse('2026-11-04T12:09')
  w.commitAt = `${Date.parse('2026-11-04T11:09') / 1000}\n`
  w.progress = PROG.replace('/implement 진행 (T1)', '/implement DONE (T1)') // 구현을 끝내고 검증 없이 커밋했다
  await begin($, w)
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /devFSD · / }))?.text).toContain('devFSD · 최근 20261104-b · 중단')
  expect(await ui.find({ type: 'Text', text: /▶ / })).toBeUndefined()
  await ui.unmount()
})

test('devFSD: during manual work the console says so and shows the devFSD task as recent', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  await begin($, w)
  const before = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await before.find({ type: 'Text', text: /수동 작업 중/ })).toBeUndefined()
  await before.unmount()
  await $.session.append({ door: 'prompt', origin: { kind: 'unclassified' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: 'rename this variable' }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'W2' })
  await drain()
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /수동 작업 중/ })).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /devFSD · / }))?.text).toContain('devFSD · 최근 20261104-b')
  expect(await ui.find({ type: 'Text', text: /▶ 구현|검증 STALE/ })).toBeUndefined()
  await ui.unmount()
})

test('devFSD: a plain request right after an off-flow commit is manual work, without waiting for the grace period', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  w.now = Date.parse('2026-11-04T10:12')
  await begin($, w)
  w.progress = PROG.replace("- 2026-11-04 10:05", "- 2026-11-04 10:09 /review 진행 (x)\n- 2026-11-04 10:05")
  w.commitAt = `${Date.parse('2026-11-04T10:11') / 1000}\n`
  await $.tool.call(editCall('toolu_c1')) // 이 세션이 움직인 작업 — 커밋 1분 뒤라 아직 중단으로 안 본다
  await drain()
  await $.session.append({ door: 'prompt', origin: { kind: 'unclassified' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: 'rename this variable' }] } } as never)
  await drain()
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /수동 작업 중/ })).toBeDefined()
  await ui.unmount()
})

test('devFSD: the first line of a turn is a manual request even when the turn already started (real engine order)', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  w.now = Date.parse('2026-11-04T10:12')
  await begin($, w)
  await $.tool.call(editCall('toolu_c1')) // 이 세션이 움직인 작업 — 갈래 표시 기록이 있어 devFSD 가 쥐고 있던 일
  await drain()
  await $.turn.start({ text: 'commit the working tree', turnId: 'W1' }) // 엔진은 턴을 연 뒤 첫 줄을 붙인다
  await drain()
  await $.session.append({ door: 'prompt', origin: { kind: 'human' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: 'commit the working tree' }] } } as never)
  await drain()
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /수동 작업 중/ })).toBeDefined()
  await ui.unmount()
})

// ── 자유작업 기록 (20261217) — 수동 작업 중 고친 파일만 scripts/freework-ledger.sh record 로 넘긴다 ──
const LEDGER_SH = '/scripts/freework-ledger.sh'
const ledgerRuns = (w: World) => w.runs.filter(r => String(r.argv[1]).endsWith(LEDGER_SH))

test('devFSD: an edit during manual work is recorded with the human request and the file', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  await begin($, w)
  await $.session.append({ door: 'prompt', origin: { kind: 'human' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: '입고 API 에 수량 상한 추가' }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  await $.tool.call(editCall('toolu_f1', { file_path: '/repo/server/api/ReceiptController.java' }))
  await drain()
  const runs = ledgerRuns(w)
  expect(runs.length).toBe(1)
  expect(runs[0]?.argv[2]).toBe('record')
  expect(runs[0]?.init?.cwd).toBe('/repo')
  const sent = JSON.parse(String(runs[0]?.init?.stdin))
  expect(sent).toEqual({ file: '/repo/server/api/ReceiptController.java', request: '입고 API 에 수량 상한 추가', fid: '20261104-b' })
})

test('devFSD: an edit while devFSD holds the work is not recorded as free work', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  await begin($, w)
  await $.session.append({ door: 'prompt', origin: { kind: 'human' }, uuid: 'u0', message: { type: 'user', content: [{ type: 'text', text: '먼저 수동으로' }] } } as never)
  await $.session.append({ door: 'command', origin: { kind: 'human' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: '<command-name>/specops-ko:maintain</command-name>' }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /수동 작업 중/ })).toBeUndefined()
  await ui.unmount()
  await $.tool.call(editCall('toolu_f2'))
  await drain()
  expect(ledgerRuns(w).length).toBe(0)
})

test('devFSD: a denied edit during manual work is not recorded', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  await begin($, w)
  await $.session.append({ door: 'prompt', origin: { kind: 'human' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: 'x 고쳐' }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  w.reply = { deny: 'no' }
  await $.tool.call(editCall('toolu_f3'))
  await drain()
  expect(ledgerRuns(w).length).toBe(0)
})

// ── 일괄(/start-all) 중의 말 (20261222) — 첫 FR 이 기록되기 전에는 활성 작업이 앞서 끝난 작업이다 ──
const batchWorld = (on: PaneOn) => {
  const w = verifyWorld(on)
  w.isBatchActive = true
  w.progress = PROG_DONE.replace('# p\n', '# p\n\n<!-- active-fid: 20261104-b -->\n')
  on('fs.list', (_, e) => {
    if (e.path !== '/repo/.specops') throw new Error('ENOENT')

    return { value: [{ name: 'batch-20261104-0900', kind: 'dir', size: 0, mtimeMs: 0 }] as never }
  })
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))

  return w
}
const say = async ($: Pane$, uuid: string, door: string, text: string) => {
  await $.session.append({ door, origin: { kind: 'human' }, uuid, message: { type: 'user', content: [{ type: 'text', text }] } } as never)
  await drain()
}
const turnEnds = async ($: Pane$, turnId: string) => {
  await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId, reason: 'answer' })
  await drain()
}
const isManualShown = async ($: Pane$) => {
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  const found = await ui.find({ type: 'Text', text: /수동 작업 중/ })
  await ui.unmount()

  return found !== undefined
}
const START_ALL = `<command-name>/${['devfsd', 'start-all'].join(':')}</command-name>` // 이름을 나눠 적는다 — gate-presence 의 비활성 명령 호출 검사
const QUEUE_MD = '/repo/.specops/batch-20261104-0900/queue.md'

test('devFSD: words during /start-all stay devFSD work while the active task is an earlier finished one', async ($, on) => {
  const w = batchWorld(on)
  await begin($, w)
  await say($, 'u1', 'command', START_ALL)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await turnEnds($, 'W1')
  await say($, 'u2', 'prompt', '진행중?')
  await $.turn.start({ text: 'go', turnId: 'W2' })
  await drain()
  expect(await isManualShown($)).toBe(false)
  await $.tool.call(editCall('toolu_b1', { file_path: '/repo/.specops/20261104-c/spec.md', agentId: 'sub1' }))
  await drain()
  expect(ledgerRuns(w).length).toBe(0) // 작업자가 쓴 문서는 자유작업이 아니다
})

test('devFSD: once the batch is over the next request is manual work again', async ($, on) => {
  const w = batchWorld(on)
  await begin($, w)
  await say($, 'u1', 'command', START_ALL)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await $.tool.call(fgBash('toolu_b2'))
  await drain()
  w.isBatchActive = false
  await turnEnds($, 'W1')
  await say($, 'u2', 'prompt', '이 변수 이름 바꿔')
  await $.turn.start({ text: 'go', turnId: 'W2' })
  await drain()
  expect(await isManualShown($)).toBe(true)
})

test('devFSD: after an app restart, moving the batch queue claims the batch again', async ($, on) => {
  const w = batchWorld(on)
  await begin($, w)
  await say($, 'u1', 'prompt', '이어서 해')
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  expect(await isManualShown($)).toBe(true) // 아직 근거가 없다
  await $.tool.call(editCall('toolu_b3', { file_path: QUEUE_MD }))
  await drain()
  expect(await isManualShown($)).toBe(false)
  expect(ledgerRuns(w).length).toBe(0)
  await turnEnds($, 'W1')
  await say($, 'u2', 'prompt', '진행중?')
  await $.turn.start({ text: 'go', turnId: 'W2' })
  await drain()
  expect(await isManualShown($)).toBe(false)
})

test('devFSD: another session in the same folder does not become devFSD work because a batch is active', async ($, on) => {
  const w = batchWorld(on)
  await begin($, w)
  await say($, 'u1', 'prompt', '이 변수 이름 바꿔')
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await $.tool.call(fgBash('toolu_b4', { command: `cat ${QUEUE_MD}` }))
  await drain()
  expect(await isManualShown($)).toBe(true)
})

test('devFSD: batch evidence is a queue script on a batch folder or a batch document, not a read', () => {
  expect(isBatchCommand('bash "/p a/devfsd"/scripts/_internal/queue-set-status.sh .specops/batch-1/queue.md FR-7 PLAN_DONE x')).toBe(true)
  expect(isBatchCommand('cd /r && bash /p/scripts/_internal/init-batch-queue.sh ".specops/$BATCH_ID"')).toBe(true)
  expect(isBatchCommand('cat /p/scripts/_internal/queue-set-status.sh .specops/batch-1/queue.md')).toBe(false)
  expect(isBatchCommand('bash scripts/tests/test-queue-set-status.sh')).toBe(false)
  expect(isBatchDoc(QUEUE_MD)).toBe(true)
  expect(isBatchDoc('/repo/.specops/20261104-b/plan.md')).toBe(false)
  expect(batchAtNow(5, false, 5 + BATCH_GRACE_MS - 1)).toBe(5) // 명령 직후 — ACTIVE 가 아직 없다
  expect(batchAtNow(5, false, 5 + BATCH_GRACE_MS)).toBeUndefined()
  expect(batchAtNow(BATCH_SEEN, false, 1)).toBeUndefined() // 봤던 표시가 사라졌다 = 끝났다
  expect(batchAtNow(undefined, true, 1)).toBeUndefined() // 다른 세션의 일괄
})

test('devFSD: text the app puts in the user slot is not a request, and a split child instruction is devFSD work', () => {
  const note = '<system-reminder>\nIf a tool call above failed…\n</system-reminder>'
  expect(requestOf('prompt', note)).toBeUndefined()
  expect(requestOf('prompt', `${note}\n\nThe app was quit while you were working. Please continue from where you left off.`)).toBeUndefined()
  expect(requestOf('prompt', `${note}\n<side-sessions-event>done</side-sessions-event>`)).toBeUndefined()
  expect(requestOf('prompt', `${note}\n지금부터 opus 로`)).toBe('other')
  expect(personText(`${note}\n지금부터 opus 로`)).toBe('지금부터 opus 로')
  expect(requestOf('prompt', '[분리 자식 세션 재개 — FID 20261104-b] 사용자 답: B')).toBe('devfsd')
  expect(requestOf('prompt', '[분리 자식 세션 — FID 20261104-b · 계획부터]\n…')).toBe('devfsd')
  expect(requestOf('prompt', '분리 자식 세션이 뭐야?')).toBe('other')
})

// ── 결함 자동 보고 (20261219) — devFSD 스크립트가 bash 오류로 깨진 출력만 scripts/defect-report.sh 로 넘긴다 ──
test('devFSD: only a bash error line from a plugin script counts as a fault', () => {
  const root = '/p/devfsd/5.0.0'
  expect(scriptFaultOf(`ok\n${root}/scripts/a-b.sh: line 12: x: unbound variable\n`, root)).toEqual({ component: 'scripts/a-b.sh', line: '12', symptom: 'x: unbound variable' })
  expect(scriptFaultOf(`bash: ${root}/hooks/h.sh: line 3: syntax error`, root)?.component).toBe('hooks/h.sh')
  expect(scriptFaultOf('/repo/scripts/a-b.sh: line 12: x: unbound variable', root)).toBeUndefined() // 하류 자신의 스크립트
  expect(scriptFaultOf(`${root}/scripts/a-b.sh: FID 가 없다`, root)).toBeUndefined() // 스크립트가 일부러 낸 안내
  expect(scriptFaultOf(undefined, root)).toBeUndefined()
  // 사용법 안내(`${1:?usage: …}`)는 결함이 아니다 — 그 뒤의 진짜 오류는 가리지 않는다
  const usage = `${root}/scripts/a-b.sh: line 7: 1: usage: a-b.sh <FID>`
  expect(scriptFaultOf(usage, root)).toBeUndefined()
  expect(scriptFaultOf(`${root}/scripts/a-b.sh: line 3: 1: FID required`, root)).toBeUndefined()
  expect(scriptFaultOf(`${usage}\n${root}/scripts/c.sh: line 9: y: unbound variable`, root)?.component).toBe('scripts/c.sh')
  expect(scriptFaultOf(`${root}/scripts/a-b.sh: line 7: 1: unbound variable`, root)?.symptom).toBe('1: unbound variable')
  expect(scriptFaultOf(`${root}/scripts/a-b.sh: line 7: usage: command not found`, root)?.symptom).toBe('usage: command not found')
})

test('devFSD: a broken plugin script is reported once and the tool result is untouched', async ($, on) => {
  const w = verifyWorld(on)
  await begin($, w)
  await $.tool.call({ tool: 'Bash', tool_use_id: 'toolu_d0', command: 'ls' })
  await drain()
  // 플러그인 폴더는 모듈이 스스로 부른 devFSD 스크립트의 경로에서 읽는다
  const root = [...w.runs, ...w.modeRuns].map(r => String(r.argv[1]).split('/scripts/')).find(p => p.length === 2)?.[0] ?? ''
  expect(root === '').toBe(false)
  const text = `${root}/scripts/a-b.sh: line 12: x: unbound variable`
  w.reply = { result: {}, text }
  const first = await $.tool.call({ tool: 'Bash', tool_use_id: 'toolu_d1', command: 'bash a' })
  await $.tool.call({ tool: 'Bash', tool_use_id: 'toolu_d2', command: 'bash a' })
  await drain()
  expect(first.text).toBe(text)
  const runs = w.runs.filter(r => String(r.argv[1]).endsWith('/scripts/defect-report.sh'))
  expect(runs.length).toBe(1)
  expect(runs[0]?.argv.slice(2, 7)).toEqual(['add', '--component', 'scripts/a-b.sh', '--symptom', 'x: unbound variable'])
})

// ── 계기판 동기화 (20261223) — 턴이 닫힌 동안의 기록 · 보조 skill ──
const boardNow = () => writtenValue<Board>('devfsd.board', { running: [], recent: [] })
const stageLine = () => (boardNow().stages ?? []).map(st => `${st.label}${st.mark}`).join(' ')
const CHILD_WROTE = PROG.replace('- 2026-11-04 10:05 /implement 진행 (T1)', '- 2026-11-04 10:30 /verify PASS (evidence.md)\n- 2026-11-04 10:20 /implement DONE (T1~T3)')

test('devFSD: the stage bar follows records written while the turn is closed (split child session)', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000 })
  const w = verifyWorld(on, true)
  w.answer = { exitCode: 0, stdout: 'PASS\n', stderr: '' } as never
  w.reply = { result: {}, text: 'Command running in background with ID: bsplit1' }
  await begin($, w)
  await $.tool.call(bgBash('toolu_split', { command: 'bash /p/scripts/split-session.sh run 20261104-b --from plan' }))
  await drain()
  expect(stageLine()).toContain('구현● 검증○')

  // 자식 세션이 단계를 남긴다 — 부모는 턴을 닫고 기다리는 중이라 도구 호출이 없다
  w.progress = CHILD_WROTE
  await clock.advance(5_000)
  await drain()
  expect(stageLine()).toContain('구현✓ 검증✓')
  expect(boardNow().verify).toBe('검증 PASS')
})

test('devFSD: an unchanged record is not recomputed on every tick, and an idle session does not read it', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000 })
  const w = verifyWorld(on, true)
  w.reply = { result: {}, text: 'Command running in background with ID: bsplit2' }
  const base = await begin($, w)
  const reads = w.reads
  await clock.advance(30_000)
  await drain()
  expect(w.reads).toBe(reads) // 도는 것이 없으면 기록 파일을 읽지 않는다
  expect(bash(w).length).toBe(base)

  await $.tool.call(bgBash('toolu_split2'))
  await drain()
  const ran = bash(w).length
  await clock.advance(30_000)
  await drain()
  expect(bash(w).length).toBe(ran) // 기록이 그대로면 검증기를 다시 부르지 않는다
})

test('devFSD: a helper skill during manual work does not turn the session into devFSD work', async ($, on) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  await begin($, w)
  await say($, 'u1', 'prompt', '이 오류 원인 찾아줘')
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  expect(boardNow().isManual).toBe(true)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_h1', skill: 'devfsd:systematic-debugging-ko' } as never)
  await drain()
  expect(boardNow().isManual).toBe(true)
  expect(boardNow().isUntouched).toBe(true)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_h2', skill: 'devfsd:implementing-ko' } as never)
  await drain()
  expect(boardNow().isManual).toBe(false)
})

test('devFSD: a flow skill is a stage skill or a command that starts work', () => {
  const cmd = (name: string) => ['devfsd', name].join(':') // 이름을 나눠 적는다 — gate-presence 의 비활성 명령 호출 검사
  for (const s of ['devfsd:specifying-ko', 'devfsd:verifying-evidence-ko', 'specops-ko:planning-ko', cmd('init-project'), cmd('start-all-auto'), cmd('quick-fix')]) expect(isFlowSkill(s)).toBe(true)
  for (const s of ['devfsd:systematic-debugging-ko', 'devfsd:karpathy-ko', 'devfsd:advisor-ko', 'devfsd:gbrain-ko', cmd('doctor'), cmd('status'), 'simplify', 'other:planning-ko']) expect(isFlowSkill(s)).toBe(false)
  expect(isWorkCommand('maintain')).toBe(true)
  expect(isWorkCommand('doctor')).toBe(false)
})

// ── 이어 가는 말로 읽은 턴이 다른 일이었다 (20261223 · talk-resume.ts) ─────────────────────────────────
// 멈춰 있는 작업이 있는 세션의 일반 요청은 뜻을 가리지 않고 이어 가는 말로 읽는다. 하류 실측: 12월 작업 85건 중 19건이 끝맺음 없이 멈춰 있었고,
//   그 세션에서 시킨 다른 일이 모두 `자율주행 중` 으로 보였으며 그때 고친 파일은 자유작업으로 남지 않았다. 말 대신 그 턴이 한 일로 가른다.
const TOUCHED = PROG.replace('- 2026-11-04 10:05', '- 2026-11-04 10:09 /implement 진행 (T2)\n- 2026-11-04 10:05')
const AT_PLAN = PROG.replace('- 2026-11-04 10:05 /implement 진행 (T1)\n- 2026-11-04 10:04 /tasks 완료 (tasks.md)\n- 2026-11-04 10:03 /plan SKIP (lite)', '- 2026-11-04 10:03 /plan 진행 (x)')

/** 이 세션이 움직인 멈춘 작업 — 기록이 세션을 연 뒤 바뀌었고 턴은 닫혀 있다. */
const pausedWorld = async ($: Pane$, on: PaneOn, progress = TOUCHED) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))
  w.now = Date.parse('2026-11-04T10:12')
  await begin($, w)
  w.progress = progress
  await $.tool.call(fgBash('toolu_p0', { command: 'bash /p/scripts/basic-path.sh seal 20261104-b' }))
  await drain()
  await $.tool.call(editCall('toolu_p1', { file_path: '/repo/.specops/20261104-b/spec.md' }))
  await drain()

  return w
}
const asks = async ($: Pane$, uuid: string, turnId: string, text: string) => {
  await say($, uuid, 'prompt', text)
  await $.turn.start({ text: 'go', turnId })
  await drain()
}
const ends = async ($: Pane$, turnId: string) => {
  await stopWith($, undefined)
  await turnEnds($, turnId)
}
const ledgerFiles = (w: World) => ledgerRuns(w).map(r => JSON.parse(String(r.init?.stdin)).file)

test('devFSD: a turn read as resuming that only edited code was other work — manual from the turn end', async ($, on) => {
  const w = await pausedWorld($, on)
  await asks($, 'u1', 'W1', '헤더 색 바꿔줘')
  expect(boardNow().isManual).toBe(false) // 멈춘 작업을 이어 가는 말로 읽는다
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/header.css' }))
  await $.tool.call(editCall('toolu_e2', { file_path: '/repo/src/header.css' }))
  await $.tool.call(editCall('toolu_e3', { file_path: '/repo/docs/notes.md' }))
  await drain()
  expect(ledgerRuns(w).length).toBe(0) // 구현 단계는 주 세션이 신호 없이도 코드를 고친다 — 턴이 끝날 때까지 미룬다
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(true)
  expect(boardNow().isAside).toBe(true)
  expect(ledgerFiles(w)).toEqual(['/repo/src/header.css']) // 같은 파일은 한 번 · 문서는 세지 않는다
  expect(JSON.parse(String(ledgerRuns(w)[0]?.init?.stdin)).request).toBe('헤더 색 바꿔줘')

  await asks($, 'u2', 'W2', '여백도 줄여줘') // 다음 일반 요청은 처음부터 수동 작업이다
  expect(await isManualShown($)).toBe(true)
  await $.tool.call(editCall('toolu_e4', { file_path: '/repo/src/layout.css' }))
  await drain()
  expect(ledgerFiles(w)).toEqual(['/repo/src/header.css', '/repo/src/layout.css'])
})

test('devFSD: a resuming turn that moved the record or called devFSD stays devFSD work', async ($, on) => {
  const w = await pausedWorld($, on)
  await asks($, 'u1', 'W1', '진행해')
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/a.ts' }))
  w.progress = TOUCHED.replace('- 2026-11-04 10:09', '- 2026-11-04 10:13 /implement 완료 (T2)\n- 2026-11-04 10:09') // 기록이 나아갔다
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)
  expect(boardNow().isAside).not.toBe(true)

  await asks($, 'u2', 'W2', '계속')
  await $.tool.call(editCall('toolu_e2', { file_path: '/repo/src/b.ts' }))
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_s1', skill: 'devfsd:implementing-ko' } as never) // 단계 skill
  await ends($, 'W2')
  expect(boardNow().isManual).toBe(false)

  await asks($, 'u3', 'W3', '응')
  await $.tool.call(editCall('toolu_e3', { file_path: '/repo/src/c.ts' }))
  await $.tool.call({ tool: 'Agent', tool_use_id: 'toolu_a1', subagent_type: 'devfsd:code-reviewer-ko', description: '리뷰', prompt: 'x' } as never)
  await ends($, 'W3')
  expect(boardNow().isManual).toBe(false)

  await asks($, 'u4', 'W4', '이건 왜 이래?') // 곁가지 질문 — 코드를 고치지 않았다
  await $.tool.call(editCall('toolu_e4', { file_path: '/repo/.specops/20261104-b/spec.md' }))
  await ends($, 'W4')
  expect(boardNow().isManual).toBe(false)
  expect(ledgerRuns(w).length).toBe(0)
})

test('devFSD: a verify or freework record alone is not the flow moving', async ($, on) => {
  const w = await pausedWorld($, on)
  await asks($, 'u1', 'W1', '로그 문구 고쳐줘')
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/log.ts' }))
  w.progress = TOUCHED.replace('- 2026-11-04 10:09', '- 2026-11-04 10:14 /freework 완료 (x)\n- 2026-11-04 10:13 /verify PASS (x)\n- 2026-11-04 10:09')
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(true)
  expect(ledgerFiles(w)).toEqual(['/repo/src/log.ts'])
})

test('devFSD: at a stage where the main session writes no code, the first code edit is other work at once', async ($, on) => {
  const w = await pausedWorld($, on, AT_PLAN)
  await asks($, 'u1', 'W1', '버튼 문구 바꿔줘')
  expect(boardNow().isManual).toBe(false)
  await $.tool.call(editCall('toolu_e0', { file_path: '/repo/.specops/20261104-b/plan.md' })) // 설계 문서 — 그 단계의 일이다
  await drain()
  expect(boardNow().isManual).toBe(false)
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/button.tsx' }))
  await drain()
  expect(await isManualShown($)).toBe(true) // 턴이 끝나기 전에 바로
  expect(ledgerFiles(w)).toEqual(['/repo/src/button.tsx'])
  await $.tool.call(editCall('toolu_e2', { file_path: '/repo/src/button.test.tsx' }))
  await drain()
  expect(ledgerFiles(w)).toEqual(['/repo/src/button.tsx', '/repo/src/button.test.tsx'])
})

test('devFSD: after other work, a devFSD signal or a moved record returns to devFSD work', async ($, on) => {
  const w = await pausedWorld($, on)
  await asks($, 'u1', 'W1', '헤더 색 바꿔줘')
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/header.css' }))
  await ends($, 'W1')
  expect(boardNow().isAside).toBe(true)

  await asks($, 'u2', 'W2', '이제 하던 작업 계속해')
  expect(boardNow().isManual).toBe(true)
  w.progress = TOUCHED.replace('- 2026-11-04 10:09', '- 2026-11-04 10:20 /implement 완료 (T2)\n- 2026-11-04 10:09') // 스크립트가 단계 기록을 남겼다
  await $.tool.call(fgBash('toolu_b1'))
  await $.tool.call(editCall('toolu_e2', { file_path: '/repo/.specops/20261104-b/tasks.md' }))
  await drain()
  expect(boardNow().isManual).toBe(false)
  expect(boardNow().isAside).toBe(false)
  await ends($, 'W2')

  await asks($, 'u3', 'W3', '응') // 다시 이어 가는 말로 읽는다
  expect(boardNow().isManual).toBe(false)
})

test('devFSD: flowSignature ignores verify and freework records; code files exclude task documents', () => {
  const sig = flowSignature(TOUCHED)
  expect(sig).toBe('20261104-b|7|/implement 진행')
  expect(flowSignature(TOUCHED.replace('- 2026-11-04 10:09', '- 2026-11-04 10:14 /freework 완료 (x)\n- 2026-11-04 10:13 /verify PASS (x)\n- 2026-11-04 10:09'))).toBe(sig)
  expect(flowSignature(TOUCHED.replace('- 2026-11-04 10:09', '- 2026-11-04 10:13 /implement 진행 (T3)\n- 2026-11-04 10:09'))).not.toBe(sig) // 같은 낱말이어도 기록이 늘었다
  expect(flowSignature('# p\n')).toBe('')
  for (const f of ['/repo/src/a.ts', '/repo/hooks/x.sh', '/repo/screens-old/a.html', '/repo/package.json']) expect(isCodeFile(f)).toBe(true)
  for (const f of ['/repo/.specops/20261104-b/spec.md', '/repo/screens/login.html', '/repo/README.md', '/repo/docs/a.txt', 'screens/a.html']) expect(isCodeFile(f)).toBe(false)
  const at = (key: string) => ({ running: [], recent: [], stages: [{ key, label: key, mark: '●', isCurrent: true }] }) as never
  for (const k of ['analyze', 'specify', 'clarify', 'plan', 'tasks', 'demo', 'pr']) expect(isNoCodeStage(at(k))).toBe(true)
  for (const k of ['implement', 'verify', 'security', 'integration', 'performance']) expect(isNoCodeStage(at(k))).toBe(false)
  expect(isNoCodeStage({ running: [], recent: [] })).toBe(false) // 지금 단계를 모르면 턴 끝으로 미룬다
})

// ── 계기판 동기화 2차 (20261224) — 말·커밋으로 짐작하지 않고 이 세션이 실제로 부른 devFSD 신호를 믿는다 ─────────────────
const FULL_IMPL = ['- 2026-12-15 10:53 /implement 진행 (T3 완료)', '- 2026-12-15 10:20 /tasks 완료 (x)', '- 2026-12-15 09:22 /specify 완료 (x)']
const GATES_DONE = ['- 2026-12-15 11:55 /performance-test DONE (x)', '- 2026-12-15 11:55 /integration-test DONE (x)', '- 2026-12-15 11:55 /security-review DONE (x)', '- 2026-12-15 11:06 /verify PASS (x)', '- 2026-12-15 10:55 /implement DONE (x)', ...FULL_IMPL]
/** 턴·요청 이벤트까지 받는 세계 — 세션을 열기 전이다. */
const talkWorld = (on: PaneOn) => {
  const w = verifyWorld(on)
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  on('session.append', (_$, e, next) => next(e))
  on('ui.status', () => ({ value: undefined }))

  return w
}

test('devFSD: commits before the full-path implementation is over are normal, not a stalled task', () => {
  const stalled = (lines: string[]) => isStalledRecord(STALL_PROG(lines), '20261215-x', AT + 20 * 60_000, AT + 90 * 60_000)
  expect(stalled(FULL_IMPL)).toBe(false) // 태스크마다 커밋한다
  expect(stalled(['- 2026-12-15 10:53 /clarify 완료 (승인 대기)', '- 2026-12-15 10:50 /specify 완료 (x)'])).toBe(false) // 설계 문서 커밋
  expect(stalled(['- 2026-12-15 10:53 /implement DONE (x)', ...FULL_IMPL.slice(1)])).toBe(true) // 구현이 끝났는데 검증 없이 커밋
  expect(stalled(['- 2026-12-15 10:53 /implement 완료 (x)', '- 2026-12-15 09:22 /basic 시작 (x)'])).toBe(true)
  expect(stalled(['- 2026-12-15 10:53 /plan 진행 (x)', '- 2026-12-15 10:50 /approve 완료 (x)', '- 2026-12-15 09:22 /basic 시작 (x)'])).toBe(true) // 기본 경로는 끝에 한 번 커밋한다
})

test('devFSD: a re-verification after the gates does not move the stage back to security', () => {
  const at = (lines: string[]) => currentStageKey(STALL_PROG(lines), '20261215-x')
  expect(at(['- 2026-12-15 12:01 /verify PASS (x)', ...GATES_DONE])).toBe('demo')
  expect(at(['- 2026-12-15 12:01 /verify PASS (x)', '- 2026-12-15 11:58 /demo DONE (x)', ...GATES_DONE])).toBe('pr')
  expect(at(['- 2026-12-15 12:01 /verify PASS (x)', '- 2026-12-15 11:58 /implement 완료 (수정)', ...GATES_DONE])).toBe('security') // 코드가 다시 바뀌었으면 게이트도 다시다
  expect(at(['- 2026-12-15 12:01 /verify PASS (x)', '- 2026-12-15 11:55 /security-review FAIL (x)', ...GATES_DONE.slice(4)])).toBe('security')
  expect(at(['- 2026-12-15 11:58 /implement 완료 (수정)', ...GATES_DONE])).toBe('verify')
  expect(at(['- 2026-12-15 12:01 /security-review DONE (x)', ...GATES_DONE])).toBe('integration') // 게이트를 다시 돌리는 중이면 다음 게이트로 간다
})

test('devFSD: CI notices, shell lines the person ran, and screen commands are not requests', () => {
  expect(requestOf('prompt', '<ci-monitor-event>"Auto-fix pull requests" is watching</ci-monitor-event>')).toBeUndefined()
  expect(requestOf('prompt', '<bash-input>ls</bash-input><bash-stdout>a</bash-stdout><bash-stderr></bash-stderr>')).toBeUndefined()
  expect(requestOf('prompt', '<ci-monitor-event pr="1">x</ci-monitor-event>')).toBeUndefined()
  expect(requestOf('prompt', '<ci-monitor-event>x</ci-monitor-event>\n이것도 고쳐줘')).toBe('other')
  for (const name of ['reload-plugins', 'model', 'devfsd-gauge']) expect(requestOf('command', `<command-name>/${name}</command-name>`)).toBeUndefined()
  expect(requestOf('command', '<command-name>/code-review</command-name>')).toBe('other')
})

test('devFSD: the scripts that record a stage are a devFSD signal; reading them or recording a verify is not', () => {
  const at = '/p/scripts'
  for (const c of [`bash '${at}/session-progress-append.sh' 20261104-b /implement 완료 "T2"`, `bash "${at}/session-progress-append.sh" "$FID" "/security-review" DONE`, `cd /r && bash ${at}/_internal/record-task-done.sh 20261104-b T1 "x"`, `bash ${at}/split-session.sh run 20261104-b --from plan`, `bash ${at}/basic-path.sh review 20261104-b`]) expect(isLifecycleCommand(c)).toBe(true)
  for (const c of [`bash ${at}/session-progress-append.sh 20261104-b /verify PASS "x"`, `bash ${at}/session-progress-append.sh 20261104-b /freework 완료`, `cat ${at}/session-progress-append.sh | head`, `sed -n 1,9p ${at}/_internal/record-task-done.sh | cat`, `bash ${at}/split-session.sh decide 20261104-b`, `bash ${at}/basic-path.sh route start "x"`,
    `cat ${at}/_internal/record-task-done.sh 2>/dev/null`, `wc -l ${at}/_internal/record-task-done.sh ${at}/a.sh`, `git diff -- ${at}/_internal/record-task-done.sh hooks/x.ts`, `grep -rn "${at}/session-progress-append.sh \\"$FID\\" /implement" skills`]) expect(isLifecycleCommand(c)).toBe(false)
})

test('devFSD: an answer typed after /start and before its first record stays devFSD work', async ($, on) => {
  const w = talkWorld(on)
  w.progress = PROG_DONE // 활성 작업은 앞서 끝난 작업이다
  await begin($, w)
  await say($, 'u1', 'command', `<command-name>/${['devfsd', 'start'].join(':')}</command-name>`)
  await $.turn.start({ text: 'go', turnId: 'W1' })
  await drain()
  await ends($, 'W1')
  await asks($, 'u2', 'W2', '두 번째 안으로')
  expect(boardNow().isManual).toBe(false)
  await ends($, 'W2')

  await asks($, 'u3', 'W3', '그건 됐고 헤더 색 바꿔줘') // 그 턴이 코드만 고쳤으면 시작을 거둔 것이다
  await $.tool.call(editCall('toolu_s1', { file_path: '/repo/src/header.css' }))
  await ends($, 'W3')
  expect(boardNow().isManual).toBe(true)
  await asks($, 'u4', 'W4', '여백도')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: without a start, a request over a finished task is still manual work', async ($, on) => {
  const w = talkWorld(on)
  w.progress = PROG_DONE
  await begin($, w)
  await asks($, 'u1', 'W1', '헤더 색 바꿔줘')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: recording a stage from this session returns manual work to devFSD work', async ($, on) => {
  const w = talkWorld(on)
  await begin($, w)
  await asks($, 'u1', 'W1', '진행해') // 앱을 다시 켠 세션 — 아직 신호가 없다
  expect(boardNow().isManual).toBe(true)
  await $.tool.call(fgBash('toolu_v1', { command: 'bash /p/scripts/session-progress-append.sh 20261104-b /verify PASS "x"' }))
  await drain()
  expect(boardNow().isManual).toBe(true)
  await $.tool.call(fgBash('toolu_v2', { command: 'bash /p/scripts/_internal/record-task-done.sh 20261104-b T2 "x"' }))
  await drain()
  expect(boardNow().isManual).toBe(false)
  expect(boardNow().isUntouched).toBe(false)
})

test('devFSD: a turn that edited a file the task documents name is that task, even without a record', async ($, on) => {
  const w = await pausedWorld($, on)
  w.spec = '- 파일: `src/header.css`'
  await asks($, 'u1', 'W1', '진행해')
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/header.css' }))
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)
  expect(ledgerRuns(w).length).toBe(0)

  await asks($, 'u2', 'W2', '로고 바꿔줘')
  await $.tool.call(editCall('toolu_e2', { file_path: '/repo/src/logo.css' }))
  await ends($, 'W2')
  expect(boardNow().isManual).toBe(true) // 문서에 없는 파일만 고쳤다
  const before = ledgerRuns(w).length

  await asks($, 'u3', 'W3', '헤더 마저 해줘')
  expect(boardNow().isManual).toBe(true)
  await $.tool.call(editCall('toolu_e3', { file_path: '/repo/src/header.css' }))
  await drain()
  expect(boardNow().isManual).toBe(false) // 계획된 파일로 돌아왔다
  expect(ledgerRuns(w).length).toBe(before)
})

test('devFSD: a scratch script written outside the repository does not turn devFSD work into manual work', async ($, on) => {
  const w = await pausedWorld($, on, AT_PLAN)
  await asks($, 'u1', 'W1', '건수를 확인해줘')
  await $.tool.call(editCall('toolu_o1', { file_path: '/private/tmp/scratchpad/counts.py' }))
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)
  expect(ledgerRuns(w).length).toBe(0)
  expect(isOwnCode('/repo2/src/a.ts', ['/repo'])).toBe(false)
  expect(isOwnCode('/repo/src/a.ts', ['/repo'])).toBe(true)
  expect(isOwnCode('src/a.ts', ['/repo'])).toBe(true)
  expect(isOwnCode('/repo/README.md', ['/repo'])).toBe(false)
})

test('devFSD: a planned file is matched by its last two path parts', () => {
  const docs = '- 만들기: `frontend/src/a/index.ts`\n- package.json'
  expect(isPlannedFile('/repo/frontend/src/a/index.ts', '/repo', docs)).toBe(true)
  expect(isPlannedFile('/repo/frontend/src/b/index.ts', '/repo', docs)).toBe(false)
  expect(isPlannedFile('/repo/frontend/src/a/index.tsx', '/repo', docs)).toBe(false)
  expect(isPlannedFile('/repo/package.json', '/repo', docs)).toBe(true)
  expect(isPlannedFile('/repo/x/aXts', '/repo', 'x/a.ts')).toBe(false)
  expect(isPlannedFile('/repo/backend/src/a/index.ts', '/repo', docs)).toBe(false) // 앞 폴더가 다르다
  expect(isPlannedFile('/repo/index.ts', '/repo', docs)).toBe(false)
  expect(isPlannedFile('/repo/web/src/a.ts', '/repo', '만들기: src/a.ts.')).toBe(true)
  // 태스크 목록(templates/tasks.md)과 문서에 실제로 적는 꼴
  for (const written of ['outputs: [src/a.ts, tests/a.test.ts]', 'outputs: [src/a.ts]', '(src/a.ts)', '[a](src/a.ts)', '/repo/src/a.ts', './src/a.ts', '| src/a.ts:12 |', '**src/a.ts**', 'src/a.ts를 고친다']) expect(isPlannedFile('/repo/src/a.ts', '/repo', written)).toBe(true)
  for (const written of ['src/a.ts.bak', 'other/src/a.ts', 'src/a.tsx', 'my-src/a.ts']) expect(isPlannedFile('/repo/src/a.ts', '/repo', written)).toBe(false)
  expect(isPlannedFile('/repo/src/components/b.tsx', '/repo', '@/components/b.tsx')).toBe(true)
  expect(isPlannedFile('/repo/src/routes/+page.svelte', '/repo', 'x: src/routes/+page.svelte')).toBe(true)
  expect(isPlannedFile('/repo/src/[id]/화면.tsx', '/repo', '`src/[id]/화면.tsx`')).toBe(true)
  expect(isPlannedFile('/repo/Dockerfile', '/repo', 'outputs: [Dockerfile]')).toBe(true)
})

const BASIC_PLANNED = '# p\n\n## 20261104-b · x\n\n- 2026-11-04 10:09 /plan 진행 (계획 2태스크 (/basic))\n- 2026-11-04 10:09 /approve 완료 (spec 1장 승인 (/basic))\n- 2026-11-04 10:00 /basic 시작 (x)\n'
test('devFSD: the basic path implements under its plan record — a question midway keeps it, and the stage reads 구현', async ($, on) => {
  const w = await pausedWorld($, on, BASIC_PLANNED)
  w.spec = '`src/a.py`'
  const current = () => boardNow().stages?.find(s => s.isCurrent)?.label
  await $.tool.call(editCall('toolu_e0', { file_path: '/repo/.specops/20261104-b/plan.md' }))
  await drain()
  expect(current()).toBe('계획')
  await asks($, 'u1', 'W1', '이거 무엇을 만드는 거야?')
  await $.tool.call(editCall('toolu_e1', { file_path: '/repo/src/a.py' }))
  await drain()
  expect(boardNow().isManual).toBe(false)
  expect(current()).toBe('구현')
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)
  expect(ledgerRuns(w).length).toBe(0)
})

test('devFSD: a record another session in the same folder wrote is not this session\'s work', async ($, on) => {
  const w = talkWorld(on)
  await begin($, w)
  w.progress = TOUCHED
  await $.tool.call(fgBash('toolu_l1'))
  await drain()
  expect(boardNow().isUntouched).toBe(true)
  await asks($, 'u1', 'W1', '이 변수 이름 바꿔줘')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: a first record made by another session is not this session\'s work either', async ($, on) => {
  const w = talkWorld(on)
  w.progress = '# p\n'
  await begin($, w)
  w.progress = TOUCHED
  await $.tool.call(fgBash('toolu_l1'))
  await drain()
  expect(boardNow().isUntouched).toBe(true)
})

/** `/start` 를 치고 그 턴이 질문으로 끝났다. */
const startsAndAsks = async ($: Pane$) => {
  await say($, 'u0', 'command', `<command-name>/${['devfsd', 'start'].join(':')}</command-name>`)
  await $.turn.start({ text: 'go', turnId: 'W0' })
  await drain()
  await ends($, 'W0')
}

test('devFSD: a start that was dropped in a project with no records becomes manual after code edits', async ($, on) => {
  const w = talkWorld(on)
  w.readable = false
  await begin($, w)
  await startsAndAsks($)
  await asks($, 'u1', 'W1', '그건 됐고 헤더 색 바꿔줘')
  expect(boardNow().isManual).toBe(false)
  await $.tool.call(editCall('toolu_n1', { file_path: '/repo/src/header.css' }))
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(true)
  await asks($, 'u2', 'W2', '여백도')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: answers before the first record are counted — a dropped start does not stay devFSD work forever', async ($, on) => {
  const w = talkWorld(on)
  w.progress = PROG_DONE
  await begin($, w)
  await startsAndAsks($)
  for (const n of [1, 2, 3]) {
    await asks($, `u${n}`, `W${n}`, '로그 좀 봐줘')
    expect(boardNow().isManual).toBe(false)
    await ends($, `W${n}`)
  }
  await asks($, 'u4', 'W4', '로그 좀 봐줘')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: a start by natural language (the skill comes first) keeps the answer; a finished record ends it', async ($, on) => {
  const w = talkWorld(on)
  w.progress = PROG_DONE
  await begin($, w)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_k1', skill: 'devfsd:specifying-ko' } as never)
  await drain()
  await asks($, 'u1', 'W1', '두 번째 안으로')
  expect(boardNow().isManual).toBe(false)
  await ends($, 'W1')
  w.progress = PROG_DONE.replace('20261104-b', '20261104-c') // 새 작업이 기록을 남기고 끝났다
  await $.tool.call(fgBash('toolu_k2'))
  await drain()
  await asks($, 'u2', 'W2', '이 변수 이름 바꿔줘')
  expect(boardNow().isManual).toBe(true)
})

test('devFSD: a basic task promoted to the full path shows its design stages, not 구현', async ($, on) => {
  const w = await pausedWorld($, on, BASIC_PLANNED)
  const current = () => boardNow().stages?.find(s => s.isCurrent)?.label
  await $.tool.call(editCall('toolu_p1', { file_path: '/repo/src/a.py' }))
  await drain()
  expect(current()).toBe('구현')
  w.progress = BASIC_PLANNED.replace('- 2026-11-04 10:09 /plan 진행', '- 2026-11-04 10:12 /clarify 완료 (x)\n- 2026-11-04 10:11 /specify 완료 (x)\n- 2026-11-04 10:10 /full 승격 (x)\n- 2026-11-04 10:09 /plan 진행')
  await $.tool.call(fgBash('toolu_p2'))
  await drain()
  expect(current()).not.toBe('구현')
})

test('devFSD: manual edits under a basic plan do not show the task as implementing', async ($, on) => {
  const w = talkWorld(on)
  w.progress = BASIC_PLANNED
  await begin($, w)
  await asks($, 'u1', 'W1', '헤더 색 바꿔줘')
  expect(boardNow().isManual).toBe(true)
  await $.tool.call(editCall('toolu_m1', { file_path: '/repo/src/header.css' }))
  await drain()
  expect(boardNow().codingFid).toBeUndefined()
})

test('devFSD: a turn that mixed planned and other files keeps the task and records only the other files', async ($, on) => {
  const w = await pausedWorld($, on)
  w.spec = '`src/header.css`'
  await asks($, 'u1', 'W1', '진행해')
  await $.tool.call(editCall('toolu_x1', { file_path: '/repo/src/header.css' }))
  await $.tool.call(editCall('toolu_x2', { file_path: '/repo/src/logo.css' }))
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)
  const runs = ledgerRuns(w).map(r => String(r.init?.stdin))
  expect(runs.length).toBe(1)
  expect(runs[0]).toContain('/repo/src/logo.css')
})

test('devFSD: files named only in the task list count, and a finished task\'s documents do not', async ($, on) => {
  const w = talkWorld(on)
  w.tasks = '- `src/header.css`'
  await begin($, w)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_t0', skill: 'devfsd:implementing-ko' } as never)
  await drain()
  await asks($, 'u1', 'W1', '진행해')
  await $.tool.call(editCall('toolu_t1', { file_path: '/repo/src/header.css' }))
  await ends($, 'W1')
  expect(boardNow().isManual).toBe(false)

  await startsAndAsks($)
  w.progress = PROG_DONE
  await $.tool.call(fgBash('toolu_t2'))
  await drain()
  await asks($, 'u2', 'W2', '헤더 색 바꿔줘')
  await $.tool.call(editCall('toolu_t3', { file_path: '/repo/src/header.css' }))
  await ends($, 'W2')
  expect(boardNow().isManual).toBe(true)
})

const homeWith = (...paths: string[]) => ({ fs: { exists: async (p: string) => paths.includes(p) } }) as never

test('하위 폴더에서 연 세션은 작업 트리 최상위의 기록을 본다 — 자기 기록이 있거나 저장소가 아니면 그대로', async () => {
  expect(await workTop(homeWith('/repo/.git', '/repo/.specops'), '/repo/backend/api')).toBe('/repo')
  expect(await workTop(homeWith('/repo/.git'), '/repo/backend')).toBe('/repo') // 관할은 세션 도중에 열릴 수 있다
  expect(await workTop(homeWith('/repo/.git', '/repo/.specops', '/repo/backend/.specops'), '/repo/backend')).toBe('/repo/backend')
  expect(await workTop(homeWith('/repo/.git', '/repo/.specops'), '/repo')).toBe('/repo')
  expect(await workTop(homeWith(), '/plain/dir')).toBe('/plain/dir')
})

// ---------------------------------------------------------------- 한도·오류로 멈춤 · 조용한 백그라운드 명령 (20261231)

/** 턴 하나를 열고 닫는 세계 — 출력 시각은 `mtime`(초)으로 정한다. undefined 면 읽지 못한 것이다. */
const haltWorld = async ($: Pane$, on: PaneOn, mtime: { sec: number | undefined }) => {
  const clock = clockWorld(on, (_, e) => {
    const call = e as { tool: string; tool_use_id: string }

    return call.tool === 'Agent' ? { result: {}, text: `Async agent launched successfully\nagentId: ${call.tool_use_id}` } : launched(call.tool_use_id)
  })
  on('process.run', (_, e) => {
    const argv = (e as unknown as { argv: string[] }).argv
    const stdout = isScan(argv) && mtime.sec !== undefined ? argv.slice(4).map(p => `${mtime.sec} ${p}`).join('\n') : ''

    return { value: { exitCode: 0, stdout, stderr: '' } }
  })
  on('ui.status', () => ({ value: undefined }))
  on('turn.start', (_$, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  on('session.append', (_$, e, next) => next(e))
  on('classic.StopFailure', () => ({ value: {} }) as never)
  await startedClock($, clock)
  await $.session.append({ door: 'prompt', origin: { kind: 'unclassified' }, uuid: 'h0', message: { type: 'user', content: [{ type: 'text', text: 'rename this variable' }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'H1' })

  return clock
}

const failTurn = async ($: Pane$, error: string) => {
  await $.classic.StopFailure({ session_id: 's1', transcript_path: '/t.jsonl', cwd: '/repo', hook_event_name: 'StopFailure', error } as never)
  await $.turn.complete({ ...mainDone('H1'), reason: 'error' })
}

const haltBoard = () => writtenValue<Board>('devfsd.board', { running: [], recent: [] })
const saysNow = () => turnOf(haltBoard(), false, stopsOf(haltBoard().stages)).text
const consoleShows = async ($: Pane$, text: RegExp): Promise<boolean> => {
  const ui = await $.ui.mount({ ...CONSOLE, surface: 'desktop' })
  const found = await ui.find({ type: 'Text', text })
  await ui.unmount()

  return found !== undefined
}

test('a turn ended by the usage limit says so on both screens even while a server keeps running, until the next turn', async ($, on) => {
  await haltWorld($, on, { sec: 1 })
  await $.tool.call(bgBash('srv'))
  await failTurn($, 'rate_limit')
  expect(haltBoard().running.length).toBe(1)
  expect(saysNow()).toBe('한도로 멈춤')
  expect(await consoleShows($, /한도로 멈춤/)).toBe(true)
  expect(await consoleShows($, /◌/)).toBe(false) // 기다리는 움직임도 없다
  expect(await consoleShows($, /BG 1/)).toBe(true) // 건수는 남는다
  await $.turn.start({ text: '이어서 해줘', turnId: 'H2' })
  expect(haltBoard().halt).toBeUndefined()
  await $.turn.complete(mainDone('H2'))
  expect(haltBoard().halt).toBeUndefined()
})

test('another API error reads as stopped by an error, and a subagent failing alone changes nothing', async ($, on) => {
  await haltWorld($, on, { sec: 1 })
  await $.classic.StopFailure({ session_id: 's1', transcript_path: '/t.jsonl', cwd: '/repo', hook_event_name: 'StopFailure', error: 'rate_limit', agent_id: 'a1' } as never)
  await $.turn.complete({ ...mainDone('A1'), agentId: 'a1', reason: 'error' })
  expect(haltBoard().halt).toBeUndefined()
  await failTurn($, 'server_error')
  expect(saysNow()).toBe('오류로 멈춤')
})

test('a background command silent for 30 minutes no longer counts as work, and new output brings it back', async ($, on) => {
  const mtime: { sec: number | undefined } = { sec: 1 }
  const clock = await haltWorld($, on, mtime)
  await $.tool.call(bgBash('srv'))
  await $.turn.complete(mainDone('H1'))
  await clock.advance(29 * 60_000)
  expect(saysNow()).toBe('수동 작업 중')
  expect(await consoleShows($, /◌/)).toBe(true) // 양성 대조
  await clock.advance(2 * 60_000)
  expect(saysNow()).toBe('대기 · 백그라운드 1건')
  expect(await consoleShows($, /◌|정체 의심/)).toBe(false)
  expect(await consoleShows($, /BG 1/)).toBe(true)
  mtime.sec = 31 * 60
  await clock.advance(5_000)
  expect(saysNow()).toBe('수동 작업 중')
})

test('the split child session stays busy after 30 quiet minutes', async ($, on) => {
  const clock = await haltWorld($, on, { sec: 1 })
  await $.tool.call(bgBash('child', { command: 'bash "/p/scripts/split-session.sh" run 20261231-x' }))
  await $.turn.complete(mainDone('H1'))
  await clock.advance(31 * 60_000)
  expect(haltBoard().running[0]?.isQuiet === true).toBe(false)
  expect(saysNow()).not.toContain('백그라운드 1건')
})

test('agents and commands whose output cannot be read stay busy after 30 quiet minutes', async ($, on) => {
  const mtime: { sec: number | undefined } = { sec: 1 }
  const clock = await haltWorld($, on, mtime)
  await $.tool.call(agentCall('ag'))
  await $.turn.complete(mainDone('H1'))
  await clock.advance(31 * 60_000)
  expect(saysNow()).toBe('수동 작업 중')
  await notify($, 'ag', 'completed')
  mtime.sec = undefined
  await $.tool.call(bgBash('unknown'))
  await clock.advance(31 * 60_000)
  expect(saysNow()).toBe('수동 작업 중')
})
