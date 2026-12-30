import http from 'k6/http';
import {check,fail} from 'k6';

const credentials=open(__ENV.BTHWANI_LOGIN_FILE).trim().split('\n');
const origin=__ENV.BTHWANI_CUSTOMER_ORIGIN||'http://customer.localhost:60279';
export const options={
 vus:2,duration:'5s',hosts:{'customer.localhost':'127.0.0.1'},
 thresholds:{http_req_failed:['rate<0.01'],http_req_duration:['p(95)<250'],checks:['rate==1']},
};
export function setup(){
 const headers={Accept:'application/json',Origin:origin,Referer:origin+'/'};
 const flow=http.get(origin+'/self-service/login/browser',{headers}).json();
 const csrf=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=http.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),
  JSON.stringify({method:'password',identifier:credentials[0],password:credentials[1],csrf_token:csrf}),
  {headers:{...headers,'Content-Type':'application/json'},redirects:0});
 if(response.status!==200&&response.status!==303)fail('Synthetic login failed');
 const cookies=http.cookieJar().cookiesForURL(origin);
 return {cookie:Object.entries(cookies).map(([key,values])=>key+'='+values[0]).join('; ')};
}
export default function(data){
 const r=http.post(origin+'/me/stores/1/discount-quote',
  JSON.stringify({subtotalMinor:600,currency:'YER'}),
  {headers:{'Content-Type':'application/json',Origin:origin,Cookie:data.cookie}});
 check(r,{'authenticated quote':x=>x.status===200&&typeof x.json('finalSubtotalMinor')==='number'});
}
