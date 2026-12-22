// 결함 자동 보고 — devFSD 스크립트가 bash 오류로 깨진 출력을 보면 결함함에 남긴다 (20261219).
// 관찰만 한다: 도구 결과를 바꾸지 않고, 보고가 실패해도 작업에는 영향이 없다.
// 저장·마스킹·중복 묶기는 scripts/defect-report.sh 한 곳이 한다.
import type { EngineInterface } from 'claude-code'

const REPORT_SCRIPT = '/scripts/defect-report.sh'
const SCAN_MAX = 200_000
/** 인자 없이 부른 스크립트의 사용법 안내 — `${1:?usage: …}` 는 bash 가 `line N: 1: usage: …` 로 낸다. */
const USAGE_NOTICE = /^\d+: .*(?:usage|required|사용법)/i

export type ScriptFault = { component: string; line: string; symptom: string }

/** 이 세션에서 이미 보낸 것 — 같은 오류가 되풀이돼도 한 번만 보낸다. */
let sent = new Set<string>()

export function resetFaults(): void {
  sent = new Set()
}

/**
 * bash 가 스스로 낸 오류 줄(`<플러그인>/scripts/x.sh: line 12: …`)만 결함으로 본다.
 * 스크립트가 일부러 낸 거부·안내 문구에는 `line N:` 이 없어 걸리지 않는다. 사용법 안내만 예외라 따로 거른다(20261223).
 */
export function scriptFaultOf(text: string | undefined, root: string): ScriptFault | undefined {
  if (!text || root === '') return undefined
  for (const line of text.slice(-SCAN_MAX).split('\n')) {
    const at = line.indexOf(`${root}/`)
    if (at < 0) continue
    const found = line.slice(at + root.length + 1).match(/^((?:scripts|hooks)\/[\w./-]+\.sh): line (\d+): (.+)$/)
    if (found?.[3] && USAGE_NOTICE.test(found[3])) continue
    if (found?.[1] && found[2] && found[3]) return { component: found[1], line: found[2], symptom: found[3].trim().slice(0, 300) }
  }

  return undefined
}

export async function reportFault($: EngineInterface, dir: string, text: string | undefined): Promise<void> {
  const fault = scriptFaultOf(text, $.plugin.root)
  if (!fault) return
  const key = `${fault.component}|${fault.symptom}`
  if (sent.has(key)) return
  sent.add(key)
  await $.process.run(
    ['bash', `${$.plugin.root}${REPORT_SCRIPT}`, 'add', '--component', fault.component, '--symptom', fault.symptom, '--severity', 'high', '--source', 'runtime', '--line', fault.line],
    { cwd: dir, timeoutMs: 10_000 },
  )
}
