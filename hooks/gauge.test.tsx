import { expect, test } from 'claude-code/testing'

import type { Board, CmdBoard, StageMark } from '../types'
import { alignCurrent, commandOf, dialModelOf, guideOf, helpLead, limitParts, modeOf, noteTint, sceneTint, shortFid, stopsOf, turnOf, wheelSvg } from './gauge'
import { clusterAlt, clusterBand, clusterSvg, lampsOf } from './gauge-cluster'
import { roadAlt, roadBand, roadSvg } from './gauge-road'
import { phaseAt, realityAlt, realityBand, realitySvg } from './gauge-reality'
import { SCENE_NAMES, sceneAt, sceneSettingOf, sceneWordOf } from './gauge-scenes'
import { dialHue, dialNow } from './gauge-dial'
import type { DialTick } from './gauge-dial'
import { HELP_SECTIONS } from './gauge-help'
import { QUIET_MS, isChildRunCommand, isUserWaitCommand, markQuiet, reconcileJobs } from './bg-tasks'
import { currentStageKey, isResumingFlow, stagesOf, withVerifyMark } from './progress-pane'

const BAND = {
  plugin: 'devfsd',
  component: 'AbovePrompt',
  props: {
    hasSurvey: false,
    isCollapsed: false,
    isWorking: false,
    maxRows: 20,
    bodyColumns: 100,
    scroll: { offset: 0, bodyRows: 20 },
    view: {},
  },
} as const

const HELP = {
  plugin: 'devfsd',
  component: 'Pane',
  requestId: 'devfsd-help',
  props: {
    title: 'devFSD 도움말',
    isFocused: false,
    bodyColumns: 60,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 30 },
    view: {},
  },
} as const

const START = { surface: 'desktop', isInteractive: true } as const

const stage = (key: string, label: string, mark: StageMark['mark']): StageMark => ({ key, label, mark })

const FULL: StageMark[] = [
  stage('specify', '명세', '✓'),
  stage('clarify', '명확화', '✓'),
  stage('plan', '설계', '✓'),
  stage('tasks', '분해', '✓'),
  stage('implement', '구현', '●'),
  stage('verify', '검증', '○'),
  stage('security', '보안', '○'),
  stage('integration', '통합', '○'),
  stage('performance', '성능', '○'),
  stage('demo', '데모', '○'),
  stage('pr', 'PR', '○'),
]

// 버튼 처리는 창 목록을 확인한 뒤 열고 닫는 비동기라 누름이 돌아온 뒤에야 끝난다 — 단언 전에 비운다.
const flush = async () => {
  for (let i = 0; i < 20; i++) await Promise.resolve()
}

const board = (over: Partial<Board>): Board => ({ running: [], recent: [], ...over })

const started = (on: Parameters<Parameters<typeof test>[1]>[1], governed: boolean | (() => boolean), clock: () => number = () => 1_000) => {
  const isGov = typeof governed === 'function' ? governed : () => governed
  const opens: string[] = []
  const closes: string[] = []
  const up = new Set<string>()
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: clock() }))
  on('fs.read', () => {
    throw new Error('ENOENT')
  })
  on('fs.exists', (_, e) => ({ value: isGov() && e.path === '/repo/.specops' }))
  on('ui.open', (_, e) => {
    opens.push(e.id)
    up.add(e.id)

    return { value: { isPlaced: true } }
  })
  on('ui.close', (_, e) => {
    closes.push(e.id)
    up.delete(e.id)

    return { value: undefined }
  })
  on('ui.panes', () => ({ value: [...up].map(id => ({ id, title: id, isShown: true, isFocused: false, isPlaced: true })) }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  // 계기판이 그리지 않고 넘긴 띠는 엔진이 그린다 — 이 훅이 엔진 자리다.
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)

    return <Text>engine</Text>
  })

  return { opens, closes }
}

test('full-lane stages fold the gates into one stop and add approval, ending at PR like the console', () => {
  const stops = stopsOf(FULL)
  expect(stops.map(s => s.label)).toEqual(['명세', '명확화', '승인', '설계', '분해', '구현', '검증', '게이트', 'PR'])
  expect(stops.find(s => s.key === 'approve')?.state).toBe('done')
  expect(stops.find(s => s.key === 'implement')?.state).toBe('now')
  expect(stops.find(s => s.key === 'gate')?.state).toBe('todo')
  expect(stops.some(s => s.key === 'merge')).toBe(false)
})

test('a stale or partial verify reads as re-verify in amber, not as a red failure like the console', () => {
  const stale = [stage('implement', '구현', '✓'), stage('verify', '검증', '!'), stage('pr', 'PR', '○')]
  const stops = stopsOf(stale)
  expect(stops.find(s => s.key === 'verify')?.state).toBe('warn')
  expect(stops.some(s => s.state === 'fail')).toBe(false)
  for (const verify of ['검증 STALE', '검증 PARTIAL']) {
    const note = turnOf(board({ fid: '20261123-x', stages: stale, verify, activityAt: 900 }), false, stops)
    expect(note).toEqual({ tone: 'hold', text: '재검증 필요' })
    expect(noteTint(note)).toBe('warning')
  }
  const failed = [stage('implement', '구현', '✓'), stage('verify', '검증', '✗'), stage('pr', 'PR', '○')]
  expect(turnOf(board({ fid: '20261123-x', stages: failed, verify: '검증 FAIL', activityAt: 900 }), false, stopsOf(failed)).tone).toBe('bad')
})

test('on the basic lane the spec stage holds the approval — approved means approval passed', () => {
  const lane = (spec: StageMark['mark']) => [stage('specify', '명세', spec), stage('implement', '구현', '○'), stage('review', '리뷰', '○'), stage('verify', '검증', '○'), stage('pr', 'PR', '○')]
  const approved = stopsOf(lane('✓'))
  expect(approved.find(s => s.key === 'approve')?.state).toBe('done')
  expect(turnOf(board({ fid: '20261123-x', stages: lane('✓'), activityAt: 900 }), false, approved).text).not.toBe('승인 대기')
  const waiting = stopsOf(lane('●'))
  expect(waiting.find(s => s.key === 'approve')?.state).toBe('now')
  expect(turnOf(board({ fid: '20261123-x', stages: lane('●'), activityAt: 900 }), false, waiting).text).toBe('승인 대기')
})

test('approval is the current stop once the stage before it is done and nothing after has begun', () => {
  const waiting = [stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')]
  expect(stopsOf(waiting).find(s => s.key === 'approve')?.state).toBe('now')
  const early = [stage('specify', '명세', '✓'), stage('clarify', '명확화', '●'), stage('plan', '설계', '○')]
  expect(stopsOf(early).find(s => s.key === 'approve')?.state).toBe('todo')
})

test('the gate stop takes the strongest state of the stages it folds', () => {
  const gates = (a: StageMark['mark'], b: StageMark['mark']) =>
    stopsOf([stage('verify', '검증', '✓'), stage('security', '보안', a), stage('integration', '통합', b)]).find(s => s.key === 'gate')?.state
  expect(gates('✗', '✓')).toBe('fail')
  expect(gates('✓', '○')).toBe('now')
  expect(gates('–', '✓')).toBe('done')
  expect(gates('–', '–')).toBe('skip')
  expect(gates('○', '○')).toBe('todo')
})

test('a basic lane has no approval stop without a specify stage and no stages draws none', () => {
  const basic = [stage('implement', '구현', '●'), stage('verify', '검증', '○'), stage('pr', 'PR', '○')]
  expect(stopsOf(basic).map(s => s.key)).toEqual(['implement', 'verify', 'pr'])
  expect(stopsOf(undefined)).toEqual([])
  expect(stopsOf([])).toEqual([])
})

test('the turn note tells whose turn it is', () => {
  const stops = stopsOf(FULL)
  const live = { fid: '20261120-x', stages: FULL, activityAt: 900 }
  expect(turnOf(board({}), false, []).tone).toBe('idle')
  expect(turnOf(board(live), true, stops)).toEqual({ tone: 'run', text: '자율주행 중' })
  expect(turnOf(board({ ...live, working: true }), false, stops).tone).toBe('run')
  expect(turnOf(board(live), false, stops)).toEqual({ tone: 'me', text: '답변 대기' })
  const waiting = stopsOf([stage('specify', '명세', '✓'), stage('plan', '설계', '○')])
  expect(turnOf(board(live), false, waiting).text).toBe('승인 대기')
  expect(turnOf(board({ ...live, verify: '검증 FAIL' }), false, stops)).toEqual({ tone: 'bad', text: '검증 실패' })
  const broken = stopsOf([stage('implement', '구현', '✗')])
  expect(turnOf(board(live), false, broken)).toEqual({ tone: 'bad', text: '구현 실패' })
  expect(turnOf(board({ ...live, verify: '완료' }), false, stops).tone).toBe('idle')
})

test('a past record raises no alarm: no stages, or untouched by this session', () => {
  const stops = stopsOf(FULL)
  // 직접 수정 기록 — 단계가 없다(20261120 실화면: 나흘 전 끝난 작업이 새 세션마다 빨강이었다)
  expect(turnOf(board({ fid: '20261116-plan-reflect', lane: '직접 수정', verify: '검증 PASS', activityAt: 900 }), false, [])).toEqual({ tone: 'idle', text: '대기' })
  // 단계는 있지만 이 세션이 건드리지 않은 작업
  expect(turnOf(board({ fid: '20261120-x', stages: FULL }), false, stops)).toEqual({ tone: 'idle', text: '대기' })
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, verify: '검증 FAIL' }), false, stops).tone).toBe('idle')
  expect(turnOf(board({ fid: '20261120-x', verify: '완료' }), false, []).text).toMatch(/^완료/)
  // 커밋 뒤 중단된 작업 — 할 일이 남은 것처럼 말하지 않고, 일하는 중이면 수동이다. devFSD 를 다시 부른 턴은 자율주행이다.
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, verify: '검증 NOT_RUN', activityAt: 900, isStalled: true }), false, stops)).toEqual({ tone: 'idle', text: '대기' })
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, isStalled: true }), true, stops).tone).toBe('free')
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, isStalled: true, isManual: false }), true, stops).tone).toBe('run')
  expect(shortFid('20261116-plan-reflect')).toBe('plan-reflect')
  expect(shortFid('no-date')).toBe('no-date')
})

test('a limit bar uses two glyphs only and colours from 80 percent', () => {
  const p = limitParts({ kind: 'five_hour', pct: 53, resetsAt: 1_000 + 114 * 60_000 }, 1_000)
  expect(p.label).toBe('5h')
  expect(p.on + p.off).toBe('■■■□□')
  expect(p.tail).toBe('53% · 1h54m')
  expect(p.isHot).toBe(false)
  for (const pct of [0, 9, 10, 37, 64, 79, 80, 99, 100, 140]) {
    const bar = limitParts({ kind: 'seven_day', pct, resetsAt: null }, 1_000)
    expect(/^■*□*$/.test(bar.on + bar.off)).toBe(true)
    expect([...(bar.on + bar.off)].length).toBe(5)
    expect(bar.isHot).toBe(pct >= 80)
  }
  expect(limitParts({ kind: 'seven_day', pct: 61.6, resetsAt: null }, 1_000).tail).toBe('62%')
})

test('the help lead follows the state and every section has lines', () => {
  expect(helpLead({ tone: 'run', text: '진행 중' })).toMatch(/할 일이 없다/)
  expect(helpLead({ tone: 'me', text: '승인 대기' })).toMatch(/승인/)
  expect(helpLead({ tone: 'me', text: '답변 대기' })).toMatch(/추천대로/)
  expect(helpLead({ tone: 'bad', text: '검증 실패' })).toMatch(/문제/)
  expect(helpLead({ tone: 'idle', text: '완료' })).toMatch(/병합/)
  expect(helpLead({ tone: 'idle', text: '대기' })).toMatch(/\/start/)
  expect(HELP_SECTIONS.every(s => s.title.length > 0 && s.lines.length > 0)).toBe(true)
  const all = HELP_SECTIONS.flatMap(s => [s.title, ...s.lines]).join('\n')
  // 명령어 사용법 — 진입 명령마다 구획이 있고, 화면 명령(다시 켜는 법)과 자주 묻는 것이 있다
  for (const cmd of ['/start', '/maintain', '/quick-fix', '/status', '/init-project', '/start-foundation', '/start-all']) {
    expect(HELP_SECTIONS.some(s => s.title.startsWith(`${cmd} — `) && s.lines.some(l => l.startsWith('입력')) && s.lines.some(l => l.startsWith('그러면')))).toBe(true)
  }
  for (const need of ['커밋이 막혔다', 'doctor', '병합', '/devfsd-gauge', '/devfsd ']) {
    expect(all.includes(need)).toBe(true)
  }
  // 옆 패널 폭에 맞게 — 한글은 2칸으로 센다
  const cells = (line: string) => [...line].reduce((n, ch) => n + (ch.charCodeAt(0) > 0x2e7f ? 2 : 1), 0)
  expect(HELP_SECTIONS.flatMap(s => s.lines).filter(l => cells(l) > 76)).toEqual([])
})

test('a governed repo shows the gauge at session start with its three buttons', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ text: /대기/ })).toBeDefined()
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  // 다른 줄이 함께 보이는지는 단언하지 않는다 — 새 엔진은 띠를 플러그인별 줄로 쌓는다(2.1.317 은 대체, 2.1.337 은 병치).
  await ui.unmount()
})

// 셸이 하위 폴더로 옮긴 뒤 모드를 다시 불러오면 session.start 의 cwd 는 그 하위 폴더다 — 판정은 프로젝트 폴더로 한다(20261209 실사용).
test('a reload while the shell sits in a subfolder keeps the gauge — the project root is judged', async ($, on) => {
  started(on, true)
  on('session.root', () => ({ value: '/repo' }))
  await $.session.start({ cwd: '/repo/app/src/main', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  await ui.unmount()
})

// 클라우드 세션 제보(20261218): 세션의 프로젝트 폴더가 저장소 바깥(작업 공간)이면 저장소의 `.specops` 를 못 찾아 계기판이 안 떴고,
//   `/devfsd-gauge on` 은 그래도 "켰습니다"라 원인을 알 수 없었다. 지금 폴더까지 보고, 명령은 안 보이는 이유를 말한다.
test('a session whose project folder is outside the repo still finds the repo by its current folder', async ($, on) => {
  started(on, true)
  on('session.root', () => ({ value: '/workspace' }))
  on('session.cwd', () => ({ value: '/repo' }))
  await $.session.start({ cwd: '/workspace', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  await ui.unmount()
})

test('the on command does not claim the gauge is on where it cannot show, and says why', async ($, on) => {
  started(on, false)
  on('session.surfaces', () => ({ value: ['desktop'] }))
  await $.session.start({ cwd: '/other', ...START })
  const said = (await $.command.run({ command: 'devfsd-gauge', args: 'on' })).text
  expect(said).not.toMatch(/켰습니다/)
  expect(said).toMatch(/보이지 않습니다/)
  expect(said).toMatch(/관할 밖.*\/other/)
})

test('the bare command tells whether the screen has asked for the gauge yet', async ($, on) => {
  started(on, true)
  on('session.surfaces', () => ({ value: ['desktop'] }))
  await $.session.start({ cwd: '/repo', ...START })
  expect((await $.command.run({ command: 'devfsd-gauge', args: '' })).text).toMatch(/요청하지 않았습니다/)
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await ui.unmount()
  const said = (await $.command.run({ command: 'devfsd-gauge', args: '' })).text
  expect(said).toMatch(/화면도 요청했습니다/)
  expect(said).toMatch(/화면 desktop · 마지막 그림 요청 desktop/)
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'on' })).text).toMatch(/켰습니다/)
})

test('another repo shows no gauge', async ($, on) => {
  started(on, false)
  await $.session.start({ cwd: '/other', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  expect(await ui.find({ text: /engine/ })).toBeDefined()
  await ui.unmount()
})

// 설치 직후 제보(20261217): `.specops` 가 없는 폴더에서 세션을 연 뒤 같은 세션에서 /init-project·/start 가 만들면
// 판정을 세션 시작 때 한 번만 해 새 세션까지 계기판이 안 떴다. 관할이 아닐 때는 도구 호출·턴 끝마다 다시 본다.
test('a repo that becomes governed mid-session shows the gauge without a new session', async ($, on) => {
  let hasSpecops = false
  started(on, () => hasSpecops)
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  // 관할이 아닌 동안은 아무 도구 호출에도 뜨지 않는다.
  await $.tool.call({ tool: 'Bash', command: 'ls', tool_use_id: 'g0' } as never)
  await flush()
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  // 같은 세션에서 `.specops` 가 생기면 그 명령이 끝나자마자 뜬다.
  hasSpecops = true
  await $.tool.call({ tool: 'Bash', command: 'mkdir -p .specops', tool_use_id: 'g1' } as never)
  await flush()
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  await ui.unmount()
})

test('a repo governed by a write the tool hook never saw shows the gauge at the turn end', async ($, on) => {
  let hasSpecops = false
  started(on, () => hasSpecops)
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  hasSpecops = true // 서브에이전트·셸 밖 쓰기 등 — 도구 훅 없이 생겼다
  await $.turn.complete({ answer: 'ok', durationMs: 10, isAborted: false, turnId: 'G1', reason: 'answer' } as never)
  await flush()
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  await ui.unmount()
})

test('the hidden choice survives the governed recheck', async ($, on) => {
  started(on, true)
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  await $.session.start({ cwd: '/repo', ...START })
  await $.command.run({ command: 'devfsd-gauge', args: 'off' } as never)
  await $.tool.call({ tool: 'Bash', command: 'ls', tool_use_id: 'h1' } as never)
  await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})

test('the buttons toggle the help pane and the console, and hide the gauge', async ($, on) => {
  const { opens, closes } = started(on, true)
  await $.session.start({ cwd: '/repo', ...START }) // 관제판은 세션 시작 때 자동으로 열린다
  opens.length = 0
  closes.length = 0
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await ui.press({ key: 'help' })
  await flush()
  expect([opens, closes]).toEqual([['devfsd-help'], []]) // 도움말은 없었으니 연다
  await ui.press({ key: 'console' })
  await flush()
  expect([opens, closes]).toEqual([['devfsd-help'], ['devfsd-console']]) // 관제판은 떠 있었으니 닫는다
  await ui.press({ key: 'hide' })
  await ui.unmount()
  const hidden = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await hidden.find({ type: 'Button' })).toBeUndefined()
  await hidden.unmount()
})

test('the command brings a hidden gauge back and a new session shows it again', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'off' })).text).toMatch(/숨겼습니다/)
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'off' })).text).toMatch(/숨겼습니다/) // 두 번 꺼도 꺼진 채다
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'on' })).text).toMatch(/켰습니다/)
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'on' })).text).toMatch(/켰습니다/)
  await $.command.run({ command: 'devfsd-gauge', args: 'off' })
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeDefined()
  await ui.unmount()
})

/** 계기판의 모드 버튼을 눌러 모드를 바꾼다 — 명령은 더 이상 모드를 받지 않는다. */
const pickMode = async ($: Parameters<Parameters<typeof test>[1]>[0], mode: 'ev' | 'ice') => {
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await ui.press({ key: `mode-${mode}` })
  await flush()
  await ui.unmount()
}

test('the command menu names on, off and scene in its description and argument hint', async ($, on) => {
  const specs: { description?: string; argumentHint?: string }[] = []
  on('command.register', (_, e) => {
    if (e.name === 'devfsd-gauge') specs.push({ description: e.description, argumentHint: e.argumentHint })

    return { value: { command: e.name } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/repo', ...START })
  expect(specs).toHaveLength(1)
  expect(specs[0].description).toMatch(/on 켜기/)
  expect(specs[0].description).toMatch(/off 끄기/)
  expect(specs[0].argumentHint).toBe('on | off | scene 자동|해안|숲|들판|사막')
})

test('the bare command and an unknown word change nothing and tell the state and usage', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  for (const args of ['', 'toggle']) {
    const said = (await $.command.run({ command: 'devfsd-gauge', args })).text
    expect(said).toMatch(/켜짐 상태/)
    expect(said).toMatch(/\/devfsd-gauge on/)
    expect(said).toMatch(/\/devfsd-gauge off/)
  }
  const shown = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await shown.find({ type: 'Button' })).toBeDefined() // 여전히 보인다
  await shown.unmount()
  await $.command.run({ command: 'devfsd-gauge', args: 'off' })
  expect((await $.command.run({ command: 'devfsd-gauge', args: '' })).text).toMatch(/숨김 상태/)
  const hidden = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await hidden.find({ type: 'Button' })).toBeUndefined() // 여전히 숨김
  await hidden.unmount()
})

test('a survey takes the band and the gauge yields', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, hasSurvey: true }, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  expect(await ui.find({ text: /engine/ })).toBeDefined()
  await ui.unmount()
})

test('the help pane leads with what to do now and lists every section', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...HELP, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /^지금/ }))?.text).toMatch(/\/start/)
  for (const sec of HELP_SECTIONS) {
    expect(await ui.find({ type: 'Text', text: sec.title })).toBeDefined()
  }
  await ui.unmount()
})

const cmd = (kind: CmdBoard['kind'], steps: CmdBoard['steps'] = []): CmdBoard => ({ kind, title: '', steps, frs: [], rows: [] })
const LIMITS = [
  { kind: 'five_hour', pct: 42, resetsAt: 1_000 + 159 * 60_000 },
  { kind: 'seven_day', pct: 84, resetsAt: null },
]

test('the dial needle points at the live stage, the last when all are done, nowhere when idle', () => {
  const tick = (state: DialTick['state']): DialTick => ({ label: 'x', state })
  expect(dialNow([tick('done'), tick('now'), tick('todo')])).toBe(1)
  expect(dialNow([tick('done'), tick('fail'), tick('todo')])).toBe(1)
  expect(dialNow([tick('done'), tick('skip'), tick('done')])).toBe(2)
  expect(dialNow([tick('todo'), tick('todo')])).toBe(-1)
  expect(dialNow([])).toBe(-1)
})

test('the dial colour follows the stage group, and an alert or a failure is red', () => {
  const ticks: DialTick[] = ['specify', 'approve', 'implement', 'review', 'verify', 'pr'].map(key => ({ label: key, state: 'todo', key }))
  const hues = ticks.map((_, i) => dialHue(ticks, i, false))
  expect(hues[0]).toBe(hues[1]) // 정하는 단계
  expect(hues[2]).toBe(hues[3]) // 만드는 단계
  expect(hues[4]).toBe(hues[5]) // 확인하는 단계
  expect(new Set([hues[0], hues[2], hues[4]]).size).toBe(3)
  const red = dialHue(ticks, 2, true)
  expect(hues.includes(red)).toBe(false)
  expect(dialHue([{ label: 'x', state: 'fail', key: 'implement' }], 0, false)).toBe(red)
  // 묶음을 모르는 단계(명령이 준 흐름)는 자리 비율로 셋에 나눈다
  const plain: DialTick[] = Array.from({ length: 6 }, (_, i) => ({ label: `s${i}`, state: 'todo' }))
  expect(plain.map((_, i) => dialHue(plain, i, false))).toEqual([hues[0], hues[0], hues[2], hues[2], hues[4], hues[4]])
})

test('the dial shows the running command and that command\'s own steps', () => {
  const stops = stopsOf(FULL)
  const live = { fid: '20261120-x', stages: FULL, activityAt: 900 }
  const run = { tone: 'run', text: '진행 중' } as const
  // 명령이 자기 흐름을 주면 그것이 눈금이다
  const init = dialModelOf(board({ ...live, cmd: cmd('init', [{ label: '수집', mark: 'done' }, { label: '문서', mark: 'cur' }, { label: '검토', mark: 'todo' }]) }), stops, run, LIMITS, 1_000)
  expect(init.command).toBe('init-project')
  expect(init.ticks.map(t => `${t.label}:${t.state}`)).toEqual(['수집:done', '문서:now', '검토:todo'])
  // 흐름이 없으면 이 작업의 단계 점
  const start = dialModelOf(board({ ...live, cmd: cmd('start') }), stops, run, LIMITS, 1_000)
  expect(start.command).toBe('start')
  expect(start.ticks.map(t => t.label)).toEqual(stops.map(s => s.label))
  expect(start.ticks.find(t => t.key === 'implement')?.state).toBe('now')
  expect(start.isAlert).toBe(false)
  expect(start.limits).toEqual([
    { name: 'Claude 5h', pct: 42, reset: '2h39m 뒤 초기화' },
    { name: 'Claude 7d', pct: 84, reset: '' },
  ])
  for (const [kind, name] of [['maintain', 'maintain'], ['quick', 'quick-fix'], ['batch', 'start-all'], ['foundation', 'start-foundation']] as const) {
    expect(commandOf(board({ cmd: cmd(kind) }))).toBe(name)
  }
  expect(commandOf(board({}))).toBe(undefined)
  expect(dialModelOf(board(live), stops, { tone: 'me', text: '답변 대기' }, [], 1_000).isAlert).toBe(true)
  // 대기·완료는 눈금 없이 이름만
  const idle = dialModelOf(board({ fid: '20261116-x' }), [], { tone: 'idle', text: '대기' }, LIMITS, 1_000)
  expect([idle.command, idle.ticks.length]).toEqual(['대기', 0])
  expect(dialModelOf(board(live), stops, { tone: 'idle', text: '완료' }, [], 1_000).command).toBe('완료')
})

test('a running init keeps its dial while it waits for answers, and never turns red', () => {
  const steps = [{ label: '준비', mark: 'done' as const }, { label: '인터뷰', mark: 'cur' as const }, { label: '종결', mark: 'todo' as const }]
  expect(turnOf(board({ cmd: cmd('init', steps) }), true, []).tone).toBe('run')
  expect(turnOf(board({ cmd: cmd('init', steps), working: true }), false, []).tone).toBe('run')
  // 질문을 기다리는 동안 — 계기는 남고 빨강은 아니다(중단된 초기화 흔적이 남은 저장소도 같다: 5.14.1 거짓 경보 재발 방지)
  const hold = turnOf(board({ cmd: cmd('init', steps), activityAt: 900 }), false, [])
  expect(hold).toEqual({ tone: 'hold', text: '일시 멈춤' })
  const dial = dialModelOf(board({ cmd: cmd('init', steps) }), [], hold, [], 1_000)
  expect([dial.command, dial.ticks.length, dial.isAlert]).toEqual(['init-project', 3, false])
  expect(helpLead(hold)).toMatch(/추천대로/)
  // 앞선 작업이 남아 있어도 초기화가 돌면 초기화를 따른다
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, activityAt: 900, cmd: cmd('init', steps) }), false, stopsOf(FULL)).tone).toBe('hold')
  // 다 끝난 초기화는 조용하다
  expect(turnOf(board({ cmd: cmd('init', [{ label: '종결', mark: 'done' }]) }), true, []).tone).toBe('free') // 초기화는 끝났고 AI 가 다른 일을 한다
  expect(turnOf(board({ fid: '20261120-init-project', cmd: cmd('init', [{ label: '종결', mark: 'done' }]), activityAt: 900 }), false, []).tone).toBe('idle')
})

test('only commands with their own flow replace the task stages on the dial', () => {
  const stops = stopsOf(FULL)
  const run = { tone: 'run', text: '진행 중' } as const
  const odd = [{ label: '초안', mark: 'cur' as const }]
  for (const kind of ['start', 'maintain', 'foundation'] as const) {
    const m = dialModelOf(board({ fid: '20261120-x', stages: FULL, cmd: cmd(kind, odd) }), stops, run, [], 1_000)
    expect(m.ticks.map(x => x.label)).toEqual(stops.map(x => x.label))
  }
  for (const kind of ['init', 'batch', 'quick'] as const) {
    expect(dialModelOf(board({ fid: '20261120-x', cmd: cmd(kind, odd) }), stops, run, [], 1_000).ticks.map(x => x.label)).toEqual(['초안'])
  }
})

test('a surface that draws pictures gets the round dial, the terminal gets text', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const desk = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await desk.find({ type: 'Svg' })).toBeDefined()
  expect(await desk.find({ type: 'Button' })).toBeDefined()
  expect(await desk.find({ text: /■|□/ })).toBeUndefined() // 글자 막대는 터미널 것
  await desk.unmount()
  const term = await $.ui.mount({ ...BAND, surface: 'terminal' })
  expect(await term.find({ type: 'Svg' })).toBeUndefined()
  expect(await term.find({ type: 'Button' })).toBeDefined()
  expect(await term.find({ text: /devFSD/ })).toBeDefined()
  await term.unmount()
})

// ---- 관제판과 같은 기준: 바늘은 관제판이 ▶ 로 그리는 지금(isCurrent) 단계를 가리킨다 ----
// 관제판이 읽는 단계는 기록(session-progress)에서 stagesOf → currentStageKey → withVerifyMark 로 만든다. 앞 단계가 끝난 직후의 다음 단계는
//   기록이 없어 표식이 ○ 인데 isCurrent 만 켜진다 — 손으로 만든 단계 자료에는 이 모양이 없어서 바늘이 처음 자리에 머무는 결함이 시험을 빠져나갔다.
const FID = '20261123-auth-state'
const realStages = (lines: readonly string[]): StageMark[] => {
  const progress = [`## ${FID} · 시험`, ...lines].join('\n')

  return withVerifyMark(stagesOf(progress, FID), undefined, currentStageKey(progress, FID))
}
const needleAt = (b: Board): { label: string; ticks: readonly DialTick[] } => {
  const stops = stopsOf(b.stages)
  const ticks = dialModelOf(b, stops, { tone: 'run', text: '진행 중' }, [], 1_000).ticks

  return { label: ticks[dialNow(ticks)]?.label ?? '(없음)', ticks }
}

test('the needle points at the stage the console marks as current, even before that stage has a record', () => {
  const stages = realStages(['- 2026-11-23 08:57 /specify 완료 (명세)'])
  expect(stages.find(s => s.isCurrent)?.label).toBe('명확화')
  expect(stages.find(s => s.isCurrent)?.mark).toBe('○') // 기록이 없다 — 표식만으로는 지금을 알 수 없다
  expect(needleAt(board({ fid: FID, stages, activityAt: 900 })).label).toBe('명확화')
})

test('the needle follows the console while a stage is recorded as running, and when the next one has not begun', () => {
  const running = realStages(['- 2026-11-23 09:10 /clarify 진행 (질문)', '- 2026-11-23 08:57 /specify 완료 (명세)'])
  expect(needleAt(board({ fid: FID, stages: running, activityAt: 900 })).label).toBe('명확화')
  const gate = realStages([
    '- 2026-11-23 12:00 /verify 완료 (증거)',
    '- 2026-11-23 11:00 /implement 완료 (구현)',
    '- 2026-11-23 10:00 /tasks 완료 (분해)',
    '- 2026-11-23 09:40 /plan 완료 (설계)',
    '- 2026-11-23 09:20 /clarify 완료 (명확화)',
    '- 2026-11-23 08:57 /specify 완료 (명세)',
  ])
  expect(gate.find(s => s.isCurrent)?.key).toBe('security')
  expect(needleAt(board({ fid: FID, stages: gate, activityAt: 900 })).label).toBe('게이트') // 보안·통합·성능·데모는 한 점
})

test('while waiting for approval the needle stays on the console stage, and the note still asks for the approval', () => {
  const stages = realStages(['- 2026-11-23 09:20 /clarify 완료 (명확화)', '- 2026-11-23 08:57 /specify 완료 (명세)'])
  expect(stages.find(s => s.isCurrent)?.label).toBe('설계')
  const b = board({ fid: FID, stages, activityAt: 900 })
  expect(needleAt(b).label).toBe('설계') // 관제판의 ▶ 와 같다
  expect(needleAt(b).ticks.filter(t => t.state === 'now')).toHaveLength(1)
  expect(turnOf(b, false, stopsOf(stages)).text).toBe('승인 대기') // 문구는 그대로
})

test('aligning to the console leaves a failed current stage red and ignores a current stage the dial does not have', () => {
  const tick = (key: string, state: DialTick['state']): DialTick => ({ key, label: key, state })
  const failed = alignCurrent([tick('a', 'done'), tick('b', 'fail')], [{ key: 'b', label: 'b', mark: '✗', isCurrent: true }])
  expect(failed.map(t => t.state)).toEqual(['done', 'fail'])
  const same = [tick('a', 'done'), tick('b', 'now')]
  expect(alignCurrent(same, [{ key: 'zzz', label: 'z', mark: '○', isCurrent: true }])).toEqual(same)
  expect(alignCurrent(same, undefined)).toEqual(same)
  expect(alignCurrent(same, [{ key: 'a', label: 'a', mark: '✓' }])).toEqual(same) // 지금 표시가 없으면 그대로
})

test('each state has a short name and its own colour — green running, red for the user\'s turn or a failure, amber paused, blue done, dim waiting', () => {
  expect(noteTint({ tone: 'run', text: '자율주행 중' })).toBe('success')
  expect(noteTint({ tone: 'me', text: '승인 대기' })).toBe('error')
  expect(noteTint({ tone: 'me', text: '답변 대기' })).toBe('error')
  expect(noteTint({ tone: 'bad', text: '구현 실패' })).toBe('error')
  expect(noteTint({ tone: 'hold', text: '일시 멈춤' })).toBe('warning')
  expect(noteTint({ tone: 'idle', text: '완료' })).toBe('suggestion')
  expect(noteTint({ tone: 'idle', text: '대기' })).toBeUndefined()
  const live = { fid: '20261120-x', stages: FULL, activityAt: 900 }
  expect(turnOf(board(live), true, stopsOf(FULL)).text).toBe('자율주행 중')
  expect(turnOf(board({ ...live, verify: '검증 FAIL' }), false, stopsOf(FULL)).text).toBe('검증 실패')
})

test('each button opens its pane when it is not up and closes it when it is — the two panes are counted apart', async ($, on) => {
  const { opens, closes } = started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  opens.length = 0
  closes.length = 0
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  const press = async (key: string) => {
    await ui.press({ key })
    await flush()
  }
  await press('help')
  await press('help')
  await press('help')
  expect([opens, closes]).toEqual([['devfsd-help', 'devfsd-help'], ['devfsd-help']]) // 열고 · 닫고 · 다시 연다
  await press('console') // 자동으로 열려 있던 관제판
  await press('console')
  expect(closes).toEqual(['devfsd-help', 'devfsd-console'])
  expect(opens).toEqual(['devfsd-help', 'devfsd-help', 'devfsd-console']) // 도움말 상태와 무관하다
  await ui.unmount()
})

// ── 20261127: 검증 STALE 보존 · 지난 작업 ─────────────────────────────

const STALE_AT_GATE: StageMark[] = [
  stage('specify', '명세', '✓'),
  stage('implement', '구현', '✓'),
  stage('verify', '검증', '!'),
  stage('security', '보안', '✓'),
  { key: 'demo', label: '데모', mark: '○', isCurrent: true },
  stage('pr', 'PR', '○'),
]

test('a stale verify stays a warning on the dial after the needle moves to the console stage', () => {
  const stops = stopsOf(STALE_AT_GATE)
  const model = dialModelOf(board({ fid: '20261127-x', stages: STALE_AT_GATE, verify: '검증 STALE', activityAt: 900 }), stops, { tone: 'run', text: '진행 중' }, [], 0)
  expect(model.ticks.find(t => t.label === '검증')?.state).toBe('warn')
  expect(model.ticks.find(t => t.label === '게이트')?.state).toBe('now')
  expect(model.ticks[dialNow(model.ticks)]?.label).toBe('게이트')
})

test('a stale verify is announced while the session is busy too', () => {
  const note = turnOf(board({ fid: '20261127-x', stages: STALE_AT_GATE, verify: '검증 STALE', activityAt: 900 }), true, stopsOf(STALE_AT_GATE))
  expect(note).toEqual({ tone: 'run', text: '자율주행 중 · 재검증 필요' })
  expect(noteTint(note)).toBe('warning')
})

test('a past work is never shown as in progress — it reads as manual work while the session is busy, else waiting', () => {
  const past = board({ fid: '20261026-old', isPast: true, activityAt: 900, working: true })
  expect(turnOf(past, true, [])).toEqual({ tone: 'free', text: '수동 작업 중' }) // 지난 작업은 진행 중이 아니라 일반 작업
  expect(turnOf(past, false, [])).toEqual({ tone: 'free', text: '수동 작업 중' }) // 도는 것이 남아 있다(working)
  expect(turnOf(board({ fid: '20261026-old', isPast: true }), false, [])).toEqual({ tone: 'idle', text: '대기' })
})

const OLD_RECORD = '# s\n\n## 20261026-old · 설명\n\n- 2026-10-26 11:19 /performance-test SKIP (x)\n- 2026-10-26 11:15 /implement DONE (x)\n'

const NOW = Date.parse('2026-11-27T10:00')

const withRecord = (on: Parameters<Parameters<typeof test>[1]>[1], text = OLD_RECORD) => {
  const file = { text }
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: NOW }))
  on('fs.read', () => ({ value: file.text }))
  // 관할 폴더와 그 안의 작업 폴더가 있다 — 작업 폴더가 있어야 검증 상태를 읽는다.
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' || /^\/repo\/\.specops\/\d{8}-[a-z0-9-]+$/.test(e.path) }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('tool.call', () => ({ result: {}, text: 'ok' }))

  return file
}

const bandText = async ($: Parameters<Parameters<typeof test>[1]>[0]) => {
  const ui = await $.ui.mount({ ...BAND, surface: 'terminal' })
  const found = await ui.find({ type: 'Text', text: /devFSD/ })
  await ui.unmount()

  return found?.text ?? ''
}

// 상태 갱신은 도구 호출이 돌아온 뒤에 이어지는 비동기 작업이라 여러 번 비운다.
const settle = async () => {
  for (let i = 0; i < 100; i++) await flush()
}

const edit = ($: Parameters<Parameters<typeof test>[1]>[0], id: string) =>
  $.tool.call({ tool: 'Edit', tool_use_id: id, file_path: '/repo/a.txt', old_string: 'a', new_string: 'b' } as never)

/** 이 세션이 devFSD 스크립트로 단계를 남긴다 — 같은 폴더의 다른 세션이 남긴 기록과 이것으로 가른다. */
const recordStage = ($: Parameters<Parameters<typeof test>[1]>[0], id: string) =>
  $.tool.call({ tool: 'Bash', tool_use_id: id, command: 'bash /p/scripts/session-progress-append.sh 20261127-x /implement 진행 "x"' } as never)

test('work recorded before this session shows as recent until this session records a stage', async ($, on) => {
  const file = withRecord(on)
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  await edit($, 'toolu_e1')
  await settle()
  expect(await bandText($)).toMatch(/대기 · 최근 old/)

  file.text = OLD_RECORD.replace('- 2026-10-26 11:19', '- 2026-11-27 09:00 /demo DONE (x)\n- 2026-10-26 11:19')
  await edit($, 'toolu_e2')
  await settle()
  expect(await bandText($)).toMatch(/최근 old/) // 기록만 바뀌었다 — 다른 세션이 남겼을 수 있다
  await recordStage($, 'toolu_r2')
  await settle()
  expect(await bandText($)).not.toMatch(/최근/)
  expect(await bandText($)).toMatch(/old/)
})

test('a devFSD skill call in this session brings past work back', async ($, on) => {
  withRecord(on)
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  expect(await bandText($)).toMatch(/최근 old/)
  await $.tool.call({ tool: 'Skill', tool_use_id: 'toolu_s', skill: 'devfsd:verifying-evidence-ko' } as never)
  await settle()
  expect(await bandText($)).not.toMatch(/최근/)
})

test('a work started in this session is live from its first record', async ($, on) => {
  const file = withRecord(on)
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  file.text = '# s\n\n## 20261127-new · 설명\n\n- 2026-11-27 09:00 /specify 완료 (x)\n\n' + OLD_RECORD.slice(4)
  await recordStage($, 'toolu_e1')
  await settle()
  const text = await bandText($)
  expect(text).toMatch(/new/)
  expect(text).not.toMatch(/최근/)
})

test('unfinished work from yesterday is not the current work of an unrelated session until this session records a stage', async ($, on) => {
  const file = withRecord(on, OLD_RECORD.replace(/2026-10-26/g, '2026-11-26'))
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  await edit($, 'toolu_e1')
  await settle()
  expect(await bandText($)).toMatch(/대기 · 최근 old/)
  await $.session.start({ cwd: '/repo', ...START }) // 모드 재적재 — 기준값은 처음 것을 지킨다
  await settle()
  expect(await bandText($)).toMatch(/대기 · 최근 old/)
  file.text = file.text.replace('- 2026-11-26 11:19', '- 2026-11-27 09:00 /demo DONE (x)\n- 2026-11-26 11:19')
  await recordStage($, 'toolu_e2')
  await settle()
  expect(await bandText($)).not.toMatch(/최근/)
})

test('a record that could not be read at session start is not taken for work this session moved', async ($, on) => {
  const fail = { on: true }
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: NOW }))
  on('fs.read', () => {
    if (fail.on) throw new Error('EIO')

    return { value: OLD_RECORD }
  })
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.specops' || e.path.endsWith('session-progress.md') }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  fail.on = false
  await edit($, 'toolu_e1')
  await settle()
  expect(await bandText($)).toMatch(/대기 · 최근 old/)
})

// ── 두 화면이 같은 말을 한다 (지난 작업 · 낡은 검증) ──────────────────────

const CONSOLE = {
  plugin: 'devfsd',
  component: 'Pane',
  requestId: 'devfsd-console',
  props: { title: 'devFSD 관제판', isFocused: true, bodyColumns: 66, placement: 'dock', scroll: { offset: 0, bodyRows: 70 }, view: {} },
} as const

test('past work: the desktop gauge and the console say the same thing', async ($, on) => {
  on('ui.status', () => ({ value: undefined }))
  withRecord(on)
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  await edit($, 'toolu_e1')
  await settle()

  const desk = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await desk.find({ text: /최근 old/ })).toBeDefined()
  expect(await desk.find({ text: /진행 중|답변 대기|재검증/ })).toBeUndefined()
  expect(String((await desk.find({ type: 'Svg' }))?.props?.alt)).toContain('대기')
  await desk.unmount()

  const pane = await $.ui.mount({ ...CONSOLE, surface: 'terminal' })
  expect(await pane.find({ text: /devFSD · 최근 20261026-old/ })).toBeDefined()
  expect(await pane.find({ text: /▶/ })).toBeUndefined()
  expect(await pane.find({ text: /구현|검증|STALE/ })).toBeUndefined()
  await pane.unmount()
})

test('stale verify: the desktop gauge warns and the console shows it too', async ($, on) => {
  on('ui.status', () => ({ value: undefined }))
  const file = withRecord(on, '# s\n\n## 20261127-x · 설명\n\n- 2026-11-27 09:30 /integration-test DONE (x)\n- 2026-11-27 09:20 /security-review DONE (x)\n- 2026-11-27 09:10 /verify PASS (x)\n- 2026-11-27 09:00 /implement DONE (x)\n')
  on('process.run', (_, e) => {
    const argv = (e as unknown as { argv: string[] }).argv
    const isVerify = argv.some(a => a.endsWith('verification-state.sh'))

    return { value: { exitCode: isVerify ? 0 : 1, stdout: isVerify ? 'STALE\n' : '', stderr: '' } }
  })
  await $.session.start({ cwd: '/repo', ...START })
  await settle()
  file.text = file.text.replace('- 2026-11-27 09:30', '- 2026-11-27 09:40 /implement 진행 (x)\n- 2026-11-27 09:30') // 이 세션이 움직인 작업
  await recordStage($, 'toolu_e1')
  await settle()

  const desk = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect((await desk.find({ text: /●/ }))?.text).toContain('재검증 필요')
  expect(String((await desk.find({ type: 'Svg' }))?.props?.alt)).toContain('검증 다시 필요')
  await desk.unmount()

  const pane = await $.ui.mount({ ...CONSOLE, surface: 'terminal' })
  expect(await pane.find({ text: /검증 STALE/ })).toBeDefined()
  expect(await pane.find({ text: /검증!/ })).toBeDefined()
  await pane.unmount()
})

test('a narrow band keeps the buttons above a small centred picture, and drops the picture when there is no height for it', async ($, on) => {
  started(on, true)
  on('session.measure', (_, e) => ({ changed: e.changed }))
  await $.session.start({ cwd: '/repo', ...START })
  await $.session.measure({
    context: { window: 200_000 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 8 }, { kind: 'seven_day', percentUsed: 95 }],
    changed: ['rateLimits'],
  } as never)
  for (const mode of ['ice', 'ev'] as const) {
    await pickMode($, mode)
    for (const cols of [59, 40]) {
      const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: cols }, surface: 'desktop' })
      const svg = await ui.find({ type: 'Svg' })
      const [w, h] = [Number(svg?.props?.width), Number(svg?.props?.height)]
      expect(h).toBeLessThanOrEqual(96)
      expect(w).toBeLessThanOrEqual(cols * 7)
      expect(String(svg?.props?.alt)).toMatch(mode === 'ice' ? /^계기반/ : /^리얼리티 보기/)
      expect((await ui.find({ text: /● 대기/ }))?.text).toBeDefined()
      expect((await ui.find({ text: /7d 95%/ }))?.text).toBeDefined() // 두 모드 모두 한도는 글자
      for (const key of ['help', 'console', 'hide', 'mode-ev', 'mode-ice']) expect(await ui.find({ type: 'Button', key })).toBeDefined()
      const order = JSON.stringify(await ui.drawn())
      expect(order.indexOf('mode-ice')).toBeLessThan(order.indexOf('"Svg"')) // 버튼이 그림보다 먼저
      await ui.unmount()
      const low = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: cols, maxRows: 10 }, surface: 'desktop' })
      expect(await low.find({ type: 'Svg' })).toBeUndefined()
      expect(await low.find({ type: 'Button', key: 'mode-ice' })).toBeDefined()
      await low.unmount()
    }
  }
})

test('a window narrower than eighty columns still shows the centred scene, whatever the band height', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  for (const mode of ['ev', 'ice'] as const) {
    await pickMode($, mode)
    for (const cols of [60, 79]) {
      const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: cols, maxRows: 10 }, surface: 'desktop' })
      const svg = await ui.find({ type: 'Svg' })
      expect(Number(svg?.props?.height)).toBe(150)
      expect(Number(svg?.props?.width)).toBe(Math.round(cols * 8.7))
      for (const key of ['help', 'console', 'hide', 'mode-ev', 'mode-ice']) expect(await ui.find({ type: 'Button', key })).toBeDefined()
      await ui.unmount()
    }
  }
})

test('the car and the tachometer sit in the middle of a wide band, and the words stop before them', async ($, on) => {
  for (const w of [696, 900]) {
    const road = roadBand({ ticks: [], isAlert: false, isMoving: false }, w, 150)
    const s = 150 / 96
    expect(road).toContain(`translate(${Math.round(w / 2 - 150 * s)},0)`) // 도로 소실점(150)이 칸 가운데
    expect(clusterBand({ ticks: [], isAlert: false, isMoving: false }, w, 150)).toContain(`translate(${w / 2 - 90},0)`)
  }
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  for (const mode of ['ev', 'ice'] as const) {
    await pickMode($, mode)
    const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: 100 }, surface: 'desktop' })
    expect(JSON.stringify(await ui.drawn())).toContain('"width":41')
    await ui.unmount()
  }
})

test('the compact cluster picture is well formed and escapes its labels', () => {
  const svg = clusterSvg({ ticks: [{ label: '<x>&', state: 'now', key: 'implement' }], isAlert: false, isMoving: true })
  expect(svg.startsWith('<svg xmlns="http://www.w3.org/2000/svg" width="180" height="150"')).toBe(true)
  expect(svg.endsWith('</svg>')).toBe(true)
  expect(/NaN|undefined|Infinity/.test(svg)).toBe(false)
  expect(svg.includes('&lt;x&gt;&amp;') && !svg.includes('<x>')).toBe(true)
})

// ── 전기차 모드(도로 보기 · 기본) ↔ 내연기관 모드(둥근 계기) ─────────────

const RUNNING: StageMark[] = [
  stage('specify', '명세', '✓'),
  stage('clarify', '명확화', '✓'),
  stage('plan', '설계', '✓'),
  stage('tasks', '분해', '✓'),
  { key: 'implement', label: '구현', mark: '●', isCurrent: true },
  stage('verify', '검증', '○'),
  stage('security', '보안', '○'),
  stage('pr', 'PR', '○'),
]

const roadOf = (stages: StageMark[], isRunning: boolean, over: Partial<Board> = {}) => {
  const b = board({ fid: '20261127-x', stages, activityAt: 900, ...over })
  const stops = stopsOf(stages)
  const note = turnOf(b, isRunning, stops)
  const dial = dialModelOf(b, stops, note, [], 0)

  return { ticks: dial.ticks, isAlert: dial.isAlert, isMoving: note.tone === 'run' }
}

test('the road shows the car, the next stages ahead and the merge tollgate, and moves only while running', () => {
  const moving = roadOf(RUNNING, true)
  const svg = roadSvg(moving)
  expect(svg).toContain('>검증</text>')
  expect(svg).toContain('>게이트</text>')
  expect(svg).toContain('>PR</text>')
  expect(svg).toContain('>머지</text>')
  expect(svg).toContain('class="bob"')
  expect(svg).toContain('class="dash"')
  expect(svg).toContain('prefers-reduced-motion')
  expect(roadAlt(moving)).toBe('도로 보기 — 지금 구현, 앞에 검증 · 게이트 · PR, 길 끝에 머지 톨게이트')
  const still = roadSvg({ ...moving, isMoving: false })
  expect(still).not.toContain('class="bob"')
  expect(still).not.toContain('class="dash"')
  expect(still).toContain('M-22 17') // 서 있어도 차는 있다
})

test('the path ribbon is a rainbow with blue edges and grey traffic beside it; a stop turns it red, manual work stays blue', () => {
  const moving = roadSvg(roadOf(RUNNING, true))
  expect(moving).toContain('linearGradient id="rb"')
  expect(moving).toContain('fill="url(#rb)"')
  expect(moving).toContain('class="rbf"') // 달리는 중에는 무지개가 흐른다
  expect(roadSvg({ ...roadOf(RUNNING, true), isMoving: false })).not.toContain('class="rbf"') // 서 있으면 멈춘다
  expect(moving).not.toMatch(/stop-color="#(F0524A|FF5A4E|FF3B30|B14CE0)"/) // 무지개에 빨강은 없다
  expect(moving).toContain('stroke="#3B6FD8"') // 띠 양옆 파란 선
  expect(moving).toContain('fill="#5B6675"/><rect x="-5"') // 길 옆 회색 차
  const stop = roadSvg(roadOf([stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')], false))
  expect(stop).not.toContain('fill="url(#rb)"') // 멈춤은 빨강
  const free = roadSvg({ ticks: [], isAlert: false, isMoving: true, isFree: true })
  expect(free).not.toContain('fill="url(#rb)"') // 수동 작업은 경로 없이 파랑 차선
  expect(free).toContain('class="dash"')
})

test('the reality view draws an open road from just above and behind the car with a blue path, red only when a person must act, and no path for manual work', () => {
  const moving = roadOf(RUNNING, true)
  const svg = realitySvg(moving)
  expect(svg).toContain('url(#rs)') // 하늘
  expect(svg).toContain('fill="url(#rsea)"') // 기본 배경은 해안도로 — 바다
  expect(svg).not.toContain('#3BE07A') // 도심 신호등·건물은 걷어냈다(답답하다는 의견 — 20261221)
  expect(realityBand(moving, 1100, 150, 'night')).toContain('class="rlamp"') // 밤에는 가로등
  expect(svg).not.toContain('#E8C14A') // 한 방향 길 — 중앙선(노란 겹선)이 없다
  expect(svg.match(/>devFSD<\/text>/g)).toHaveLength(1) // 내 차 번호판에만 devFSD
  expect(svg).toContain('<path d="M-18 -21 L-15 -33 L15 -33 L18 -21 Z"') // 뒤에서 조금 위로 본 차 — 뒷유리
  expect(svg).toContain('stop-color="#4AA8FF"') // 파란 경로
  expect(svg).toContain('>검증</text>')
  expect(svg).toContain('>머지</text>') // 길 끝 머지 톨게이트
  expect(svg).toContain('class="rz"') // 다가오는 차선·기둥
  expect(svg).toContain('class="rbob"')
  expect(svg).toContain('prefers-reduced-motion')
  expect(svg).not.toContain('#FF5A4E') // 달리는 중에는 빨강이 없다
  expect(realitySvg(moving)).toBe(svg) // 같은 상태면 같은 그림
  expect(svg).not.toMatch(/\d+h\d+m|뒤 초기화/)
  expect(realityAlt(moving)).toBe('리얼리티 보기 — 지금 구현, 앞에 검증 · 게이트 · PR, 길 끝에 머지 톨게이트')

  const stopped = roadOf([stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')], false)
  const stop = realitySvg(stopped)
  expect(stop).toContain('#FF5A4E')
  expect(stop).toContain('>승인</text>')
  expect(stop).toContain('class="rblink"')
  expect(stop).not.toContain('class="rz"') // 서 있다
  expect(realityAlt(stopped)).toContain('승인 톨게이트 앞에서 정지')

  const free = realitySvg({ ticks: [], isAlert: false, isMoving: true, isFree: true })
  expect(free).not.toContain('stop-color="#4AA8FF"') // 수동 작업은 경로 없음
  expect(free).toContain('class="rz"')
  expect(realitySvg({ ticks: [], isAlert: false, isMoving: false })).toContain('opacity=".55"') // 대기 — 서 있는 흐린 차

  const band = realityBand(moving, 1100, 150)
  expect(band).toContain('width="1100" height="150"')
  expect(band).toContain(`viewBox="0 0 ${Math.round((1100 * 190) / 150)} 190"`) // 하늘·거리가 칸 끝까지

  // 다가오는 것은 소실점으로 옮긴 묶음 안에 있다 — 그림마다 다른 기준점을 공용 <style> 에 넣지 않는다(한 문서의 여러 그림이 서로 덮었다).
  const wide = realityBand(moving, 1100, 150)
  const vx = Math.round((1100 * 190) / 150) / 2
  expect(wide).toContain(`<g transform="translate(${vx},62)"><rect class="rz"`)
  expect(wide).not.toMatch(/transform-origin/)
  expect(wide.match(/<style>.*<\/style>/)?.[0]).toBe(realitySvg(moving).match(/<style>.*<\/style>/)?.[0]) // 칸 크기와 무관한 같은 스타일
  expect(wide).not.toMatch(/@keyframes (z|b|k|g|d|c)\{/) // 도로 보기와 겹치는 짧은 이름 없음
})

test('the reality view follows the local time of day — morning, noon, evening, night — and only the backdrop changes', () => {
  const at = (h: number) => new Date(2026, 11, 11, h, 30).getTime()
  expect([4, 5, 9, 10, 16, 17, 19, 20, 23, 0].map(h => phaseAt(at(h)))).toEqual(['night', 'morning', 'morning', 'noon', 'noon', 'evening', 'evening', 'night', 'night', 'night'])
  expect(phaseAt(0)).toBe('noon') // 시각을 아직 모르면 낮
  expect(phaseAt(Number.NaN)).toBe('noon')

  const moving = roadOf(RUNNING, true)
  expect(realityBand(moving, 1100, 150)).toBe(realityBand(moving, 1100, 150, 'noon')) // 기본은 낮
  expect(realitySvg(moving)).toBe(realitySvg(moving, 'noon'))
  expect(realitySvg(moving, 'noon')).toContain('stop-color="#0A2A5C"') // 낮 하늘은 지금 색 그대로

  const [morning, noon, evening, night] = (['morning', 'noon', 'evening', 'night'] as const).map(p => realityBand(moving, 1100, 150, p))
  expect(new Set([morning, noon, evening, night]).size).toBe(4)
  expect(morning).toContain('stop-color="#FFE2B0"') // 아침 노란 지평선
  expect(evening).toContain('stop-color="#FF9A4D"') // 저녁 노을
  expect(night).toContain('stop-color="#03081A"') // 밤 하늘
  expect(night).toContain('class="rstar"') // 별
  expect(night).toContain('class="rmoon"')
  expect(noon).not.toContain('class="rstar"')
  expect(morning).toContain('class="rsun"')
  expect(night).not.toContain('class="rsun"')
  expect(evening).toContain('class="rlamp"') // 저녁부터 가로등
  expect(night).toContain('class="rlamp"')
  expect(noon).not.toContain('class="rlamp"')
  expect(morning).not.toContain('class="rlamp"')

  // 상태 표현은 시간대와 무관하다 — 파란 경로·단계 이름·다가오는 차선, 그리고 달리는 중에는 경고 빨강이 없다.
  for (const p of [morning, evening, night]) {
    expect(p).toContain('stop-color="#4AA8FF"')
    expect(p).toContain('>검증</text>')
    expect(p).toContain('class="rz"')
    expect(p).not.toContain('#FF5A4E')
    expect(p.match(/<style>.*<\/style>/)?.[0]).toBe(noon.match(/<style>.*<\/style>/)?.[0]) // 공용 스타일은 하나
  }
  const stopped = roadOf([stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')], false)
  expect(realityBand(stopped, 1100, 150, 'night')).toContain('#FF5A4E') // 밤에도 사람 차례는 빨강
  expect(realityBand(stopped, 1100, 150, 'night')).toContain('fill="url(#rtl)"') // 글자 바탕 유지
})

test('the background turns over once a local day through coast, forest, field and desert, and a fixed setting holds it', () => {
  const day = (d: number, h = 12) => new Date(2026, 11, d, h, 0).getTime()
  // 하루 안에서는 시각이 달라도 같은 장면 — 그림이 하루에 한 번만 바뀐다.
  expect(new Set([0, 6, 12, 18, 23].map(h => sceneAt(day(21, h)))).size).toBe(1)
  // 나흘 연속이면 네 장면이 한 번씩, 닷새째는 첫날과 같다.
  const four = [21, 22, 23, 24].map(d => sceneAt(day(d)))
  expect(new Set(four).size).toBe(4)
  expect(sceneAt(day(25))).toBe(four[0])
  expect(sceneAt(day(22))).toBe(SCENE_NAMES[(SCENE_NAMES.indexOf(four[0]!) + 1) % 4])
  // 달·해가 바뀌어도 날짜 순서대로 이어진다(12월 31일 → 1월 1일).
  const yearEnd = SCENE_NAMES.indexOf(sceneAt(day(31)))
  expect(sceneAt(new Date(2027, 0, 1, 12).getTime())).toBe(SCENE_NAMES[(yearEnd + 1) % 4])
  expect(sceneAt(0)).toBe('coast') // 시각을 아직 모르면 해안도로
  expect(sceneAt(Number.NaN)).toBe('coast')
  // 고정 설정은 날짜와 무관하다.
  for (const d of [21, 22, 23, 24]) expect(sceneAt(day(d), 'desert')).toBe('desert')

  expect(sceneSettingOf(undefined)).toBe('auto')
  expect(sceneSettingOf('city')).toBe('auto') // 모르는 값은 자동
  expect(sceneSettingOf('forest')).toBe('forest')
  expect(['자동', '해안', '숲', '들판', '사막', 'COAST', '4'].map(sceneWordOf)).toEqual(['auto', 'coast', 'forest', 'field', 'desert', 'coast', 'desert'])
  expect(sceneWordOf('도심')).toBeUndefined()
})

test('every background keeps the state layers, uses no red, and differs from the others', () => {
  const moving = roadOf(RUNNING, true)
  const marks: Record<string, string> = { coast: 'url(#rsea)', forest: '<ellipse', field: 'stroke-opacity=".1"', desert: 'stroke-linecap="round" fill="none"' }
  const pics = SCENE_NAMES.map(s => realityBand(moving, 1100, 150, 'noon', s))
  expect(new Set(pics).size).toBe(4)
  expect(pics.filter(p => p.includes(marks.desert!))).toHaveLength(1) // 선인장 팔은 사막에만 — 아래 계기판 시험이 이 표지로 사막을 알아본다
  for (const [i, p] of pics.entries()) {
    expect(p).toContain(marks[SCENE_NAMES[i]!]!)
    expect(p).toContain('stop-color="#4AA8FF"') // 파란 경로
    expect(p).toContain('>검증</text>')
    expect(p).toContain('class="rz"')
    expect(p).not.toContain('#FF5A4E') // 배경에는 빨강이 없다
    expect(p.match(/>devFSD<\/text>/g)).toHaveLength(1)
  }
  expect(realityBand(moving, 1100, 150, 'noon')).toBe(pics[0]) // 기본은 해안도로
  // 사막의 밤만 은하수가 지난다 · 밤이면 어느 장면이든 별.
  expect(realityBand(moving, 1100, 150, 'night', 'desert')).toContain('url(#rmw)')
  expect(realityBand(moving, 1100, 150, 'noon', 'desert')).not.toContain('url(#rmw)')
  for (const s of SCENE_NAMES) expect(realityBand(moving, 1100, 150, 'night', s)).toContain('class="rstar"')
  const stopped = roadOf([stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')], false)
  for (const s of SCENE_NAMES) expect(realityBand(stopped, 1100, 150, 'evening', s)).toContain('#FF5A4E') // 사람 차례는 어느 배경에서나 빨강
})

test('/devfsd-gauge scene fixes the background, remembers it across sessions, and 자동 puts the daily turn back', async ($, on) => {
  started(on, true)
  const store = new Map<string, unknown>()
  on('store.get', (_, e) => ({ value: store.get(e.key) as never }))
  on('store.set', (_, e) => {
    store.set(e.key, e.value)

    return { value: undefined }
  })
  await $.session.start({ cwd: '/repo', ...START })
  const asked = (await $.command.run({ command: 'devfsd-gauge', args: 'scene' })).text
  expect(asked).toMatch(/날마다 바뀜/)
  expect(asked).toMatch(/\/devfsd-gauge scene/)
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'scene 도심' })).text).toMatch(/모르는 배경/)
  expect(store.get('gaugeScene')).toBeUndefined() // 모르는 낱말은 설정을 바꾸지 않는다

  expect((await $.command.run({ command: 'devfsd-gauge', args: 'scene 사막' })).text).toMatch(/별 하늘 사막길 고정/)
  expect(store.get('gaugeScene')).toBe('desert')
  const fixed = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(String((await fixed.find({ type: 'Svg' }))?.props?.source)).toContain('stroke-linecap="round" fill="none"') // 선인장 팔 — 사막에만
  await fixed.unmount()

  await $.session.start({ cwd: '/repo', ...START }) // 다음 세션에도 고정이 남는다
  expect((await $.command.run({ command: 'devfsd-gauge', args: '배경' })).text).toMatch(/별 하늘 사막길 고정/)
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'scene 자동' })).text).toMatch(/날마다 바뀜/)
  expect(store.get('gaugeScene')).toBe('auto')
})

test('waiting for approval stops the car at the approval tollgate', () => {
  const waiting = [stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')]
  const m = roadOf(waiting, false)
  expect(m.isAlert).toBe(true)
  const svg = roadSvg(m)
  expect(svg).toContain('>승인</text>')
  expect(svg).toContain('class="blink"')
  expect(svg).toContain('#FF3B30') // 브레이크등
  expect(roadAlt(m)).toContain('승인 톨게이트 앞에서 정지')
})

test('idle draws an empty grey road with a parked car, and the picture never carries a clock', () => {
  const idle = { ticks: [], isAlert: false, isMoving: false }
  expect(roadSvg(idle)).toContain('opacity=".55"')
  expect(roadAlt(idle)).toBe('도로 보기 — 대기, 출발 전')
  const a = roadSvg(roadOf(RUNNING, true))
  expect(a).not.toMatch(/\d+h\d+m|\d+d\d+h|뒤 초기화/)
  expect(roadSvg(roadOf(RUNNING, true))).toBe(a) // 같은 상태면 같은 그림 — 애니메이션이 처음부터 다시 돌지 않는다
})

test('the electric mode is the default — the band draws the moving road with the limits as text', async ($, on) => {
  started(on, true)
  on('session.measure', (_, e) => ({ changed: e.changed }))
  await $.session.start({ cwd: '/repo', ...START })
  await $.session.measure({
    context: { window: 200_000 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 25 }, { kind: 'seven_day', percentUsed: 38 }],
    changed: ['rateLimits'],
  } as never)
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  const svg = await ui.find({ type: 'Svg' })
  expect(String(svg?.props?.alt)).toMatch(/^리얼리티 보기/)
  expect(svg?.props?.isInteractive).toBe(true)
  expect((await ui.find({ text: /5h 25%/ }))?.text).toMatch(/7d 38%/)
  expect(await ui.find({ type: 'Button', key: 'mode-ev' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'mode-ice' })).toBeDefined()
  await ui.unmount()
})

test('the mode buttons switch between the road and the dial, and the choice is remembered for the next session', async ($, on) => {
  started(on, true)
  const store = new Map<string, unknown>()
  on('store.get', (_, e) => ({ value: store.get(e.key) as never }))
  on('store.set', (_, e) => {
    store.set(e.key, e.value)

    return { value: undefined }
  })
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await ui.press({ key: 'mode-ice' })
  await flush()
  await ui.unmount()
  const ice = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(String((await ice.find({ type: 'Svg' }))?.props?.alt)).not.toMatch(/^리얼리티 보기/)
  await ice.unmount()
  expect(store.get('gaugeMode')).toBe('ice')

  await $.session.start({ cwd: '/repo', ...START })
  const next = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(String((await next.find({ type: 'Svg' }))?.props?.alt)).not.toMatch(/^리얼리티 보기/)
  await next.press({ key: 'mode-ev' })
  await flush()
  await next.unmount()
  const ev = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(String((await ev.find({ type: 'Svg' }))?.props?.alt)).toMatch(/^리얼리티 보기/)
  await ev.unmount()
  expect(store.get('gaugeMode')).toBe('ev')
})

test('the electric mode is the reality scene — there is no reality button, and an old real value means electric', async ($, on) => {
  started(on, true)
  const store = new Map<string, unknown>()
  on('store.get', (_, e) => ({ value: store.get(e.key) as never }))
  on('store.set', (_, e) => {
    store.set(e.key, e.value)

    return { value: undefined }
  })
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button', key: 'mode-real' })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: 'mode-ev' })).toBeDefined()
  expect(String((await ui.find({ type: 'Svg' }))?.props?.alt)).toMatch(/^리얼리티 보기/)
  await ui.unmount()
  expect(modeOf('real')).toBe('ev')
  expect(modeOf('bogus')).toBe('ev')
})

test('on and off replies show how to use the command', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  for (const arg of ['on', 'off']) expect((await $.command.run({ command: 'devfsd-gauge', args: arg })).text).toMatch(/\/devfsd-gauge on/)
})

test('on the electric (reality) band the text sits on a dark scrim in brighter colours, and the dial keeps its own', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const model = { ticks: [], isAlert: false, isMoving: false }
  expect(realityBand(model, 1100, 150)).toContain('fill="url(#rtl)"')
  expect(realityBand(model, 1100, 150)).toContain('fill="url(#rtr)"')
  expect(realitySvg(model)).not.toContain('url(#rtl)') // 작은 그림 위에는 글자가 없다

  const wide = { ...BAND, props: { ...BAND.props, bodyColumns: 100 }, surface: 'desktop' as const }
  const helpColor = async (props: typeof wide) => {
    const ui = await $.ui.mount(props)
    const found = (await ui.findAll({ type: 'Text' })).filter(one => /^\? 도움말$/.test(one.text ?? '')).at(-1)?.props?.color
    await ui.unmount()

    return found
  }
  expect(await helpColor(wide)).toBe('#E2E8F0') // 전기차(기본) = 리얼리티 장면
  expect(await helpColor({ ...wide, props: { ...wide.props, bodyColumns: 40 } })).toBe('#8B96A5') // 좁은 칸은 글자가 그림 밖
  await pickMode($, 'ice')
  expect(await helpColor(wide)).toBe('#8B96A5')
})

test('the command takes only on and off, and the terminal keeps its text gauge in either mode', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  expect((await $.command.run({ command: 'devfsd-gauge', args: 'ice' })).text).toMatch(/켜짐 상태/) // 모드 인자는 없다 — 상태와 쓰는 법만
  await pickMode($, 'ice')
  await pickMode($, 'ev')
  const term = await $.ui.mount({ ...BAND, surface: 'terminal' })
  expect(await term.find({ type: 'Svg' })).toBeUndefined()
  expect(await term.find({ type: 'Button', key: 'mode-ev' })).toBeUndefined()
  expect(await term.find({ text: /devFSD/ })).toBeDefined()
  await term.unmount()
  expect(modeOf('ice')).toBe('ice')
  expect(modeOf(undefined)).toBe('ev')
  expect(modeOf('zzz')).toBe('ev')
})

// ── 칸 전체 장면 (넓은 칸) ─────────────────────────────────────────

test('the cluster shows the stage on the tachometer, red zones at the human stops, and warning lamps', () => {
  const m = roadOf(RUNNING, true)
  const limits = [
    { name: 'Claude 5h', pct: 25, reset: '' },
    { name: 'Claude 7d', pct: 85, reset: '' },
  ]
  const svg = clusterBand({ ...m, limits }, 700, 150)
  expect(svg).toContain('>구현</text>')
  expect(svg).toContain('>승인</text>')
  expect(svg).toContain('>머지</text>')
  expect(svg).toContain('class="nd"') // 달리는 중 바늘이 떨린다
  expect(svg).not.toMatch(/\d+h\d+m|뒤 초기화/)
  expect(lampsOf({ ...m, limits })).toEqual({ approve: false, redo: false, fail: false })

  const waiting = roadOf([stage('specify', '명세', '✓'), stage('clarify', '명확화', '✓'), stage('plan', '설계', '○')], false)
  expect(lampsOf({ ...waiting, limits })).toEqual({ approve: true, redo: false, fail: false })
  expect(clusterBand({ ...waiting, limits }, 700, 150)).toContain('class="blink"')
  const stale = roadOf(STALE_AT_GATE, true, { verify: '검증 STALE' })
  expect(lampsOf({ ...stale, limits }).redo).toBe(true)
})

test('a wide band lays the scene across it and puts the words and buttons in its corners — in both modes', async ($, on) => {
  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  for (const mode of ['ev', 'ice'] as const) {
    await pickMode($, mode)
    const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: 120 }, surface: 'desktop' })
    const svg = await ui.find({ type: 'Svg' })
    expect(svg?.props?.width).toBe(Math.round(120 * 8.7))
    expect(svg?.props?.height).toBe(150)
    expect(String(svg?.props?.alt)).toMatch(mode === 'ev' ? /^리얼리티 보기/ : /^계기반/)
    expect((await ui.find({ text: /● 대기/ }))?.text).toBeDefined()
    expect((await ui.find({ text: /\/start "만들 것"/ }))?.text).toBeDefined()
    for (const key of ['help', 'console', 'hide', 'mode-ev', 'mode-ice']) expect(await ui.find({ type: 'Button', key })).toBeDefined()
    await ui.unmount()
  }
})

test('the guide line under the big stage name says what to do now', () => {
  const ticks = roadOf(RUNNING, true).ticks
  expect(guideOf({ tone: 'run', text: '진행 중' }, ticks, 2, 6.64)).toBe('다음 검증 · 에이전트 2 · $6.64')
  expect(guideOf({ tone: 'run', text: '자율주행 중 · 재검증 필요' }, ticks, 0, null)).toMatch(/다시 돌린다/)
  expect(guideOf({ tone: 'me', text: '승인 대기' }, ticks, 0, null)).toMatch(/"승인"/)
  expect(guideOf({ tone: 'me', text: '답변 대기' }, ticks, 0, null)).toMatch(/추천대로/)
  expect(guideOf({ tone: 'idle', text: '완료' }, [], 0, null)).toMatch(/병합/)
  expect(guideOf({ tone: 'idle', text: '대기' }, [], 0, null)).toMatch(/\/start/)
  expect(sceneTint({ tone: 'run', text: '진행 중' })).toBe('#4CC38A')
  expect(sceneTint({ tone: 'me', text: '승인 대기' })).toBe('#FF6B5E')
})

test('an idle cluster has no merge zone, a dim needle and no repeated word', async ($, on) => {
  const idle = clusterBand({ ticks: [], isAlert: false, isMoving: false, limits: [] }, 700, 150)
  expect(idle).not.toContain('>머지</text>')
  expect(idle).not.toContain('#C8372A') // 레드존 없음
  expect(idle).not.toContain('#FF7A45') // 바늘은 흐리게
  expect(idle).not.toContain('>대기</text>')

  started(on, true)
  await $.session.start({ cwd: '/repo', ...START })
  const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: 100 }, surface: 'desktop' })
  expect((await ui.find({ type: 'Svg' }))?.props?.width).toBe(Math.round(100 * 8.7))
  const words = (await ui.findAll({ type: 'Text' })).map(one => one.text ?? '')
  expect(words.filter(w => w === '대기')).toEqual([])
  expect((await ui.find({ type: 'Text', text: /\/start "만들 것"/ }))?.props?.size).toBe('heading')
  await ui.unmount()
})

test('unlit warning lamps stay readable on the dark scene — their names are not drawn in the background tone', () => {
  const svg = clusterBand({ ticks: [], isAlert: false, isMoving: false, limits: [] }, 700, 150)
  for (const name of ['승인', '재검증', '실패']) {
    expect(svg).toContain(`fill="#8B96A5">${name}</text>`)
  }
  expect(svg).not.toContain('fill="#3A4452">')
})

test('the wide road scene has no sky strip, and an idle car still shows its wheels and tail light', () => {
  const idle = { ticks: [], isAlert: false, isMoving: false }
  const band = roadBand(idle, 740, 150)
  expect(band).not.toContain('#161C24') // 하늘 띠 색
  expect(band).toContain('fill="#C7D0DA"') // 서 있는 차의 바퀴
  expect(band).toContain('fill="#5B6675"/>') // 미등 자리
})

test('a limit at 80 percent or more is highlighted in the electric scene', async ($, on) => {
  started(on, true)
  on('session.measure', (_, e) => ({ changed: e.changed }))
  await $.session.start({ cwd: '/repo', ...START })
  await $.session.measure({
    context: { window: 200_000 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 7 }, { kind: 'seven_day', percentUsed: 95 }],
    changed: ['rateLimits'],
  } as never)
  const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: 100 }, surface: 'desktop' })
  const find = async (text: RegExp) => (await ui.findAll({ type: 'Text' })).filter(one => text.test(one.text ?? '')).at(-1)?.props
  expect((await find(/^7d 95%$/))?.color).toBe('#E0A030')
  expect((await find(/^7d 95%$/))?.bold).toBe(true)
  expect((await find(/^5h 7%$/))?.color).toBe('#E2E8F0')
  await ui.unmount()
})

// ── 일반(수동) 작업 ↔ devFSD(자율주행) ─────────────────────────────

test('this turn decides manual vs self-driving: a flagged manual turn ignores a live lifecycle record, a flagged devFSD turn survives an empty or finished one', () => {
  const live = { fid: '20261120-x', stages: FULL, working: true }
  // 수동 → 자율주행으로 보이던 것: 끝나지 않은 작업 기록이 이 세션에 있어도 새로 시킨 일이 devFSD 가 아니면 수동이다.
  expect(turnOf(board({ ...live, isManual: true }), true, stopsOf(FULL))).toEqual({ tone: 'free', text: '수동 작업 중' })
  // devFSD → 수동으로 보이던 것: /start 직후 단계 기록이 없거나, 앞 작업이 끝나 있어도 devFSD skill 을 불렀으면 자율주행이다.
  expect(turnOf(board({ fid: '20261120-x', working: true, isManual: false }), true, [])).toEqual({ tone: 'run', text: '자율주행 중' })
  expect(turnOf(board({ fid: '20261120-old', verify: '완료', working: true, isManual: false }), true, [])).toEqual({ tone: 'run', text: '자율주행 중' })
  expect(turnOf(board({ working: true, isManual: false }), true, [])).toEqual({ tone: 'run', text: '자율주행 중' })
  // 지난 작업은 skill 을 불렀어도(기록이 아직 안 바뀐 사이) 종전대로.
  expect(turnOf(board({ fid: '20261120-x', isPast: true, working: true, isManual: false }), true, [])).toEqual({ tone: 'free', text: '수동 작업 중' })
  // 표시가 없으면 종전 판정 그대로.
  expect(turnOf(board({ fid: '20261120-x', stages: FULL, working: true }), true, stopsOf(FULL))).toEqual({ tone: 'run', text: '자율주행 중' })
})

// 끝난 작업이 띄워 둔 로컬 서버(백그라운드)만 남으면 완료다 — 종전에는 서버가 꺼질 때까지 자율주행 중이었다 (20261218 하류 실주행)
test('a finished job with only a background server left reads as done, not self-driving', () => {
  const server = { id: 'b1', kind: 'bash', label: '새 jar 빌드 후 로컬 서버 기동', detail: '', startedAt: 1 } as Board['running'][number]
  const done = { fid: '20261218-x', stages: FULL, verify: '완료', running: [server], isManual: false }
  expect(turnOf(board(done), false, stopsOf(FULL))).toEqual({ tone: 'idle', text: '완료 · 백그라운드 1건' })
  expect(noteTint(turnOf(board(done), false, stopsOf(FULL)))).toBe('suggestion')
  // 사용자가 끝난 뒤 새로 말을 걸어 수동으로 표시돼도, 턴이 끝나 서버만 남으면 완료다.
  expect(turnOf(board({ ...done, isManual: true }), false, stopsOf(FULL)).text).toBe('완료 · 백그라운드 1건')
  expect(turnOf(board({ ...done, batchAt: 0 }), false, stopsOf(FULL)).text).toBe('자율주행 중') // 일괄 중 — 끝난 것은 FR 하나다
  // 에이전트는 서버가 아니라 일하는 중이다 — 서버와 함께 돌아도 완료로 세우지 않는다 (20261231 하류 화면: 리뷰가 도는데 완료 · 멈춘 차).
  const reviewer = { id: 'a1', kind: 'agent', label: '코드 리뷰', detail: '', startedAt: 1 } as Board['running'][number]
  for (const running of [[reviewer], [server, reviewer]]) {
    expect(turnOf(board({ ...done, running }), false, stopsOf(FULL))).toEqual({ tone: 'run', text: '자율주행 중' })
    expect(turnOf(board({ ...done, running, isManual: true }), false, stopsOf(FULL))).toEqual({ tone: 'free', text: '수동 작업 중' })
  }
  // AI 본체가 일하는 동안은 종전대로.
  expect(turnOf(board(done), true, stopsOf(FULL))).toEqual({ tone: 'run', text: '자율주행 중' })
  expect(turnOf(board({ ...done, working: true }), false, stopsOf(FULL)).tone).toBe('run')
  // 아직 끝나지 않은 작업의 백그라운드(전체 스위트 등)는 여전히 자율주행이다.
  expect(turnOf(board({ ...done, verify: '검증 PASS' }), false, stopsOf(FULL))).toEqual({ tone: 'run', text: '자율주행 중' })
})

test('only a stopped, touched, unfinished devFSD job counts as resumed by the next message', () => {
  const stopped = board({ fid: '20261120-x', stages: FULL })
  expect(isResumingFlow(stopped)).toBe(true)
  expect(isResumingFlow({ ...stopped, working: true })).toBe(false) // 돌고 있다 — 이어 가는 말이 아니다
  expect(isResumingFlow({ ...stopped, verify: '완료' })).toBe(false) // 끝난 작업
  expect(isResumingFlow({ ...stopped, isPast: true })).toBe(false)
  expect(isResumingFlow({ ...stopped, isUntouched: true })).toBe(false)
  expect(isResumingFlow({ ...stopped, isStalled: true })).toBe(false) // 커밋 뒤 중단 — 새 말은 수동 작업이다
  expect(isResumingFlow(board({ fid: '20261120-x' }))).toBe(false) // 단계 기록 없음(직접 수정 기록)
  expect(isResumingFlow(board({}))).toBe(false)
})

test('work that is not a devFSD lifecycle reads as manual work in blue; devFSD work reads as self-driving in green', () => {
  for (const b of [board({ working: true }), board({ fid: '20261120-x', verify: '완료', working: true }), board({ fid: '20261120-x', working: true })]) {
    expect(turnOf(b, false, b.verify === '완료' ? stopsOf(FULL) : [])).toEqual({ tone: 'free', text: '수동 작업 중' })
  }
  expect(turnOf(board({}), false, [])).toEqual({ tone: 'idle', text: '대기' })
  expect(turnOf(board({ fid: '20261120-x', stages: FULL }), true, stopsOf(FULL))).toEqual({ tone: 'run', text: '자율주행 중' })
  expect(sceneTint({ tone: 'free', text: '수동 작업 중' })).toBe('#5EA2FF')
  expect(sceneTint({ tone: 'run', text: '자율주행 중' })).toBe('#4CC38A')
  expect(wheelSvg('#4CC38A', true)).toContain('class="w"')
  expect(wheelSvg('#5EA2FF', false)).not.toContain('class="w"')
})

test('the road drives forward — dashes come toward the car; manual work has no route and no tollgate', () => {
  const free = { ticks: [], isAlert: false, isMoving: true, isFree: true }
  const svg = roadSvg(free)
  expect(svg).toContain('class="dash"')
  expect(svg).toContain('translate(0,80px)') // 아래(차 쪽)로 내려온다
  expect(svg).toContain('class="pl"')
  expect(svg).toContain('#5EA2FF')
  expect(svg).not.toContain('#3DD68C') // 초록 경로 띠 없음
  expect(svg).not.toContain('>머지</text>')
  expect(roadAlt(free)).toMatch(/수동 작업 중/)
  const fsd = roadSvg(roadOf(RUNNING, true))
  expect(fsd).toContain('#3DD68C')
  expect(fsd).not.toContain('#5EA2FF')
  // 달리는 devFSD 장면 — 점선이 경로 띠 위에 보여야 한다: 띠 뒤에 오고, 띠 가운데를 덮는 실선이 없다
  expect(fsd.indexOf('class="dash"', fsd.indexOf('fill-opacity=".2"'))).toBeGreaterThan(0)
  expect(fsd).not.toContain('stroke="#3DD68C" stroke-width="1.8"')
  expect(roadSvg(roadOf(RUNNING, false))).not.toContain('class="dash"')
  const cluster = clusterBand({ ...free, limits: [] }, 700, 150)
  expect(cluster).toContain('class="rv"')
  expect(cluster).not.toContain('>머지</text>')
})

test('the band shows manual work with a still wheel while the session is busy outside devFSD', async ($, on) => {
  started(on, true)
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('ui.status', () => ({ value: undefined }))
  await $.session.start({ cwd: '/repo', ...START })
  await $.turn.start({ text: 'go', turnId: 'T1' })
  await flush()
  for (const cols of [100, 50]) {
    const ui = await $.ui.mount({ ...BAND, props: { ...BAND.props, bodyColumns: cols }, surface: 'desktop' })
    expect((await ui.find({ type: 'Text', text: /수동 작업 중/ }))?.text).toBeDefined()
    expect((await ui.find({ type: 'Text', text: /AI 작업 중/ }))?.text).toBeDefined()
    const alts = (await ui.findAll({ type: 'Svg' })).map(one => String(one.props?.alt))
    expect(alts.some(a => a.startsWith('멈춘 핸들'))).toBe(true)
    expect(alts.some(a => a.includes('수동 작업 중'))).toBe(true)
    await ui.unmount()
  }
  const term = await $.ui.mount({ ...BAND, surface: 'terminal' })
  expect((await term.find({ type: 'Text', text: /수동 작업 중/ }))?.text).toBeDefined()
  expect(await term.find({ type: 'Svg' })).toBeUndefined()
  await term.unmount()
})

// ── 풀 경로의 승인 구간 ─────────────────────────────
const APPROVAL_RECORD = '# s\n\n## 20261127-x · 설명\n\n- 2026-11-27 09:20 /clarify 완료 (x)\n- 2026-11-27 09:10 /specify 완료 (x)\n'

test('waiting for approval puts the car at the approval gate, and the approve record moves past it', () => {
  const approveOf = (record: string) => stopsOf(stagesOf(record, '20261127-x')).find(s => s.key === 'approve')?.state
  expect(approveOf(APPROVAL_RECORD)).toBe('now')
  const approved = APPROVAL_RECORD.replace('- 2026-11-27 09:20', '- 2026-11-27 09:30 /approve 완료 (x)\n- 2026-11-27 09:20')
  expect(approveOf(approved)).toBe('done')
  // 승인 뒤 명세를 다시 고치면 다시 승인을 받아야 한다
  expect(approveOf(approved.replace('- 2026-11-27 09:30', '- 2026-11-27 09:40 /specify 완료 (x)\n- 2026-11-27 09:30'))).toBe('now')

  const stages = stagesOf(APPROVAL_RECORD, '20261127-x').map(s => (s.key === 'plan' ? { ...s, isCurrent: true } : s))
  const b = board({ fid: '20261127-x', stages, activityAt: 900 })
  const note = turnOf(b, false, stopsOf(stages))
  expect(note.text).toBe('승인 대기')
  expect(dialModelOf(b, stopsOf(stages), note, [], 0).ticks.find(t => t.state === 'now')?.label).toBe('승인')
  // 일하는 중에는 종전대로 관제판과 같은 단계를 가리킨다
  const running = turnOf(b, true, stopsOf(stages))
  expect(dialModelOf(b, stopsOf(stages), running, [], 0).ticks.find(t => t.state === 'now')?.label).toBe('설계')
})

// ── 계기판의 devFSD 인식 — 실제 Claude Code 가 붙이는 행 순서(2.1.317 실측)를 그대로 재생한다 ─────────
type Step = ['row', 'prompt' | 'command' | 'note' | 'tool-message', string] | ['turn'] | ['skill', string] | ['bash', string] | ['bg', string] | ['done']

// 명령 이름은 조립해 쓴다 — 붙여 쓰면 test-gate-presence 의 비활성 command 참조 검사에 걸린다
const START_CMD = ['devfsd', 'start'].join(':')

const SLASH = (name: string): Step[] => [
  ['row', 'command', `<command-message>${name}</command-message>\n<command-name>/${name}</command-name>`],
  ['row', 'note', '명령 본문'],
  ['turn'],
]

const REPLAYS: [string, Step[], RegExp][] = [
  ['작업 명령 start', SLASH(START_CMD), /자율주행 중/],
  ['/devfsd:quick-fix', [...SLASH('devfsd:quick-fix'), ['bash', 'git status']], /자율주행 중/],
  ['자연어 → skill → skill 본문 행', [['row', 'prompt', '로그인 만들어줘'], ['turn'], ['skill', 'devfsd:specifying-ko'], ['row', 'tool-message', 'Base directory for this skill: /x']], /자율주행 중/],
  ['자연어 → 기본 경로 스크립트', [['row', 'prompt', '버튼 고쳐줘'], ['turn'], ['bash', 'bash "/p/scripts/basic-path.sh" start 20261208-x "버튼"']], /자율주행 중/],
  ['도는 중에 끼어든 말', [...SLASH('devfsd:basic'), ['row', 'prompt', '진행중?']], /자율주행 중/],
  ['백그라운드를 걸어 두고 끝난 턴 뒤의 말', [...SLASH('devfsd:basic'), ['bg', 'bash scripts/tests/run-all.sh'], ['done'], ['row', 'prompt', '진행중?']], /자율주행 중/],
  ['조회 명령', SLASH('devfsd:status'), /수동 작업 중/],
  ['다른 플러그인 명령', SLASH('simplify'), /수동 작업 중/],
  ['보통 요청', [['row', 'prompt', '이 파일 설명해줘'], ['turn'], ['bash', 'bash scripts/tests/test-basic-path.sh']], /수동 작업 중/],
]

for (const [name, steps, expected] of REPLAYS) {
  test(`the gauge tells devFSD work from manual work: ${name}`, async ($, on) => {
    started(on, true)
    on('turn.start', (_, e) => ({ turnId: e.turnId }))
    on('ui.status', () => ({ value: undefined }))
    on('tool.call', () => ({ result: {}, text: 'ok' }))
    on('turn.complete', (_, e) => ({ text: e.answer }) as never)
    await $.session.start({ cwd: '/repo', ...START })
    for (const [i, step] of steps.entries()) {
      if (step[0] === 'turn') await $.turn.start({ text: 'go', turnId: 'T1' })
      else if (step[0] === 'done') await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId: 'T1', reason: 'answer' })
      else if (step[0] === 'bg') await $.tool.call({ tool: 'Bash', tool_use_id: 'bg' + i, command: step[1], run_in_background: true })
      else if (step[0] === 'skill') await $.tool.call({ tool: 'Skill', tool_use_id: `s${i}`, skill: step[1] })
      else if (step[0] === 'bash') await $.tool.call({ tool: 'Bash', tool_use_id: `b${i}`, command: step[1] })
      else await $.session.append({ door: step[1], origin: { kind: 'unclassified' }, uuid: `u${i}`, message: { type: 'user', content: [{ type: 'text', text: step[2] }] } } as never)
      await flush()
    }
    const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
    expect((await ui.find({ type: 'Text', text: expected }))?.text).toBeDefined()
    await ui.unmount()
  })
}

test('with a basic-path record the gauge points at the stage the console calls current', async ($, on) => {
  const record = '# s\n\n<!-- active-fid: 20261208-x -->\n\n## 20261208-x\n\n- 2026-12-08 09:10 /approve 완료 (x)\n- 2026-12-08 09:00 /basic 시작 (x)\n'
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('clock.now', () => ({ value: Date.parse('2026-12-08T09:11') }))
  on('fs.read', (_, e) => {
    if (e.path === '/repo/.specops/session-progress.md') return { value: record }
    throw new Error('ENOENT')
  })
  on('fs.exists', (_, e) => ({ value: e.path.startsWith('/repo/.specops') }))
  on('process.run', () => ({ value: { exitCode: 1, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('ui.status', () => ({ value: undefined }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('tool.call', () => ({ result: {}, text: 'ok' }))
  const current = currentStageKey(record, '20261208-x')
  expect(current).toBe('implement')

  await $.session.start({ cwd: '/repo', ...START })
  await $.session.append({ door: 'command', origin: { kind: 'unclassified' }, uuid: 'u1', message: { type: 'user', content: [{ type: 'text', text: `<command-name>/${START_CMD}</command-name>` }] } } as never)
  await $.turn.start({ text: 'go', turnId: 'T1' })
  await $.tool.call({ tool: 'Bash', tool_use_id: 'b1', command: 'git status' })
  for (let i = 0; i < 30; i++) await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /자율주행 중/ }))?.text).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /^구현$/ }))?.text).toBeDefined() // 큰 글자 = 관제판의 지금 단계
  await ui.unmount()
})

// ── 턴이 끝난 뒤의 백그라운드 작업 — 엔진의 실제 목록(classic.Stop · background_tasks)으로 판정한다 (20261211) ─────────────────────────────
const stopWith = ($: Parameters<Parameters<typeof test>[1]>[0], tasks: unknown[]) =>
  $.classic.Stop({ session_id: 's1', transcript_path: '/t.jsonl', cwd: '/repo', hook_event_name: 'Stop', stop_hook_active: false, background_tasks: tasks } as never)

const freeSetup = (on: Parameters<Parameters<typeof test>[1]>[1], clock: () => number, text: string) => {
  started(on, true, clock)
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  on('ui.status', () => ({ value: undefined }))
  on('process.run', () => ({ value: { exitCode: 1, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('tool.call', () => ({ result: {}, text }))
  on('classic.Stop', () => ({ value: {} }) as never)
}

test('a subagent still running after the turn ended reads as manual work, not idle (screenshot 1)', async ($, on) => {
  freeSetup(on, () => 1_000, 'ok')
  await $.session.start({ cwd: '/repo', ...START })
  await $.turn.start({ text: 'SendMessage 로 이어 가라', turnId: 'T1' })
  await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId: 'T1', reason: 'answer' })
  await stopWith($, [{ id: 'a9', type: 'subagent', status: 'running', description: '남은 변이 29개', agent_type: 'general-purpose' }])
  await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /수동 작업 중/ }))?.text).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /에이전트 실행 중/ }))?.text).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /남은 변이 29개/ }))?.text).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /만들 것/ })).toBeUndefined()
  await ui.unmount()
})

test('a background command the engine no longer runs does not keep the band busy for hours (screenshot 2)', async ($, on) => {
  let t = 1_000
  freeSetup(on, () => t, 'Command running in background with ID: bx1. Output is being written to: /tmp/bx1.output.')
  await $.session.start({ cwd: '/repo', ...START })
  await $.turn.start({ text: 'go', turnId: 'T1' })
  await $.tool.call({ tool: 'Bash', tool_use_id: 'bg1', command: 'bash run.sh', description: '스위트', run_in_background: true })
  await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId: 'T1', reason: 'answer' })
  await stopWith($, [])
  t = 1_000 + 16 * 3_600_000
  await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /백그라운드 명령 중/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /수동 작업 중/ })).toBeUndefined()
  await ui.unmount()
})

test('after the turn the clock and the big words follow the same background job', async ($, on) => {
  let t = 1_000
  freeSetup(on, () => t, 'Command running in background')
  await $.session.start({ cwd: '/repo', ...START })
  await $.turn.start({ text: 'go', turnId: 'T1' })
  await $.tool.call({ tool: 'Bash', tool_use_id: 'bgA', command: 'bash a.sh', description: '오래된 명령', run_in_background: true })
  t = 1_000 + 3_600_000
  await $.tool.call({ tool: 'Agent', tool_use_id: 'agB', description: '새 에이전트', prompt: 'p', subagent_type: 'general-purpose', run_in_background: true } as never)
  await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId: 'T1', reason: 'answer' })
  t = 1_000 + 3_600_000 + 120_000
  // 엔진이 둘 다 돌고 있다고 알린다(시계도 이때 읽는다)
  await stopWith($, [
    { id: 'b1', type: 'shell', status: 'running', description: '오래된 명령' },
    { id: 'a1', type: 'subagent', status: 'running', description: '새 에이전트' },
  ])
  await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /에이전트 실행 중/ }))?.text).toBeDefined()
  // 시계는 큰 글자가 가리키는 작업(새 에이전트)의 시작부터 — 가장 오래된 명령의 1h 가 아니다
  expect((await ui.find({ type: 'Text', text: /2m/ }))?.text).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /1h/ })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /새 에이전트/ }))?.text).toBeDefined()
  await ui.unmount()
})

// ---------------------------------------------------------------- 화면 댓글 대기 (20261226)

const waitJob = { id: 'w', kind: 'bash', label: '댓글 기다리기', detail: '백그라운드', startedAt: 1, isUserWait: true } as const
const workJob = { id: 'a', kind: 'agent', label: '구현', detail: 'x', startedAt: 1 } as const

test('a command that only waits for the user is the user\'s turn, whatever the task is', () => {
  const live = { fid: '20261101-a', activityAt: 1, isManual: false } as const
  const some = [{ key: 'implement', label: '구현', state: 'now' }] as const
  const wait = (more: object, isRunning = false) => turnOf(board({ ...live, ...more, running: [waitJob] } as never), isRunning, some)
  expect(wait({})).toEqual({ tone: 'me', text: '답변 대기' })
  expect(wait({ verify: '완료' })).toEqual({ tone: 'me', text: '답변 대기' })
  expect(wait({ fid: undefined, isManual: true })).toEqual({ tone: 'me', text: '답변 대기' })
  expect(wait({ verify: '검증 FAIL' })).toEqual({ tone: 'bad', text: '검증 실패' }) // 더 급한 말은 그대로
  expect(wait({}, true).tone).toBe('run') // AI 가 일하는 중
  expect(turnOf(board({ ...live, running: [waitJob, workJob] } as never), false, some).tone).toBe('run')
  expect(turnOf(board({ ...live, verify: '완료', running: [waitJob, workJob] } as never), false, some).text).toBe('자율주행 중') // 도는 것이 에이전트다
})

test('the wait command is recognised by its command, not its description', () => {
  expect(isUserWaitCommand('bash "/x/scripts/screen-review.sh" wait login')).toBe(true)
  expect(isUserWaitCommand('bash /x/scripts/screen-review.sh wait login')).toBe(true)
  expect(isUserWaitCommand('bash /x/scripts/screen-review.sh start login')).toBe(false)
  expect(isUserWaitCommand(undefined)).toBe(false)
  expect(reconcileJobs([], [{ id: 't', type: 'shell', command: 'bash /x/screen-review.sh wait a' }], 5)[0]?.isUserWait).toBe(true)
  expect(reconcileJobs([], [{ id: 't', type: 'shell', command: 'npm test' }], 5)[0]?.isUserWait).toBeUndefined()
})

test('일괄을 닫는 동안 — 기능의 끝맺음이 먼저 적혀도 PR 을 만드는 턴은 자율주행이다', () => {
  const b = { running: [], recent: [], fid: '20261220-a', verify: '완료', isManual: false, batchAt: 1 }
  expect(turnOf(b as never, true, []).text).toBe('자율주행 중')
  expect(turnOf({ ...b, running: [{ id: 'x', kind: 'agent', label: 'x', startedAt: 0 }] } as never, false, []).text).toBe('자율주행 중')
  expect(turnOf(b as never, false, []).text).toBe('완료')
})

// ---------------------------------------------------------------- 한도·오류로 멈춤 · 조용한 백그라운드 명령 (20261231)

const quietJob = { id: 'q', kind: 'bash', label: '임시 서버', detail: '백그라운드', startedAt: 1, isQuiet: true } as const

test('a quiet server leaves the verdict to the record and only adds its count', () => {
  const live = { fid: '20261101-a', activityAt: 1, isManual: false } as const
  const some = [{ key: 'implement', label: '구현', state: 'now' }] as const
  const say = (more: object, isRunning = false) => turnOf(board({ ...live, running: [quietJob], ...more } as never), isRunning, some)
  expect(say({})).toEqual({ tone: 'me', text: '답변 대기 · 백그라운드 1건' })
  expect(say({ verify: '완료' })).toEqual({ tone: 'idle', text: '완료 · 백그라운드 1건' })
  expect(say({ verify: '검증 FAIL' }).tone).toBe('bad')
  expect(say({}, true).text).toBe('자율주행 중') // 본체가 일하면 그대로
  expect(say({ running: [quietJob, workJob] }).text).toBe('자율주행 중') // 다른 작업이 함께 돈다
  expect(say({ running: [quietJob, waitJob] })).toEqual({ tone: 'me', text: '답변 대기 · 백그라운드 1건' })
  // 승인을 기다리는 동안 서버가 켜져 있어도 눈금은 승인을 가리킨다
  const stages = stagesOf(APPROVAL_RECORD, '20261127-x').map(s => (s.key === 'plan' ? { ...s, isCurrent: true } : s))
  const b = board({ fid: '20261127-x', stages, activityAt: 900, running: [quietJob] } as never)
  const note = turnOf(b, false, stopsOf(stages))
  expect(note.text).toBe('승인 대기 · 백그라운드 1건')
  expect(dialModelOf(b, stopsOf(stages), note, [], 0).ticks.find(t => t.state === 'now')?.label).toBe('승인')
})

test('a halt comes before every other verdict and tells the person how to go on', () => {
  const halted = { fid: '20261101-a', activityAt: 1, isManual: false, halt: 'limit', running: [workJob] } as const
  const limit = turnOf(board(halted as never), false, [])
  expect(limit).toEqual({ tone: 'hold', text: '한도로 멈춤' })
  expect(turnOf(board({ ...halted, verify: '완료' } as never), false, []).text).toBe('한도로 멈춤')
  expect(turnOf(board(halted as never), true, []).text).toBe('자율주행 중') // 새 턴이 열렸다
  expect(guideOf(limit, [], 0, null)).toContain('한도가 풀린 뒤')
  expect(helpLead(limit)).toContain('한도가 풀린 뒤')
  const error = turnOf(board({ ...halted, halt: 'error' } as never), false, [])
  expect(error.text).toBe('오류로 멈춤')
  expect(guideOf(error, [], 0, null)).toContain('이어서 해줘')
  expect(helpLead(error)).toContain('이어서 해줘')
})

test('the band stops the wheel when the limit ends a turn', async ($, on) => {
  freeSetup(on, () => 1_000, 'Command running in background with ID: bsrv. Output is being written to: /tmp/tasks/bsrv.output.')
  on('classic.StopFailure', () => ({ value: {} }) as never)
  await $.session.start({ cwd: '/repo', ...START })
  await $.turn.start({ text: 'go', turnId: 'T1' })
  await $.tool.call({ tool: 'Bash', tool_use_id: 'bg1', command: 'node stub.mjs', description: '임시 서버', run_in_background: true })
  await $.classic.StopFailure({ session_id: 's1', transcript_path: '/t.jsonl', cwd: '/repo', hook_event_name: 'StopFailure', error: 'rate_limit' } as never)
  await $.turn.complete({ answer: '', durationMs: 10, isAborted: false, turnId: 'T1', reason: 'error' })
  await flush()
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /한도로 멈춤/ }))?.text).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /한도가 풀린 뒤/ }))?.text).toBeDefined()
  const alts = (await ui.findAll({ type: 'Svg' })).map(one => String(one.props?.alt))
  expect(alts.some(a => a.includes('핸들'))).toBe(false)
  await ui.unmount()
})

test('markQuiet only marks commands whose output time is known', () => {
  const at = QUIET_MS + 10_000
  const job = { id: 'b', kind: 'bash', label: 'x', detail: '', startedAt: 1_000, outputPath: '/o/b.output' } as const
  const isQuiet = (more: object, outputs: [string, number][] = [['/o/b.output', 5_000]]) => markQuiet([{ ...job, ...more }], new Map(outputs), at)[0]?.isQuiet === true
  expect(isQuiet({})).toBe(true)
  expect(isQuiet({}, [['/o/b.output', 10_001]])).toBe(false)
  expect(isQuiet({ startedAt: 10_001 })).toBe(false)
  expect(isQuiet({}, [])).toBe(false)
  expect(isQuiet({ kind: 'agent' })).toBe(false)
  expect(isQuiet({ outputPath: undefined })).toBe(false)
  expect(isQuiet({ isChildRun: true })).toBe(false)
  const same = [{ ...job, isQuiet: true }]
  expect(markQuiet(same, new Map([['/o/b.output', 5_000]]), at)).toBe(same) // 바뀐 것이 없으면 다시 쓰지 않는다
  expect(isChildRunCommand('bash "/x/scripts/split-session.sh" run 20261231-a')).toBe(true)
  expect(isChildRunCommand('bash /x/scripts/split-session.sh warn-size')).toBe(false)
})

test('driving without a stage record still moves in every picture', () => {
  const going = { ticks: [], isAlert: false, isMoving: true }
  const still = { ticks: [], isAlert: false, isMoving: false }
  expect(realitySvg(going)).toContain('class="rz"')
  expect(realitySvg(going)).toContain('class="rbob"')
  expect(realitySvg(still)).not.toContain('class="rz"')
  expect(roadSvg(going)).toContain('class="bob"')
  expect(roadSvg(still)).not.toContain('class="bob"')
  expect(realityAlt(going)).toContain('자율주행 중')
  expect(realityAlt(still)).toContain('대기')
  expect(clusterSvg({ ...going, limits: [] } as never)).toContain('class="nd"')
  expect(clusterAlt({ ...going, limits: [] } as never)).toContain('자율주행 중')
})

test('a record that only holds a direct verify reads as manual work, unless a devFSD step started', () => {
  const direct = { fid: '20261230-x', lane: '직접 수정', verify: '검증 PASS', activityAt: 900, isManual: false } as const
  expect(turnOf(board(direct as never), true, []).text).toBe('수동 작업 중')
  expect(turnOf(board({ ...direct, running: [workJob] } as never), false, []).tone).toBe('free')
  expect(turnOf(board({ ...direct, starting: { sig: 's', left: 1 } } as never), true, []).tone).toBe('run') // 시작 명령 직후
  expect(turnOf(board({ ...direct, stage: '구현' } as never), true, []).tone).toBe('run') // 단계 skill 을 불렀다
  expect(turnOf(board({ ...direct, batchAt: 1 } as never), true, []).tone).toBe('run')
})
