import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL;
export const options={vus:4,duration:'10s',thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 if(!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api||''))throw Error('Local synthetic API required');
}
export default function(){
 const response=http.get(api+'/public/discovery/offers?q=Synthetic%20honey&offset=0');
 check(response,{'English search returns eligible product content':r=>{
  try{const rows=r.json();return r.status===200&&Array.isArray(rows)&&rows.some(row=>row.content?.nameEn==='Synthetic honey')}catch{return false}
 }});
}
