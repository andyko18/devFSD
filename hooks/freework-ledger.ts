// 자유작업 기록 — 계기판이 "수동 작업 중"(devFSD 밖)일 때 Claude 가 고친 파일을 요청 문장과 함께 남긴다 (20261217).
// 판정은 관제판 자료 수집(progress-pane.tsx)의 isManual 을 그대로 쓴다 — 계기판과 기록이 다르게 판정하지 않게.
// 기록·층 분류·비밀 가리기는 scripts/freework-ledger.sh record 한 곳이 한다. 여기서는 언제 부를지만 정한다.
import type { EngineInterface } from 'claude-code'

const RECORD_SCRIPT = '/scripts/freework-ledger.sh'

/** 이 세션에서 사람이 마지막으로 보낸 일반 요청 — 알림·명령·압축 요약은 progress-pane 이 걸러서 넘긴다. */
let lastRequest = ''

export function noteRequest(text: string): void {
  const line = text.trim()
  if (line !== '') lastRequest = line
}

export function lastRequestText(): string {
  return lastRequest
}

/** 편집 도구 입력에서 고친 파일 경로. 없으면 undefined. */
export function editedPath(input: Record<string, unknown>): string | undefined {
  const path = input.file_path ?? input.notebook_path

  return typeof path === 'string' && path !== '' ? path : undefined
}

/** 기록할 폴더 — `.specops/` 가 있는 cwd, 없으면 그 worktree 의 프로젝트 폴더. 관할 밖이면 undefined. */
async function ledgerDir($: EngineInterface, dirs: readonly string[]): Promise<string | undefined> {
  for (const dir of dirs) {
    try {
      if (await $.fs.exists(`${dir}/.specops`)) return dir
    } catch {
      // 판정 불가 — 다음 후보
    }
  }

  return undefined
}

/** 수동 작업 중 편집 1건을 기록한다. 실패해도 편집에는 영향이 없다(호출자가 기다리지 않는다). */
export async function recordFreework(
  $: EngineInterface,
  dirs: readonly string[],
  file: string,
  fid: string | undefined,
): Promise<void> {
  const dir = await ledgerDir($, dirs)
  if (dir === undefined) return
  const stdin = JSON.stringify({ file, request: lastRequest, fid: fid ?? '' })
  await $.process.run(['bash', `${$.plugin.root}${RECORD_SCRIPT}`, 'record'], { cwd: dir, stdin, timeoutMs: 5_000 })
}
