// 진행 기록을 읽을 폴더 — 세션을 연 폴더와 실제로 일하는 작업 트리가 다를 때 (20261231).
//   세션은 본 폴더에서 열고 셸만 worktree 로 옮겨(`cd`) 일하면 기록은 worktree 에 쌓인다. 두 화면은 세션을 연 폴더만 봐서, 본 폴더에 남은
//   끝난 작업을 `완료` 로 말하고 지금 하는 작업은 보이지 않았다. 거버넌스 훅은 이미 셸이 있는 worktree 를 본다(governance-lib.sh _gov_apply_record_root).
// 여기는 어디로 옮길지만 정한다. 언제 묻는지(devFSD 신호가 있던 턴)와 상태 갱신은 progress-pane.tsx 가 한다.
import type { EngineInterface } from 'claude-code'

export const PROGRESS_FILE = '.specops/session-progress.md'

const WORKTREE_MARKERS = ['/.claude/worktrees/', '/.worktrees/']

/** The project folder a worktree belongs to, or the folder itself. */
export function projectRoot(cwd: string): string {
  const cuts = WORKTREE_MARKERS.map(m => cwd.indexOf(m)).filter(at => at >= 0)

  return cuts.length > 0 ? cwd.slice(0, Math.min(...cuts)) : cwd
}

/**
 * 기록을 찾을 폴더 — 하위 폴더에서 연 세션이면 작업 트리 최상위다(훅의 specops_top_enter 와 같은 기준 · 20261226).
 * 그 폴더에 `.specops` 가 있거나 git 저장소가 아니면 그대로다.
 */
export async function workTop($: EngineInterface, dir: string): Promise<string> {
  try {
    if (await $.fs.exists(`${dir}/.specops`)) return dir
    for (let at = dir; at.length > 1; at = at.slice(0, at.lastIndexOf('/'))) {
      if (await $.fs.exists(`${at}/.git`)) return at
    }
  } catch {
    // 판정 불가 — 종전 폴더.
  }

  return dir
}

async function progressIn($: EngineInterface, dir: string): Promise<string | undefined> {
  try {
    return await $.fs.read(`${dir}/${PROGRESS_FILE}`)
  } catch {
    return undefined
  }
}

async function gitCommonDir($: EngineInterface, dir: string): Promise<string | undefined> {
  const r = await $.process.run(['git', '-C', dir, 'rev-parse', '--path-format=absolute', '--git-common-dir'], { timeoutMs: 3_000 })

  return r.exitCode === 0 ? r.stdout.trim() || undefined : undefined
}

/** 두 폴더가 한 저장소의 작업 트리인가 — 판정하지 못하면 아니다. */
async function isSameRepo($: EngineInterface, a: string, b: string): Promise<boolean> {
  if (projectRoot(a) === projectRoot(b)) return true
  const [x, y] = [await gitCommonDir($, a), await gitCommonDir($, b)]

  return x !== undefined && x === y
}

/**
 * 셸이 있는 작업 트리로 옮겨야 하면 그 최상위, 아니면 undefined.
 * 같은 저장소이고 그쪽 기록이 지금 보는 폴더의 기록보다 **확실히 새로울 때만** 옮긴다 — git 이 추적하는 옛 기록 사본이 있는 worktree
 * (기록은 본 폴더에 쌓인다)로 옮기지 않는다.
 */
export async function movedTo($: EngineInterface, from: string, shell: string, isNewer: (other: string, base: string) => boolean): Promise<string | undefined> {
  const top = await workTop($, shell)
  if (top === '' || top === from) return undefined
  const theirs = await progressIn($, top)
  if (theirs === undefined) return undefined
  const ours = await progressIn($, from)
  if (ours !== undefined && !isNewer(theirs, ours)) return undefined

  return (await isSameRepo($, top, from)) ? top : undefined
}
