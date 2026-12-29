import http from 'k6/http';
import {check,sleep} from 'k6';

const base=__ENV.BTHWANI_LOCAL_URL||'http://127.0.0.1:60279';
if(!/^http:\/\/(127\.0\.0\.1|localhost)(:[0-9]+)?$/.test(base)||!/^[1-9][0-9]*$/.test(__ENV.STORE_ID||'')){
 throw new Error('Provide a local URL and synthetic STORE_ID');
}
export const options={vus:2,duration:'5s',maxRedirects:0,
 thresholds:{checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']}};
export default function(){
 const response=http.get(base+'/stores/'+__ENV.STORE_ID+'/preparation-estimate/public',{timeout:'2s'});
 check(response,{
  'published estimate is uncached':r=>r.status===200&&r.headers['Cache-Control']==='no-store',
  'only public estimate fields':r=>{
   try{
    const v=r.json();
    return Object.keys(v).length===3&&v.storeId===Number(__ENV.STORE_ID)&&
     typeof v.revision==='string'&&/^(0|[1-9][0-9]*)$/.test(v.revision)&&
     (v.minutes===null||Number.isInteger(v.minutes)&&v.minutes>=1&&v.minutes<=2147483647);
   }catch{return false;}
  },
 });
 sleep(.1);
}
