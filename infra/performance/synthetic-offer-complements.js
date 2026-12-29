import http from 'k6/http';
import {check,sleep} from 'k6';

const base=__ENV.BTHWANI_LOCAL_URL||'http://127.0.0.1:60279';
if(!/^http:\/\/(127\.0\.0\.1|localhost)(:[0-9]+)?$/.test(base)||
 !/^[1-9][0-9]*$/.test(__ENV.STORE_ID||'')||!/^[1-9][0-9]*$/.test(__ENV.ITEM_ID||'')){
 throw new Error('Provide a local URL and synthetic STORE_ID and ITEM_ID');
}
export const options={
 vus:2,duration:'5s',maxRedirects:0,
 thresholds:{checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']},
};
export default function(){
 const response=http.get(base+'/public/stores/'+__ENV.STORE_ID+'/items/'+__ENV.ITEM_ID+'/complements',{timeout:'2s'});
 check(response,{
  'public read succeeds':r=>r.status===200,
  'bounded public projections':r=>{
   try{const rows=r.json();return Array.isArray(rows)&&rows.length<=6&&rows.every(x=>x.offer.storeId===Number(__ENV.STORE_ID)&&!('stockQty' in x.offer)&&!('availableBase' in x.offer));}
   catch{return false;}
  },
 });
 sleep(0.1);
}
