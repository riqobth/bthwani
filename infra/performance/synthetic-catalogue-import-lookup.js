import http from 'k6/http';
import {check} from 'k6';

const origin=__ENV.BTHWANI_SYNTHETIC_ORIGIN;
const store=__ENV.BTHWANI_SYNTHETIC_STORE;
const variant=__ENV.BTHWANI_SYNTHETIC_VARIANT;
export const options={vus:4,duration:'10s',thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 if(!/^http:\/\/merchant\.localhost:[0-9]+$/.test(origin||'')||
  !/^[1-9][0-9]*$/.test(store||'')||!/^[1-9][0-9]*$/.test(variant||'')||
  !__ENV.BTHWANI_SYNTHETIC_COOKIE||!__ENV.BTHWANI_SYNTHETIC_CONTEXT)throw Error('Local synthetic session required');
}
export default function(){
 const response=http.get(origin+'/stores/'+store+'/catalogue/variants?after=0&q='+encodeURIComponent('#'+variant),{
  headers:{Cookie:__ENV.BTHWANI_SYNTHETIC_COOKIE,'X-Merchant-Context':__ENV.BTHWANI_SYNTHETIC_CONTEXT}
 });
 check(response,{'exact scoped variant':r=>{
  try{const rows=r.json();return r.status===200&&rows.length===1&&String(rows[0].variantId)===variant}catch{return false}
 }});
}
