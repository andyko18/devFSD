# 성능 테스트 실행 절차

> `performance-test-ko` 의 판정에서 성능 임계값 신호가 있을 때만 Read 한다. 측정을 마치면 SKILL.md 의 「증거화」로 돌아간다.

## 성능 테스트 단계 (임계값 신호 존재 시)

### Step 1: 테스트 시나리오 설계

spec.md §NFR에서 임계값을 추출하여 테스트 시나리오를 작성한다.

**Load 테스트 패턴** (k6 예시 — downstream 부하 도구로 등가 구현):

```javascript
// tests/performance/load.js
import http from 'k6/http'
import { check, sleep } from 'k6'

export const options = {
  stages: [
    { duration: '1m', target: 50 },   // ramp up
    { duration: '3m', target: 50 },   // steady
    { duration: '1m', target: 0 },    // ramp down
  ],
  thresholds: {
    http_req_duration: ['p(95)<200'],  // spec.md §NFR p95 < 200ms
    http_req_failed: ['rate<0.01'],    // 에러율 < 1%
  },
}

export default function () {
  const res = http.get('http://localhost:3000/api/health')
  check(res, { 'status 200': (r) => r.status === 200 })
  sleep(1)
}
```

**Stress 테스트 패턴** (점진 부하 — k6 예시):

```javascript
export const options = {
  stages: [
    { duration: '2m', target: 100 },
    { duration: '5m', target: 100 },
    { duration: '2m', target: 200 },
    { duration: '5m', target: 200 },
    { duration: '2m', target: 0 },
  ],
}
```

> **주의**: 위 예시는 k6 기준. downstream 프로젝트가 Artillery·JMeter·Gatling·wrk 등을 사용하면 **동등한 검증**을 해당 도구로 구현한다. 임계값(thresholds) 설정은 spec.md §NFR 수치를 직접 반영한다.

### Step 2: 테스트 환경 전제 확인

- 서버가 실행 중인지 확인 (로컬 또는 스테이징)
- 부하 도구 설치 확인 (k6, artillery 등)
- 프로덕션 DB·외부 서비스 연결 여부 확인 (부하 테스트는 격리 환경 권장)
- 환경 미비 시 → "성능 테스트 실행 환경이 준비되지 않았습니다. [환경 설정 후 재실행 / skip]"

### Step 3: 테스트 실행 및 결과 판정

```bash
# k6 예시
k6 run tests/performance/load.js

# Artillery 예시
artillery run tests/performance/load.yml

# wrk 예시
wrk -t12 -c400 -d30s http://localhost:3000/api/health
```

**결과 분기**:

| 결과 | 처리 |
|---|---|
| 전 thresholds PASS | `PERFORMANCE: PASS — <임계값 목록> 전부 충족` → evidence.md append → **PR 생성 게이트** |
| 1개 이상 threshold FAIL | → **FAIL 분기** (아래) |
| 부하 도구 실행 자체 실패 | 사용자에게 보고 + 해결 후 재시도 |

---

## FAIL 분기 (chain 차단)

1개 이상 임계값이 초과되면:

```
PERFORMANCE: FAIL — thresholds 초과:
  - http_req_duration p(95): 실측 XXXms > 기준 200ms
  - http_req_failed rate: 실측 2.3% > 기준 1%
```

위 내용을 `.specops/<FID>/evidence.md`에 append 후 **chain 차단** → `devfsd:systematic-debugging-ko` 호출.

systematic-debugging-ko가 성능 문제 원인 분석·수정을 완료하면 다음 경로로 복귀:
```
수정 완료 → verifying-evidence-ko 재호출 → requesting-code-review-ko → receiving-code-review-ko → (chain 대로 security-review-ko →) integration-test-ko → performance-test-ko (재진입)
```

> 5원칙 2 문지기: 임계값 초과를 "큰 문제 아님"으로 격하해 PR을 생성하는 것은 금지. spec.md §NFR이 계약이다.
