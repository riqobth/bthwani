import http from 'k6/http';
import { check, sleep } from 'k6';

// A bounded local smoke test for the disposable payment simulator.
// This does not measure payment processing or production capacity.
export const options = {
  vus: 2,
  duration: '5s',
  maxRedirects: 0,
  thresholds: {
    checks: ['rate==1'],
    http_req_failed: ['rate==0'],
  },
};

export default function () {
  const response = http.get('http://127.0.0.1:60283/health', { timeout: '2s' });
  check(response, { 'simulator responds with 200': (result) => result.status === 200 });
  sleep(0.1);
}
