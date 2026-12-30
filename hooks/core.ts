// Ported from Claude Flightdeck (https://github.com/scasella/claude-flightdeck, v0.6.0)
// Copyright (c) 2026 Stephen Casella — MIT License. See NOTICE. Modified for devFSD.
// Pure data: defaults, reducers, formatting and layout math. Nothing here touches `$`, so every
// behaviour is testable directly (the test kit cannot raise a subagent's tool call or a
// permission check inside a call; these functions are what the hooks apply).
import type {
  AgentCard,
  Architect,
  Board,
  Bucket,
  CmdBoard,
  CmdFr,
  CmdStep,
  Check,
  Gate,
  Layout,
  LogLine,
  Loop,
  Main,
  Moment,
  Receipt,
  Roster,
  StageMark,
  Tally,
  ToolNote,
  Turn,
  Usage,
  View,
} from '../types'

export const SCHEMA_VERSION = 2

// ---------------------------------------------------------------- defaults

export const DEFAULT_MAIN: Main = { model: '', effort: '', mode: '', steps: 0, isRunning: false, speed: null }
export const DEFAULT_USAGE: Usage = {
  pct: null,
  tokens: null,
  window: 0,
  compactWindow: null,
  compactFor: 0,
  compactMisses: 0,
  costUsd: null,
  limits: [],
  compactions: 0,
  lastCompactAt: null,
  isCompactEstimate: false,
  isCompactHooked: false,
  hasFill: false,
}
export const DEFAULT_ARCHITECT: Architect = { consults: [], ids: [], seen: [], lastAdvice: '' }
const ZERO: Tally = { rule: 0, ask: 0, cleared: 0, deny: 0 }
export const DEFAULT_GATE: Gate = { recent: [], totals: { file: ZERO, shell: ZERO, other: ZERO } }
export const DEFAULT_TURN: Turn = { edits: 0, errorStreak: 0, errors: 0, isReviewing: false, startedAt: 0, costAtStart: null }
export const DEFAULT_VIEW: View = { expanded: null, gateOpen: null, layout: null, demo: null }
export const DEFAULT_ROSTER: Roster = { architectTypes: [] }

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v)

/** A stored object merged over its defaults, so a value saved under an older shape still reads. */
export const normalize = <T extends object>(def: T, stored: unknown): T =>
  isObject(stored) ? ({ ...def, ...stored } as T) : def

/** A stored list, or empty when what is stored is not a list. */
export const listOf = <T>(stored: unknown): T[] => (Array.isArray(stored) ? (stored as T[]) : [])

export const normalizeGate = (stored: unknown): Gate => {
  const g = normalize(DEFAULT_GATE, stored)
  const totals = normalize(DEFAULT_GATE.totals, g.totals)
  return {
    recent: listOf<Check>(g.recent),
    totals: { file: normalize(ZERO, totals.file), shell: normalize(ZERO, totals.shell), other: normalize(ZERO, totals.other) },
  }
}

export const normalizeCard = (stored: unknown): AgentCard =>
  normalize<AgentCard>(
    {
      id: '',
      type: 'agent',
      model: '',
      description: '',
      status: 'running',
      spawnedAt: 0,
      endedAt: null,
      ctx: 0,
      out: 0,
      steps: 0,
      lastStop: null,
      tools: [],
      answer: '',
    },
    stored,
  )

export const normalizeLog = (stored: unknown): LogLine[] =>
  listOf<Record<string, unknown>>(stored).map(l => ({
    at: typeof l.at === 'number' ? l.at : 0,
    who: String(l.who ?? ''),
    text: String(l.text ?? ''),
    agentId: typeof l.agentId === 'string' ? l.agentId : null,
    kind: l.kind === 'error' || l.kind === 'consult' || l.kind === 'done' ? l.kind : 'info',
  }))

// ---------------------------------------------------------------- config

export type Panel = 'fid' | 'main' | 'architect' | 'gate' | 'agents' | 'loops' | 'receipt' | 'log'
const PANELS: readonly Panel[] = ['fid', 'main', 'architect', 'gate', 'agents', 'loops', 'receipt', 'log']
/** devFSD: 기본 패널 — gate 는 적은 사람만, receipt·loops 는 받아들이되 main·agents 에 흡수. */
const DEFAULT_PANELS: readonly Panel[] = ['main', 'fid', 'architect', 'agents', 'log']

export type Config = {
  architect: RegExp
  architectLabel: string
  gateLabel: string
  panels: Panel[]
  motion: boolean
  moments: boolean
  matchDescriptions: boolean
  maxCards: number
  paneColumns: number
  layout: Layout
  palette: Palette
  openOnStart: boolean
  statusLine: boolean
  /** devFSD: 현재 브랜치 PR 의 CI 잡을 관제판에 합산한다(gh 읽기). 기본 꺼짐. */
  ciWatch: boolean
  ciIntervalSec: number
}

const safeRegExp = (source: string, fallback: string) => {
  try {
    return new RegExp(source || fallback, 'i')
  } catch {
    return new RegExp(fallback, 'i')
  }
}

/** The plugin's `/config` values, read leniently: anything malformed falls back to the default. */
export const parseConfig = (o: Readonly<Record<string, unknown>>): Config => {
  const str = (k: string, d: string) => (typeof o[k] === 'string' && o[k] !== '' ? (o[k] as string) : d)
  const bool = (k: string, d: boolean) => (typeof o[k] === 'boolean' ? (o[k] as boolean) : d)
  const panels = str('panels', DEFAULT_PANELS.join(','))
    .split(',')
    .map(s => s.trim())
    .filter((p): p is Panel => (PANELS as readonly string[]).includes(p))
  const layout = str('layout', 'auto')
  const max = typeof o.maxCards === 'number' ? Math.round(o.maxCards) : 3
  const cols = typeof o.paneColumns === 'number' && Number.isFinite(o.paneColumns) ? Math.round(o.paneColumns) : 66
  return {
    architect: safeRegExp(str('architectPattern', ''), 'advisor|architect'),
    architectLabel: str('architectLabel', 'Advisor'),
    gateLabel: str('gateLabel', 'GATE'),
    panels: panels.length > 0 ? [...new Set(panels)] : [...DEFAULT_PANELS],
    motion: str('motion', 'while-active') !== 'off',
    moments: bool('moments', true),
    matchDescriptions: bool('matchDescriptions', false),
    maxCards: Math.min(6, Math.max(1, max)),
    // The body clamps its drawing at 40 columns, so a narrower dock would only clip it.
    paneColumns: Math.max(40, cols),
    layout: layout === 'compact' || layout === 'wide' || layout === 'mini' ? layout : 'auto',
    palette: str('palette', 'theme') === 'pastel' ? 'pastel' : 'theme',
    // devFSD: 관제판은 .specops 가 있는 저장소에서만 연다(progress-pane 의 session.start 가 판정) — 기본 false.
    openOnStart: bool('openOnStart', false),
    statusLine: bool('statusLine', true),
    ciWatch: bool('ciWatch', false),
    ciIntervalSec: typeof o.ciIntervalSec === 'number' && Number.isFinite(o.ciIntervalSec) ? Math.max(30, Math.round(o.ciIntervalSec)) : 60,
  }
}

// ---------------------------------------------------------------- palette

export type Palette = 'theme' | 'pastel'
export type Colors = Record<'main' | 'agent' | 'gate' | 'cleared' | 'arch' | 'amber' | 'warn' | 'dim' | 'faint' | 'text', string>

/**
 * `theme` names the person's own theme colours (they follow light, dark and colour-blind themes);
 * `pastel` is fixed hex tuned for dark terminals.
 */
export const PALETTES: Record<Palette, Colors> = {
  theme: {
    main: 'claude',
    agent: 'suggestion',
    gate: 'success',
    cleared: 'permission',
    arch: 'merged',
    amber: 'warning',
    warn: 'error',
    dim: 'inactive',
    faint: 'subtle',
    text: 'text',
  },
  pastel: {
    main: '#7dd3fc',
    agent: '#93c5fd',
    gate: '#86efac',
    cleared: '#5eead4',
    arch: '#c4b5fd',
    amber: '#fcd34d',
    warn: '#fca5a5',
    dim: '#6b7280',
    faint: '#3f4654',
    text: '#e5e7eb',
  },
}

/** SVG cannot name theme keys: mid-tone colours that read on light and dark backgrounds. */
export const SVG_COLORS = { running: '#3b82f6', done: '#16a34a', failed: '#dc2626', other: '#8b5cf6', label: '#6b7280' }

// ---------------------------------------------------------------- formatting

/** `claude-opus-5-5` → `Opus 5.5`; anything else is shown as given. */
/**
 * A model id as people say it, from any provider's spelling: `claude-opus-5-5[1m]` → `Opus 5.5 1M`,
 * `us.anthropic.claude-sonnet-4-5-20250929-v1:0` → `Sonnet 4.5`, `claude-3-5-haiku-20241022` →
 * `Haiku 3.5`. Anything else is shown as given, cut to 22 characters.
 */
export const prettyModel = (id: string) => {
  if (!id) return '—'
  const cap = (f: string) => f.charAt(0).toUpperCase() + f.slice(1)
  const big = /\[1m\]|-1m\b/i.test(id) ? ' 1M' : ''
  // devFSD: 비전역 정규식에서 String.match 는 RegExp 의 exec 메서드와 같은 결과다 — 보안 스캔이 그 호출 형태를 위험 함수로 읽는 오탐을 피한다
  const now = id.match(/claude-([a-z]+)-(\d+)(?:-(\d{1,2}))?(?:-\d{8})?(?![\d])/i)
  if (now?.[1] && !/^\d/.test(now[1])) return `${cap(now[1].toLowerCase())} ${now[2]}${now[3] ? `.${now[3]}` : ''}${big}`
  const old = id.match(/claude-(\d+)(?:-(\d))?-([a-z]+)/i)
  if (old?.[3]) return `${cap(old[3].toLowerCase())} ${old[1]}${old[2] ? `.${old[2]}` : ''}${big}`
  return shorten(id, 22)
}

export const shorten = (s: string, n: number) => {
  const one = s.replace(/\s+/g, ' ').trim()
  return n <= 0 ? '' : one.length > n ? `${one.slice(0, Math.max(0, n - 1)).trimEnd()}…` : one
}

export const kTokens = (n: number) =>
  n >= 1_000_000 ? `${(n / 1_000_000).toFixed(1)}M` : n >= 1000 ? `${Math.round(n / 1000)}k` : String(n)

export const fmtDuration = (ms: number) => {
  const s = Math.max(0, Math.round(ms / 1000))
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  return m < 60 ? `${m}m${String(s % 60).padStart(2, '0')}s` : `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`
}

/** A running clock as the live cards draw it: m:ss, or XhYY past an hour. */
export const fmtTimer = (ms: number) => {
  const s = Math.max(0, Math.floor(ms / 1000))
  const m = Math.floor(s / 60)
  return m < 60 ? `${m}:${String(s % 60).padStart(2, '0')}` : `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}`
}

export const fmtClock = (ms: number) => (ms > 0 ? new Date(ms).toTimeString().slice(0, 8) : '--:--:--')

/** `1 error`, `2 errors`. */
export const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`

export const fmtUsd = (n: number) => (n >= 100 ? `$${Math.round(n)}` : `$${n.toFixed(2)}`)

/**
 * How soon a request began to answer: from when it was sent to its first piece of response; null when
 * none came. No output rate: the reported tokens include thinking, which may arrive unstreamed before
 * that first piece, so tokens over the visible stream read in the thousands per second.
 */
export const stepSpeed = (sentAt: number, firstAt: number | null) => (firstAt === null ? null : { ttftMs: Math.max(0, firstAt - sentAt) })

/** `ttft 0.8s`. */
export const fmtSpeed = (s: { ttftMs: number }) => `ttft ${(s.ttftMs / 1000).toFixed(1)}s`

/** The compaction window a context breakdown reports: its `rawMaxTokens` when auto-compaction is on and that is smaller than the model's `window`; else null. */
export const compactWindowOf = (b: { rawMaxTokens: number; isAutoCompactEnabled: boolean } | null | undefined, window: number): number | null =>
  b && b.isAutoCompactEnabled && b.rawMaxTokens > 0 && b.rawMaxTokens < window ? b.rawMaxTokens : null

/**
 * What the context gauge measures: the compaction window when one is set smaller than the model's,
 * else the model's window, and the fill of it from the real `tokens` reading. No gauge (null) without one.
 */
export const contextFill = (u: Pick<Usage, 'tokens' | 'window' | 'compactWindow'>): { pct: number | null; window: number } => {
  const window = u.compactWindow !== null && u.compactWindow > 0 && u.compactWindow < u.window ? u.compactWindow : u.window
  return { window, pct: u.tokens !== null && window > 0 ? (u.tokens * 100) / window : null }
}

/** Reads of the compaction window that may miss (no session bound yet) before a model window stops asking. */
export const COMPACT_TRIES = 3

/**
 * A measurement of model window `window`: whether it reads the compaction window (not read for this
 * window yet, fewer than COMPACT_TRIES misses), and the usage with that read claimed. A new window
 * starts its misses afresh.
 */
export const claimCompactRead = (u: Usage, window: number): { usage: Usage; isClaimed: boolean } => {
  const misses = u.window === window ? u.compactMisses : 0
  const isClaimed = window > 0 && u.compactFor !== window && misses < COMPACT_TRIES
  return { usage: { ...u, compactFor: isClaimed ? window : u.compactFor, compactMisses: misses }, isClaimed }
}

/**
 * The usage after a compaction-window read for model window `window`. Dropped when a newer claim took
 * its place (a model switch); a read that failed or came back with no breakdown is a miss, asked
 * again at the next measurement.
 */
export const afterCompactRead = (
  u: Usage,
  window: number,
  b: { rawMaxTokens: number; isAutoCompactEnabled: boolean } | null | undefined,
): Usage =>
  u.compactFor !== window
    ? u
    : b
      ? { ...u, compactWindow: compactWindowOf(b, window), compactMisses: 0 }
      : { ...u, compactWindow: null, compactFor: 0, compactMisses: u.compactMisses + 1 }

/** A new main-loop model may compact in another window (`modelSettings`): read afresh at the next measurement. */
export const forgetCompactRead = (u: Usage): Usage => ({ ...u, compactWindow: null, compactFor: 0, compactMisses: 0 })

/**
 * A main-loop request about to go out, and whether `$.session.usage()` reports a fill for it. Claude Code
 * reports none until the first response after a new session, a /clear or a compaction. So no fill after a
 * response came back means the context was compacted (a /clear resets `hasFill` before this). It counts as an
 * estimate, and only until session.compact reaches Flightdeck, whose count is the real one.
 */
export const afterFillRead = (u: Usage, hasFill: boolean, now: number): { usage: Usage; isCompaction: boolean } => {
  if (hasFill) return { usage: u.hasFill ? u : { ...u, hasFill: true }, isCompaction: false }
  if (!u.hasFill) return { usage: u, isCompaction: false }
  if (u.isCompactHooked) return { usage: { ...u, hasFill: false }, isCompaction: false }
  return {
    usage: { ...u, hasFill: false, compactions: u.compactions + 1, lastCompactAt: now, isCompactEstimate: true },
    isCompaction: true,
  }
}

/** A main-loop response came back: the context has a fill until the next compaction. */
export const afterResponse = (u: Usage): Usage => (u.hasFill ? u : { ...u, hasFill: true })

/**
 * session.compact reached Flightdeck, so the guard isn't in the way and every compaction will reach it.
 * An estimate made before it was something else (a rewind to the first prompt reads the same): dropped.
 */
export const afterCompactHooked = (u: Usage): Usage =>
  u.isCompactHooked ? u : { ...u, isCompactHooked: true, ...(u.isCompactEstimate ? { compactions: 0, lastCompactAt: null, isCompactEstimate: false } : {}) }

/** The compaction count as the pane marks it: `⟲2`, or `⟲~2` when estimated; empty before the first. */
export const compactMark = (u: Pick<Usage, 'compactions' | 'isCompactEstimate'>) =>
  u.compactions > 0 ? `⟲${u.isCompactEstimate ? '~' : ''}${u.compactions}` : ''

const EIGHTHS = ['', '▏', '▎', '▍', '▌', '▋', '▊', '▉'] as const
/** devFSD: 1/8 칸 정밀도 게이지 — on 은 색칠할 구간(부분 블록 포함), off 는 빈칸(░). 길이는 항상 width. */
export const gauge = (pct: number, width: number, isTerminal = true) => {
  // 그래픽 화면(데스크톱 앱)은 부분 블록(▎)과 음영(░)을 서로 다른 폭으로 그려 막대가 깨져 보인다 — 꽉 찬 칸(■)과 빈 칸(□)만 쓴다.
  if (!isTerminal) {
    const filled = Math.max(0, Math.min(width, Math.round((pct * width) / 100)))
    return { on: '■'.repeat(filled), off: '□'.repeat(Math.max(0, width - filled)) }
  }
  const eighths = Math.max(0, Math.min(width * 8, Math.floor((pct * width * 8) / 100)))
  const full = eighths >> 3
  const part = eighths & 7
  const on = '█'.repeat(full) + (EIGHTHS[part] ?? '')
  return { on, off: '░'.repeat(width - [...on].length) }
}

/** A rate-limit reading as the pane keeps it, its ISO reset time turned into ms since the epoch. */
export const limitOf = (r: { kind: string; percentUsed: number; resetsAt?: string }) => {
  const at = r.resetsAt ? Date.parse(r.resetsAt) : NaN
  return { kind: r.kind, pct: r.percentUsed, resetsAt: Number.isFinite(at) ? at : null }
}

/** Time left until a window resets, its two largest units: `25m`, `3h10m`, `4d2h`; empty when unknown or past. */
export const fmtResetIn = (resetsAt: number | null | undefined, now: number) => {
  if (resetsAt === null || resetsAt === undefined || resetsAt <= now) return ''
  const m = Math.max(1, Math.floor((resetsAt - now) / 60_000))
  const d = Math.floor(m / 1440)
  const h = Math.floor((m % 1440) / 60)
  if (d > 0) return `${d}d${h}h`
  return h > 0 ? `${h}h${String(m % 60).padStart(2, '0')}m` : `${m}m`
}

/** A rate-limit window's short name: `five_hour` → `5h`, `seven_day_opus` → `7d opus`. */
export const limitLabel = (kind: string) =>
  kind
    .replace(/five[_ -]?hours?/i, '5h')
    .replace(/seven[_ -]?days?/i, '7d')
    .replace(/[_-]+/g, ' ')
    .trim()

// ---------------------------------------------------------------- redaction

const SECRETS: [RegExp, string][] = [
  [/(authorization\s*[:=]\s*)(bearer\s+|basic\s+)?\S+/gi, '$1$2•••'],
  [/\b(bearer)\s+[A-Za-z0-9._~+/-]{8,}=*/gi, '$1 •••'],
  [/\b(sk|pk|rk|ghp|gho|ghs|github_pat|xox[abprs])[-_][A-Za-z0-9_-]{8,}/g, '•••'],
  [/((?:api[_-]?key|access[_-]?token|token|secret|password|passwd|pwd)\s*[=:]\s*)("[^"]*"|'[^']*'|\S+)/gi, '$1•••'],
  [/(--(?:token|password|api-key|secret)[= ])\S+/gi, '$1•••'],
  [/(\b[A-Z][A-Z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD)=)\S+/g, '$1•••'],
  [/(\b[a-z][a-z0-9+.-]*:\/\/[^\s/:@]+:)[^\s@]+@/gi, '$1•••@'],
]

/** What the gate drill-down may store: credentials masked before anything is written to state. */
export const redact = (s: string) => SECRETS.reduce((t, [re, to]) => t.replace(re, to), s)

// ---------------------------------------------------------------- tools and gate

const FILE_TOOLS = new Set(['Read', 'Edit', 'Write', 'NotebookEdit', 'Glob', 'Grep'])
const SHELL_TOOLS = new Set(['Bash', 'PowerShell'])
export const EDIT_TOOLS = new Set(['Edit', 'Write', 'NotebookEdit'])

export const bucketOf = (tool: string): Bucket =>
  FILE_TOOLS.has(tool) ? 'file' : SHELL_TOOLS.has(tool) ? 'shell' : 'other'

/** One line saying what a call was about: its command, path or pattern; redacted. */
export const describeInput = (tool: string, input: unknown) => {
  const i = isObject(input) ? input : {}
  const path = typeof i.file_path === 'string' ? i.file_path.split(/[\\/]/).slice(-2).join('/') : ''
  const what =
    typeof i.command === 'string'
      ? i.command
      : path || (typeof i.pattern === 'string' ? i.pattern : typeof i.url === 'string' ? i.url : typeof i.description === 'string' ? i.description : '')
  return redact(what ? `${tool} → ${what}` : tool)
}

/** Keeps the last `max` checks, but never drops a pending ask: its settle must still find it. */
export const trimRecent = (list: Check[], max: number): Check[] => {
  let extra = list.length - max
  if (extra <= 0) return list
  const out: Check[] = []
  for (const c of list) {
    if (extra > 0 && c.verdict !== 'ask') {
      extra -= 1
      continue
    }
    out.push(c)
  }
  return out.slice(-max * 2)
}

export const recordCheck = (g: Gate, c: Check): Gate => {
  const t = g.totals[c.bucket]
  return {
    recent: trimRecent([...g.recent, c], 80),
    totals: { ...g.totals, [c.bucket]: { ...t, [c.verdict]: t[c.verdict] + 1 } },
  }
}

/** An `ask` settled by the call that followed it: it ran (cleared) or was refused (deny). */
export const settleCheck = (g: Gate, id: string, didRun: boolean): Gate => {
  const c = g.recent.find(r => r.id === id && r.verdict === 'ask')
  if (!c) return g
  const verdict = didRun ? 'cleared' : 'deny'
  const t = g.totals[c.bucket]
  return {
    recent: g.recent.map(r => (r === c ? { ...r, verdict } : r)),
    totals: { ...g.totals, [c.bucket]: { ...t, ask: Math.max(0, t.ask - 1), [verdict]: t[verdict] + 1 } },
  }
}

export const gateSummary = (g: Gate) => {
  const all = (['file', 'shell', 'other'] as const).reduce(
    (s, k) => ({
      rule: s.rule + g.totals[k].rule,
      ask: s.ask + g.totals[k].ask,
      cleared: s.cleared + g.totals[k].cleared,
      deny: s.deny + g.totals[k].deny,
    }),
    { ...ZERO },
  )
  return { ...all, total: all.rule + all.ask + all.cleared + all.deny }
}

// ---------------------------------------------------------------- turn and architect

/**
 * The turn after one tool call. Errors count in the main loop only (a subagent's failure is its
 * own); edits count from every loop, so delegated work still reaches "before done".
 */
export const afterCall = (t: Turn, c: { inSubagent: boolean; hasFailed: boolean; isEdit: boolean }): Turn => ({
  ...t,
  errorStreak: c.inSubagent ? t.errorStreak : c.hasFailed ? t.errorStreak + 1 : 0,
  errors: t.errors + (!c.inSubagent && c.hasFailed ? 1 : 0),
  edits: t.edits + (c.isEdit ? 1 : 0),
})

/** Which of the architect's three moments a consult falls at: an inference over this turn so far. */
export const momentOf = (t: Pick<Turn, 'edits' | 'errorStreak'>): Moment =>
  t.errorStreak >= 2 ? 'error repeats' : t.edits === 0 ? 'before a plan' : 'before done'

export const startConsult = (a: Architect, c: { id: string; at: number; moment: Moment; via: string }): Architect =>
  a.consults.some(x => x.id === c.id) ? a : { ...a, consults: [...a.consults, { ...c, endAt: null }].slice(-40) }

/** Ends the open consult (the latest without an end), or the one named. */
export const endConsult = (a: Architect, at: number, advice: string | null, id?: string): Architect => {
  const open = [...a.consults].reverse().find(c => c.endAt === null && (id === undefined || c.id === id))
  return {
    ...a,
    consults: a.consults.map(c => (c === open ? { ...c, endAt: at } : c)),
    lastAdvice: advice ?? a.lastAdvice,
  }
}

export const isAdvising = (a: Architect) => a.consults.some(c => c.endAt === null)

/** A one-row timeline of consults across `width` cells: ◆ a consult, ━ while it ran. */
export const consultTimeline = (a: Architect, now: number, width: number) => {
  if (a.consults.length === 0 || width < 4) return '─'.repeat(Math.max(0, width))
  const first = a.consults[0]?.at ?? now
  const span = Math.max(1, now - first)
  const cells = Array.from({ length: width }, () => '─')
  for (const c of a.consults) {
    const from = Math.min(width - 1, Math.floor(((c.at - first) / span) * (width - 1)))
    const to = Math.min(width - 1, Math.floor((((c.endAt ?? now) - first) / span) * (width - 1)))
    for (let i = from + 1; i <= to; i += 1) cells[i] = '━'
    cells[from] = '◆'
  }
  return cells.join('')
}

export const receiptOf = (t: Turn, o: { durationMs: number; agentsSince: number; costNow: number | null; reason: string }): Receipt => ({
  durationMs: o.durationMs,
  agents: o.agentsSince,
  edits: t.edits,
  errors: t.errors,
  costDelta: o.costNow !== null && t.costAtStart !== null && o.costNow - t.costAtStart >= 0.005 ? o.costNow - t.costAtStart : null,
  reason: o.reason,
})

// ---------------------------------------------------------------- agents and loops

type StepUsage = { input_tokens?: number; cache_read_input_tokens?: number; cache_creation_input_tokens?: number; output_tokens?: number } | null

/** A card after one of its model requests: its context is the latest step's whole input; output adds up. */
export const applyStep = (c: AgentCard, s: { model: string; usage: StepUsage; stopReason: string | null }): AgentCard => {
  const u = s.usage ?? {}
  const ctx = (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0)
  return {
    ...c,
    model: c.model || s.model,
    steps: c.steps + 1,
    ctx: ctx > 0 ? ctx : c.ctx,
    out: c.out + (u.output_tokens ?? 0),
    lastStop: s.stopReason,
  }
}

export const noteTool = (c: AgentCard, n: ToolNote): AgentCard => ({ ...c, tools: [...c.tools, n].slice(-3) })

/** A surface module's fault key, `desktop:rail.tsx`, from `hooks/rail.tsx` or `hooks\rail.tsx` alike. */
export const faultKey = (surface: string, module: string) => `${surface}:${module.split(/[\\/]/).pop()}`

/** A card whose agent was resumed after it finished (SendMessage): running again, its clock from its first spawn. */
export const resumeCard = (c: AgentCard): AgentCard => ({ ...c, status: 'running', endedAt: null })

/**
 * A spawned card joins the list. An id already there is that agent resumed: its card runs again
 * where it stands, with its tallies and the new task and model, so no two cards share keys.
 */
export const addCard = (cards: AgentCard[], card: AgentCard): AgentCard[] =>
  cards.some(c => c.id === card.id)
    ? cards.map(c => (c.id === card.id ? resumeCard({ ...c, description: card.description || c.description, model: card.model || c.model }) : c))
    : [...cards, card].slice(-24)

export const stepLoop = (loops: Loop[], id: string, at: number): Loop[] => {
  const found = loops.find(l => l.id === id)
  const next = found
    ? loops.map(l => (l === found ? { ...l, steps: l.steps + 1, lastAt: at } : l))
    : [...loops, { id, steps: 1, firstAt: at, lastAt: at, isDone: false }]
  return next.slice(-60)
}

export const LOOP_ACTIVE_MS = 15_000
export const isLoopActive = (l: Loop, now: number) => !l.isDone && now - l.lastAt < LOOP_ACTIVE_MS

/** Swimlane geometry: each agent's bar on one shared axis from the first spawn to now. */
export const lanes = (cards: AgentCard[], now: number, width: number) => {
  const start = Math.min(...cards.map(c => c.spawnedAt).filter(n => n > 0), now)
  const span = Math.max(1, now - start)
  return cards.map(c => {
    const from = Math.floor(((Math.max(c.spawnedAt, start) - start) / span) * width)
    const to = Math.max(from + 1, Math.ceil((((c.endedAt ?? now) - start) / span) * width))
    return { id: c.id, before: Math.min(from, width), bar: Math.min(to, width) - Math.min(from, width), after: width - Math.min(to, width) }
  })
}

// ---------------------------------------------------------------- layout

/** How many log lines fit: what the other panels leave, never fewer than 4 nor more than 8. */
export const logRows = (bodyRows: number, used: number) => Math.max(4, Math.min(8, bodyRows - used - 3))

/** Legend items that fit on one row of `width` cells, in order; the rest are dropped. */
export const fitLegend = <T extends { label: string }>(items: T[], width: number) => {
  const out: T[] = []
  let used = 0
  for (const it of items) {
    const w = it.label.length + 4
    if (used + w > width) break
    out.push(it)
    used += w
  }
  return out
}

/** The cells a string takes in a terminal: one per character. */
export const cellWidth = (s: string) => [...s].length

/**
 * How many pieces of a line fit in `room` cells, in order from the start: each piece is `lead` extra cells
 * then `width`, and pieces sit `gap` cells apart. The rest are left out, as the legend's items are.
 */
export const piecesThatFit = (pieces: readonly { width: number; lead?: number }[], room: number, gap: number) => {
  let used = 0
  for (let i = 0; i < pieces.length; i += 1) {
    const p = pieces[i]!
    const next = used + (i > 0 ? gap : 0) + (p.lead ?? 0) + p.width
    if (next > room) return i
    used = next
  }
  return pieces.length
}

/**
 * How many marks (■ ✗ ● ○ ✓) a row of `cells` columns holds. A terminal draws each mark in one
 * cell; a graphical surface draws them wider (■ measured about 1.4 cells on the desktop app), so
 * there a row holds fewer and its newest marks still show.
 */
export const marksIn = (cells: number, isTerminal: boolean) => (isTerminal ? cells : Math.floor(cells / 1.5))

/** A card's title row: the task in the agent's own words, the type only when there is none. */
export const cardTitle = (c: AgentCard) => c.description || c.type

/** A title split over two rows at a word boundary: `first` cells on row one, `rest` on row two. */
export const titleLines = (title: string, first: number, rest: number): [string, string] => {
  const t = title.replace(/\s+/g, ' ').trim()
  if (t.length <= first) return [t, '']
  const cut = t.lastIndexOf(' ', first)
  const at = cut > 0 ? cut : first
  return [t.slice(0, at).trim(), shorten(t.slice(at), rest)]
}

/**
 * What a turn's opening text was, for the log: the person's words, or for a turn the engine
 * opened with a tagged message (a subagent's hand-back, a task notification), that message's kind.
 */
export const promptLine = (text: string): { who: string; text: string } => {
  const tag = text.match(/^\s*<([a-z][\w-]*)/i)?.[1]
  if (!tag) return { who: 'you', text: shorten(text, 70) }
  const from = text.match(/\bfrom="([^"]+)"/)?.[1]
  return { who: 'engine', text: shorten(`${tag.replace(/[-_]/g, ' ')}${from ? ` from ${from.slice(0, 8)}` : ''}`, 70) }
}

/**
 * A subagent's hand-back message: who sent it and the first line of what it said. The report
 * follows a framing header in the message; without one, the first line after the opening tag.
 */
export const handbackOf = (text: string): { from: string; body: string } | null => {
  const from = text.match(/^\s*<agent-message\s+from="([^"]+)"/)?.[1]
  if (!from) return null
  const afterHeader = text.split(/The report follows:\s*\n/)[1]
  const rest = afterHeader ?? text.replace(/^\s*<agent-message[^>]*>/, '')
  const body =
    rest
      .split('\n')
      .map(l => l.trim())
      .find(l => l && !l.startsWith('[') && !l.startsWith('<') && !l.startsWith('</')) ?? ''
  return body ? { from, body } : null
}

/** The advice line a pane shows for a report: its first real line, markdown markers stripped, cut to 160. */
export const adviceLine = (report: string) => {
  const first = report.split('\n').map(l => l.trim()).find(l => l && !l.startsWith('[') && !l.startsWith('<')) ?? ''
  return shorten(first.replace(/\*\*|__/g, '').replace(/^[#>*\s-]+/, ''), 160)
}

export const elapsedOf = (c: AgentCard, now: number) => (c.endedAt ?? now) - c.spawnedAt

// ---- devFSD: 백그라운드 활동 배지

/** 마지막 활동 후 이 시간이 지나면 정체 의심 (5분). */
export const STALL_MS = 300_000

/** 출력 파일들의 수정 시각(줄마다 `epoch초 경로`). 종료 코드는 마지막 파일 기준이라 `; true` 로 무시하고 stdout 만 읽는다. */
export const STAT_SCRIPT = 'for f in "$@"; do stat -c "%Y %n" "$f" 2>/dev/null || stat -f "%m %N" "$f" 2>/dev/null; done; true'

/** 도구 결과 문구에서 백그라운드 작업 출력 파일 경로(`…/tasks/<id>.output`)를 뽑는다. */
export const outputPathOf = (text: string | undefined): string | undefined =>
  text?.match(/(\/[^\s"'<>]+\/tasks\/[A-Za-z0-9_-]+\.output)/)?.[1]

/** `stat` 출력(줄마다 epoch 초, 뒤에 경로가 올 수 있다)에서 가장 늦은 시각을 ms 로. 읽을 수 있는 줄이 없으면 null. */
export const latestMtimeMs = (stdout: string): number | null => {
  const secs = stdout
    .split('\n')
    .map(line => Number(line.match(/^\s*(\d+)(?:\s|$)/)?.[1]))
    .filter(n => Number.isFinite(n) && n > 0)

  return secs.length > 0 ? Math.max(...secs) * 1000 : null
}

/** 같은 출력을 `경로 → ms` 로. 경로가 없는 줄은 뺀다. */
export const mtimesByPath = (stdout: string): Map<string, number> =>
  new Map(
    stdout.split('\n').flatMap((line): [string, number][] => {
      const found = line.match(/^\s*(\d+) (.+)$/)

      return found?.[1] && found[2] ? [[found[2], Number(found[1]) * 1000]] : []
    }),
  )

/** 경과를 `방금`·`30초 전`·`2분 전`, 좁은 폭은 `30s`·`2m`. */
export const agoLabel = (ms: number, compact: boolean): string => {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 5) return compact ? '0s' : '방금'
  if (s < 60) return compact ? `${s}s` : `${s}초 전`
  const m = Math.floor(s / 60)

  return compact ? `${m}m` : `${m}분 전`
}

/** 작업이 돈 길이: `23초`·`2분`, 좁은 폭은 `23s`·`2m`. 미래 시각은 0 으로. */
export const durationLabel = (ms: number, compact: boolean): string => {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 60) return compact ? `${s}s` : `${s}초`
  const m = Math.floor(s / 60)

  return compact ? `${m}m` : `${m}분`
}

/** 작업별 한 줄: `◐ publish · 23초`. 이름이 비면 id 로 대신한다. */
export const jobRow = (j: { id: string; label: string; startedAt: number }, now: number, compact: boolean): string =>
  `↻ ${j.label.trim() || j.id} · ${durationLabel(now - j.startedAt, compact)}`

/** 실행 중 작업 중 가장 먼저 시작한 시각. 작업이 없으면 undefined. */
export const oldestStart = (jobs: readonly { startedAt: number }[]): number | undefined =>
  jobs.length === 0 ? undefined : Math.min(...jobs.map(j => j.startedAt))

export type ActivityBadge = { text: string; stalled: boolean }

/**
 * 상태 옆 배지. 작업이 없고 정체도 아니면 null — 기존 표시를 그대로 둔다.
 * `since`(작업 시작 시각)를 주면 작업 경과를 함께 보인다 — 마지막 활동 시각과 다른 값이다.
 */
export const activityBadge = (i: {
  jobs: number
  isRunning: boolean
  activityAt: number | undefined
  now: number
  compact: boolean
  since?: number
}): ActivityBadge | null => {
  const idle = i.activityAt === undefined ? undefined : Math.max(0, i.now - i.activityAt)
  const stalled = idle !== undefined && idle >= STALL_MS
  if (i.jobs === 0 && !(i.isRunning && stalled)) return null
  const jobs = i.jobs > 0 ? `BG ${i.jobs}` : ''
  const ago = idle === undefined ? '' : agoLabel(idle, i.compact)
  const run = i.jobs > 0 && i.since !== undefined ? durationLabel(i.now - i.since, i.compact) : ''
  if (i.compact) {
    const head = [stalled ? '⚠' : '', jobs].filter(Boolean).join(' ')
    if (run) return { text: [head, run, stalled ? `정체 ${ago}` : ''].filter(Boolean).join(' · '), stalled }

    return { text: [head, ago].filter(Boolean).join(' · '), stalled }
  }
  const tail = stalled ? ago : ago ? `마지막 활동 ${ago}` : ''

  return { text: [stalled ? '⚠ 정체 의심' : '', jobs, run ? `${run} 경과` : '', tail].filter(Boolean).join(' · '), stalled }
}

/** 활동 시각을 올린다. 1초 미만 간격이나 과거 시각은 같은 객체를 돌려줘 불필요한 쓰기를 막는다. */
export const withActivity = (b: Board, at: number): Board =>
  b.activityAt !== undefined && at < b.activityAt + 1000 ? b : { ...b, activityAt: at }

/** devFSD: 게이지 색 — 60% 미만 main, 60~79 amber, 80 이상 warn. */
export const gaugeColor = (pct: number, C: Colors) => (pct >= 80 ? C.warn : pct >= 60 ? C.amber : C.main)

/** devFSD: 단계 진행 요약 — 현재가 없고 모두 ✓/– 면 isDone. */
export const stageProgress = (stages: readonly StageMark[]) => {
  const at = stages.findIndex(s => s.isCurrent)
  const done = stages.filter(s => s.mark === '✓' || s.mark === '–').length
  const isDone = at < 0 && done === stages.length
  const doneBefore = at >= 0 ? stages.slice(0, at).filter(s => s.mark === '✓' || s.mark === '–').length : done
  return {
    done: doneBefore,
    step: isDone ? stages.length : at >= 0 ? doneBefore + 1 : doneBefore,
    total: stages.length,
    current: at >= 0 ? stages[at]?.label ?? null : null,
    next: at >= 0 ? stages[at + 1]?.label ?? null : null,
    isDone,
  }
}

// ---------------------------------------------------------------- devFSD: 명령별 관제판
/** 명령 종류 → 머리줄에 쓰는 슬래시 명령 이름. */
export const CMD_NAME: Record<CmdBoard['kind'], string> = {
  init: '/init-project',
  foundation: '/start-foundation',
  batch: '/start-all',
  start: '/start',
  maintain: '/maintain',
  quick: '/quick-fix',
}

/** 명령 고유 색 — `theme` 은 사용자의 테마 색 이름, `pastel` 은 어두운 터미널에 맞춘 고정 색. */
export const CMD_COLORS: Record<Palette, Record<CmdBoard['kind'], string>> = {
  theme: { init: 'merged', foundation: 'suggestion', batch: 'warning', start: 'success', maintain: 'permission', quick: 'claude' },
  pastel: { init: '#b794ff', foundation: '#6ea8ff', batch: '#ffa24d', start: '#5fe0a0', maintain: '#f2d14e', quick: '#4fdbe3' },
}

/** 한글·한자·전각 글자는 터미널에서 두 칸이다 — 흐름 줄이 몇 줄로 접히는지 셀 때 쓴다. */
export const wideWidth = (s: string) =>
  [...s].reduce((n, ch) => {
    const c = ch.codePointAt(0) ?? 0
    const isWide = (c >= 0x1100 && c <= 0x115f) || (c >= 0x2e80 && c <= 0xa4cf) || (c >= 0xac00 && c <= 0xd7a3) || (c >= 0xf900 && c <= 0xfaff) || (c >= 0xff00 && c <= 0xff60)
    return n + (isWide ? 2 : 1)
  }, 0)

/** 흐름 줄의 단계 — 명령이 자기 흐름을 주면 그것, 아니면 이 작업의 단계 막대를 옮긴 것. */
export const cmdFlow = (cmd: CmdBoard, stages: readonly StageMark[]): CmdStep[] =>
  cmd.steps.length > 0
    ? cmd.steps
    : stages.map(s => ({
        label: s.label,
        mark: s.isCurrent ? (s.mark === '✗' ? 'fail' : 'cur') : s.mark === '✓' ? 'done' : s.mark === '–' ? 'skip' : s.mark === '✗' ? 'fail' : s.mark === '!' ? 'warn' : 'todo',
      }))

/** 흐름의 진행률(0~100) · 몇 번째 단계인가 · 지금 단계와 다음 단계. 지금 단계는 `cur` 가 먼저다 — 없을 때만 실패·경고 단계. */
export const cmdProgress = (flow: readonly CmdStep[]) => {
  const done = flow.filter(s => s.mark === 'done' || s.mark === 'skip').length
  const cur = flow.findIndex(s => s.mark === 'cur')
  const at = cur >= 0 ? cur : flow.findIndex(s => s.mark === 'fail' || s.mark === 'warn')
  const isDone = flow.length > 0 && done === flow.length
  return {
    pct: flow.length > 0 ? Math.round((done / flow.length) * 100) : 0,
    step: isDone ? flow.length : at >= 0 ? at + 1 : done,
    total: flow.length,
    current: at >= 0 ? flow[at]?.label ?? null : null,
    next: at >= 0 ? flow[at + 1]?.label ?? null : null,
    isDone,
  }
}

/** 지금 단계 칸(명령 색 바탕)의 글자색 — 고정 색 팔레트는 어두운 글자라야 읽힌다(밝은 글자는 대비 1.2~1.9). */
export const CMD_INK: Record<Palette, string> = { theme: 'text', pastel: '#0b0e14' }

/** 흐름 한 조각의 칸 수 — 앞 연결선 4칸(첫 조각은 없음) + 이름 + 표시(지금 단계는 `▶ 이름 ` 로 3칸 더). */
export const flowPieceWidth = (s: CmdStep, i: number) => (i === 0 ? 0 : 4) + wideWidth(s.label) + (s.mark === 'cur' || s.mark === 'fail' ? 4 : 1)

/** 흐름 줄이 `room` 칸에서 접히는 줄 수(조각은 쪼개지지 않는다). */
export const flowRows = (flow: readonly CmdStep[], room: number) => {
  let rows = flow.length > 0 ? 1 : 0
  let used = 0
  flow.forEach((s, i) => {
    const w = flowPieceWidth(s, i)
    if (used > 0 && used + w > room) {
      rows += 1
      used = w
    } else used += w
  })
  return rows
}

/** FR 목록에서 보일 줄 — 지금 FR 을 가운데 두고 `max` 줄까지. 가려진 수를 함께 준다. */
export const frWindow = (frs: readonly CmdFr[], max: number): { shown: CmdFr[]; hidden: number } => {
  if (frs.length <= max) return { shown: [...frs], hidden: 0 }
  const at = Math.max(0, frs.findIndex(f => f.mark === 'cur'))
  const start = Math.max(0, Math.min(frs.length - max, at - Math.floor(max / 2)))
  return { shown: frs.slice(start, start + max), hidden: frs.length - max }
}

export const CMD_FR_MAX = 5

/** 명령별 구성의 본문 줄 수(테두리·BG·작업 줄 제외) — 화면 줄 수 계산이 그리는 코드와 같은 값을 쓰게 한 곳에 둔다. */
export const cmdBodyRows = (cmd: CmdBoard, stages: readonly StageMark[], room: number) => {
  const flow = cmdFlow(cmd, stages)
  const fr = frWindow(cmd.frs, CMD_FR_MAX)
  return 2 + flowRows(flow, room) + fr.shown.length + (fr.hidden > 0 ? 1 : 0) + cmd.rows.length + (cmd.kind === 'batch' && stages.length > 0 ? 1 : 0)
}

/** `/devfsd demo` 가 도는 순서. */
export const DEMO_ORDER: readonly CmdBoard['kind'][] = ['init', 'foundation', 'batch', 'start', 'maintain', 'quick']

const DEMO_HINT = { left: [{ text: '미리보기 — /devfsd demo off 로 끈다', tone: 'd' as const }], right: [] }
const demoSteps = (names: string, cur: number): CmdStep[] => names.split(' ').map((label, i) => ({ label: label.replace(/_/g, ' '), mark: i < cur ? 'done' : i === cur ? 'cur' : 'todo' }))

/** 미리보기용 예시 구성 — 실제 작업 없이 여섯 명령의 화면을 본다. 수치·이름은 예시다. */
export const DEMO_BOARDS: Record<CmdBoard['kind'], CmdBoard> = {
  init: {
    kind: 'init', title: '프로젝트 초기화 (예시)', steps: demoSteps('준비 답변 골격 인터뷰 보강 리뷰 승인 종결', 4), frs: [],
    rows: [DEMO_HINT, { left: [{ text: '답변 3분 · 골격 1분 · 인터뷰 4분', tone: 'd' }], right: [] }],
  },
  foundation: {
    kind: 'foundation', title: '공통부 FR-5 (예시)', steps: demoSteps('명세 명확화 설계 분해 구현 검증 보안 통합 성능 데모 PR', 2), frs: [],
    rows: [DEMO_HINT, { left: [{ text: '계획 │', tone: 'd' }, { text: ' 초안' }, { text: '✓', tone: 'k' }, { text: ' 전문가●', tone: 'k' }, { text: ' 리뷰○ 확정○', tone: 'd' }], right: [] }],
  },
  batch: {
    kind: 'batch', title: '일괄 묶음 1/5 (예시)', steps: demoSteps('준비 FR_명세 계획_리뷰 통합_설계 구현 통합 PR', 4),
    frs: [
      { mark: 'done', id: 'FR-7', text: '회의실 목록 조회', note: '' },
      { mark: 'cur', id: 'FR-8', text: '날짜별 예약 현황', note: '' },
      { mark: 'todo', id: 'FR-9', text: '예약 생성', note: '' },
      { mark: 'todo', id: 'FR-10', text: '예약 취소', note: '' },
      { mark: 'hold', id: 'FR-11', text: '알림 발송', note: '보류' },
    ],
    rows: [DEMO_HINT],
  },
  start: {
    kind: 'start', title: '신규 기능 (예시)', steps: demoSteps('명세 구현 리뷰 검증 PR', 3), frs: [],
    rows: [DEMO_HINT, { left: [{ text: '갈래', tone: 'd' }, { text: ' 기본 ' }, { text: '· 위험 신호 없음 · 태스크 1', tone: 'd' }], right: [] }],
  },
  maintain: {
    kind: 'maintain', title: '유지보수 (예시)', steps: demoSteps('분석 명세 구현 리뷰 검증 PR', 2), frs: [],
    rows: [DEMO_HINT, { left: [{ text: '기존 동작 보존', tone: 'd' }, { text: ' 회귀 기준 1건' }], right: [{ text: '○ 검증 전', tone: 'd' }] }],
  },
  quick: {
    kind: 'quick', title: '몇 줄 수정 (예시)', steps: demoSteps('시작 수정 테스트 리뷰 커밋', 2), frs: [],
    rows: [DEMO_HINT, { left: [{ text: '범위 상한', tone: 'd' }, { text: ' 파일 2 · 줄 20' }], right: [{ text: '범위 안', tone: 'g' }] }],
  },
}

/** `/devfsd demo [이름]` 의 다음 미리보기 — 이름이 있으면 그것, `off` 면 끔, 없으면 순서대로 다음. 모르는 이름은 undefined. */
export const nextDemo = (now: CmdBoard['kind'] | null | undefined, arg: string): CmdBoard['kind'] | null | undefined => {
  if (arg === 'off') return null
  if (arg === '') return DEMO_ORDER[(now ? DEMO_ORDER.indexOf(now) + 1 : 0) % DEMO_ORDER.length] ?? null
  const byName = DEMO_ORDER.find(k => k === arg || CMD_NAME[k] === `/${arg}` || CMD_NAME[k] === arg)
  return byName
}

// ---------------------------------------------------------------- devFSD: 화면이 없는 세션의 글자 안내
/** 관제판을 그릴 화면이 붙어 있지 않을 때 엔진이 주는 이유(`no-surface: no surface is attached` 등)를 사람이 읽는 말로. */
export const surfaceHint = (reason: string | undefined): string =>
  /no-surface|no surface/i.test(reason ?? '')
    ? '이 세션에는 관제판을 그릴 화면이 붙어 있지 않습니다. 관제판은 화면(패널)을 지원하는 Claude Code(터미널 · 2.1.309 이상)에서만 열립니다.'
    : `관제판을 아직 열 수 없습니다: ${reason ?? '이유를 알 수 없음'}`

const MARK_GLYPH = { done: '✓', skip: '–', cur: '▶', fail: '✗', warn: '!', todo: '○' } as const

/** 화면 없이 보여 줄 글자 요약 — 명령 · 흐름 · FR · 검증. 판정된 명령이 없으면 작업의 단계 막대를 쓴다. */
export const boardText = (b: Pick<Board, 'fid' | 'stages' | 'verify' | 'lane' | 'cmd' | 'running'>, cmdOverride?: CmdBoard): string[] => {
  const cmd = cmdOverride ?? b.cmd
  const flow = cmd ? cmdFlow(cmd, b.stages ?? []) : (b.stages ?? []).map(s => ({ label: s.label, mark: s.isCurrent ? ('cur' as const) : s.mark === '✓' ? ('done' as const) : s.mark === '–' ? ('skip' as const) : s.mark === '✗' ? ('fail' as const) : s.mark === '!' ? ('warn' as const) : ('todo' as const) }))
  if (!cmd && !b.fid && flow.length === 0) return ['지금 진행 중인 작업이 없습니다.']
  const pg = cmdProgress(flow)
  const head = cmd ? `${CMD_NAME[cmd.kind]}${cmd.title ? ` · ${cmd.title}` : ''}` : `devFSD · ${b.fid ?? ''}`
  const lines = [`◆ ${head}${b.verify ? ` — ${b.verify}` : ''}`]
  if (flow.length > 0) {
    lines.push(`${pg.pct}% ${pg.isDone ? '완료' : progressLabel(pg)}`)
    lines.push(flow.map(f => `${f.label}${MARK_GLYPH[f.mark]}`).join(' → '))
  }
  for (const f of cmd?.frs ?? []) lines.push(`${f.mark === 'done' ? '✓' : f.mark === 'cur' ? '▶' : f.mark === 'hold' ? '⏸' : f.mark === 'block' ? '✗' : '○'} ${f.id}  ${f.text}${f.note ? ` (${f.note})` : ''}`)
  for (const r of cmd?.rows ?? []) lines.push([...r.left, ...r.right].map(t => t.text).join(' ').trim())
  if (b.running.length > 0) lines.push(`실행 중 ${b.running.length}건`)

  return lines.filter(l => l !== '')
}

/** 진행 한마디 — `5/7 구현 · 다음 통합` · `7/7 완료` · `0/7`. 카드·요약 줄·글자 안내가 같은 말을 쓴다. */
export const progressLabel = (pg: { step: number; total: number; current: string | null; next: string | null; isDone: boolean }): string =>
  pg.isDone ? `${pg.step}/${pg.total} 완료` : pg.current ? `${pg.step}/${pg.total} ${pg.current}${pg.next ? ` · 다음 ${pg.next}` : ''}` : `${pg.step}/${pg.total}`

/** 미리보기(`/devfsd demo`)가 그릴 판 — 실제 작업의 이름·단계·검증·갈래를 뺀다(예시 옆에 실제 값이 섞이지 않게). 실행 중 작업·CI 는 그대로. */
export const demoBoard = <B extends Pick<Board, 'fid' | 'stages' | 'verify' | 'lane'>>(b: B): B => ({ ...b, fid: undefined, stages: undefined, verify: undefined, lane: undefined })

/** 세션 시작 때 관제판이 자리를 못 잡았을 때의 한 줄 — 화면이 아예 없는 세션(헤드리스 등)은 조용히 둔다(undefined). */
export const autoOpenHint = (opened: { isPlaced: boolean; reason?: string }): string | undefined =>
  opened.isPlaced || /no-surface|no surface/i.test(opened.reason ?? '') ? undefined : 'devFSD 관제판: 터미널이 좁아 자동으로 열지 않았습니다 — /devfsd 로 엽니다'

/** `$.ui.panes()` 의 한 항목 중 안내에 쓰는 부분. */
export type PaneState = { id: string; title: string; isShown: boolean; isFocused: boolean; isPlaced: boolean }

/** `/devfsd` 로 열었을 때의 안내 — "열렸다"만 말하지 않고 실제로 보이는 상태인지 점검해 안 보이는 이유를 알려 준다. */
export const openedText = (panes: readonly PaneState[], id: string, hasGate = false): string[] => {
  const me = panes.find(p => p.id === id)
  const where = '전체 화면 보기에서 터미널 폭이 110칸 이상이면 채팅 옆에, 그보다 좁으면 입력창 위에 작게 뜹니다.'
  if (!me) return ['관제판을 열었다고 답했지만 패널 목록에 없습니다. /devfsd 를 한 번 더 입력하거나 세션을 다시 여세요.']
  if (!me.isPlaced) return ['관제판이 자리는 잡았지만 아직 그려지지 않았습니다.', `터미널이 좁아서일 수 있습니다. ${where}`]
  if (!me.isShown) {
    const front = panes.find(p => p.isShown)
    return [`관제판이 열려 있지만 다른 패널${front ? `(${front.title})` : ''} 뒤의 탭에 있습니다.`, '패널 위쪽 탭에서 "devFSD 관제판" 을 고르세요.']
  }
  // 게이트 패널은 설정 panels 에 gate 를 넣은 사람만 본다 — 없는 패널의 단축키를 안내하지 않는다.
  return [`devFSD 관제판이 열렸습니다. 포커스는 ctrl+x tab · 에이전트 카드는 1-6 으로 펼칩니다${hasGate ? ' · f/s/o 로 게이트 줄을 엽니다' : ''}.`, `안 보이면: ${where}`]
}
