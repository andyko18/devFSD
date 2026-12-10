# SAST 룰 양성 검출용 픽스처 — 의도적으로 취약하다. 실행하지 말 것.
import os, pickle, subprocess
from sqlalchemy import text


def run(user, cur, blob, base, session):
    cur.execute(f"SELECT * FROM t WHERE name = '{user}'")
    cur.execute("SELECT * FROM t WHERE id = " + user)
    cur.execute("SELECT * FROM t WHERE id = %s" % user)
    cur.execute("SELECT * FROM t WHERE id = {}".format(user))
    cur.execute("SELECT * FROM t WHERE name = '" + user + "'")
    cur.execute(base + " WHERE id = " + user)
    session.execute(text(f"SELECT * FROM t WHERE id = {user}"))
    session.execute(text("SELECT * FROM t WHERE name = '" + user + "'"))
    subprocess.run(user, shell=True)
    os.system(user)
    eval(user)
    return pickle.loads(blob)
