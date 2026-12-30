// devFSD 백그라운드 작업 목록을 엔진의 실제 목록과 맞춘다 (20261211).
//   자료 수집(progress-pane.tsx)은 도구 호출과 종료 알림으로 `running` 을 채운다. 알림을 못 받은 작업(턴 끝에 끊긴 명령 · 앱 재시작 · 놓친 알림)은
//   영영 남고, Agent 호출 없이 도는 작업(SendMessage 재개 · Workflow · 서브에이전트가 띄운 명령)은 들어오지 않는다.
//   턴이 끝날 때마다 엔진이 Stop 훅에 넘기는 `background_tasks`(작업 등록부의 진행 중 항목)를 기준으로 삼아 둘을 바로잡는다.
import type { Job, JobKind } from '../types'

/** Stop 훅 입력의 한 항목 — 엔진의 BackgroundTaskSummary 중 쓰는 칸만. */
export type BgTask = { id: string; type: string; description?: string; agent_type?: string; command?: string }

/** 사용자가 할 일을 기다리기만 하는 명령인가 — 화면 댓글 대기(`screen-review.sh wait`). 알림(notify.sh)의 `user_wait` 와 같은 식이다. */
export function isUserWaitCommand(command: string | undefined): boolean {
  return /screen-review\.sh["']?\s+wait/.test(command ?? '')
}

/** 실제로 일하고 있는 백그라운드 작업 — 사용자를 기다리기만 하는 명령은 뺀다. */
export function workJobs(running: readonly Job[]): Job[] {
  return running.filter(j => j.isUserWait !== true)
}

/** 분리 자식 세션을 돌리는 명령인가 — 출력은 자기 기록 폴더에 쌓여 백그라운드 출력 파일은 내내 조용하다(실측 94분). */
export function isChildRunCommand(command: string | undefined): boolean {
  return /split-session\.sh["']?\s+run/.test(command ?? '')
}

/**
 * 이만큼 출력이 없으면 일하는 명령으로 세지 않는다 (30분). 하류 대화 274개의 백그라운드 명령 547건에서 스스로 끝난 442건 중
 * 433건이 이 안에 끝났고(20~30분에는 진짜 테스트·릴리즈 검사가 있었다), 켜 둔 서버는 16시간까지 남았다(20261231).
 */
export const QUIET_MS = 30 * 60_000

/** 출력 시각(`경로 → ms`)으로 조용한 명령에 표시한다. 출력 시각을 모르는 작업과 에이전트에는 붙이지 않는다. 바뀐 것이 없으면 같은 배열. */
export function markQuiet(running: readonly Job[], outputs: ReadonlyMap<string, number>, now: number): readonly Job[] {
  const isQuiet = (j: Job): boolean => {
    const at = j.outputPath === undefined ? undefined : outputs.get(j.outputPath)

    return j.kind === 'bash' && j.isChildRun !== true && at !== undefined && now - Math.max(at, j.startedAt) >= QUIET_MS
  }

  return running.some(j => isQuiet(j) !== (j.isQuiet === true)) ? running.map(j => ({ ...j, isQuiet: isQuiet(j) })) : running
}

/** 지금 일하고 있다고 볼 백그라운드 작업 — 사용자를 기다리는 명령과 오래 조용한 명령을 뺀다. */
export function activeJobs(running: readonly Job[]): Job[] {
  return workJobs(running).filter(j => j.isQuiet !== true)
}

// 실행 결과문에 엔진이 적는 작업 id — 백그라운드 명령 · 시간 초과로 옮겨진 명령 · 백그라운드 에이전트(실측 2.1.337).
const TASK_ID_RES: readonly RegExp[] = [
  /running in background with ID: ([\w-]+)/,
  /moved to the background \(ID: ([\w-]+)\)/,
  /agentId: ([\w-]+)/,
]

/** 실행 결과문의 작업 id — 없으면 undefined. */
export function taskIdOf(text: string | undefined): string | undefined {
  if (!text) return undefined
  for (const re of TASK_ID_RES) {
    const id = text.match(re)?.[1]
    if (id) return id
  }

  return undefined
}

/** 시간 초과로 백그라운드에 옮겨진 명령의 결과문인가 — `run_in_background` 없이도 백그라운드로 돈다. */
export function isMovedToBackground(text: string | undefined): boolean {
  return /moved to the background \(ID: /.test(text ?? '')
}

// 에이전트 쪽 작업 종류(엔진의 친근한 이름). 그 밖(shell · monitor · MCP 작업 …)은 명령으로 센다.
const AGENT_TYPES: readonly string[] = ['subagent', 'workflow', 'teammate', 'remote_agent', 'in_process_teammate']

export function kindOfTask(t: BgTask): JobKind {
  return AGENT_TYPES.includes(t.type) ? 'agent' : 'bash'
}

function syntheticJob(t: BgTask, now: number): Job {
  const kind = kindOfTask(t)

  return {
    id: `task:${t.id}`,
    taskId: t.id,
    kind,
    label: t.description?.trim() || t.id,
    detail: kind === 'agent' ? t.agent_type || t.type : '백그라운드',
    startedAt: now, // 실제 시작은 모른다 — 처음 안 때부터 센다
    ...(isUserWaitCommand(t.command) ? { isUserWait: true } : {}),
  }
}

/**
 * 엔진 목록 기준으로 고친 `running`. 바뀐 것이 없으면 같은 배열을 돌려준다(쓰기를 아낀다).
 *   - id 를 아는 작업: 엔진 목록에 있으면 남기고 없으면 뺀다.
 *   - id 를 모르는 작업: 종류별로, id 로 맞지 않은 엔진 항목 수만큼 최근 것부터 남긴다(끊긴 것은 대개 오래된 쪽이다).
 *   - 그래도 남는 엔진 항목은 지금 시각으로 새로 넣는다.
 */
export function reconcileJobs(running: readonly Job[], tasks: readonly BgTask[], now: number): readonly Job[] {
  const live = new Set(tasks.map(t => t.id))
  const tagged = running.filter(j => j.taskId !== undefined && live.has(j.taskId))
  const claimed = new Set(tagged.map(j => j.taskId))
  const free = tasks.filter(t => !claimed.has(t.id))
  const untagged: Job[] = []
  const extra: Job[] = []
  for (const kind of ['agent', 'bash'] as const) {
    const slots = free.filter(t => kindOfTask(t) === kind)
    const kept = running
      .filter(j => j.taskId === undefined && j.kind === kind)
      .sort((a, b) => b.startedAt - a.startedAt)
      .slice(0, slots.length)
    untagged.push(...kept)
    extra.push(...slots.slice(kept.length).map(t => syntheticJob(t, now)))
  }
  const keep = new Set([...tagged, ...untagged])
  const next = [...running.filter(j => keep.has(j)), ...extra]

  return next.length === running.length && extra.length === 0 ? running : next
}
