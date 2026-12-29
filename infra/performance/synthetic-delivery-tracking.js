import http from 'k6/http';
import {check,sleep} from 'k6';

const url=__ENV.BTHWANI_TRACKING_URL;
const token=__ENV.BTHWANI_TRACKING_TOKEN;
if(!/^http:\/\/127\.0\.0\.1:[0-9]+$/.test(url||'')||!/^[0-9a-f]{64}$/.test(token||'')){
 throw new Error('A local synthetic API origin and tracking token are required');
}
export const options={
 vus:8,duration:'10s',
 thresholds:{http_req_failed:['rate==0'],checks:['rate==1'],http_req_duration:['p(95)<500']}
};
export default function(){
 const response=http.post(url+'/public/delivery-tracking',JSON.stringify({token}),
  {headers:{'Content-Type':'application/json'},tags:{name:'public delivery tracking'}});
 check(response,{'minimal current status':r=>{
  if(r.status!==200)return false;
  try{const v=r.json();return Object.keys(v).length===2&&['assigned','in_transit','delivered'].includes(v.stage)&&!!v.expiresAt}
  catch{return false}
 }});
 sleep(0.2);
}
