import { expect, test as engineTest } from 'claude-code/testing'

import type { Board } from '../types'

import { stopsOf, turnOf } from './gauge'

// 세션은 본 폴더에서 열고 셸만 worktree 로 옮겨 일하는 세션 (20261231). 하류 화면: 리뷰 에이전트가 도는데 본 폴더의 끝난 작업이 `완료` 로 보였다.

type On = Parameters<Parameters<typeof engineTest>[1]>[1]
type Dollar = Parameters<Parameters<typeof engineTest>[1]>[0]

const MAIN = '/repo'
const WT = '/repo/.claude/worktrees/wt'
const SIBLING = '/repo-side'
const OTHER = '/else'
const NOW = Date.parse('2026-11-05T09:00:00')

const record = (fid: string, ...lines: string[]) => [`<!-- active-fid: ${fid} -->`, '', `## ${fid}`, ...lines.map(l => `- 2026-11-05 ${l}`), ''].join('\n')
const DONE = record('20261105-old', '07:59 /lifecycle DONE (x)', '07:59 /verify PASS (x)', '07:09 /basic 시작 (x)')
const REVIEW = record('20261105-new', '08:47 /review 진행 (x)', '08:47 /implement 완료 (x)', '08:35 /approve 완료 (x)', '08:30 /basic 시작 (x)')
const START_LINE = 'bash /p/scripts/basic-path.sh review 20261105-new'

const drain = async () => { for (let i = 0; i < 800; i++) await Promise.resolve() }

/**
 * 셸 폴더는 엔진처럼 **한 박자 늦게** 보인다 — 명령 안에서 옮긴 폴더는 그 명령의 처리기가 끝난 뒤의 이벤트부터 `$.session.cwd()` 에 나온다(실측 2.1.358).
 */
const world = async ($: Dollar, on: On, files: Record<string, string>) => {
  const w = { files: new Map(Object.entries(files)), shell: MAIN, next: undefined as string | undefined, board: undefined as Board | undefined }
  const repoOf = (dir: string) => (dir.startsWith(OTHER) ? OTHER : MAIN)
  on('session.root', () => ({ value: MAIN }))
  on('session.cwd', () => ({ value: w.shell }))
  on('clock.now', () => ({ value: NOW }))
  on('clock.every', () => ({ value: { cancel: () => {} } }))
  on('fs.read', (_, e) => {
    const dir = e.path.replace(/\/\.specops\/session-progress\.md$/, '')
    const text = dir === e.path ? undefined : w.files.get(dir)
    if (text === undefined) throw new Error('ENOENT')

    return { value: text }
  })
  on('fs.exists', (_, e) => {
    const [, dir, leaf] = e.path.match(/^(.*)\/(\.specops|\.git)$/) ?? []

    return { value: dir !== undefined && (leaf === '.git' ? [MAIN, WT, SIBLING, OTHER].includes(dir) && (dir === MAIN || w.files.has(dir)) : w.files.has(dir)) }
  })
  on('process.run', (_, e) => {
    const argv = (e as unknown as { argv: string[] }).argv
    const stdout = argv.includes('--git-common-dir') ? `${repoOf(argv[2] ?? '')}/.git` : ''

    return { value: { exitCode: 0, stdout, stderr: '' } }
  })
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('ui.status', () => ({ value: undefined }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', (_, e) => ({ text: e.answer }) as never)
  on('session.append', (_, e, next) => next(e))
  on('classic.Stop', () => ({ value: {} }) as never)
  on('tool.call', (_, e) => {
    const call = e as { tool: string; command?: string; tool_use_id: string }
    w.next = call.command?.match(/^cd (\S+)/)?.[1]

    return { result: {}, text: call.tool === 'Agent' ? `Async agent launched successfully\nagentId: ${call.tool_use_id}` : 'ok' }
  })
  on('state.set', { plugin: 'devfsd' }, async (_, e, next) => {
    const done = await next(e)
    const v = e.value as { shape?: string; value?: unknown }
    if (done.value.isSet && e.key === 'board') w.board = (v.shape !== undefined && 'value' in v ? v.value : v) as Board

    return done
  })
  await $.session.start({ cwd: MAIN, surface: 'desktop', isInteractive: true })
  await drain()

  return w
}

type World = Awaited<ReturnType<typeof world>>

const settle = async (w: World) => {
  await drain()
  if (w.next !== undefined) w.shell = w.next
  w.next = undefined
}

const bash = async ($: Dollar, w: World, id: string, command: string) => {
  await $.tool.call({ tool: 'Bash', tool_use_id: id, command, description: id } as never)
  await settle(w)
}

const agent = async ($: Dollar, w: World, id: string) => {
  await $.tool.call({ tool: 'Agent', tool_use_id: id, description: '코드 리뷰', prompt: 'x', subagent_type: 'devfsd:code-reviewer-ko', run_in_background: true } as never)
  await settle(w)
}

const says = async ($: Dollar, turnId: string, text: string, door = 'prompt') => {
  await $.turn.start({ text, turnId })
  await $.session.append({ door, origin: { kind: 'unclassified' }, uuid: turnId, message: { type: 'user', content: [{ type: 'text', text }] } } as never)
  await drain()
}

const ends = async ($: Dollar, turnId: string, tasks: unknown[] = []) => {
  await $.classic.Stop({ session_id: 's1', transcript_path: '/t.jsonl', cwd: MAIN, hook_event_name: 'Stop', stop_hook_active: false, background_tasks: tasks } as never)
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId, reason: 'answer' })
  await drain()
}

const task = (id: string) => ({ id, type: 'subagent', status: 'running', description: '코드 리뷰', agent_type: 'devfsd:code-reviewer-ko' })
const now = (w: World) => ({ fid: w.board?.fid, dir: w.board?.dir, says: turnOf(w.board ?? { running: [], recent: [] }, false, stopsOf(w.board?.stages)).text })

engineTest('the screens follow the shell into the worktree that holds the newer record, and stay when it steps back', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE })
  expect(now(w).fid).toBe('20261105-old')
  await says($, 'W1', '진행해')
  w.files.set(WT, REVIEW)
  await bash($, w, 'b1', `cd ${WT} && ${START_LINE}`)
  await agent($, w, 'a1')
  await agent($, w, 'a2')
  await ends($, 'W1', [task('a1'), task('a2')])
  await $.session.append({ door: 'delivery', origin: { kind: 'task-notification' }, uuid: 'n1', message: { type: 'user', content: [{ type: 'text', text: '<task-notification><tool-use-id>a1</tool-use-id><status>completed</status></task-notification>' }] } } as never)
  await drain()
  expect(now(w)).toEqual({ fid: '20261105-new', dir: WT, says: '자율주행 중' }) // 하류 화면의 그 순간 — 종전: 완료 · 백그라운드 1건
  expect(w.board?.running.length).toBe(1)

  await says($, 'W2', '계속')
  await bash($, w, 'b2', `cd ${MAIN} && git log -1`)
  await bash($, w, 'b3', `cd ${MAIN} && bash /p/scripts/basic-path.sh review 20261105-new`)
  await ends($, 'W2')
  expect(now(w)).toEqual({ fid: '20261105-new', dir: WT, says: '답변 대기' })
})

engineTest('a move made by the last command of the turn is seen at the turn end, before the next words are read', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE })
  await says($, 'W1', '진행해')
  w.files.set(WT, REVIEW)
  await bash($, w, 'b1', `cd ${WT} && ${START_LINE}`)
  await ends($, 'W1')
  expect(now(w)).toEqual({ fid: '20261105-new', dir: WT, says: '답변 대기' })
  await says($, 'W2', '응')
  expect(w.board?.isManual).toBe(false)
})

engineTest('looking into another worktree without devFSD work there does not move the screens', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE, [WT]: REVIEW })
  await says($, 'W1', '저쪽은 어때?')
  await bash($, w, 'b1', `cd ${WT} && git status`)
  await bash($, w, 'b2', 'git log -1')
  await ends($, 'W1')
  expect(now(w)).toEqual({ fid: '20261105-old', dir: undefined, says: '완료' })
})

engineTest('a worktree whose record is not newer (a tracked copy) and another repository are not followed', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE, [WT]: DONE, [OTHER]: REVIEW })
  await says($, 'W1', '진행해')
  await bash($, w, 'b1', `cd ${WT} && ${START_LINE}`)
  await bash($, w, 'b2', `cd ${OTHER} && ${START_LINE}`)
  await bash($, w, 'b3', 'pwd')
  await ends($, 'W1')
  expect(now(w).dir).toBeUndefined()
  expect(now(w).fid).toBe('20261105-old')
})

engineTest('a worktree outside the project folder is followed by its repository, a subfolder resolves to its top, and removal returns home', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE })
  await says($, 'W1', '진행해')
  w.files.set(SIBLING, REVIEW)
  await bash($, w, 'b1', `cd ${SIBLING}/frontend && ${START_LINE}`)
  await ends($, 'W1')
  expect(now(w)).toEqual({ fid: '20261105-new', dir: SIBLING, says: '답변 대기' })

  w.files.delete(SIBLING)
  w.shell = MAIN
  await says($, 'W2', '지웠어')
  await bash($, w, 'b2', 'git worktree list')
  await ends($, 'W2')
  expect(now(w).dir).toBeUndefined()
  expect(now(w).fid).toBe('20261105-old')
})

engineTest('new work recorded back in the main folder brings the screens back', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE })
  await says($, 'W1', '진행해')
  w.files.set(SIBLING, REVIEW)
  await bash($, w, 'b1', `cd ${SIBLING} && ${START_LINE}`)
  await ends($, 'W1')
  w.files.set(MAIN, record('20261105-third', '08:55 /basic 시작 (x)'))
  await says($, 'W2', '다음 일')
  await bash($, w, 'b2', `cd ${MAIN} && bash /p/scripts/basic-path.sh start 20261105-third x`)
  await ends($, 'W2')
  expect(now(w).fid).toBe('20261105-third')
  expect(now(w).dir).toBeUndefined()
})

engineTest('an answer typed after a start stays devFSD work when the shell moves before the first record', async ($, on) => {
  const old = record('20261105-mid', '08:10 /lifecycle DONE (x)', '08:00 /basic 시작 (x)')
  const w = await world($, on, { [MAIN]: DONE, [WT]: old })
  await says($, 'W1', `<command-name>/${['devfsd', 'start'].join(':')}</command-name>`, 'command')
  await bash($, w, 'b1', `cd ${WT} && ls`)
  await ends($, 'W1')
  expect(now(w).dir).toBe(WT)
  await says($, 'W2', '두 번째 안으로')
  expect(w.board?.isManual).toBe(false)
})

engineTest('reloading the module keeps the followed worktree', async ($, on) => {
  const w = await world($, on, { [MAIN]: DONE })
  await says($, 'W1', '진행해')
  w.files.set(WT, REVIEW)
  await bash($, w, 'b1', `cd ${WT} && ${START_LINE}`)
  await ends($, 'W1')
  w.shell = MAIN
  await $.session.start({ cwd: MAIN, surface: 'desktop', isInteractive: true })
  await drain()
  await bash($, w, 'b2', 'git log -1')
  expect(now(w).fid).toBe('20261105-new')
})
