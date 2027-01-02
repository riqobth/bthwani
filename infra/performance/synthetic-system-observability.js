import http from 'k6/http';
import {check} from 'k6';

const base = __ENV.BTHWANI_LOCAL_URL || 'http://127.0.0.1:60279';
if (!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(base)) {
  throw new Error('A local synthetic API URL is required');
}

export const options = {
  scenarios: {
    public_reads: {executor:'constant-arrival-rate',rate:20,timeUnit:'1s',duration:'10s',preAllocatedVUs:5,maxVUs:10},
  },
  maxRedirects: 0,
  thresholds: {dropped_iterations:['count==0'],checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']},
};

export default function () {
  const response = http.get(base+'/public/cities',{timeout:'2s'});
  check(response,{'local city read succeeds':r=>r.status===200});
}
