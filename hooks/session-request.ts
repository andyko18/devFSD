// 이 세션이 지금 devFSD 일을 하는가를 가르는 입력 판독 — 순수 함수뿐이다(progress-pane.tsx 가 부른다).
//   user 역할의 행이 모두 사람의 요청은 아니다. 슬래시 명령 하나가 명령 행(`command`)과 명령 본문(`note`)을,
//   Skill 호출이 skill 본문(`tool-message`)을 user 행으로 붙인다(Claude Code 2.1.317 실측). 이것까지 새 요청으로 읽어
//   devFSD 가 도는 내내 계기판이 `수동 작업 중` 이었다(관제판은 진행 기록만 봐서 멀쩡했다).

/** 일을 시작하는 devFSD 명령 — 조회·보조 명령(status·doctor·log 등)은 넣지 않는다. */
const WORK_COMMANDS: readonly string[] = ['start', 'maintain', 'basic', 'quick-fix', 'start-all', 'start-all-auto', 'start-foundation', 'init-project', 'promote']

// 기본 경로는 skill 을 부르지 않고 이 스크립트로만 나아간다. `route` 는 갈래를 묻기만 해서 뺀다.
const PATH_SCRIPT_RE = /\/basic-path\.sh["']?\s+(start|approve|plan|review|seal|done|promote)\b/

/**
 * 붙은 행이 사람의 요청이면 그 갈래 — `devfsd` 일을 시작하는 명령 · `other` 그 밖의 말과 명령.
 * 사람의 요청이 아닌 행(본문·도구 결과·알림)과 명령 이름이 없는 명령 행은 undefined(판정을 바꾸지 않는다).
 */
export function requestOf(door: string, text: string): 'devfsd' | 'other' | undefined {
  if (door === 'prompt') return text.trim() === '' ? undefined : 'other'
  if (door !== 'command') return undefined
  const name = text.match(/<command-name>\/([^<\s]+)<\/command-name>/)?.[1]
  if (name === undefined) return undefined
  const work = name.match(/^(?:devfsd|specops-ko):(.+)$/)?.[1]

  return work !== undefined && WORK_COMMANDS.includes(work) ? 'devfsd' : 'other'
}

/** 이 셸 명령이 devFSD 작업을 한 걸음 옮기는가. */
export function isLifecycleCommand(command: string): boolean {
  return PATH_SCRIPT_RE.test(command)
}
