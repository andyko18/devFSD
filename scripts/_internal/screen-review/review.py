"""screen-review — 화면 목업(screens/*.html)에 댓글을 다는 로컬 도구 (20261218)

부르는 쪽은 scripts/screen-review.sh 다. 하위 명령:
  serve    <root> <portfile> [--idle-min N]   127.0.0.1 임의 포트로 띄우고 포트를 portfile 에 적는다
  list     <root> <name> [--pending]          댓글 스레드를 사람이 읽는 줄로 낸다
  reply    <root> <name> <n> <text>           Claude 답글을 단다 (보내기 대기를 끈다)
  resolve  <root> <name> <n>                  스레드를 해결로 닫는다
  wait     <root> <name> [--timeout S]        "Claude 에게 보내기"를 누른 스레드가 생길 때까지 기다린다
  snapshot <root> <name>                      고치기 전 html 사본을 남긴다 (이전 버전 보기)

저장: <root>/screens/.review/<name>.json — 원본 html 은 건드리지 않는다(댓글 도구는 응답에만 덧붙인다).
외부 리소스·외부 전송 없음. 의존은 python3 표준 라이브러리뿐.
"""
import datetime
import fcntl
import html
import json
import os
import re
import shutil
import socketserver
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
NAME_RE = re.compile(r"^[A-Za-z0-9가-힣_][A-Za-z0-9가-힣_.-]{0,99}$")
MAX_BODY = 64 * 1024
MAX_TEXT = 4000
MAX_THREADS = 500


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def valid_name(name):
    return bool(NAME_RE.match(name or "")) and ".." not in name


def screen_html(root, name):
    return os.path.join(root, "screens", name + ".html")


def store_dir(root):
    return os.path.join(root, "screens", ".review")


def store_path(root, name):
    return os.path.join(store_dir(root), name + ".json")


MAX_HISTORY = 20
IGNORE = "# screen-review 실행 파일 — 댓글(*.json)·이전 버전(history/)만 남길 만하다\nserver.*\n*.lock\n*.tmp\n"


class CorruptStore(ValueError):
    """댓글 파일이 깨졌다 — 빈 목록으로 읽고 그 위에 쓰면 댓글이 통째로 사라지므로 읽기·쓰기를 멈춘다."""


def ensure_store(root):
    d = store_dir(root)
    os.makedirs(d, exist_ok=True)
    ign = os.path.join(d, ".gitignore")
    if not os.path.exists(ign):
        with open(ign, "w", encoding="utf-8") as f:
            f.write(IGNORE)


class Locked:
    """같은 화면의 댓글 파일을 서버와 명령줄이 동시에 고치지 않게 잠근다."""

    def __init__(self, root, name):
        ensure_store(root)
        self.path = store_path(root, name)
        self.fh = open(self.path + ".lock", "a")

    def __enter__(self):
        fcntl.flock(self.fh, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        fcntl.flock(self.fh, fcntl.LOCK_UN)
        self.fh.close()

    def load(self, name):
        if not os.path.exists(self.path):
            return {"screen": name, "threads": []}
        try:
            with open(self.path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError):
            data = None
        if isinstance(data, dict) and isinstance(data.get("threads"), list):
            return data
        raise CorruptStore("댓글 파일이 깨졌다 — %s 를 고치거나 다른 이름으로 옮긴 뒤 다시 한다"
                           % os.path.relpath(self.path))

    def save(self, data):
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.replace(tmp, self.path)


def read_state(root, name):
    with Locked(root, name) as lk:
        return lk.load(name)


def mutate(root, name, fn):
    with Locked(root, name) as lk:
        data = lk.load(name)
        result = fn(data)
        lk.save(data)
        return data, result


def find_thread(data, n):
    for t in data["threads"]:
        if t.get("n") == n:
            return t
    return None


def clean_text(value):
    if not isinstance(value, str):
        raise ValueError("text 는 문자열이어야 한다")
    text = value.strip()
    if not text:
        raise ValueError("빈 댓글")
    if len(text) > MAX_TEXT:
        raise ValueError("댓글이 너무 길다 (%d자 상한)" % MAX_TEXT)
    return text


def clean_anchor(value):
    if not isinstance(value, dict):
        raise ValueError("anchor 가 없다")
    out = {}
    for key, limit in (("selector", 1000), ("text", 200), ("tag", 40), ("label", 200)):
        v = value.get(key, "")
        out[key] = v[:limit] if isinstance(v, str) else ""
    for key in ("x", "y", "w", "h"):
        v = value.get(key, 0)
        num = round(float(v), 4) if isinstance(v, (int, float)) and not isinstance(v, bool) else 0
        if key in ("x", "y") or num > 0:   # w·h 는 드래그한 영역 댓글에만 있다
            out[key] = num
    if not out["selector"]:
        raise ValueError("anchor.selector 가 없다")
    return out


# ── 상태 바꾸기 (서버·명령줄 공용) ─────────────────────────────────────
def add_thread(data, anchor, text, send):
    if len(data["threads"]) >= MAX_THREADS:
        raise ValueError("댓글이 너무 많다")
    # 번호는 늘어나기만 한다 — 지운 #3 의 번호를 새 스레드가 다시 받으면 Claude 의 'reply 3' 이 엉뚱한 스레드에 붙는다
    n = max([t.get("n", 0) for t in data["threads"]] + [data.get("next_n", 1) - 1, 0]) + 1
    data["next_n"] = n + 1
    data["threads"].append({
        "n": n, "anchor": anchor, "status": "open", "pending": bool(send),
        "created_at": now(),
        "comments": [{"by": "user", "text": text, "at": now(), "to_claude": bool(send)}],
    })
    return n


def add_comment(data, n, by, text, send=False):
    t = find_thread(data, n)
    if t is None:
        raise KeyError(n)
    c = {"by": by, "text": text, "at": now()}
    if by == "user":
        c["to_claude"] = bool(send)   # 화면에 @Claude 칩으로 보인다
    if by == "claude":
        t["pending"] = unseen(t)   # Claude 가 읽은 뒤 온 보낸 댓글이 있으면 계속 기다린다
        if not t["pending"]:
            t.pop("seen", None)
    t["comments"].append(c)
    if by != "claude":
        t["status"] = "open"
        if send:
            t["pending"] = True
    return n


def unseen(t):
    """'list --pending' 으로 Claude 가 읽은 뒤에 도착한 '보내기' 사용자 댓글이 있는가.
    읽은 기록(seen)이 없으면 모두 읽은 것으로 본다(종전 동작)."""
    seen = t.get("seen")
    if not isinstance(seen, int):
        return False
    return any(c.get("by") == "user" and c.get("to_claude") for c in t["comments"][seen:])


def mark_seen(data):
    """보낸 스레드마다 지금 댓글 수를 '읽은 지점'으로 적는다 — list --pending 이 부른다."""
    for t in data["threads"]:
        if t.get("pending") and t.get("status") != "resolved":
            t["seen"] = len(t["comments"])
    return None


def set_status(data, n, status, by="user"):
    t = find_thread(data, n)
    if t is None:
        raise KeyError(n)
    if status == "resolved" and by == "claude" and unseen(t):
        return n   # Claude 가 못 본 새 댓글이 있다 — 닫지 않고 열어 둔다
    t["status"] = status
    if status == "resolved":
        t["pending"] = False
        t.pop("seen", None)
    return n


def set_pending(data, n):
    t = find_thread(data, n)
    if t is None:
        raise KeyError(n)
    t["pending"] = True
    t["status"] = "open"
    return n


def user_comment(data, n, i):
    t = find_thread(data, n)
    if t is None or not isinstance(i, int) or not 0 <= i < len(t["comments"]):
        raise KeyError(n)
    return t, t["comments"][i]


def edit_comment(data, n, i, text):
    _, c = user_comment(data, n, i)
    if c.get("by") != "user":
        raise ValueError("Claude 답글은 고칠 수 없다")
    c["text"] = text
    c["edited_at"] = now()
    return n


def remove_comment(data, n, i):
    """답글 하나를 지운다. 첫 댓글은 스레드 삭제로 지운다."""
    t, _ = user_comment(data, n, i)
    if i == 0:
        raise ValueError("첫 댓글은 스레드 삭제로 지운다")
    del t["comments"][i]
    return n


def move_thread(data, n, anchor):
    t = find_thread(data, n)
    if t is None:
        raise KeyError(n)
    t["anchor"] = anchor
    return n


def resolve_all(data):
    count = 0
    for t in data["threads"]:
        if t.get("status") != "resolved":
            t["status"], t["pending"] = "resolved", False
            count += 1
    return count


def delete_thread(data, n):
    before = len(data["threads"])
    data["threads"] = [t for t in data["threads"] if t.get("n") != n]
    if len(data["threads"]) == before:
        raise KeyError(n)
    return n


# ── 서버 ────────────────────────────────────────────────────────────
def inject(html, name):
    tag = ('<script src="/__review/overlay.js" data-screen="%s" defer></script>' % name)
    idx = html.lower().rfind("</body>")
    return html[:idx] + tag + html[idx:] if idx >= 0 else html + tag


CTYPES = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
          ".js": "text/javascript; charset=utf-8", ".svg": "image/svg+xml",
          ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
          ".gif": "image/gif", ".webp": "image/webp", ".json": "application/json"}


def user_name(root):
    """댓글 아바타·이름에 쓸 이름 — 그 저장소의 git user.name, 없으면 '나'. 화면 밖으로 나가지 않는다."""
    try:
        out = subprocess.run(["git", "-C", root, "config", "user.name"], capture_output=True,
                             text=True, timeout=3).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        out = ""
    return out[:40] or "나"


def shell_page(name):
    """위쪽 막대(댓글·뷰포트) + 화면 iframe. 이름은 NAME_RE 를 통과한 것만 오지만 그래도 escape 한다."""
    with open(os.path.join(HERE, "shell.html"), encoding="utf-8") as f:
        page = f.read()
    safe = html.escape(name, quote=True)
    return page.replace("__TITLE__", safe).replace("__NAME__", safe)


def make_handler(root, touch):
    screens = os.path.realpath(os.path.join(root, "screens"))
    me = user_name(root)

    class Handler(BaseHTTPRequestHandler):
        server_version = "devfsd-screen-review"

        def log_message(self, *args):  # 터미널을 시끄럽게 하지 않는다
            pass

        def host_ok(self):
            """DNS rebinding 막기 — 악성 사이트가 자기 이름을 127.0.0.1 로 바꿔 부르면 브라우저는 그 사이트와
            같은 출처로 보고 사용자 정의 헤더도 막지 않는다. 그래서 Host(와 있으면 Origin)가 이 서버의 이름인지 본다."""
            port = self.server.server_address[1]
            allowed = {"127.0.0.1:%d" % port, "localhost:%d" % port}
            if self.headers.get("Host", "") not in allowed:
                return False
            origin = self.headers.get("Origin")
            return origin is None or origin in {"http://" + h for h in allowed}

        def send(self, code, body, ctype="application/json; charset=utf-8"):
            if isinstance(body, (dict, list)):
                body = json.dumps(body, ensure_ascii=False)
            if isinstance(body, str):
                body = body.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            # 다른 사이트가 이 화면을 자기 페이지에 끼워 넣어 클릭을 훔치지 못하게
            self.send_header("Content-Security-Policy", "frame-ancestors 'self'")
            self.send_header("X-Frame-Options", "SAMEORIGIN")
            self.end_headers()
            self.wfile.write(body)

        def fail(self, code, msg):
            self.send(code, {"error": msg})

        def do_GET(self):
            if not self.host_ok():
                return self.fail(403, "허용되지 않은 주소")
            touch()
            try:
                return self.get_route()
            except CorruptStore as e:
                return self.fail(500, str(e))

        def get_route(self):
            url = urlparse(self.path)
            path = unquote(url.path)
            if path == "/__review/overlay.js":
                with open(os.path.join(HERE, "overlay.js"), "rb") as f:
                    return self.send(200, f.read(), CTYPES[".js"])
            if path == "/__review/state":
                name = parse_qs(url.query).get("screen", [""])[0]
                if not valid_name(name) or not os.path.isfile(screen_html(root, name)):
                    return self.fail(404, "화면 없음")
                data = read_state(root, name)
                data["version"] = os.stat(screen_html(root, name)).st_mtime_ns
                data["user"] = me
                data["history"] = sorted(os.listdir(hist_dir(root, name)), reverse=True) \
                    if os.path.isdir(hist_dir(root, name)) else []
                return self.send(200, data)
            m = re.match(r"^/__review/history/([^/]+)/([0-9T-]+\.html)$", path)
            if m and valid_name(m.group(1)):
                f = os.path.join(hist_dir(root, m.group(1)), m.group(2))
                if os.path.isfile(f):
                    with open(f, "rb") as fh:
                        return self.send(200, fh.read(), CTYPES[".html"])
                return self.fail(404, "버전 없음")
            m = re.match(r"^/review/([^/]+)$", path)
            if m:
                if not valid_name(m.group(1)) or not os.path.isfile(screen_html(root, m.group(1))):
                    return self.fail(404, "화면 없음")
                return self.send(200, shell_page(m.group(1)), CTYPES[".html"])
            if path.startswith("/screens/"):
                return self.serve_screen(path[len("/screens/"):])
            if path in ("/", "/screens"):
                names = sorted(f[:-5] for f in os.listdir(screens) if f.endswith(".html"))
                links = "".join('<li><a href="/review/%s">%s</a></li>' % (html.escape(n), html.escape(n))
                                for n in names if valid_name(n))
                return self.send(200, "<!DOCTYPE html><meta charset=utf-8><title>화면 목록</title>"
                                 "<ul>%s</ul>" % links, CTYPES[".html"])
            return self.fail(404, "없음")

        def serve_screen(self, rel):
            full = os.path.realpath(os.path.join(screens, rel))
            if not full.startswith(screens + os.sep) or "/." in "/" + rel:
                return self.fail(404, "없음")
            if not os.path.isfile(full):
                return self.fail(404, "없음")
            ext = os.path.splitext(full)[1].lower()
            ctype = CTYPES.get(ext)
            if ctype is None:
                return self.fail(404, "지원하지 않는 파일")
            with open(full, "rb") as f:
                body = f.read()
            name = os.path.splitext(os.path.basename(full))[0]
            if ext == ".html" and os.path.dirname(full) == screens and valid_name(name):
                body = inject(body.decode("utf-8", "replace"), name)
            return self.send(200, body, ctype)

        def do_POST(self):
            if not self.host_ok():
                return self.fail(403, "허용되지 않은 주소")
            touch()
            # 다른 사이트가 이 서버로 몰래 요청하지 못하게: 사용자 정의 헤더는 교차 출처에서 사전 요청(OPTIONS)을
            # 부르는데 이 서버는 그것을 허락하지 않는다.
            if self.headers.get("X-Screen-Review") != "1":
                return self.fail(403, "허용되지 않은 요청")
            length = int(self.headers.get("Content-Length") or 0)
            if length <= 0 or length > MAX_BODY:
                return self.fail(413, "요청이 너무 크거나 비었다")
            try:
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                if not isinstance(body, dict):
                    raise ValueError("JSON 객체가 아니다")
            except ValueError as e:
                return self.fail(400, "잘못된 JSON: %s" % e)
            name = body.get("screen", "")
            if not valid_name(name) or not os.path.isfile(screen_html(root, name)):
                return self.fail(404, "화면 없음")
            action = urlparse(self.path).path
            try:
                if action == "/__review/thread":
                    anchor, text = clean_anchor(body.get("anchor")), clean_text(body.get("text"))
                    fn = lambda d: add_thread(d, anchor, text, body.get("send"))
                elif action == "/__review/comment":
                    text = clean_text(body.get("text"))
                    fn = lambda d: add_comment(d, int(body.get("n")), "user", text, body.get("send"))
                elif action == "/__review/status":
                    status = body.get("status")
                    if status not in ("open", "resolved"):
                        raise ValueError("status 는 open|resolved")
                    fn = lambda d: set_status(d, int(body.get("n")), status)
                elif action == "/__review/send":
                    fn = lambda d: set_pending(d, int(body.get("n")))
                elif action == "/__review/delete":
                    fn = lambda d: delete_thread(d, int(body.get("n")))
                elif action == "/__review/edit":
                    text = clean_text(body.get("text"))
                    fn = lambda d: edit_comment(d, int(body.get("n")), body.get("i"), text)
                elif action == "/__review/remove":
                    fn = lambda d: remove_comment(d, int(body.get("n")), body.get("i"))
                elif action == "/__review/move":
                    anchor = clean_anchor(body.get("anchor"))
                    fn = lambda d: move_thread(d, int(body.get("n")), anchor)
                elif action == "/__review/resolve-all":
                    fn = resolve_all
                else:
                    return self.fail(404, "없음")
                data, n = mutate(root, name, fn)
            except KeyError:
                return self.fail(404, "댓글 없음")
            except (TypeError, ValueError) as e:
                return self.fail(400, str(e))
            return self.send(200, {"ok": True, "n": n})

    return Handler


class LocalServer(ThreadingHTTPServer):
    """표준 HTTPServer 는 포트를 연 뒤 getfqdn 으로 이름을 되찾는다(역방향 DNS) — 느린 네트워크에서는 그 조회만 몇 초라
    start 의 대기 상한을 넘겨 "서버를 띄우지 못했다" 가 났다. 127.0.0.1 에만 열므로 이름이 필요 없다 (20261226)."""

    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


def serve(root, portfile, idle_min):
    root = os.path.realpath(root)
    last = [time.time()]

    def touch():
        last[0] = time.time()

    httpd = LocalServer(("127.0.0.1", 0), make_handler(root, touch))
    httpd.timeout = 30
    with open(portfile + ".tmp", "w") as f:
        f.write(str(httpd.server_address[1]))
    os.replace(portfile + ".tmp", portfile)
    try:
        while time.time() - last[0] < idle_min * 60:
            httpd.handle_request()
    finally:
        httpd.server_close()
        try:
            os.remove(portfile)
        except OSError:
            pass
        # 꺼진 뒤 남은 pid 를 다른 프로그램이 받으면 'stop' 이 그것을 끌 수 있다 — 내 pid 면 지운다
        pidfile = os.path.join(os.path.dirname(portfile), "server.pid")
        try:
            with open(pidfile) as f:
                mine = f.read().strip() == str(os.getpid())
            if mine:
                os.remove(pidfile)
        except OSError:
            pass


# ── 명령줄 ──────────────────────────────────────────────────────────
def hist_dir(root, name):
    return os.path.join(store_dir(root), "history", name)


def fmt_thread(t):
    state = "해결" if t.get("status") == "resolved" else "열림"
    if t.get("pending"):
        state += "·보냄"
    a = t.get("anchor", {})
    head = "#%d [%s] %s" % (t["n"], state, a.get("selector", ""))
    if a.get("w") and a.get("h"):   # 드래그한 영역 — 요소 안의 왼쪽 위·크기 비율
        head += "  (영역 x=%s y=%s w=%s h=%s)" % (a.get("x"), a.get("y"), a["w"], a["h"])
    if a.get("text"):
        head += "  «%s»" % a["text"][:60]
    lines = [head]
    for c in t.get("comments", []):
        who = "Claude" if c.get("by") == "claude" else "사용자"
        body = c.get("text", "").replace("\n", "\n      ")
        lines.append("    %s: %s" % (who, body))
    return "\n".join(lines)


def need_screen(root, name):
    if not valid_name(name):
        fail("화면 이름이 올바르지 않다 — %s" % name)
    if not os.path.isfile(screen_html(root, name)):
        fail("화면 없음 — screens/%s.html" % name)


def cmd_list(root, name, pending):
    need_screen(root, name)
    if pending:   # Claude 가 읽는 시점을 남긴다 — 그 뒤에 온 댓글은 reply·resolve 가 끄지 않는다
        data, _ = mutate(root, name, mark_seen)
        threads = [t for t in data["threads"] if t.get("pending") and t.get("status") != "resolved"]
    else:
        threads = read_state(root, name)["threads"]
    if not threads:
        print("(댓글 없음)" if not pending else "(보낸 댓글 없음)")
        return 0
    print("\n".join(fmt_thread(t) for t in threads))
    return 0


def cmd_simple(root, name, fn):
    need_screen(root, name)
    try:
        mutate(root, name, fn)
    except KeyError as e:
        fail("댓글 #%s 없음" % e.args[0])
    return 0


def cmd_wait(root, name, timeout):
    need_screen(root, name)
    end = time.time() + timeout
    while True:
        pend = [t for t in read_state(root, name)["threads"]
                if t.get("pending") and t.get("status") != "resolved"]
        if pend:
            print("REVIEW-SENT: %s — 댓글 %s" % (name, " ".join("#%d" % t["n"] for t in pend)))
            return 0
        if time.time() >= end:
            print("REVIEW-WAIT: 시간 초과 — 보낸 댓글 없음")
            return 3
        time.sleep(1)


def cmd_snapshot(root, name):
    need_screen(root, name)
    d = hist_dir(root, name)
    os.makedirs(d, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%dT%H%M%S")
    dst = os.path.join(d, stamp + ".html")
    i = 1
    while os.path.exists(dst):
        dst = os.path.join(d, "%s-%d.html" % (stamp, i))
        i += 1
    shutil.copyfile(screen_html(root, name), dst)
    files = sorted((os.path.join(d, f) for f in os.listdir(d)), key=lambda p: (os.path.getmtime(p), p))
    for old in files[:-MAX_HISTORY]:   # 오래된 것부터 지워 최근 20개만 둔다
        os.remove(old)
    print(os.path.relpath(dst, root))
    return 0


def fail(msg):
    """사용 오류는 rc 2 (screen-review.sh 의 종료 코드 계약)."""
    print("screen-review: %s" % msg, file=sys.stderr)
    sys.exit(2)


def main(argv):
    try:
        return run(argv)
    except CorruptStore as e:
        fail(e)
    except ValueError as e:   # 빈 답글·너무 긴 답글·번호가 숫자가 아님
        fail(e)


def run(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    cmd, root = argv[1], argv[2]
    rest = argv[3:]
    if cmd == "serve":
        idle = 120
        if "--idle-min" in rest:
            idle = float(rest[rest.index("--idle-min") + 1])
        return serve(root, rest[0], idle)
    if not rest:
        sys.exit("screen-review: 화면 이름이 필요하다")
    name = rest[0]
    if cmd == "list":
        return cmd_list(root, name, "--pending" in rest)
    if cmd == "reply" and len(rest) >= 3:
        text = clean_text(rest[2])
        return cmd_simple(root, name, lambda d: add_comment(d, int(rest[1]), "claude", text))
    if cmd == "resolve" and len(rest) >= 2:
        return cmd_simple(root, name, lambda d: set_status(d, int(rest[1]), "resolved", by="claude"))
    if cmd == "wait":
        timeout = 3600.0
        if "--timeout" in rest:
            timeout = float(rest[rest.index("--timeout") + 1])
        return cmd_wait(root, name, timeout)
    if cmd == "snapshot":
        return cmd_snapshot(root, name)
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv) or 0)
