// SAST 룰 양성 검출용 픽스처 — 의도적으로 취약하다. 실행하지 말 것.
import { exec } from "child_process";
import * as cp from "node:child_process";

export function run(user: string, db: any, el: any, prisma: any, base: string) {
  db.query(`SELECT * FROM t WHERE name = '${user}'`);
  db.query("SELECT * FROM t WHERE id = " + user);
  exec(`ls ${user}`);
  eval(user);
  el.innerHTML = user;
  db.query("SELECT * FROM t WHERE name = '" + user + "'");
  db.query(base + " WHERE id = " + user);
  prisma.$queryRawUnsafe("SELECT * FROM t WHERE id = " + user);
  cp.execSync(user);
  const found = /a+/.exec(user);
  return [new Function(user), found];
}
