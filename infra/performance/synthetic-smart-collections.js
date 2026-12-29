import http from 'k6/http';
import {check,sleep} from 'k6';

const base=__ENV.BTHWANI_LOCAL_URL||'http://127.0.0.1:60279';
if(!/^http:\/\/(127\.0\.0\.1|localhost)(:[0-9]+)?$/.test(base)||!/^[1-9][0-9]*$/.test(__ENV.STORE_ID||'')){
 throw new Error('Provide a local URL and synthetic STORE_ID');
}
export const options={vus:2,duration:'5s',maxRedirects:0,
 thresholds:{checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']}};
export default function(){
 for(const key of ['newest','discounted']){
  const response=http.get(base+'/stores/'+__ENV.STORE_ID+'/smart-collections/'+key+'?limit=24',{timeout:'2s'});
  check(response,{
   'successful uncached collection':r=>r.status===200&&r.headers['Cache-Control']==='no-store',
   'bounded public offers':r=>{
    try{const data=r.json();return data.storeId===Number(__ENV.STORE_ID)&&data.items.length<=24&&
     data.items.every(x=>x.entry.offer.storeId===data.storeId&&!('stockQty' in x.entry.offer)&&!('availableBase' in x.entry.offer));}
    catch{return false;}
   },
  });
 }
 sleep(.1);
}
