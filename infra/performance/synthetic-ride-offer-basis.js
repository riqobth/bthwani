import http from 'k6/http';
import {check,sleep} from 'k6';
const origin=__ENV.BTHWANI_API,token=__ENV.BTHWANI_TOKEN,scope=__ENV.BTHWANI_SCOPE,id=__ENV.BTHWANI_RIDE;
if(!/^http:\/\/127\.0\.0\.1:[0-9]+$/.test(origin||'')||!token||!/^[a-f0-9]{64}$/.test(scope||'')||!/^\d+$/.test(id||''))throw Error('Local synthetic credentials required');
export const options={vus:8,duration:'10s',thresholds:{http_req_failed:['rate==0'],checks:['rate==1'],http_req_duration:['p(95)<500']}};
export default function(){
 const r=http.get(origin+'/mobility/ride-offers/'+id+'/basis',{headers:{'X-Session-Token':token,'X-Merchant-Context':scope},tags:{name:'customer ride offer basis'}});
 check(r,{'authorized captured estimate':v=>{try{const p=v.json();return v.status===200&&p.offers.length>0&&p.offers[0].estimate.isEstimate===true}catch{return false}}});
 sleep(.2);
}
