#!/usr/bin/env bash
# 성능 테스트의 CPU 시간 판정 — TIMEFORMAT='%3U %3S' 로 잰 파일을 읽는다(source 전용).
#   측정 줄을 외부 프로그램(tail·tr·awk·grep) 없이 읽고, 읽지 못하면 파일 원문을 판정에 싣는다. 종전에는 `bad` 만 남아,
#   CI 에서 9.7초(기준 20초)인데 떨어진 실패의 원인을 알 수 없었다(20261224).

# cpu_read <파일> <상한 초> — CPU(표시용 초)와 CPU_OK 를 정한다: 1 이내 · 0 초과(또는 0초) · bad[<원문>] 읽지 못함
cpu_read() {
  local line last="" raw="" ms re='^([0-9]+)[.,]([0-9][0-9][0-9]) ([0-9]+)[.,]([0-9][0-9][0-9])$'
  CPU='?'; CPU_OK=''
  while IFS= read -r line || [ -n "$line" ]; do raw="$raw$line\\n"; last=$line; done < "$1"
  if [[ $last =~ $re ]]; then
    ms=$(( (10#${BASH_REMATCH[1]} + 10#${BASH_REMATCH[3]}) * 1000 + 10#${BASH_REMATCH[2]} + 10#${BASH_REMATCH[4]} ))
    CPU="$((ms / 1000)).$((ms % 1000 / 100))"
    if [ "$ms" -gt 0 ] && [ "$ms" -le $(($2 * 1000)) ]; then CPU_OK=1; else CPU_OK=0; fi
  else
    printf -v CPU_OK 'bad[%q]' "$raw"
  fi
}
