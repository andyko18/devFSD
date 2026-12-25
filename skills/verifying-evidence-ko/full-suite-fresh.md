# 전체 스위트 신선도 확인 (verifying-evidence-ko 보조 문서)

> `skills/verifying-evidence-ko/procedure.md` 에서 참조 — `scripts/tests/run-all.sh` 가 있는 repo 에서 전체 스위트를 돌리기 전에 읽는다.
> **경로**: 이 문서는 Read 로 읽힌다 — 명령에 적힌 플러그인 루트 변수(CLAUDE_PLUGIN_ROOT)는 치환되지 않고 Bash 에도 없다. 이 파일 경로에서 `/skills/` 앞까지(플러그인 루트 절대경로)로 바꿔 실행한다.

- [ ] **전체 스위트 신선도 확인** (`scripts/tests/run-all.sh` 가 있는 repo 한정 — 20261005): 전체 스위트를 포그라운드로 돌리기 **전에** 조회한다(repo 로컬 헬퍼를 우선하고 없으면 플러그인 사본).
  ```bash
  H=scripts/_internal/full-suite-fresh.sh; [ -f "$H" ] || H="${CLAUDE_PLUGIN_ROOT}/scripts/_internal/full-suite-fresh.sh"; bash "$H"
  ```
  - rc 0 (`full-suite FRESH (fp=...)`) → 직전 통과 이후 비문서 트리가 같다. 전체 스위트 **재실행을 생략**하고 그 1줄을 evidence.md 에 남긴다.
  - implementing-ko 가 띄운 백그라운드 `run-all.log` 가 아직 도는 중이면(`==== run-all:` 완료줄 없음) 종료 알림을 기다린 뒤 다시 조회한다.
  - rc 1(STALE)·헬퍼 부재(rc 127)·백그라운드 FAIL·판정 불가 → 종전대로 포그라운드 `run-all.sh` 를 재실행한다. 생략 판정이 애매하면 **재실행**한다.
  - 생략 대상은 이 수동 전체 스위트뿐이다. 게이트 증거는 여전히 `run-verification.sh` 의 `VERIFY: PASS` 실행 출력이다 — 그것이 PARTIAL·NOT_RUN 이면 run-all 의 `VERIFY: PASS` 가 증거이므로 **생략하지 않는다**(포그라운드 재실행).
  - 지문 한계: 읽을 수 없는 untracked 파일이 있으면 헬퍼가 STALE 로 처리한다. 그 밖에 지문을 의심할 사정이 있으면 재실행한다.
