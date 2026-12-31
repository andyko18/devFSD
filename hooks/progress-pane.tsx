import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Board, CmdBoard, CmdFr, CmdSeg, CmdStep, Job, StageMark } from '../types'
import { movedTo, PROGRESS_FILE, projectRoot } from './work-dir'
import { activeJobs, isChildRunCommand, isMovedToBackground, isUserWaitCommand, markQuiet, reconcileJobs, taskIdOf } from './bg-tasks'
import type { BgTask } from './bg-tasks'
import { pollCi } from './ci-watch'
import { STAT_SCRIPT, autoOpenHint, outputPathOf, latestMtimeMs, mtimesByPath, redact, withActivity } from './core'
import { BATCH_SEEN, batchAtNow, hasActiveBatch, isBatchCommand, isBatchDoc } from './batch-flow'
import { isAskingRequest, isAskingSkill, isBatchRequest, isLifecycleCommand, isWorkCommand, personText, requestOf } from './session-request'
import { reportFault, resetFaults } from './defect-watch'
import { editedPath, noteRequest, recordFreework } from './freework-ledger'
import { asideClose, asideNow, asideOpen, CLOSING_STAGES, isBasicPlan, isNoCodeStage, isOwnCode, isPlannedFile, talkClose, talkNote, talkNow, talkOpen } from './talk-resume'

const TICK_MS = 5000
const END_TICK_MS = 1000 // 끝난 명령이 카드에서 빠지는 순간을 맞추는 보조 틱
const RECENT_MS = 60_000 // 끝난 명령이 카드에 남는 시간(console.tsx 의 60_000 과 같다)
const RECENT_MAX = 5
// devFSD: 세션 시작 때 여는 패널은 관제판(console.tsx)이다. 이 모듈은 화면을 그리지 않고 자료(board·now)만 모은다 — 관제판과 계기판이 읽는다.
const CONSOLE_PANE = 'devfsd-console'
const CONSOLE_TITLE = 'devFSD 관제판'
const VERIFY_TIMEOUT_MS = 10_000
const REFRESH_TOOLS = /^(Edit|Write|NotebookEdit)$/ // 정규식 한 개 — 문자열 union 은 on() 의 도구별 overload 에 맞지 않는다 · Bash·Agent·Skill 은 각자의 hook 안에서

// Change a tag when its value's fields change: it declines what an earlier
// version stored, which outlives a reload.
export const board = atom(
  { plugin: 'devfsd', key: 'board' } as const,
  { running: [], recent: [] } as Board,
  { shape: 'board-4' },
)
const now = atom({ plugin: 'devfsd', key: 'now' } as const, 0, {
  shape: 'now-1',
})

const STAGE_NAMES: Record<string, string> = {
  'using-specops': '진입',
  analyzing: '분석',
  specifying: '명세',
  clarifying: '명확화',
  planning: '설계',
  decomposing: '분해',
  implementing: '구현',
  'verifying-evidence': '검증',
  'requesting-code-review': '리뷰 요청',
  'receiving-code-review': '리뷰 반영',
  'security-review': '보안 리뷰',
  'integration-test': '통합 테스트',
  'performance-test': '성능 테스트',
  demo: '데모',
  'finishing-a-development-branch': 'PR',
  release: '릴리즈',
}

/** `devfsd:planning-ko` → `설계 (planning-ko)`; anything else → undefined. */
export function stageOf(skill: string): string | undefined {
  const match = skill.match(/^(?:devfsd|specops-ko):(.+)$/)
  const name = match?.[1]
  if (!name) return undefined
  const base = name.replace(/-ko$/, '')
  const label = STAGE_NAMES[base]

  return label ? `${label} (${name})` : name
}

/**
 * 작업을 한 걸음 옮기는 skill 인가 — 단계 skill 과 일을 시작하는 명령. 디버깅·행동 원칙·조회 같은 보조 skill 은 수동 작업 중에도 불리므로
 * 이 세션을 devFSD 작업으로 바꾸지 않는다(종전: `devfsd:` 로 시작하면 무엇이든 자율주행으로 바꿨다).
 */
export function isFlowSkill(skill: string): boolean {
  const name = skill.match(/^(?:devfsd|specops-ko):(.+)$/)?.[1]
  if (!name) return false

  return STAGE_NAMES[name.replace(/-ko$/, '')] !== undefined || isWorkCommand(name)
}

/** First `## <FID>` heading of session-progress.md. */
export function fidOf(progress: string): string | undefined {
  const match = progress.match(/^## (\S+)/m)

  return match?.[1]
}

const FID_RE = /^\d{8}-[a-z0-9-]+$/
type StageDef = { key: string; cmds: readonly string[]; label: string }
const STAGES: readonly StageDef[] = [
  { key: 'analyze', cmds: ['/analyze'], label: '분석' },
  { key: 'specify', cmds: ['/specify'], label: '명세' },
  { key: 'clarify', cmds: ['/clarify'], label: '명확화' },
  { key: 'plan', cmds: ['/plan'], label: '설계' },
  { key: 'tasks', cmds: ['/tasks'], label: '분해' },
  { key: 'implement', cmds: ['/implement'], label: '구현' },
  { key: 'verify', cmds: ['/verify'], label: '검증' },
  { key: 'security', cmds: ['/security-review'], label: '보안' },
  { key: 'integration', cmds: ['/integration-test'], label: '통합' },
  { key: 'performance', cmds: ['/performance-test'], label: '성능' },
  { key: 'demo', cmds: ['/demo'], label: '데모' },
  { key: 'pr', cmds: ['/lifecycle'], label: 'PR' },
]
// devFSD: `/basic` 경로의 단계 — 기록 이름은 scripts/basic-path.sh 가 남긴다(start `/basic` · approve `/approve` ·
//   review `/implement`+`/review` · seal `/review` · done `/lifecycle`), `/verify` 는 commands/basic.md 7번이 남긴다.
const BASIC_CMD = '/basic'
// 기본 경로에서 풀 경로로 올린 FID — scripts/basic-path.sh promote 가 `/full 승격` 줄을 남긴다. 그 뒤로는 풀 경로 단계로 표시한다.
const PROMOTED_CMD = '/full'
const BASIC_STAGES: readonly StageDef[] = [
  { key: 'specify', cmds: ['/approve', BASIC_CMD], label: '명세' },
  { key: 'implement', cmds: ['/implement'], label: '구현' },
  { key: 'review', cmds: ['/review'], label: '리뷰' },
  { key: 'verify', cmds: ['/verify'], label: '검증' },
  { key: 'pr', cmds: ['/lifecycle'], label: 'PR' },
]
// devFSD: 기본 경로에서 **켜졌을 때만** 보이는 단계(통합 절차 20261114) — 기록 줄이 있으면 그 자리에 끼운다.
//   `/analyze` 는 approve 가(분석 문서가 있을 때), `/plan` 은 basic-path.sh plan(진행)·review(완료)가 남긴다.
const BASIC_ANALYZE: StageDef = { key: 'analyze', cmds: ['/analyze'], label: '분석' }
const BASIC_PLAN: StageDef = { key: 'plan', cmds: ['/plan'], label: '계획' }
// devFSD: `/start-all` 의 FR 하나 — 보안·통합·성능·데모·PR 은 FR 마다가 아니라 묶음에서 한 번 돈다(commands/start-all.md).
const BATCH_KEYS: readonly string[] = ['analyze', 'specify', 'clarify', 'plan', 'tasks', 'implement', 'verify']
const BATCH_STAGES: readonly StageDef[] = STAGES.filter(s => BATCH_KEYS.includes(s.key))
/** 일괄 묶음에서 이 FID 의 위치 — `id` 묶음 이름 · `done`/`total` 은 건너뛴 FR 을 뺀 수. */
export type BatchInfo = { id: string; done: number; total: number }
const VERIFY_WORDS = ['PASS', 'STALE', 'FAIL', 'PARTIAL', 'NOT_RUN', 'WAIVED']

/** 활성 FID — active-fid 마커 우선, 없으면 FID 형식의 첫 `## ` 제목. */
export function activeFid(progress: string): string | undefined {
  const marked = progress.match(/<!--\s*active-fid:\s*(\S+)\s*-->/)?.[1]
  if (marked && FID_RE.test(marked)) return marked
  for (const line of progress.split('\n')) {
    const id = line.match(/^## (\S+)/)?.[1]
    if (id && FID_RE.test(id)) return id
  }

  return undefined
}

const STAMP_RE = /^- (\d{4}-\d{2}-\d{2} \d{2}:\d{2}) /

/** 활성 FID 섹션 맨 위 기록 줄의 시각(`YYYY-MM-DD HH:MM`, 최신이 위) — 기록 줄이 없으면 undefined. */
export function latestStamp(progress: string): string | undefined {
  const fid = activeFid(progress)
  if (!fid) return undefined
  const lines = progress.split('\n')
  const start = lines.findIndex(l => l.match(/^## (\S+)/)?.[1] === fid)
  if (start < 0) return undefined
  for (const line of lines.slice(start + 1)) {
    if (line.startsWith('## ')) break
    const stamp = line.match(STAMP_RE)?.[1]
    if (stamp) return stamp
  }

  return undefined
}

/**
 * 활성 작업 기록의 서명(작업 · 기록 줄 수 · 최신 시각). 세션을 열 때 것과 같으면 그 뒤로 아무 기록도 없는 작업이다 —
 * 끝맺음 줄 없이 남은 옛 작업이 무관한 일을 하는 세션에서 `진행 중` 으로 보였다. 활성 작업이 없으면 빈 문자열.
 */
export function recordSignature(progress: string): string {
  const fid = activeFid(progress)
  if (!fid) return ''

  return `${fid}|${recordsOf(progress, fid).length}|${latestStamp(progress) ?? ''}`
}

// 마지막 기록이 이보다 오래됐으면 지난 작업 후보 — 어제·지난 금요일에 하던 일은 다시 열어도 그대로 보인다.
const PAST_AFTER_MS = 3 * 24 * 60 * 60 * 1000

// 세션을 열 때 활성 작업이 없었다(`Board.opened`).
const NO_TASK = '-'

// 커밋 직후에는 기록이 아직 따라오는 중일 수 있다 — 이만큼 지난 커밋만 본다.
const STALL_GRACE_MS = 5 * 60 * 1000

/**
 * 흐름을 벗어나 커밋한 작업인가 — 마지막 단계 기록 뒤에 커밋이 있고, 검증 통과도 끝맺음도 없다. 그런 작업은 다음 단계가 돌지 않는데
 * 두 화면이 `리뷰 진행` 으로 말했다(20261215 실사용: 훅을 우회해 커밋한 뒤 일반 작업). `/freework` 는 자유작업 기록이라 단계 시각으로 치지 않는다.
 * 검증 통과 뒤의 커밋은 정상 흐름이다(게이트가 남았다). 단 닫기(데모·PR)만 남은 작업이 커밋됐으면 끝맺음 없이 끝난 것이다 — 끝맺음은 커밋 전에
 * 쓰므로(v5.42.3) 그 뒤의 커밋은 끝맺음을 건너뛴 흐름이고, 그대로 두면 같은 세션의 일반 요청이 모두 자율주행으로 읽혔다(하류 실측 20261223: 7건).
 * 풀 경로의 구현이 끝나기 전 커밋은 정상이다 — 설계 문서와 태스크마다 커밋한다. 이것까지 중단으로 읽어 구현 내내 `중단`·`수동 작업 중` 이었다
 * (하류 실측 20261224: 161건 중 15건). 기본 경로는 리뷰·검증을 마치고 한 번 커밋하므로 구현 중의 커밋도 흐름을 벗어난 것이다.
 */
export function isStalledRecord(progress: string, fid: string, commitAt: number, now: number): boolean {
  const recs = recordsOf(progress, fid)
  if (recs.length === 0 || isLifecycleDone(progress, fid)) return false
  const isVerified = recs.some(r => r.cmd === '/verify' && markOf(r.word) === '✓')
  const current = currentStageKey(progress, fid) ?? ''
  const suspect = isVerified ? CLOSING_STAGES : [...CLOSING_STAGES, 'review', 'verify', ...(isBasicRecs(recs) ? ['plan', 'implement'] : [])]
  if (!suspect.includes(current)) return false
  const lines = progress.split('\n')
  const start = lines.findIndex(l => l.match(/^## (\S+)/)?.[1] === fid)
  let last = NaN
  for (const line of lines.slice(start + 1)) {
    if (line.startsWith('## ')) break
    if (/^- \S+ \S+ \/freework /.test(line)) continue
    const stamp = line.match(STAMP_RE)?.[1]
    if (stamp) {
      last = Date.parse(stamp.replace(' ', 'T'))
      break
    }
  }

  // 기록 시각은 분 단위다 — 같은 분의 커밋은 뒤라고 보지 않는다.
  return Number.isFinite(last) && commitAt >= last + 60_000 && now - commitAt >= STALL_GRACE_MS
}

/** 세션을 열 때의 기준 — 마지막 기록이 오래된 작업이면 그 서명, 아니면(최근·시각 판독 실패) 빈 문자열. */
export function pastBaseline(progress: string, now: number): string {
  const stamp = latestStamp(progress)
  const at = stamp ? Date.parse(stamp.replace(' ', 'T')) : NaN

  return Number.isFinite(at) && now - at > PAST_AFTER_MS ? recordSignature(progress) : ''
}

/** `other` 기록이 `base` 보다 확실히 최근일 때만 true — 동률·판독 실패는 false(종전: base 우선). */
export function isNewer(other: string, base: string): boolean {
  const o = latestStamp(other)
  const b = latestStamp(base)

  return o !== undefined && b !== undefined && o > b
}

/** FID 섹션의 기록 줄(최신이 위)에서 `/<cmd> <첫 낱말>` 만 뽑는다. */
function recordsOf(progress: string, fid: string): { cmd: string; word: string }[] {
  const lines = progress.split('\n')
  const start = lines.findIndex(l => l.match(/^## (\S+)/)?.[1] === fid)
  if (start < 0) return []
  const out: { cmd: string; word: string }[] = []
  for (const line of lines.slice(start + 1)) {
    if (line.startsWith('## ')) break
    const m = line.match(/^- \S+ \S+ (\/[a-z-]+) (\S+)/)
    if (m) out.push({ cmd: m[1] ?? '', word: m[2] ?? '' })
  }

  return out
}

function markOf(word: string): StageMark['mark'] {
  if (/^(완료|DONE|PASS)$/.test(word)) return '✓'
  if (word === 'SKIP') return '–'
  if (/^(FAIL|BLOCK|BLOCKED)$/.test(word)) return '✗' // PARTIAL·진행 등 그 밖은 ●

  return '●'
}

/** 기본 경로(`/basic`) FID 인가 — 그 FID 섹션에 `/basic` 기록 줄이 있다. */
export function isBasicLane(progress: string, fid: string): boolean {
  return isBasicRecs(recordsOf(progress, fid))
}

function isBasicRecs(recs: readonly { cmd: string }[]): boolean {
  return recs.some(r => r.cmd === BASIC_CMD) && !recs.some(r => r.cmd === PROMOTED_CMD)
}

/** 이 FID 가 보여 줄 단계 — 일괄의 FR · 기본 경로(켜진 분석·계획 포함) · 풀 경로. */
function stageDefsOf(recs: readonly { cmd: string }[], isBatch = false): readonly StageDef[] {
  if (isBatch) return BATCH_STAGES
  if (!isBasicRecs(recs)) return STAGES
  const has = (cmd: string) => recs.some(r => r.cmd === cmd)
  if (!has('/analyze') && !has('/plan')) return BASIC_STAGES

  return BASIC_STAGES.flatMap(s => {
    if (s.key === 'specify') return [...(has('/analyze') ? [BASIC_ANALYZE] : []), s, ...(has('/plan') ? [BASIC_PLAN] : [])]

    return [s]
  })
}

const FULL_LANE = '풀 경로'
/** lifecycle 밖에서 직접 고친 작업의 갈래 이름 — 단계 막대 없이 이름과 검증만 보인다. */
export const DIRECT_LANE = '직접 수정'
// 단계가 있는 작업임을 말해 주는 기록 — 검증(`/verify`)과 자유작업(`/freework`)만으로는 어느 경로도 시작된 것이 아니다.
const LIFECYCLE_CMDS: readonly string[] = [...new Set([...STAGES, ...BASIC_STAGES, BASIC_ANALYZE, BASIC_PLAN].flatMap(s => s.cmds)), BASIC_CMD, PROMOTED_CMD, '/quick-fix'].filter(c => c !== '/verify')

// 흐름 밖에서도 남기는 기록 — 직접 고치고 남기는 검증과 자유작업은 devFSD 작업이 나아갔다는 근거가 아니다.
const OFF_FLOW_CMDS: readonly string[] = ['/verify', '/freework']

/** 활성 작업의 흐름 서명(작업 · 흐름 기록 수 · 가장 최근 흐름 기록) — 같으면 그 사이 devFSD 작업이 나아가지 않았다. 활성 작업이 없으면 빈 문자열. */
export function flowSignature(progress: string): string {
  const fid = activeFid(progress)
  if (!fid) return ''
  const recs = recordsOf(progress, fid).filter(r => !OFF_FLOW_CMDS.includes(r.cmd))

  return `${fid}|${recs.length}|${recs[0]?.cmd ?? ''} ${recs[0]?.word ?? ''}`
}

/** 기록이 있는데 lifecycle 단계 기록은 하나도 없는가 — `/verify`·`/freework` 뿐인 작업(직접 고치고 검증만 남김).
 *  기록이 아예 없는 작업은 false 다 — 막 만든 작업일 수 있어 종전 표시를 둔다. */
export function isDirectRecord(progress: string, fid: string): boolean {
  const recs = recordsOf(progress, fid)

  return recs.length > 0 && !recs.some(r => LIFECYCLE_CMDS.includes(r.cmd))
}
/** 어느 경로인지 한마디 — 머리 줄에 붙인다(풀 경로는 표시부가 생략한다). */
export function laneLabel(progress: string, fid: string, batch?: BatchInfo): string {
  if (batch) return `일괄 ${batch.done}/${batch.total}`
  const recs = recordsOf(progress, fid)
  if (!isBasicRecs(recs)) return FULL_LANE

  return recs.some(r => r.cmd === '/analyze' || r.cmd === '/plan') ? '기본 경로+' : '기본 경로'
}

/** `<묶음 이름> <끝난 FR 수> <전체 FR 수>` 한 줄(batch-progress.sh 의 출력) → BatchInfo. 그 밖은 undefined(일괄이 아니다). */
export function batchOf(stdout: string): BatchInfo | undefined {
  const m = stdout.trim().match(/^(batch-\S+) (\d+) (\d+)$/)
  if (!m) return undefined
  const total = Number(m[3])

  return total > 0 ? { id: m[1] ?? '', done: Number(m[2]), total } : undefined
}

// 검증보다 새로우면 작업을 다시 연 것인 기록 — 게이트(보안·통합·성능) 기록은 아니다. `batch-close.sh` 의 REOPEN 과 같다.
const REOPEN_CMDS: readonly string[] = ['/analyze', '/specify', '/clarify', '/plan', '/tasks', '/implement', '/basic', '/quick-fix']

/** 마지막 검증이 통과했고 그 뒤에 다시 열지 않았는가 — 닫힌 일괄의 FR 은 여기까지가 자기 몫이다. */
export function isVerifiedLast(progress: string, fid: string): boolean {
  const recs = recordsOf(progress, fid)
  const verifiedAt = recs.findIndex(r => r.cmd === '/verify')

  return verifiedAt >= 0 && markOf(recs[verifiedAt]?.word ?? '') === '✓' && !recs.slice(0, verifiedAt).some(r => REOPEN_CMDS.includes(r.cmd))
}

export function stagesOf(progress: string, fid: string, batch?: BatchInfo): StageMark[] {
  const recs = recordsOf(progress, fid)
  const defs = stageDefsOf(recs, batch !== undefined)
  const isBasic = !batch && isBasicRecs(recs)
  const newestOf = (s: StageDef) => recs.find(r => s.cmds.includes(r.cmd))
  // 기본 경로는 스크립트가 순서를 강제한다(봉인은 승인·리뷰 보고서를, 검증은 봉인을 요구) —
  //   기록이 빠진 단계라도 뒤 단계에 기록이 있으면 지난 단계다.
  const lastRecorded = defs.reduce((at, s, i) => (newestOf(s) ? i : at), -1)
  // 풀 경로의 승인은 단계가 아니라 기록 한 줄이다 — 뒤에 명세·명확화를 다시 했으면 그 승인은 낡았다(기록은 최신이 위).
  const approvedAt = recs.findIndex(r => r.cmd === '/approve' && markOf(r.word) === '✓')
  const draftedAt = recs.findIndex(r => defs.some(s => (s.key === 'specify' || s.key === 'clarify') && s.cmds.includes(r.cmd)))
  const isApproved = !isBasic && approvedAt >= 0 && (draftedAt < 0 || approvedAt < draftedAt)

  return defs.flatMap((s, i) => {
    const newest = newestOf(s)
    if (!newest && s.key === 'analyze') return []
    const open: StageMark['mark'] = isBasic && i < lastRecorded ? '✓' : '○'

    const approved = isApproved && (s.key === 'specify' || s.key === 'clarify') ? { isApproved: true } : {}

    return [{ key: s.key, label: s.label, mark: newest ? markOf(newest.word) : open, ...approved }]
  })
}

/** devFSD: 지금 하는 단계 — 가장 최근 기록의 단계, 그 기록이 완료면 다음 미완 단계. lifecycle 완료면 null. */
export function currentStageKey(progress: string, fid: string, batch?: BatchInfo): string | null {
  if (isLifecycleDone(progress, fid)) return null
  const recs = recordsOf(progress, fid)
  const defs = stageDefsOf(recs, batch !== undefined)
  const newest = recs.find(r => defs.some(s => s.cmds.includes(r.cmd)))
  if (!newest) return null
  const at = defs.findIndex(s => s.cmds.includes(newest.cmd))
  const isPassed = (word: string) => markOf(word) === '✓' || markOf(word) === '–'
  if (!isPassed(newest.word)) return defs[at]?.key ?? null
  // 게이트까지 마친 뒤의 재검증은 단계를 되돌리지 않는다 — 마지막 구현 기록보다 뒤에 끝난 단계는 건너뛴다(기록은 최신이 위).
  const isRecheck = newest.cmd === '/verify'
  const codedAt = recs.findIndex(r => r.cmd === '/implement')
  const isStillDone = (s: StageDef) => {
    const i = recs.findIndex(r => s.cmds.includes(r.cmd))

    return i >= 0 && (codedAt < 0 || i < codedAt) && isPassed(recs[i]?.word ?? '')
  }

  return defs.slice(at + 1).find(s => !(isRecheck && isStillDone(s)))?.key ?? null
}

/** 기본 경로의 계획 기록 아래에서 코드를 고치기 시작했으면 구현 단계로 보인다 — 다음 기록은 리뷰 직전에야 남는다. */
export function withCoding(stages: StageMark[]): StageMark[] {
  return stages.map(s => {
    if (s.key === 'plan') return { ...s, mark: '✓' as const, isCurrent: false }

    return s.key === 'implement' ? { ...s, mark: '●' as const, isCurrent: true } : s
  })
}

/** devFSD: 검증 배지 상태를 단계 막대에 맞춘다(기록 없는 ○ 는 그대로) + 현재 단계 표시. */
export function withVerifyMark(stages: StageMark[], verify: string | undefined, current: string | null): StageMark[] {
  const vm: StageMark['mark'] | null = verify === '검증 FAIL' ? '✗' : verify === '검증 STALE' || verify === '검증 PARTIAL' ? '!' : null

  return stages.map(s => ({
    ...s,
    ...(s.key === 'verify' && vm && s.mark !== '○' ? { mark: vm } : {}),
    ...(s.key === current ? { isCurrent: true } : {}),
  }))
}

/**
 * 끝난 작업인가 — 가장 최근 **단계 기록**이 `/lifecycle DONE` 이다. 끝맺음 위에 쌓인 검증·자유작업 기록(`/verify`·`/freework` 등)은
 * 끝난 작업을 다시 열지 않는다: 끝낸 뒤 직접 고치고 검증만 남기면 그 작업이 `답변 대기` 로 되살아나고 다음 일반 요청이 자율주행으로 읽혔다.
 */
export function isLifecycleDone(progress: string, fid: string): boolean {
  const top = recordsOf(progress, fid).find(r => LIFECYCLE_CMDS.includes(r.cmd))

  return top?.cmd === '/lifecycle' && top.word === 'DONE'
}

export function verifyWord(r: { exitCode: number; stdout: string }): string {
  const w = r.stdout.trim()

  return r.exitCode === 0 && VERIFY_WORDS.includes(w) ? `검증 ${w}` : '검증 ?'
}

/** A task notification's tool-use id and whether it failed. */
export function notificationOf(
  text: string,
): { id: string; isFailed: boolean } | undefined {
  const id = text.match(/<tool-use-id>([^<]+)<\/tool-use-id>/)?.[1]
  if (!id) return undefined
  const status = text.match(/<status>([^<]+)<\/status>/)?.[1] ?? ''

  return { id: id.trim(), isFailed: /fail|error|kill/i.test(status) }
}

/** devFSD 관할: cwd 또는 그 worktree 의 프로젝트 폴더에 `.specops/` 가 있다. */
export async function isGoverned($: EngineInterface, cwd: string): Promise<boolean> {
  for (const dir of [cwd, projectRoot(cwd)]) {
    try {
      if (await $.fs.exists(`${dir}/.specops`)) return true
    } catch {
      // 판정 불가 — 다음 후보, 끝내 못 찾으면 열지 않는다.
    }
  }

  return false
}

/** 기록을 읽을 폴더 — [cwd, 프로젝트 폴더] 중 최신 기록 쪽. 동률·판독 실패·한쪽뿐이면 먼저 찾은 쪽(종전). */
async function readRecord($: EngineInterface, cwd: string): Promise<{ dir: string; progress: string } | undefined> {
  const found: { dir: string; progress: string }[] = []
  for (const dir of [...new Set([cwd, projectRoot(cwd)])]) {
    try {
      found.push({ dir, progress: await $.fs.read(`${dir}/${PROGRESS_FILE}`) })
    } catch {
      // 이 폴더에는 기록이 없다 — 다음 후보.
    }
  }
  const [first, second] = found

  return first && second && isNewer(second.progress, first.progress) ? second : first
}

/**
 * 세션 기준 둘 — 처음 읽힌 기록의 서명(`opened`)과, 그때 이미 오래됐으면 같은 서명(`baseline`, 지난 작업).
 * 기록이나 작업이 없으면 `opened` 는 `-` 다(빈 문자열은 이 세션이 devFSD 작업을 했다는 뜻이라 쓰지 않는다 — 뒤에 생기는 기록은 다른 세션 것일 수 있다). 파일은 있는데 못 읽었으면 undefined —
 * **저장하지 않고** 다음 갱신에서 다시 잡는다(빈 값이 굳으면 옛 작업이 세션 내내 지금 작업이 된다).
 */
async function sessionMarks($: EngineInterface, cwd: string, now: number): Promise<{ opened: string; baseline: string } | undefined> {
  try {
    const record = await readRecord($, cwd)
    if (record) return { opened: recordSignature(record.progress) || NO_TASK, baseline: pastBaseline(record.progress, now) }
    for (const dir of new Set([cwd, projectRoot(cwd)])) {
      if (await $.fs.exists(`${dir}/${PROGRESS_FILE}`)) return undefined
    }

    return { opened: NO_TASK, baseline: '' }
  } catch {
    return undefined
  }
}

async function readFid($: EngineInterface, cwd: string): Promise<string | undefined> {
  const record = await readRecord($, cwd)

  return record ? activeFid(record.progress) : undefined
}

/** 이 FID 의 verify 상태 낱말 — 읽기 전용 `current` 만 부른다. 판정 불가는 `검증 ?`. */
async function verifyFor($: EngineInterface, cwd: string, fid: string, preferred?: string): Promise<string> {
  // devFSD: FID 기록이 있는 첫 폴더를 진행 읽기와 같은 순서([cwd, 프로젝트 폴더])로 찾는다.
  //   새 FID 는 워크트리 안에 만들어질 수 있어 프로젝트 폴더 고정이면 `검증 ?` 가 된다.
  let root: string | undefined
  for (const dir of [...new Set([preferred ?? cwd, cwd, projectRoot(cwd)])]) {
    try {
      if (await $.fs.exists(`${dir}/.specops/${fid}`)) {
        root = dir
        break
      }
    } catch {
      // 판정 불가 — 다음 후보
    }
  }
  if (!root) return '검증 ?'
  const env: Record<string, string> = {}
  if (root !== cwd) {
    const g = await $.process.run(['git', '-C', cwd, 'rev-parse', '--absolute-git-dir'], { timeoutMs: VERIFY_TIMEOUT_MS })
    if (g.exitCode !== 0) return '검증 ?'
    env.GIT_DIR = g.stdout.trim()
    env.GIT_WORK_TREE = cwd
  }
  const r = await $.process.run(
    ['bash', `${$.plugin.root}/scripts/_internal/verification-state.sh`, 'current', fid],
    { cwd: root, env, timeoutMs: VERIFY_TIMEOUT_MS },
  )

  return verifyWord(r)
}

/** 이 FID 가 일괄 묶음의 FR 인가 — `batch` 는 진행 중인 묶음, `ended` 는 이미 닫힌 묶음에서 끝난 FR. 아니거나 판정 불가면 빈 값(단계는 종전대로 표시). */
async function batchFor($: EngineInterface, dir: string, fid: string): Promise<{ batch?: BatchInfo; ended?: BatchInfo }> {
  // 일괄의 FR 은 spec 에 `**§batch**:` 라벨이 있다 — 그 라벨이 없으면 큐를 세는 명령을 돌리지 않는다.
  const spec = await $.fs.read(`${dir}/.specops/${fid}/spec.md`).catch(() => '')
  if (!/^\*\*§batch\*\*:/m.test(spec)) return {}
  // 큐 읽기는 스크립트 한 곳이 한다(scripts/_internal/batch-progress.sh — 큐의 정규 파서 queue-lib.sh 를 쓴다).
  const r = await $.process.run(['bash', `${$.plugin.root}/scripts/_internal/batch-progress.sh`, fid], { cwd: dir, timeoutMs: 3_000 })

  if (r.exitCode !== 0) return {}
  const id = r.stdout.trim().match(/^ENDED (batch-\S+)$/)?.[1]

  return id ? { ended: { id, done: 0, total: 0 } } : { batch: batchOf(r.stdout) }
}

const CMD_KINDS: readonly CmdBoard['kind'][] = ['init', 'foundation', 'batch', 'start', 'maintain', 'quick']
const STEP_MARKS: readonly CmdStep['mark'][] = ['done', 'cur', 'todo', 'skip', 'fail']
const FR_MARKS: readonly CmdFr['mark'][] = ['done', 'cur', 'todo', 'hold', 'block']

/** `{k|글자}` 조각 표기 → 조각 목록. 표기 밖의 글자는 보통 글자다. */
export function segsOf(text: string): CmdSeg[] {
  const out: CmdSeg[] = []
  const re = /\{([kdgwb])\|([^{}]*)\}/g
  let at = 0
  for (const m of text.matchAll(re)) {
    const start = m.index ?? at
    if (start > at) out.push({ text: text.slice(at, start) })
    out.push({ text: m[2] ?? '', tone: m[1] as NonNullable<CmdSeg['tone']> })
    at = start + m[0].length
  }
  if (at < text.length) out.push({ text: text.slice(at) })

  return out.filter(seg => seg.text !== '')
}

/** board-mode.sh 의 출력(탭으로 나눈 줄) → CmdBoard. MODE 줄이 없거나 모르는 종류면 undefined(종전 표시). */
export function cmdBoardOf(stdout: string): CmdBoard | undefined {
  const lines = stdout.split('\n').map(l => l.split('\t'))
  const mode = lines.find(l => l[0] === 'MODE')
  const kind = CMD_KINDS.find(k => k === mode?.[1])
  if (!mode || !kind) return undefined
  const steps: CmdStep[] = []
  const frs: CmdFr[] = []
  const rows: CmdBoard['rows'] = []
  let since: number | undefined
  for (const l of lines) {
    if (l[0] === 'STEP') {
      const mark = STEP_MARKS.find(m => m === l[1])
      if (mark && l[2]) steps.push({ label: l[2], mark })
    } else if (l[0] === 'FR') {
      const mark = FR_MARKS.find(m => m === l[1])
      if (mark && l[2]) frs.push({ mark, id: l[2], text: l[3] ?? '', note: l[4] ?? '' })
    } else if (l[0] === 'ROW') {
      rows.push({ left: segsOf(l[1] ?? ''), right: segsOf(l[2] ?? '') })
    } else if (l[0] === 'SINCE' && /^\d+$/.test(l[1] ?? '')) {
      since = Number(l[1]) * 1000
    }
  }

  return { kind, title: mode[2] ?? '', steps, frs, rows, ...(since !== undefined ? { since } : {}) }
}

/** 이 폴더에서 도는 명령에 맞춘 구성 — 스크립트가 아무것도 내지 않거나 실패하면 undefined. */
async function cmdFor($: EngineInterface, dir: string, fid?: string): Promise<CmdBoard | undefined> {
  const r = await $.process.run(['bash', `${$.plugin.root}/scripts/_internal/board-mode.sh`, ...(fid ? [fid] : [])], { cwd: dir, timeoutMs: 3_000 })

  return r.exitCode === 0 ? cmdBoardOf(r.stdout) : undefined
}

/** `.specops/` 가 있는 첫 폴더 — [cwd, 프로젝트 폴더] 순. 없으면 undefined. */
async function governedDir($: EngineInterface, cwd: string): Promise<string | undefined> {
  for (const dir of [...new Set([cwd, projectRoot(cwd)])]) {
    try {
      if (await $.fs.exists(`${dir}/.specops`)) return dir
    } catch {
      // 판정 불가 — 다음 후보
    }
  }

  return undefined
}

/** 이 FID 폴더에 lifecycle 이 만드는 문서(명세·태스크·의도·기본 경로 판정)가 있는가 — 판독 실패는 없다로 본다. */
async function hasLifecycleDocs($: EngineInterface, dirs: readonly (string | undefined)[], fid: string): Promise<boolean> {
  for (const dir of [...new Set(dirs.filter((d): d is string => !!d))]) {
    for (const doc of ['spec.md', 'tasks.md', 'intent.md', 'steps.txt']) {
      try {
        if (await $.fs.exists(`${dir}/.specops/${fid}/${doc}`)) return true
      } catch {
        // 판정 불가 — 다음 후보
      }
    }
  }

  return false
}

/** 일괄 표시(`batchAt`)를 `ACTIVE` 에 맞춘다 — 일괄을 맡지 않은 세션에서는 아무것도 읽지 않는다. */
async function settleBatch($: EngineInterface, cwd: string): Promise<void> {
  if ((await read($, board)).batchAt === undefined) return
  const isActive = await hasActiveBatch($, [cwd, projectRoot(cwd)])
  const t = await $.clock.now()
  await update($, board, b => {
    const batchAt = batchAtNow(b.batchAt, isActive, t)

    return batchAt === b.batchAt ? b : { ...b, batchAt }
  })
}

/** 이 세션이 진행 중인 일괄의 큐를 움직였다 — 앱을 껐다 켠 뒤처럼 명령을 받은 기록이 없어도 그 일괄을 하고 있다. */
async function claimBatch($: EngineInterface, cwd: string): Promise<void> {
  if (await hasActiveBatch($, [cwd, projectRoot(cwd)])) await claim($, b => ({ ...b, batchAt: BATCH_SEEN }))
}

type RefreshGate = { refreshing: boolean; again: boolean }

/**
 * 멈춰 있던 devFSD 작업을 이어 가는 말인가 — 이 세션이 움직인 끝나지 않은 작업이 있고 지금 돌고 있지 않다(승인·답변 대기 · 일시 멈춤 · 실패).
 * 같은 상태에서 곁가지 질문을 해도 이어 가기로 읽는다 — 말의 뜻은 가리지 않는다.
 */
export function isResumingFlow(b: Board): boolean {
  const isBusy = b.working === true || b.running.length > 0

  return !isBusy && b.fid !== undefined && b.isPast !== true && b.isUntouched !== true && b.isStalled !== true && b.isAside !== true && (b.stages?.length ?? 0) > 0 && b.verify !== '완료'
}

/** 이 세션이 devFSD 일을 시작했다 — 첫 기록이 남기 전이라도 지난 작업·수동 작업으로 두지 않는다. */
const claimed = (b: Board): Board => ({ ...b, opened: '', baseline: '', isUntouched: false, isPast: false, isStalled: false, isManual: false, isAside: false })

/** devFSD 신호 — 이 세션을 devFSD 작업으로 표시하고, 이어 가는 말의 판정 대기(talk-resume.ts)를 끝낸다. */
async function claim($: EngineInterface, more: (b: Board) => Board = b => b): Promise<void> {
  talkClose()
  asideClose()
  await update($, board, b => more(claimed(b)))
}

/** 두 화면이 읽는 폴더를 옮긴다 — 첫 기록 전의 표시(`starting`)는 폴더가 바뀐 것을 진행으로 읽지 않게 새 폴더의 서명으로 바꿔 둔다. */
async function moveDir($: EngineInterface, dir: string): Promise<void> {
  const was = await flowNow($)
  cwd = dir
  const sig = await flowNow($)
  await update($, board, b => ({ ...b, dir: dir === home ? undefined : dir, starting: b.starting?.sig === was ? { ...b.starting, sig } : b.starting }))
}

/**
 * 셸이 옮겨 간 작업 트리를 따라간다. devFSD 신호가 있던 턴에만 묻는다 — 다른 worktree 를 들여다본 것만으로 그쪽 작업을 말하지 않는다.
 * 옮긴 뒤 셸이 본 폴더로 돌아와도 그대로 둔다(일하면서 오간다). 옮겨 간 작업 트리가 지워지면 세션을 연 폴더로 돌아온다.
 */
async function syncDir($: EngineInterface): Promise<void> {
  await safe(async () => {
    if (cwd !== home && !(await $.fs.exists(`${cwd}/.specops`))) await moveDir($, home)
    if (!isFollowing) return
    const top = await movedTo($, cwd, await $.session.cwd(), isNewer)
    if (top !== undefined) await moveDir($, top)
  })
}

/**
 * devFSD 일을 하는 신호가 왔다 — 이 턴이 끝날 때까지 셸을 따라간다. `cd` 한 폴더는 그 명령의 다음 이벤트부터 보인다(실측 2.1.358) —
 * 그래서 신호가 온 자리에서 한 번 보고 끝내지 않는다.
 */
async function follow($: EngineInterface): Promise<void> {
  isFollowing = true
  await syncDir($)
}

/** 지금 활성 작업의 흐름 서명 — 작업이나 기록이 없으면 빈 문자열. */
async function flowNow($: EngineInterface): Promise<string> {
  const record = await readRecord($, cwd).catch(() => undefined)

  return flowSignature(record?.progress ?? '')
}

// 첫 기록 전에 글로 하는 답변의 상한 — 질문 묶음 최대 2회와 승인 1회(skills/specifying-ko/once-approval.md).
const START_ANSWERS = 3

/** 첫 기록 전에 사용자에게 묻는 일을 시작했다. */
async function startMark($: EngineInterface): Promise<Pick<Board, 'starting'>> {
  return { starting: { sig: await flowNow($), left: START_ANSWERS } }
}

/** 고친 파일 중 지금 작업의 문서에 적힌 것 — 끝난 작업의 문서는 보지 않는다. */
async function plannedOf($: EngineInterface, files: readonly string[]): Promise<string[]> {
  const b = await read($, board)
  if (b.fid === undefined || b.verify === '완료') return []
  const texts: string[] = []
  for (const dir of new Set([cwd, projectRoot(cwd)])) {
    for (const doc of ['tasks.md', 'plan.md', 'spec.md']) {
      try {
        texts.push(await $.fs.read(`${dir}/.specops/${b.fid}/${doc}`))
      } catch {
        // 이 문서는 없다 — 다음 후보
      }
    }
  }
  const docs = texts.join('\n')

  return files.filter(f => isPlannedFile(f, cwd, docs))
}

/** 이어 가는 말로 읽은 뒤 진행 기록이 움직였는가 — 움직였으면 devFSD 작업을 이은 것이다. 있던 기록을 읽지 못하면 서명이 비어 움직인 것이 된다(바꾸지 않는 쪽). */
async function hasFlowMoved($: EngineInterface, sig: string): Promise<boolean> {
  return (await flowNow($)) !== sig
}

/** 이어 가는 말로 읽었던 턴이 다른 일이었다 — 수동 작업으로 바로잡고 그 턴에 고친 코드 파일을 자유작업으로 남긴다. */
async function setAside($: EngineInterface, files: readonly string[], sig: string): Promise<void> {
  talkClose()
  asideOpen(sig)
  await update($, board, b => ({ ...b, isManual: true, isAside: true, starting: undefined, codingFid: undefined }))
  const b = await read($, board)
  for (const file of files) await recordFreework($, [cwd, projectRoot(cwd)], file, b.fid)
}

/** 주 세션의 편집 1건 — 이어 가는 말로 읽은 턴에 신호 없이 코드를 고쳤으면 적어 두고, 코드를 고치지 않는 단계면 바로 판정한다. true 면 방금 바로잡았다. */
async function noteTalkEdit($: EngineInterface, file: string): Promise<boolean> {
  const t = talkNow()
  if (!t || !isOwnCode(file, [cwd, projectRoot(cwd)])) return false
  if (!isNoCodeStage(await read($, board)) || (await plannedOf($, [file])).length > 0) {
    talkNote(file)

    return false
  }
  if (await hasFlowMoved($, t.sig)) {
    talkClose()

    return false
  }
  await setAside($, [file], t.sig)

  return true
}

/** 다른 일을 하다가 그 작업의 문서에 적힌 파일을 고쳤다 — devFSD 작업으로 돌아왔다. true 면 방금 되돌렸다. */
async function returnToTask($: EngineInterface, file: string): Promise<boolean> {
  const b = await read($, board)
  if (b.isAside !== true || b.isStalled === true || !isOwnCode(file, [cwd, projectRoot(cwd)]) || (await plannedOf($, [file])).length === 0) return false
  asideClose()
  // 같은 턴에 이어서 고치는 문서 밖의 파일은 턴 끝에 가른다.
  talkOpen(await flowNow($))
  talkNote(file)
  await update($, board, b => (b.isAside === true ? { ...b, isAside: false, isManual: false, codingFid: b.fid } : b))

  return true
}

/** 다른 일로 바로잡은 뒤 진행 기록이 나아갔다 — devFSD 작업으로 돌아왔다(신호 없이 스크립트가 기록만 남긴 경우). */
async function endAside($: EngineInterface, progress: string): Promise<void> {
  const sig = asideNow()
  if (sig === undefined || progress === '' || flowSignature(progress) === sig) return
  asideClose()
  await update($, board, b => (b.isAside === true ? { ...b, isAside: false, isManual: false } : b))
}

/** 턴이 정상으로 끝났다 — 이어 가는 말로 읽었는데 신호 없이 코드만 고쳤으면 다른 일이었다. */
async function settleTalk($: EngineInterface): Promise<void> {
  const t = talkNow()
  talkClose()
  if (!t || t.files.length === 0 || (await hasFlowMoved($, t.sig))) return
  const planned = await plannedOf($, t.files)
  if (planned.length === 0) return setAside($, t.files, t.sig)
  // 이 작업을 했지만 문서에 없는 파일도 고쳤다 — 상태는 그대로 두고 그 파일만 자유작업으로 남긴다(다음 진입이 따라잡는다).
  const b = await read($, board)
  for (const file of t.files.filter(f => !planned.includes(f))) await recordFreework($, [cwd, projectRoot(cwd)], file, b.fid)
}

/** 마지막 커밋 시각(ms) — `.specops` 만 바꾼 커밋은 빼고 센다. 읽지 못하면 undefined. */
async function lastCommitAt($: EngineInterface, cwd: string): Promise<number | undefined> {
  const r = await $.process.run(['git', '-C', cwd, 'log', '-1', '--format=%ct', '--', '.', ':(exclude).specops'], { timeoutMs: 3_000 })
  const at = Number(r.stdout.trim()) * 1000

  return r.exitCode === 0 && at > 0 ? at : undefined
}

/**
 * 새 일반 요청 직전의 중단 판정. 커밋 뒤의 유예를 두지 않는다 — 새 요청이 왔다는 것은 커밋을 낸 턴이 끝났다는 뜻이다.
 * 갱신은 도구 호출 때만 돌아, 커밋 직후의 요청이 `이어 가는 말`로 읽혀 수동 작업이 자율주행으로 보였다.
 */
async function isStalledNow($: EngineInterface, cwd: string): Promise<boolean> {
  const record = await readRecord($, cwd)
  const fid = record ? activeFid(record.progress) : undefined
  const commitAt = fid ? await lastCommitAt($, cwd) : undefined

  return record !== undefined && fid !== undefined && commitAt !== undefined && isStalledRecord(record.progress, fid, commitAt, commitAt + STALL_GRACE_MS)
}

/** 단계 막대·배지를 다시 계산한다. 겹치면 끝난 뒤 1회만 다시. 실패는 `?`. */
async function refreshStatus($: EngineInterface, gate: RefreshGate): Promise<void> {
  if (gate.refreshing) {
    gate.again = true

    return
  }
  gate.refreshing = true
  try {
    do {
      gate.again = false
      await syncDir($) // 폴더는 돌 때마다 다시 정한다 — 겹쳐서 미뤄 둔 갱신이 옮기기 전 폴더를 읽지 않게
      await settleBatch($, cwd)
      const record = await readRecord($, cwd)
      const progress = record?.progress ?? ''
      seenRecord = progress
      await endAside($, progress)
      const fid = activeFid(progress)
      if (!fid) {
        // 작업(FID)이 없어도 명령이 돌고 있을 수 있다 — /init-project 는 끝날 때까지 작업을 만들지 않는다.
        const dir = record?.dir ?? (await governedDir($, cwd))
        const cmd = dir ? await cmdFor($, dir).catch(() => undefined) : undefined
        await update($, board, b => ({ ...b, fid: undefined, stages: undefined, verify: undefined, lane: undefined, cmd, isPast: false, isStalled: false }))
        continue
      }
      let seen = await read($, board)
      if (seen.opened === undefined) {
        const marks = await sessionMarks($, cwd, await $.clock.now())
        if (marks) await update($, board, b => ({ ...b, opened: b.opened ?? marks.opened, baseline: b.baseline ?? marks.baseline }))
        seen = await read($, board)
      }
      const baseline = seen.baseline
      // 이 세션이 움직이지 않은 작업 — 계기판은 이것을 지금 작업으로 말하지 않는다(단계 자료는 관제판이 그대로 보인다).
      //   기록이 바뀐 것만으로는 이 세션의 일이 아니다: 같은 폴더의 다른 세션도 같은 파일에 남긴다. devFSD 신호(claim)가 `opened` 를 비운다.
      //   쓰는 순간의 값으로 정한다 — 계산하는 사이에 온 신호를 옛 값으로 덮지 않는다.
      const isUntouched = (b: Board) => !!b.opened
      if (baseline && recordSignature(progress) === baseline) {
        // 지난 작업 — 단계·검증을 싣지 않는다(계기판·관제판이 같은 자료를 읽는다). 초기화는 작업과 무관하게 도니 남긴다.
        const flow = record ? await cmdFor($, record.dir).catch(() => undefined) : undefined
        const cmd = flow?.kind === 'init' ? flow : undefined
        await update($, board, b => ({ ...b, fid, stages: undefined, verify: undefined, lane: undefined, stage: undefined, cmd, isPast: true, isStalled: false, isUntouched: isUntouched(b) }))
        continue
      }
      const { batch, ended } = record ? await batchFor($, record.dir, fid).catch(() => ({ batch: undefined, ended: undefined })) : { batch: undefined, ended: undefined }
      // 닫힌 일괄의 FR 은 끝맺음 기록이 없어도 끝났다 — 게이트·PR 은 일괄이 한 번에 했다(종전: `보안 · 답변 대기` 로 되살아났다, 20261226).
      const isDone = isLifecycleDone(progress, fid) || (ended !== undefined && isVerifiedLast(progress, fid))
      const scope = batch ?? (isDone ? ended : undefined) // 일괄 FR 의 단계 막대(게이트·PR 없음)
      // 직접 고치고 검증만 기록한 작업(단계 기록·작업 문서 없음) — 단계 막대를 그리면 `검증✓ ▶ 보안●` 처럼 돌지 않는 단계가 진행 중으로 보인다.
      if (!batch && isDirectRecord(progress, fid) && !(await hasLifecycleDocs($, [record?.dir, cwd, projectRoot(cwd)], fid))) {
        const verify = await verifyFor($, cwd, fid, record?.dir).catch(() => '검증 ?')
        await update($, board, b => ({ ...b, fid, stages: undefined, verify, lane: DIRECT_LANE, cmd: undefined, isPast: false, isStalled: false, isUntouched: isUntouched(b) }))
        continue
      }
      const stages = stagesOf(progress, fid, scope)
      const verify = isDone ? '완료' : await verifyFor($, cwd, fid, record?.dir).catch(() => '검증 ?')
      const current = currentStageKey(progress, fid, scope)
      const isCoding = seen.codingFid === fid && current === 'plan' && isBasicLane(progress, fid) // 풀 경로로 올라온 작업의 설계는 설계다
      const marked = withVerifyMark(isCoding ? withCoding(stages) : stages, verify, isCoding ? 'implement' : current)
      // 경로 이름 — 풀 경로는 종전 표시 그대로 두고(이름을 붙이지 않는다) 기본 경로·일괄만 알린다.
      const label = laneLabel(progress, fid, batch)
      const lane = label === FULL_LANE ? undefined : label
      const cmd = record ? await cmdFor($, record.dir, fid).catch(() => undefined) : undefined
      const commitAt = await lastCommitAt($, cwd).catch(() => undefined)
      const isStalled = !isDone && commitAt !== undefined && isStalledRecord(progress, fid, commitAt, await $.clock.now())
      await update($, board, b => ({ ...b, fid, stages: marked, verify, lane, cmd, isPast: false, isStalled, isUntouched: isUntouched(b) }))
    } while (gate.again)
  } catch {
    await safe(() => update($, board, b => ({ ...b, verify: '검증 ?' })))
  } finally {
    gate.refreshing = false
  }
}

/**
 * 턴이 닫혀 있어도 기록은 바뀐다 — 분리 자식 세션(`split-session.sh run`)과 서브에이전트가 단계를 남긴다. 갱신은 주 세션의 도구 호출 때만 돌아,
 * 자식이 구현부터 성능 게이트까지 가는 동안 두 화면이 부모가 멈춘 단계에 서 있었다(하류 실측 20261223: 자식 1회에 단계 기록 3~9줄).
 * 일하는 중(턴·백그라운드 작업)에만 기록 파일을 읽고, 마지막으로 계산한 내용과 다를 때만 다시 계산한다. 읽지 못하면 그대로 둔다.
 */
async function followRecord($: EngineInterface): Promise<void> {
  const b = await read($, board)
  if (b.running.length === 0 && b.working !== true) return
  const record = await readRecord($, cwd)
  if (record && record.progress !== seenRecord) void refreshStatus($, gate)
}

/** 명령을 보고 붙이는 표시(사용자를 기다리기만 한다 · 자식 세션을 돌린다) — 라벨은 설명글이라 명령을 볼 수 있는 시작 때 붙인다. */
const commandMarks = (command: string): Pick<Job, 'isUserWait' | 'isChildRun'> => ({
  ...(isUserWaitCommand(command) ? { isUserWait: true } : {}),
  ...(isChildRunCommand(command) ? { isChildRun: true } : {}),
})

function startJob($: EngineInterface, job: Job): Promise<unknown> {
  return update($, board, b => ({
    ...b,
    running: [...b.running.filter(one => one.id !== job.id), job],
  }))
}

async function endJob($: EngineInterface, id: string, isFailed: boolean): Promise<void> {
  const endedAt = await $.clock.now()
  let isBash = false
  await update($, board, b => {
    const job = b.running.find(one => one.id === id)
    if (!job) return b
    isBash = job.kind === 'bash'
    const done: Job = { ...job, endedAt, isFailed }

    return {
      ...b,
      running: b.running.filter(one => one.id !== id),
      recent: [done, ...b.recent].slice(0, RECENT_MAX),
    }
  })
  if (isBash) startEndTicker($)
}

/** 끝난 명령이 카드에 머무는 60초(AC-10)를 5초 틱 정렬과 무관하게 맞춘다 — 1초 보조 틱을 돌리고, 할 일이 없으면 스스로 멈춘다. */
function startEndTicker($: EngineInterface): void {
  endTicker?.cancel()
  endTicker = $.clock.every(END_TICK_MS, () => {
    void safe(async () => {
      const b = await read($, board)
      const lastNow = await read($, now)
      if (!b.recent.some(j => j.kind === 'bash' && j.endedAt !== undefined && lastNow - j.endedAt < RECENT_MS + END_TICK_MS)) {
        endTicker?.cancel()
        endTicker = undefined

        return
      }
      const t = await $.clock.now()
      await update($, now, () => t)
    })
  })
}

export function textOf(content: readonly { type: string; [field: string]: unknown }[]): string {
  return content
    .filter(block => block.type === 'text' && typeof block.text === 'string')
    .map(block => block.text as string)
    .join('\n')
}

/** 관찰은 실패해도 조용히 넘어간다 — 원 호출의 결과·실행 횟수에 영향 금지. */
async function safe(work: () => Promise<unknown>): Promise<void> {
  try {
    await work()
  } catch {
    // 표시만 어긋날 뿐 동작은 그대로 둔다.
  }
}

/** 백그라운드 출력 파일들의 수정 시각을 읽어 활동 시각과 조용한 명령 표시에 반영한다. 종료 코드는 보지 않고 stdout 만 해석한다. 던지면 호출자의 safe 가 삼킨다. */
async function scanOutputs($: EngineInterface, paths: readonly string[], at: number): Promise<void> {
  const r = await $.process.run(['bash', '-c', STAT_SCRIPT, '_', ...paths], { timeoutMs: 3_000 })
  const ms = latestMtimeMs(r.stdout)
  if (ms !== null) await update($, board, b => withActivity(b, Math.min(ms, at))) // 미래 시각은 지금으로 자른다
  const outputs = mtimesByPath(r.stdout)
  await update($, board, b => {
    const running = markQuiet(b.running, outputs, at)

    return running === b.running ? b : { ...b, running: [...running] }
  })
}

/** 시작한 작업에 출력 경로와 엔진 작업 id 를 적는다. 둘 다 없으면 아무것도 하지 않는다. */
async function noteOutput($: EngineInterface, id: string, text: string | undefined): Promise<void> {
  const outputPath = outputPathOf(text)
  const taskId = taskIdOf(text)
  if (!outputPath && !taskId) return
  const extra = { ...(outputPath ? { outputPath } : {}), ...(taskId ? { taskId } : {}) }
  await update($, board, b => ({ ...b, running: b.running.map(j => (j.id === id ? { ...j, ...extra } : j)) }))
}

/** 턴 끝 엔진의 진행 중 작업 목록 — 배열이 아니면(목록을 주지 않는 CLI) undefined. 항목은 id 가 글자인 것만. */
export function bgTasksOf(input: unknown): BgTask[] | undefined {
  const list = (input as { background_tasks?: unknown } | null)?.background_tasks
  if (!Array.isArray(list)) return undefined

  return list.filter((t): t is BgTask => typeof t === 'object' && t !== null && typeof (t as BgTask).id === 'string' && typeof (t as BgTask).type === 'string')
}

/** 자료 수집의 세션 시작 — 관제판(console.tsx)의 session.start 가 엔진 동작 뒤에 부른다.
 *  엔진은 같은 이벤트를 matcher 없이 두 번 등록하는 것을 거부하므로 session.start 는 한 곳에만 둔다. */
// 자료 수집의 세션 값 — 모듈 변수는 재로드 때 새로 시작하고, registerProgress 가 다시 비운다.
let cwd = ''
let home = '' // 세션을 연 폴더 — cwd 는 셸을 따라 같은 저장소의 다른 작업 트리로 옮길 수 있다(work-dir.ts)
let isFollowing = false // 이 턴에 devFSD 신호가 있었다
let ticker: { cancel(): void } | undefined
let ciTicker: { cancel(): void } | undefined
let endTicker: { cancel(): void } | undefined
let isCiPolling = false
let gate: RefreshGate = { refreshing: false, again: false }
let seenRecord: string | undefined // 마지막으로 단계를 계산한 기록 내용 — followRecord 가 견준다

/** devFSD: PR 의 CI 잡을 한 번 읽어 board.ci 에 쓴다. 겹치면 건너뛰고, 실패는 조용히 비운다. */
async function pollCiOnce($: EngineInterface): Promise<void> {
  if (isCiPolling) return
  isCiPolling = true
  try {
    const ci = await pollCi($, cwd)
    await update($, board, b => ({ ...b, ci }))
  } catch {
    // 관찰만 — 표시가 비는 것으로 충분하다.
  } finally {
    isCiPolling = false
  }
}

export async function progressStart($: EngineInterface, cwdNow: string, ciOpt?: { watch: boolean; intervalSec: number }): Promise<void> {
    cwd = cwdNow
    home = cwdNow
    // 모드를 다시 불러와도 옮겨 간 폴더를 이어서 본다 — 셸이 그 자리에 없어도 하던 작업은 그대로다.
    await safe(async () => {
      const dir = (await read($, board)).dir
      if (dir !== undefined && (await $.fs.exists(`${dir}/.specops`))) cwd = dir
    })
    ciTicker?.cancel()
    ciTicker = undefined
    endTicker?.cancel()
    endTicker = undefined
    if (ciOpt?.watch) {
      void pollCiOnce($)
      ciTicker = $.clock.every(ciOpt.intervalSec * 1000, () => void pollCiOnce($))
    } else {
      // 이전 세션이 남긴 CI 잡이 합산되지 않게 비운다.
      void safe(() => update($, board, b => (b.ci ? { ...b, ci: undefined } : b)))
    }
    await safe(async () => {
      const fid = await readFid($, cwd)
      // 다시 불려도(모드 재적재) 처음 값을 지킨다 — 이 세션에서 움직인 작업이 지난 작업으로 되돌아가지 않게.
      const t = await $.clock.now()
      const marks = await sessionMarks($, cwd, t)
      await update($, board, b => ({ ...b, fid, opened: b.opened ?? marks?.opened, baseline: b.baseline ?? marks?.baseline }))
      await update($, now, () => t)
      // Keeps elapsed times moving while something runs. A restart replaces the old timer.
      ticker?.cancel()
      ticker = $.clock.every(TICK_MS, () => {
        void safe(async () => {
          const b = await read($, board)
          const lastNow = await read($, now) // 저장된 시계 — clock.now() 를 새로 부르지 않는다
          const isRecentEnd = b.recent.some(j => j.kind === 'bash' && j.endedAt !== undefined && lastNow - j.endedAt < 61_000)
          if (b.running.length > 0 || b.working === true || isRecentEnd) {
            const t = await $.clock.now()
            await update($, now, () => t)
            const paths = b.running.flatMap(j => (j.outputPath ? [j.outputPath] : []))
            if (paths.length > 0) await scanOutputs($, paths, t)
          }
        })
        void safe(() => followRecord($))
      })
    })
    // 청하지 않은 열기는 엔진이 넓은 터미널에서만 자리를 준다(처음 144칸 · 연 뒤 110칸) — 못 잡았으면 여는 법을 한 줄 알린다(종전: 말없이 안 뜸).
    if (await isGoverned($, cwd)) {
      void safe(async () => {
        const hint = autoOpenHint(await $.ui.open({ id: CONSOLE_PANE, title: CONSOLE_TITLE, columns: 66, rows: 8 }))
        if (hint) $.ui.toast(hint)
      })
    }
    void refreshStatus($, gate)
}

export function registerProgress(on: Parameters<Register>[0]): void {
  cwd = ''
  home = ''
  isFollowing = false
  ticker?.cancel()
  ticker = undefined
  ciTicker?.cancel()
  ciTicker = undefined
  endTicker?.cancel()
  endTicker = undefined
  isCiPolling = false
  gate = { refreshing: false, again: false }
  seenRecord = undefined
  talkClose()
  asideClose()
  resetFaults()

  // Subagents: done when a foreground call returns, else on its notification.
  on('tool.call', { tool: 'Agent' }, async ($, e, next) => {
    if (e.agentId) return next(e)
    if (/^(?:devfsd|specops-ko):/.test(e.subagent_type ?? '')) talkClose() // devFSD 에이전트를 부른 턴은 그 작업을 잇는 중이다
    await safe(async () => {
      const startedAt = await $.clock.now()
      await startJob($, {
        id: e.tool_use_id,
        kind: 'agent',
        label: e.description,
        detail: e.subagent_type ?? 'general-purpose',
        startedAt,
      })
    })
    const ran = await next(e)
    const isLaunched = ran.deny === undefined && /launched|background/i.test(ran.text ?? '')
    if (!isLaunched) {
      await safe(() => endJob($, e.tool_use_id, ran.deny !== undefined || ran.isError === true))
      void refreshStatus($, gate)
    } else {
      await safe(() => noteOutput($, e.tool_use_id, ran.text))
    }

    return ran
  }).catch(($, e, next) => next(e))

  // Background commands: done on their notification.
  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    if (e.agentId) {
      const ran = await next(e)
      void safe(() => reportFault($, cwd, ran.text)) // 서브에이전트가 돌린 devFSD 스크립트의 오류도 결함이다

      return ran
    }
    if (isLifecycleCommand(e.command) || isBatchCommand(e.command)) await follow($)
    if (isLifecycleCommand(e.command)) await safe(() => claim($))
    if (e.run_in_background !== true) {
      const done = await next(e)
      // 시간 초과로 백그라운드에 옮겨진 명령 — 끝나면 같은 tool_use_id 로 종료 알림이 온다. 종전에는 보지 않아 도는 동안 `대기` 였다.
      if (isMovedToBackground(done.text)) {
        await safe(async () => {
          const startedAt = await $.clock.now()
          await startJob($, { id: e.tool_use_id, kind: 'bash', label: e.description === undefined ? redact(e.command).slice(0, 40) : redact(e.description), detail: '백그라운드', startedAt, ...commandMarks(e.command) })
          await noteOutput($, e.tool_use_id, done.text)
        })
      }
      void refreshStatus($, gate)
      if (isBatchCommand(e.command)) void safe(() => claimBatch($, cwd))
      void safe(() => reportFault($, cwd, done.text))

      return done
    }
    await safe(async () => {
      const startedAt = await $.clock.now()
      await startJob($, {
        id: e.tool_use_id,
        kind: 'bash',
        label: e.description === undefined ? redact(e.command).slice(0, 40) : redact(e.description), // 비밀은 자르기 전에 가린다 — 카드·로그가 이 라벨을 그대로 쓴다
        detail: '백그라운드',
        startedAt,
        ...commandMarks(e.command),
      })
    })
    const ran = await next(e)
    // 거부됐거나 오류로 끝난 호출은 백그라운드로 뜨지 않았다 — 종료 알림이 오지 않으므로 여기서 닫는다(안 그러면 '진행 중'이 풀리지 않는다).
    if (ran.deny !== undefined || ran.isError === true) await safe(() => endJob($, e.tool_use_id, true))
    else await safe(() => noteOutput($, e.tool_use_id, ran.text))
    void refreshStatus($, gate)

    return ran
  }).catch(($, e, next) => next(e))

  // 턴 끝 — 엔진의 진행 중 작업 목록으로 `running` 을 바로잡는다(bg-tasks.ts). 목록이 없는 CLI 는 그대로 둔다. 관찰만 한다.
  on('classic.Stop', async ($, e, next) => {
    const done = await next(e)
    const tasks = bgTasksOf(e)
    if (tasks) {
      await safe(async () => {
        const t = await $.clock.now()
        await update($, board, b => {
          const running = reconcileJobs(b.running, tasks, t)

          return running === b.running ? b : { ...b, running: [...running] }
        })
        await update($, now, () => t)
      })
    }
    // 마지막 명령이 `cd` 로 옮긴 폴더는 여기서야 보인다 — 다음 말을 옛 폴더의 상태로 읽지 않게 맞추고 나서 따라가기를 끝낸다.
    const was = cwd
    await syncDir($)
    isFollowing = false
    await safe(() => settleTalk($))
    if (cwd !== was) await refreshStatus($, gate)

    return done
  }).catch(($, e, next) => next(e))

  on('tool.call', { tool: 'Skill' }, async ($, e, next) => {
    const stage = e.agentId || !isFlowSkill(e.skill) ? undefined : stageOf(e.skill)
    if (stage) {
      await follow($)
      await safe(async () => {
        const fid = await readFid($, cwd)
        const starting = isAskingSkill(e.skill) ? await startMark($) : {}
        // devFSD skill 을 부른 세션은 그 작업을 하고 있다.
        await claim($, b => ({ ...b, stage, fid: fid ?? b.fid, ...starting }))
      })
    }

    const ran = await next(e)
    if (stage) void refreshStatus($, gate)

    return ran
  }).catch(($, e, next) => next(e))

  on('tool.call', { tool: REFRESH_TOOLS }, async ($, e, next) => {
    const ran = await next(e)
    const file = editedPath(e as unknown as Record<string, unknown>)
    if (!e.agentId && file && isOwnCode(file, [cwd, projectRoot(cwd)]) && ran.deny === undefined && ran.isError !== true) {
      await safe(() => update($, board, b => (b.isManual !== true && b.isUntouched !== true && b.codingFid !== b.fid && isBasicPlan(b) ? { ...b, codingFid: b.fid } : b)))
    }
    if (!e.agentId) void refreshStatus($, gate)
    // 수동 작업 중(계기판과 같은 판정)에 고친 파일은 자유작업 기록에 남긴다 — 다음 devFSD 진입이 따라잡기를 판정한다.
    if (file && ran.deny === undefined && ran.isError !== true) {
      void safe(async () => {
        if (!e.agentId && isBatchDoc(file)) return claimBatch($, cwd)
        if (!e.agentId && (await returnToTask($, file))) return
        if (!e.agentId && (await noteTalkEdit($, file))) return // 방금 수동 작업으로 바로잡았고 이 파일도 남겼다
        const b = await read($, board)
        if (b.isManual === true) await recordFreework($, [cwd, projectRoot(cwd)], file, b.fid)
      })
    }

    return ran
  }).catch(($, e, next) => next(e))

  on('session.append', async ($, e, next) => {
    const stored = await next(e)
    if (!e.agentId && e.message.type === 'user') {
      const note = notificationOf(textOf(e.message.content))
      if (note) {
        await safe(async () => {
          const t = await $.clock.now() // update 콜백은 동기여야 하므로 시각을 먼저 읽는다
          await update($, board, b => withActivity(b, t))
        })
        await safe(() => endJob($, note.id, note.isFailed))
        void refreshStatus($, gate)
      } else {
        // 새 요청 — devFSD 명령이면 자율주행이다. 그 밖의 말은 도는 중(턴·백그라운드 작업)에 끼어든 것이면 그대로 두고, 멈춰 있던 devFSD 작업
        //   (승인·답변 대기 · 일시 멈춤)을 이어 가는 말이 아니면 수동 작업으로 시작한다. devFSD skill·기본 경로 스크립트가 돌면 풀린다.
        const text = textOf(e.message.content)
        const kind = requestOf(e.door, text)
        if (kind === 'devfsd') {
          await follow($)
          await safe(async () => {
            const batch = isBatchRequest(e.door, text) ? { batchAt: await $.clock.now() } : {}
            const starting = isAskingRequest(e.door, text) ? await startMark($) : {}
            await claim($, b => ({ ...b, ...batch, ...starting, isPrompted: true }))
          })
        } else if (kind === 'other') {
          noteRequest(personText(text))
          await safe(() => settleBatch($, cwd))
          const isStalled = await isStalledNow($, cwd).catch(() => false)
          const sig = await flowNow($)
          // 턴의 첫 줄은 새 요청이다 — 엔진은 턴을 연 뒤에 이 줄을 붙이므로 그때 `working` 은 이미 true 다(종전: 그래서 판정이 건너뛰어
          //   앞서 쥔 devFSD 작업이 수동 요청에도 자율주행으로 보였다). 같은 턴에 끼어든 두 번째 말과 백그라운드 작업이 도는 중의 말은 종전대로 둔다.
          // 이번 말을 어떻게 읽었나 — `resumed` 이어 가는 말 · `fresh` 새 수동 요청이나 일괄 · `kept` 끼어든 말(판정을 바꾸지 않았다)
          let reading = 'kept' as 'resumed' | 'fresh' | 'kept'
          await safe(() => update($, board, b => {
            reading = 'fresh'
            // 일괄이 도는 세션의 말은 그 일괄에 하는 말이다 — 활성 작업이 앞서 끝난 작업이어도(첫 FR 기록 전) 수동으로 돌리지 않는다.
            if (b.batchAt !== undefined) return { ...b, isPrompted: true, isManual: false }
            const isFirst = b.isPrompted !== true
            // 백그라운드 작업이 도는 중의 말은 그 작업에 끼어든 것으로 두되, 작업이 이미 끝났으면(/lifecycle DONE) 남은 것은 띄워 둔 서버 같은
            //   것이라 새 요청으로 판정한다 — 종전에는 서버가 도는 동안 무슨 말을 해도 자율주행이 풀리지 않았다(20261218).
            if ((activeJobs(b.running).length > 0 && b.verify !== '완료') || (!isFirst && b.working === true)) {
              reading = 'kept'

              return b
            }
            // 작업을 시작하고 첫 기록이 남기 전의 말은 그 작업의 질문에 하는 답이다 — 활성 작업이 앞서 끝난 작업이라 수동으로 읽혔다(20261224).
            const start = b.starting !== undefined && b.starting.sig === sig && b.starting.left > 0 ? b.starting : undefined
            const isResumed = start !== undefined || isResumingFlow({ ...b, working: false, isStalled: isStalled || b.isStalled })
            reading = isResumed ? 'resumed' : 'fresh'

            return { ...b, isPrompted: true, isManual: !isResumed, starting: start && { ...start, left: start.left - 1 } }
          }))
          // 이어 가는 말로 읽은 것은 추정이다 — 이 턴이 한 일로 확인한다(talk-resume.ts). 기록을 못 읽으면 서명이 비어 바로잡지 않는 쪽이 된다.
          if (reading === 'resumed') talkOpen(sig)
          else if (reading === 'fresh') talkClose()
        }
      }
    }

    return stored
  }).catch(($, e, next) => next(e))
}
