#!/usr/bin/env python3
"""문서 속 명령 조각 검사 — 명령·스킬·에이전트 문서에 적힌 대로 실행하면 깨지는 곳을 릴리즈 전에 잡는다.

왜 필요한가(20261222 점검): 스위트는 스크립트를 검사한다. 그런데 문서에 적힌 명령 조각이 구현과 어긋나도
  스위트는 전부 통과했고, 어긋남은 실사용에서 모델이 그 조각을 따라 하다 깨질 때에야 드러났다(하루에 27건).

Usage: check-doc-snippets.py [<plugin-root>]
검사:
  syntax   ```bash 블록이 셸 문법으로 읽히는가(bash -n · <자리표시자> 는 낱말로 바꿔 본다)
  script   문서가 부르는 scripts/… 파일이 있는가
  flag     그 호출에 붙은 --옵션 글자가 그 스크립트 소스에 있는가
  trap     알려진 함정 꼴(아래 TRAPS)
예외: scripts/_internal/.doc-snippet-allow — 한 줄에 `<종류> <문서 경로> <그 줄에 들어 있는 글자>` (# 주석).
Exit: 0 = 깨끗 · 1 = 발견 · 2 = 사용 오류
"""
import re
import subprocess
import sys
from pathlib import Path

FENCE_OPEN = re.compile(r'^(\s*)```(\w*)\s*$')
FENCE_CLOSE = re.compile(r'^\s*```\s*$')
PLACEHOLDER = re.compile(r'<[^<>\n&;$`"\']{1,60}>')   # <FID> · <low|medium|high> — 셸은 리다이렉션·파이프로 읽는다
SCRIPT_REF = re.compile(
    r'(?:"\$\{CLAUDE_PLUGIN_ROOT\}"/|\$\{CLAUDE_PLUGIN_ROOT\}/|(?<![\w/.-]))'
    r'(scripts/[\w./-]+\.(?:sh|py|cjs|js))((?:[ \t]+[^\n`|;&)]*)?)')
FLAG = re.compile(r'(?<![\w-])(--[a-z][a-z0-9-]+)')
# (이름, 정규식, 왜 깨지는가)
TRAPS = [
    ('grep-c-echo0', re.compile(r'grep -c[^\n|]*\|\| *echo 0'),
     'grep -c 는 0건이면 "0" 을 찍고 rc 1 — || echo 0 이 붙으면 "0" 이 두 번 찍혀 산술이 깨진다'),
    ('cat-heredoc-in-subst', re.compile(r'\$\(cat <<'),
     '$( ) 안의 heredoc 은 본문에 작은따옴표가 있으면 bash 3.2 에서 구문 오류 — stdin 이나 파일로 넘긴다'),
    ('bash-on-lib', re.compile(r'bash [^\n`]*scripts/dag/parse-dag\.sh'),
     'parse-dag.sh 는 source 용 라이브러리 — bash 로 실행하면 아무것도 나오지 않는다'),
    ('git-add-multi-devnull', re.compile(r'git add (?:\S+ ){2,}\S* *2>/dev/null'),
     'git add 는 없는 파일이 하나라도 섞이면 전부 거부한다 — 오류를 버리면 아무것도 안 담긴 채 지나간다'),
    ('for-glob-unguarded', re.compile(r'for \w+ in [^\n;]*\*[^\n;]*; *do'),
     'zsh 는 매치 0건인 glob 을 오류로 낸다 — find 로 찾거나 그 줄을 bash 로 실행한다'),
]


def load_allow(root):
    out = []
    f = root / 'scripts' / '_internal' / '.doc-snippet-allow'
    if not f.is_file():
        return out
    for raw in f.read_text(encoding='utf-8').split('\n'):
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        parts = line.split(None, 2)
        if len(parts) == 3:
            out.append(tuple(parts))
    return out


def allowed(allow, kind, doc, text):
    return any(k == kind and d == doc and needle in text for k, d, needle in allow)


def bash_blocks(lines):
    """(시작 줄 번호, 본문) — ```bash|sh|shell 블록만. 들여쓴 블록은 그만큼 내어 쓴다."""
    i = 0
    while i < len(lines):
        m = FENCE_OPEN.match(lines[i])
        if m and m.group(2) in ('bash', 'sh', 'shell'):
            ind = len(m.group(1))
            j = i + 1
            body = []
            while j < len(lines) and not FENCE_CLOSE.match(lines[j]):
                body.append(lines[j][ind:] if lines[j][:ind].strip() == '' else lines[j])
                j += 1
            yield i + 1, '\n'.join(body)
            i = j
        i += 1


def normalize(body):
    return PLACEHOLDER.sub('X', body).replace('…', 'X').replace('{{', 'X').replace('}}', '')


def check(root):
    docs = sorted(list((root / 'commands').glob('*.md')) + list((root / 'skills').rglob('*.md'))
                  + list((root / 'agents').glob('*.md')))
    allow = load_allow(root)
    found = []
    for path in docs:
        doc = str(path.relative_to(root))
        lines = path.read_text(encoding='utf-8').split('\n')
        for start, body in bash_blocks(lines):
            if allowed(allow, 'syntax', doc, body):
                continue
            try:
                r = subprocess.run(['bash', '-n'], input=normalize(body), capture_output=True, text=True, timeout=20)
            except (OSError, subprocess.SubprocessError) as e:
                found.append(('syntax', doc, start, f'bash -n 을 돌릴 수 없다: {e}'))
                continue
            if r.returncode != 0:
                first = (r.stderr.strip().split('\n') or [''])[0]
                found.append(('syntax', doc, start, f'```bash 블록이 셸 문법이 아니다 — {first[:140]}'))
        for ln, line in enumerate(lines, 1):
            for m in SCRIPT_REF.finditer(line):
                ref = m.group(1)
                target = root / ref
                if not target.is_file():
                    if not allowed(allow, 'script', doc, line):
                        found.append(('script', doc, ln, f'없는 스크립트를 부른다: {ref}'))
                    continue
                src = target.read_text(encoding='utf-8', errors='replace')
                for flag in FLAG.findall(m.group(2) or ''):
                    if flag not in src and not allowed(allow, 'flag', doc, line):
                        found.append(('flag', doc, ln, f'{ref} 에 없는 옵션: {flag}'))
            for name, rx, why in TRAPS:
                if rx.search(line) and not allowed(allow, 'trap', doc, line):
                    found.append(('trap', doc, ln, f'{name} — {why}'))
    return docs, found


def main(argv):
    if len(argv) > 2:
        print(__doc__.strip().split('\n')[2], file=sys.stderr)
        return 2
    root = Path(argv[1]) if len(argv) == 2 else Path(__file__).resolve().parents[2]
    if not (root / 'commands').is_dir() or not (root / 'skills').is_dir():
        print(f'check-doc-snippets: 플러그인 루트가 아니다(commands/·skills/ 없음): {root}', file=sys.stderr)
        return 2
    docs, found = check(root)
    for kind, doc, ln, msg in found:
        print(f'DOC-SNIPPET [{kind}] {doc}:{ln} — {msg}')
    if found:
        print(f'DOC-SNIPPETS: FAIL ({len(found)}건 · 문서 {len(docs)}개) — 고치거나, 일부러 둔 것이면 '
              f'scripts/_internal/.doc-snippet-allow 에 사유와 함께 적는다')
        return 1
    print(f'DOC-SNIPPETS: OK (문서 {len(docs)}개)')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
