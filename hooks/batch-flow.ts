// 이 세션이 일괄(/start-all)을 돌리고 있는가 (20261222).
//   일괄은 FR 명세를 에이전트로 만들어 주 세션이 devFSD skill 을 부르지 않고, 첫 FR 이 기록되기 전에는 활성 작업이 앞서 끝난 작업이다.
//   그 사이에 온 말("진행중?")이 새 수동 요청으로 읽혀, 관제판은 `/start-all` 인데 계기판은 `수동 작업 중` 이고
//   작업자가 쓴 문서가 자유작업으로 기록됐다(하류 실측).
// 진행 여부의 근거는 `.specops/batch-*/ACTIVE` 하나다(commands/start-all.md — PR 게이트와 같은 표시). 어느 세션 것인지는 적혀 있지 않아
//   이 세션이 일괄 명령을 받았거나 그 큐를 움직였을 때만 `Board.batchAt` 을 켠다 — 같은 폴더의 다른 세션을 자율주행으로 만들지 않는다.
import type { EngineInterface } from 'claude-code'

/** 명령을 받은 뒤 `ACTIVE` 가 생기기까지(사전 점검·되묻기) 기다려 주는 시간. */
export const BATCH_GRACE_MS = 10 * 60_000

/** `ACTIVE` 를 본 뒤의 `batchAt` 값 — 이때부터는 표시 파일만 따른다. */
export const BATCH_SEEN = 0

// 큐를 만들거나 옮기는 스크립트를 일괄 폴더에 대고 돌렸다. 내용을 읽기만 하는 명령(cat·grep)은 해당하지 않는다.
const BATCH_SCRIPT_RE = /\bbash\s[^;&|\n]*\/(?:init-batch-queue|queue-set-status|batch-phase1-mode)\.sh["']?\s[^;&|\n]*\.specops\//
const BATCH_DOC_RE = /(?:^|\/)\.specops\/batch-[^/]+\/[^/]+\.md$/

export function isBatchCommand(command: string): boolean {
  return BATCH_SCRIPT_RE.test(command)
}

export function isBatchDoc(file: string): boolean {
  return BATCH_DOC_RE.test(file)
}

/** 진행 중인 일괄 묶음이 있는가 — 읽지 못한 폴더는 없는 것으로 본다. */
export async function hasActiveBatch($: EngineInterface, dirs: readonly string[]): Promise<boolean> {
  for (const dir of new Set(dirs)) {
    try {
      const entries = await $.fs.list(`${dir}/.specops`)
      for (const one of entries) {
        if (one.kind === 'dir' && one.name.startsWith('batch-') && (await $.fs.exists(`${dir}/.specops/${one.name}/ACTIVE`))) return true
      }
    } catch {
      // 판정 불가 — 다음 후보
    }
  }

  return false
}

/** 지금의 `batchAt` — 표시 파일이 있으면 BATCH_SEEN, 명령 직후의 유예 안이면 그대로, 그 밖은 끝난 일괄이라 비운다. */
export function batchAtNow(batchAt: number | undefined, isActive: boolean, now: number): number | undefined {
  if (batchAt === undefined) return undefined
  if (isActive) return BATCH_SEEN

  return batchAt !== BATCH_SEEN && now - batchAt < BATCH_GRACE_MS ? batchAt : undefined
}
