// 이 세션이 지금 devFSD 일을 하는가를 가르는 입력 판독 — 순수 함수뿐이다(progress-pane.tsx 가 부른다).
//   user 역할의 행이 모두 사람의 요청은 아니다. 슬래시 명령 하나가 명령 행(`command`)과 명령 본문(`note`)을,
//   Skill 호출이 skill 본문(`tool-message`)을 user 행으로 붙인다(Claude Code 2.1.317 실측). 이것까지 새 요청으로 읽어
//   devFSD 가 도는 내내 계기판이 `수동 작업 중` 이었다(관제판은 진행 기록만 봐서 멀쩡했다).

/** 일을 시작하는 devFSD 명령 — 조회·보조 명령(status·doctor·log 등)은 넣지 않는다. */
const WORK_COMMANDS: readonly string[] = ['start', 'maintain', 'basic', 'quick-fix', 'start-all', 'start-all-auto', 'start-foundation', 'init-project', 'promote']

// 기본 경로는 skill 을 부르지 않고 이 스크립트로만 나아간다. `route` 는 갈래를 묻기만 해서 뺀다.
const PATH_SCRIPT_RE = /\/basic-path\.sh["']?\s+(start|approve|plan|review|seal|done|promote)\b/

// 풀 경로는 압축·재시작 뒤 skill 을 다시 부르지 않고 이 스크립트들로 단계를 남긴다 — 이 세션이 그 작업을 하고 있다는 가장 확실한 신호다(20261224).
//   검증·자유작업 기록은 직접 고친 뒤에도 남기므로 신호로 치지 않는다. 스크립트를 읽거나 찾는 명령(`cat`·`grep`·`git diff`)과 가르려고
//   `bash <경로>` 로 실행하고 첫 인자가 작업 ID(또는 변수)인 꼴만 본다.
const RECORD_SCRIPT_RE =
  /\bbash\s+[^;|&\n]*?\/(?:record-task-done\.sh["']?\s+["']?(?:\$|\d{8}-)|split-session\.sh["']?\s+run\b|session-progress-append\.sh["']?\s+["']?(?:\$|\d{8}-)\S*\s+["']?\/(?!verify\b|freework\b)[a-z])/

// 요구를 물은 뒤에야 첫 기록이 남는 명령 — 그 사이의 글 답변은 그 작업에 하는 말이다. 초기화·일괄·몇 줄 수정은 자기 표시가 따로 있다.
const ASKING_COMMANDS: readonly string[] = ['start', 'maintain', 'basic', 'start-foundation', 'promote']
const ASKING_SKILLS: readonly string[] = ['specifying-ko', 'analyzing-ko']

// 화면·설정만 바꾸는 내장 명령 — 일을 시키는 말이 아니다.
const UI_COMMANDS: readonly string[] = [
  'reload-plugins', 'model', 'effort', 'fast', 'config', 'permissions', 'context', 'cost', 'usage', 'status', 'compact', 'clear', 'help', 'theme',
  'mcp', 'hooks', 'plugin', 'memory', 'rename', 'resume', 'login', 'logout', 'statusline', 'vim', 'export', 'color', 'output-style', 'add-dir',
  'agents', 'tasks', 'release-notes', 'devfsd', 'devfsd-gauge',
]

const BATCH_COMMANDS: readonly string[] = ['start-all', 'start-all-auto']

// 앱·엔진이 사람 자리에 넣는 글 — 앞에 붙은 안내, 옆 세션 결과, PR 의 CI 알림, 사람이 `!` 로 직접 돌린 셸 명령과 출력, 앱을 껐다 켠 뒤의
//   이어 가기 문구(하류 실측 20261222·24).
const HARNESS_BLOCK_RE = /<(system-reminder|side-sessions-event|ci-monitor-event|bash-input|bash-stdout|bash-stderr)(?:\s[^>]*)?>[\s\S]*?<\/\1>/g
const APP_CONTINUE_RE = /^The app was quit while you were working\. Please continue from where you left off\.$/

// scripts/split-session.sh 가 자식 세션에 주는 지시의 첫머리 — 그 작업을 이어 가라는 devFSD 의 말이다.
const SPLIT_CHILD_RE = /^\[분리 자식 세션(?: 재개)? — FID /

/** 사람이 쓴 부분만 — 앱·엔진이 넣은 글뿐이면 빈 문자열. */
export function personText(text: string): string {
  const own = text.replace(HARNESS_BLOCK_RE, '').trim()

  return APP_CONTINUE_RE.test(own) ? '' : own
}

/** 일을 시작하는 devFSD 명령 이름인가(접두 없이). */
export function isWorkCommand(name: string): boolean {
  return WORK_COMMANDS.includes(name)
}

/** 명령 행의 devFSD 명령 이름(접두 없이). devFSD 명령이 아니면 undefined. */
function workCommandOf(text: string): string | undefined {
  return text.match(/<command-name>\/(?:devfsd|specops-ko):([^<\s]+)<\/command-name>/)?.[1]
}

/** 일괄을 시작하거나 다시 들어가는 명령 행인가. */
export function isBatchRequest(door: string, text: string): boolean {
  const work = door === 'command' ? workCommandOf(text) : undefined

  return work !== undefined && BATCH_COMMANDS.includes(work)
}

/**
 * 붙은 행이 사람의 요청이면 그 갈래 — `devfsd` 일을 시작하는 명령 · `other` 그 밖의 말과 명령.
 * 사람의 요청이 아닌 행(본문·도구 결과·알림)과 명령 이름이 없는 명령 행은 undefined(판정을 바꾸지 않는다).
 */
export function requestOf(door: string, text: string): 'devfsd' | 'other' | undefined {
  if (door === 'prompt') {
    const own = personText(text)
    if (own === '') return undefined

    return SPLIT_CHILD_RE.test(own) ? 'devfsd' : 'other'
  }
  if (door !== 'command') return undefined
  const name = text.match(/<command-name>\/([^<\s]+)<\/command-name>/)?.[1]
  if (name === undefined || UI_COMMANDS.includes(name)) return undefined
  const work = workCommandOf(text)

  return work !== undefined && WORK_COMMANDS.includes(work) ? 'devfsd' : 'other'
}

/** 이 셸 명령이 devFSD 작업을 한 걸음 옮기는가. */
export function isLifecycleCommand(command: string): boolean {
  const line = command.replace(/\\\n/g, ' ')

  return PATH_SCRIPT_RE.test(line) || RECORD_SCRIPT_RE.test(line)
}

/** 첫 기록 전에 사용자에게 묻는 명령 행인가. */
export function isAskingRequest(door: string, text: string): boolean {
  const work = door === 'command' ? workCommandOf(text) : undefined

  return work !== undefined && ASKING_COMMANDS.includes(work)
}

/** 첫 기록 전에 사용자에게 묻는 skill 인가(자연어 진입은 명령 행 없이 이것부터 부른다). */
export function isAskingSkill(skill: string): boolean {
  const name = skill.match(/^(?:devfsd|specops-ko):(.+)$/)?.[1]

  return name !== undefined && (ASKING_SKILLS.includes(name) || ASKING_COMMANDS.includes(name))
}
