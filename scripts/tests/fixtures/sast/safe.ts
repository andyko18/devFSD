// SAST 룰 음성 대조 픽스처 — 안전한 관용구. 이 파일에 매치가 나면 픽스처가 아니라 룰을 고친다.
import { execFile, exec } from "node:child_process";

export function run(user: string, db: any, el: any, prisma: any, sqlite: any) {
  db.query("SELECT * FROM t WHERE id = $1", [user]);
  db.query(`SELECT 1`);
  db.query("SELECT 1 " + "FROM t");
  prisma.$queryRaw`SELECT * FROM t WHERE id = ${user}`;
  const message = `hello ${user}`;
  execFile("ls", [user]);
  exec("ls -la");
  const found = /a+/.exec(user);
  sqlite.exec("CREATE TABLE t (id INTEGER)");
  el.textContent = user;
  el.innerHTML = "<b>static</b>";
  eval("1 + 1");
  return [JSON.parse(user), message, found];
}
