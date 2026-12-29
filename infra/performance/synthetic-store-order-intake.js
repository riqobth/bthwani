import http from 'k6/http';
import {check,sleep} from 'k6';

const base=__ENV.BTHWANI_LOCAL_URL||'http://127.0.0.1:60279';
const expected=__ENV.EXPECT_ACCEPTING||'true';
if(!/^http:\/\/(127\.0\.0\.1|localhost)(:[0-9]+)?$/.test(base)||
 !/^[1-9][0-9]*$/.test(__ENV.STORE_ID||'')||!['true','false'].includes(expected)){
 throw new Error('Provide a local URL, synthetic STORE_ID and boolean EXPECT_ACCEPTING');
}
export const options={vus:2,duration:'5s',maxRedirects:0,
 thresholds:{checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']}};
export default function(){
 const response=http.get(base+'/public/stores/'+__ENV.STORE_ID,{timeout:'2s'});
 check(response,{
  'published Store remains readable':r=>r.status===200,
  'effective intake matches scenario':r=>{
   try{
    const store=r.json();
    return store.id===Number(__ENV.STORE_ID)&&store.acceptingOrders===(expected==='true')&&
     (expected==='true'||store.pauseReason==='');
   }catch{return false;}
  },
 });
 sleep(.1);
}
