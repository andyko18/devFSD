// "이어 가는 말"로 읽은 턴이 실제로 devFSD 작업을 이었는가 (20261223).
//   멈춰 있는 작업(승인·답변 대기 · 중간에 멈춘 작업)이 있는 세션의 일반 요청은 말의 뜻을 가리지 않고 그 작업을 이어 가는 말로 읽는다
//   (progress-pane.tsx isResumingFlow). 그래서 작업을 두고 다른 일을 시켜도 `자율주행 중` 이었고 그때 고친 파일이 자유작업으로
//   남지 않았다(하류 실측: 12월 작업 85건 중 19건이 끝맺음 없이 멈춰 있었다).
// 말로는 가를 수 없으니 한 일로 가른다 — 그 턴에 devFSD 신호(단계 skill · 기본 경로 스크립트 · devFSD 에이전트 · 진행 기록 변화)가
//   없는데 주 세션이 코드를 고쳤으면 다른 일이다. 주 세션이 코드를 고치지 않는 단계에서는 첫 편집에서 바로, 그 밖의 단계(구현·리뷰·검증·게이트는
//   주 세션이 신호 없이도 코드를 고친다)에서는 턴이 정상으로 끝났을 때 판정한다.
// 여기는 순수 판정과 이 턴의 메모뿐이다. 상태를 바꾸는 일은 progress-pane.tsx 가 한다.
import type { Board } from '../types'

/** 주 세션이 코드를 직접 고치지 않는 단계 — 문서만 쓰거나(분석·명세·명확화·설계·분해) 닫기만 남았다(데모·PR). */
const NO_CODE_STAGES: readonly string[] = ['analyze', 'specify', 'clarify', 'plan', 'tasks', 'demo', 'pr']

/** 닫기만 남은 단계 — 여기서 커밋이 나갔는데 끝맺음 기록이 없으면 흐름이 끝맺음 없이 끝난 것이다. */
export const CLOSING_STAGES: readonly string[] = ['demo', 'pr']

const DOC_DIR_RE = /(?:^|\/)(?:\.specops|screens)\//
const DOC_EXT_RE = /\.(?:md|txt|rst)$/i

const literal = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')

/** 코드 파일인가 — 작업 문서(`.specops/`)·화면 설계(`screens/`)·문서 확장자는 devFSD 단계도 고친다. */
export function isCodeFile(file: string): boolean {
  return !DOC_DIR_RE.test(file) && !DOC_EXT_RE.test(file)
}

/** 이 저장소의 코드 파일인가 — 저장소 밖의 임시 스크립트를 쓴 것은 다른 일을 했다는 증거가 아니다(하류 실측 20261224). */
export function isOwnCode(file: string, dirs: readonly string[]): boolean {
  return isCodeFile(file) && (!file.startsWith('/') || dirs.some(dir => file.startsWith(`${dir}/`)))
}

/** 기본 경로의 계획 단계인가 — 기본 경로는 `/plan 진행` 기록 하나로 계획과 구현을 함께 지나간다(다음 기록은 리뷰 직전에 남는다). */
export function isBasicPlan(b: Board): boolean {
  return b.lane?.startsWith('기본 경로') === true && b.stages?.find(s => s.isCurrent)?.key === 'plan'
}

/** 지금 단계가 주 세션이 코드를 고치지 않는 단계인가 — 지금 단계를 모르면 false(턴 끝으로 미룬다). */
export function isNoCodeStage(b: Board): boolean {
  const cur = b.stages?.find(s => s.isCurrent)?.key

  return cur !== undefined && NO_CODE_STAGES.includes(cur) && !isBasicPlan(b)
}

/**
 * 고친 파일이 작업 문서(태스크·계획·명세)에 적혀 있는가 — 적혀 있으면 기록 없이 끝난 턴이어도 그 작업을 한 것이다.
 * 문서에 적힌 경로가 이 파일의 경로와 같거나 그 끝(두 마디 이상)일 때만 맞다 — `src/index.ts` 가 적혔으면 `a/src/index.ts` 는 맞고, 이름만 적힌
 * `index.ts` 는 저장소 맨 위의 파일만 맞다.
 */
export function isPlannedFile(file: string, root: string, docs: string): boolean {
  const own = file.startsWith(`${root}/`) ? file.slice(root.length + 1) : file.replace(/^\/+/, '')
  const parts = own.split('/')
  // 문서에 적혔을 수 있는 꼴 — 전체 경로와, 앞 폴더를 뺀 두 마디 이상의 끝부분. 바로 앞에 다른 폴더가 붙어 있으면 다른 파일이다.
  const forms = [own, ...parts.slice(1, -1).map((_, i) => parts.slice(i + 1).join('/'))].filter(f => f !== '' && docs.includes(f))

  return forms.some(f => new RegExp(`(?:^|[^\\w./@$+-])(?:\\./|@/|${literal(root)}/)?${literal(f)}(?![\\w-]|\\.\\w)`, 'm').test(docs))
}

/** 이어 가는 말로 읽은 턴의 메모 — 그때의 기록 서명과, 신호 없이 주 세션이 고친 코드 파일. */
export type TalkTurn = { sig: string; files: string[] }

let talk: TalkTurn | undefined

/** 일반 요청을 이어 가는 말로 읽었다 — 근거는 아직 없다. */
export function talkOpen(sig: string): void {
  talk = { sig, files: [] }
}

/** devFSD 신호가 왔거나 턴이 끝났다 — 더 판정할 것이 없다. */
export function talkClose(): void {
  talk = undefined
}

export function talkNow(): TalkTurn | undefined {
  return talk
}

/** 다른 일로 바로잡았을 때의 흐름 서명 — 그 뒤 진행 기록이 나아가면 devFSD 작업으로 돌아온 것이다. */
let aside: string | undefined

export function asideOpen(sig: string): void {
  aside = sig
}

export function asideClose(): void {
  aside = undefined
}

export function asideNow(): string | undefined {
  return aside
}

/** 이 턴에 고친 코드 파일을 적어 둔다(턴 끝 판정용 · 같은 파일은 한 번). */
export function talkNote(file: string): void {
  if (talk && !talk.files.includes(file)) talk = { ...talk, files: [...talk.files, file] }
}
