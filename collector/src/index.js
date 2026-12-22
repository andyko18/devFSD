// devFSD 결함 수집 서버 (Cloudflare Workers 무료 요금제 · D1)
//   POST /v1/defects  정해진 항목만 받는다. 자유 글은 받지 않는다.
//   GET  /v1/defects  관리자 토큰이 있어야 읽는다.
// IP·계정·프로젝트 정보는 저장하지 않는다. IP 는 전송 횟수 제한에만 쓰고 남기지 않는다.

export const KINDS = [
  'unbound-variable', 'syntax-error', 'command-not-found', 'bad-substitution',
  'no-such-file', 'permission-denied', 'integer-expected', 'other',
  // 마찰 — 커밋·PR 차단의 반복·우회 (scripts/defect-send.sh FRICTION_KINDS 와 같은 목록)
  'friction-repeat-receipt', 'friction-repeat-stale', 'friction-repeat-exec', 'friction-repeat-anchor', 'friction-repeat-other',
  'friction-bypass-receipt', 'friction-bypass-stale', 'friction-bypass-exec', 'friction-bypass-anchor', 'friction-bypass-other',
  'friction-bypass-cold',
]
const SYSTEMS = ['darwin', 'linux', 'windows', 'other']
const FIELDS = ['component', 'kind', 'line', 'version', 'os']
const BODY_MAX = 512
const NEW_ROWS_PER_DAY = 500 // 장난 전송이 무료 저장 공간을 채우지 못하게 한다

const reply = (status, body) => new Response(JSON.stringify(body), {
  status,
  headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
})

/** 형식이 정확히 맞을 때만 값을 돌려준다. 모르는 항목이 하나라도 있으면 버린다. */
export function parseReport(text) {
  let raw
  try { raw = JSON.parse(text) } catch { return undefined }
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) return undefined
  const keys = Object.keys(raw)
  if (keys.length !== FIELDS.length || !FIELDS.every(key => keys.includes(key))) return undefined
  const { component, kind, line, version, os } = raw
  const valid = typeof component === 'string' && component.length <= 120
    && /^(scripts|hooks)\/(?:[A-Za-z0-9_-]+\/)*[A-Za-z0-9_-]+\.sh$/.test(component)
    && KINDS.includes(kind)
    && Number.isInteger(line) && line >= 0 && line <= 100000
    && typeof version === 'string' && /^\d{1,4}\.\d{1,4}\.\d{1,4}$/.test(version)
    && SYSTEMS.includes(os)

  return valid ? { component, kind, line, version, os } : undefined
}

async function sameSecret(given, expected) {
  if (!expected) return false
  const digest = text => crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  const [a, b] = (await Promise.all([digest(given), digest(expected)])).map(d => new Uint8Array(d))

  return a.reduce((diff, byte, i) => diff | (byte ^ b[i]), 0) === 0
}

async function receive(request, env) {
  if (env.LIMITER) {
    const { success } = await env.LIMITER.limit({ key: request.headers.get('cf-connecting-ip') ?? 'none' })
    if (!success) return reply(429, { error: 'too many' })
  }
  if (Number(request.headers.get('content-length') ?? 0) > BODY_MAX) return reply(413, { error: 'too large' })
  const text = await request.text()
  if (text.length > BODY_MAX) return reply(413, { error: 'too large' })
  const r = parseReport(text)
  if (!r) return reply(400, { error: 'bad report' })

  const day = new Date().toISOString().slice(0, 10)
  const seen = await env.DB.prepare(
    'UPDATE defects SET count = count + 1, last_day = ?1 WHERE component = ?2 AND kind = ?3 AND line = ?4 AND version = ?5 AND os = ?6',
  ).bind(day, r.component, r.kind, r.line, r.version, r.os).run()
  if (seen.meta.changes > 0) return reply(202, { ok: true })

  const added = await env.DB.prepare(
    `INSERT INTO defects (component, kind, line, version, os, count, first_day, last_day)
     SELECT ?2, ?3, ?4, ?5, ?6, 1, ?1, ?1
     WHERE (SELECT COUNT(*) FROM defects WHERE first_day = ?1) < ?7
     ON CONFLICT (component, kind, line, version, os) DO UPDATE SET count = count + 1, last_day = excluded.last_day`,
  ).bind(day, r.component, r.kind, r.line, r.version, r.os, NEW_ROWS_PER_DAY).run()

  return added.meta.changes > 0 ? reply(202, { ok: true }) : reply(429, { error: 'daily limit' })
}

async function list(request, env) {
  const given = (request.headers.get('authorization') ?? '').replace(/^Bearer /, '')
  if (!await sameSecret(given, env.ADMIN_TOKEN)) return reply(401, { error: 'unauthorized' })
  const { results } = await env.DB.prepare(
    'SELECT component, kind, line, version, os, count, first_day, last_day FROM defects ORDER BY last_day DESC, count DESC LIMIT 500',
  ).all()

  return reply(200, { defects: results })
}

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== '/v1/defects') return reply(404, { error: 'not found' })
    try {
      if (request.method === 'POST') return await receive(request, env)
      if (request.method === 'GET') return await list(request, env)
    } catch {
      return reply(500, { error: 'failed' }) // 내부 오류 내용은 밖에 보이지 않는다
    }

    return reply(405, { error: 'method' })
  },
}
