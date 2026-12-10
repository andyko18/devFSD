# SAST 룰 음성 대조 픽스처 — 안전한 관용구. 이 파일에 매치가 나면 픽스처가 아니라 룰을 고친다.
import ast, json, logging, os, pickle, subprocess
from sqlalchemy import text

log = logging.getLogger(__name__)


def run(user, cur, blob, rows, session, path):
    cur.execute("SELECT * FROM t WHERE id = ?", (user,))
    cur.execute("SELECT 1")
    cur.execute(f"SELECT 1")
    cur.execute("SELECT * FROM %s" % "tbl")
    cur.execute("SELECT " + "1")
    cur.executemany("INSERT INTO t VALUES (?)", rows)
    session.execute(text("SELECT * FROM t WHERE id = :id"), {"id": user})
    log.info(f"user {user}")
    message = "id = " + user
    subprocess.run(["ls", user])
    subprocess.run("ls", shell=False)
    os.system("true")
    eval("1 + 1")
    ast.literal_eval(user)
    cache = pickle.load(open(path, "rb"))
    return json.loads(blob), message, cache
