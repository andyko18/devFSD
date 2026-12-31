// devFSD 상태 계약 — 관제판과 자료 수집(진행 기록)을 한 플러그인 상태 'devfsd' 아래에 둔다.
// Flightdeck types: Copyright (c) 2026 Stephen Casella — MIT License. See NOTICE.

// ---- 관제판 ----
export type Moment = 'before a plan' | 'error repeats' | 'before done'

export type Bucket = 'file' | 'shell' | 'other'

/** rule: settings allowed it. ask: put to the decider, outcome pending. cleared: asked, then ran. deny: refused. */
export type Verdict = 'rule' | 'ask' | 'cleared' | 'deny'

export type Main = {
  model: string
  effort: string
  mode: string
  steps: number
  isRunning: boolean
  /** devFSD: 세션이 시작할 때 알려 준 모델 — 첫 요청 전 표시용. `model` 이 채워지면 쓰지 않는다. 옛 상태에는 없다. */
  startModel?: string
  /** The main loop's last answered request: time to its first piece of response. Null until one is
   *  measured, absent in older state; a `tokPerS` kept by 0.5.0 and earlier is ignored. */
  speed?: { ttftMs: number } | null
}

export type Usage = {
  pct: number | null
  tokens: number | null
  window: number
  /** The compaction window (`autoCompactWindow`, or the host's own) the host measures context against, when auto-compaction
   *  is on and the window is smaller than the model's; null when none is set or none could be read. */
  compactWindow: number | null
  /** The model window `compactWindow` was read for, so a model switch reads it again; 0 = not read yet. */
  compactFor: number
  /** Reads for this model window that came back with no breakdown or failed; it stops asking at 3. */
  compactMisses: number
  costUsd: number | null
  /** `resetsAt`: when the window resets, in ms since the epoch; null when the API gave no time,
   *  absent in state saved before it was kept. */
  limits: { kind: string; pct: number; resetsAt?: number | null }[]
  compactions: number
  lastCompactAt: number | null
  /** `compactions` counts main-loop requests that found the context emptied (afterFillRead), not
   *  session.compact calls, which Claude Code's built-in guard keeps from user plugins. */
  isCompactEstimate: boolean
  /** session.compact has reached Flightdeck: from then on the count is that hook's alone. */
  isCompactHooked: boolean
  /** A main-loop response has come back since the context last started over (a new session, a /clear,
   *  a compaction), so `$.session.usage()` reports a fill until the next compaction. */
  hasFill: boolean
}

export type Consult = { id: string; at: number; endAt: number | null; moment: Moment; via: string }

export type Architect = { consults: Consult[]; ids: string[]; seen: string[]; lastAdvice: string }

export type Check = {
  id: string
  tool: string
  bucket: Bucket
  verdict: Verdict
  inSubagent: boolean
  detail: string
  at: number
}

export type Tally = { rule: number; ask: number; cleared: number; deny: number }

export type Gate = { recent: Check[]; totals: Record<Bucket, Tally> }

export type ToolNote = { tool: string; text: string; isError: boolean }

export type AgentCard = {
  id: string
  type: string
  model: string
  description: string
  status: string
  spawnedAt: number
  endedAt: number | null
  /** The agent's context now: input + cache read + cache write of its latest step. */
  ctx: number
  /** Output tokens summed over its steps. */
  out: number
  steps: number
  lastStop: string | null
  tools: ToolNote[]
  answer: string
}

/** A model loop whose id matches no card: a workflow agent, a compaction or a memory fork. */
export type Loop = { id: string; steps: number; firstAt: number; lastAt: number; isDone: boolean }

export type LogLine = {
  at: number
  who: string
  text: string
  agentId: string | null
  kind: 'info' | 'error' | 'consult' | 'done'
}

export type Turn = {
  edits: number
  errorStreak: number
  errors: number
  isReviewing: boolean
  startedAt: number
  costAtStart: number | null
}

export type Receipt = {
  durationMs: number
  agents: number
  edits: number
  errors: number
  costDelta: number | null
  reason: string
}

export type Layout = 'auto' | 'compact' | 'wide' | 'mini'

export type View = { expanded: string | null; gateOpen: Bucket | null; layout: Layout | null; /** devFSD: 미리보기 중인 명령(`/devfsd demo`) — 실제 진행 대신 그 명령의 예시 구성을 그린다. */ demo?: CmdBoard['kind'] | null }

export type Roster = { architectTypes: string[] }

// ---- devFSD 자료 수집 (진행 기록) ----
export type JobKind = 'agent' | 'bash'

export type Job = {
  id: string
  kind: JobKind
  label: string
  detail: string
  startedAt: number
  endedAt?: number
  isFailed?: boolean
  outputPath?: string // 백그라운드 출력 파일 — 수정 시각이 활동 신호
  taskId?: string // 엔진 작업 id(실행 결과문의 `ID:`·`agentId:`) — 턴 끝 작업 목록(Stop background_tasks)과 맞출 때 쓴다
  isUserWait?: boolean // 사용자가 할 일을 기다리기만 하는 명령(화면 댓글 대기) — 일하는 중으로 세지 않는다
  isChildRun?: boolean // 분리 자식 세션을 돌리는 명령 — 출력 파일이 조용해도 일하는 중이다
  isQuiet?: boolean // 오래(30분) 출력이 없는 명령(켜 둔 서버 등) — 5초 틱이 켜고 끈다. 이것만 남으면 일하는 중으로 세지 않는다
}

export type StageMark = {
  key: string
  label: string
  mark: '✓' | '–' | '✗' | '●' | '○' | '!'
  isCurrent?: boolean
  /** devFSD: 풀 경로에서 이 명세·명확화 뒤에 `/approve 완료` 가 남았다 — 계기판의 승인 점은 지난 것이다. */
  isApproved?: boolean
}

/** devFSD: 명령별 관제판 — scripts/_internal/board-mode.sh 의 출력을 옮긴 것(관제판은 이것이 있을 때만 명령별로 그린다). */
export type CmdSeg = { text: string; tone?: 'k' | 'd' | 'g' | 'w' | 'b' }
export type CmdStep = { label: string; mark: 'done' | 'cur' | 'todo' | 'skip' | 'fail' | 'warn' }
export type CmdFr = { mark: 'done' | 'cur' | 'todo' | 'hold' | 'block'; id: string; text: string; note: string }
export type CmdBoard = {
  kind: 'init' | 'foundation' | 'batch' | 'start' | 'maintain' | 'quick'
  title: string
  /** 명령 흐름 — 비어 있으면 이 작업(FID)의 단계 막대를 흐름으로 쓴다. */
  steps: CmdStep[]
  frs: CmdFr[]
  rows: { left: CmdSeg[]; right: CmdSeg[] }[]
  /** 지금 단계가 시작된 시각(ms) — 초기화만 싣는다. */
  since?: number
}

export type CiCheck = { name: string; bucket: 'pass' | 'pending' | 'fail' | 'skipping' | 'cancel' }

export type Board = {
  running: Job[]
  recent: Job[]
  stage?: string
  fid?: string
  stages?: StageMark[]
  verify?: string
  /** 경로 이름 — `기본 경로` · `기본 경로+`(분석·계획이 켜짐) · `일괄 n/m`. 풀 경로는 싣지 않는다. */
  lane?: string
  /** devFSD: 현재 브랜치 PR 의 CI 잡 — ciWatch 를 켠 세션만 채운다. */
  ci?: CiCheck[]
  /** devFSD: 어느 명령이 도는가에 맞춘 구성 — 판정할 수 없으면 없다(종전 표시). */
  cmd?: CmdBoard
  activityAt?: number // 마지막 활동 시각(ms) — 훅 이벤트·출력 파일 중 늦은 쪽
  working?: boolean // 메인 턴이 열려 있는 동안 true (시계가 계속 돌게)
  /** devFSD: 메인 턴이 API 오류로 끝났다 — limit 은 사용 한도, error 는 그 밖. 다음 메인 턴이 열리면 지운다. */
  halt?: 'limit' | 'error'
  /** devFSD: 세션을 열 때 이미 오래돼 있던 활성 작업의 기록 서명 — 서명이 그대로면 지난 작업이다. 빈 문자열은 "지금 작업". */
  baseline?: string
  /** devFSD: 이 세션이 처음 읽은 활성 작업의 기록 서명(`-` 는 그때 작업 없음). 빈 문자열은 "이 세션이 devFSD 작업을 했다", undefined 는 아직 못 잡음. */
  opened?: string
  /** devFSD: 이 세션은 아직 devFSD 작업을 하지 않았다(기록이 바뀌었어도 같은 폴더의 다른 세션이 남긴 것) — 계기판은 자율주행·내 차례로 말하지 않는다. */
  isUntouched?: boolean
  /**
   * devFSD: 작업을 시작했을 때의 흐름 서명(`sig`) — 지금 서명이 같으면 아직 첫 기록 전이라, 글로 한 답변도 그 작업에 하는 말이다.
   * 그렇게 읽어 줄 답변은 `left` 번까지다 — 시작만 하고 그만둔 세션이 계속 자율주행으로 보이지 않게 한다.
   */
  starting?: { sig: string; left: number }
  /** devFSD: 기본 경로의 계획 기록 아래에서 코드를 고치기 시작한 작업(FID) — 두 화면이 그 작업을 구현 단계로 보인다. */
  codingFid?: string
  /**
   * devFSD: 이번 대화 턴이 어느 쪽인가 — true 는 사용자가 새로 일을 시켰고 devFSD skill 을 아직 부르지 않았다(수동 작업),
   * false 는 devFSD skill 을 불렀거나 멈춰 있던 devFSD 작업을 이어 간다(자율주행). 없으면 종전 판정(작업 기록만 본다).
   */
  isManual?: boolean
  /**
   * devFSD: 이 세션이 일괄(/start-all)을 돌린다 — 명령을 받은 시각(ms), `ACTIVE` 표시를 본 뒤로는 0. 일괄이 끝나면 없다.
   * 켜져 있는 동안의 말은 그 일괄을 이어 가는 말이다(hooks/batch-flow.ts).
   */
  batchAt?: number
  /** devFSD: 진행 기록을 읽는 작업 트리 — 세션을 연 폴더와 다를 때만 있다(hooks/work-dir.ts). */
  dir?: string
  /** devFSD: 이 세션에서 움직이지 않은 지난 작업 — fid 만 남기고 단계·검증·경로는 싣지 않는다. */
  isPast?: boolean
  /** 마지막 단계 기록 뒤에 커밋됐고 검증·끝맺음이 없다(또는 닫기만 남기고 커밋됐다) — 흐름을 벗어난 작업이다. */
  isStalled?: boolean
  /**
   * devFSD: 멈춰 있던 작업을 두고 다른 일을 했다 — "이어 가는 말"로 읽은 턴이 단계는 그대로 둔 채 코드만 고쳤다(hooks/talk-resume.ts).
   * 켜져 있는 동안의 일반 요청은 수동 작업이다. devFSD 명령·단계 skill·기본 경로 스크립트가 끈다.
   */
  isAside?: boolean
  /**
   * devFSD: 이 턴의 첫 사람 요청을 이미 판정했다 — 턴이 끝나면 꺼진다. 엔진은 턴을 연 뒤에 첫 줄을 붙이므로(`working` 이 이미 true)
   * 이 표시가 없으면 새 요청과 도는 중에 끼어든 말을 가를 수 없다.
   */
  isPrompted?: boolean
}

/** devFSD 계기판(입력창 위 띠) — 관할 저장소에서만 뜨고, 숨김은 세션마다 풀린다. */
/** `mode`: 전기차(리얼리티 장면 · 기본) 또는 내연기관(둥근 계기). 옛 상태에는 없다 — 없으면 전기차. 세션을 넘겨 `$.store` 에도 둔다. */
export type GaugeMode = 'ev' | 'ice'
/** `scene`: 전기차 장면의 배경 — `auto`(날마다 바뀜 · 기본) 또는 고정 장면. 옛 상태에는 없다 — 없으면 `auto`. 세션을 넘겨 `$.store` 에도 둔다. */
export type GaugeScene = 'auto' | 'coast' | 'forest' | 'field' | 'desert'
export type GaugeView = { isGoverned: boolean; isHidden: boolean; mode?: GaugeMode; scene?: GaugeScene }

declare module 'claude-code' {
  interface PluginState {
    'devfsd': {
      meta: { schemaVersion: number }
      main: Main
      usage: Usage
      architect: Architect
      gate: Gate
      agents: AgentCard[]
      loops: Loop[]
      log: LogLine[]
      turn: Turn
      receipt: Receipt | null
      view: View
      roster: Roster
      board: Shaped<Board>
      now: Shaped<number>
      gauge: Shaped<GaugeView>
    }
  }
}
