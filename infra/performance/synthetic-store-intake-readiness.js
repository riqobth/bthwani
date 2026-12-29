import http from 'k6/http';
import {check} from 'k6';

const origin=__ENV.BTHWANI_SYNTHETIC_ORIGIN;
const store=__ENV.BTHWANI_SYNTHETIC_STORE;
export const options={vus:4,duration:'10s',thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 if(!/^http:\/\/merchant\.localhost:[0-9]+$/.test(origin||'')||!/^[1-9][0-9]*$/.test(store||'')||
  !__ENV.BTHWANI_SYNTHETIC_COOKIE||!__ENV.BTHWANI_SYNTHETIC_CONTEXT)throw Error('Local synthetic session required');
}
export default function(){
 const response=http.get(origin+'/stores/'+store+'/intake-readiness',{
  headers:{Cookie:__ENV.BTHWANI_SYNTHETIC_COOKIE,'X-Merchant-Context':__ENV.BTHWANI_SYNTHETIC_CONTEXT}
 });
 check(response,{'scoped readiness':r=>{
  try{const v=r.json();return r.status===200&&String(v.storeId)===store&&
   typeof v.orderable==='boolean'&&typeof v.saleable==='boolean'&&(!v.orderable||!v.contactOnly)}
  catch{return false}
 }});
}
