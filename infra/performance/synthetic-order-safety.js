import http from 'k6/http';
import {check,sleep} from 'k6';

const base=__ENV.BTHWANI_LOCAL_URL||'http://127.0.0.1:60279';
const host=__ENV.BTHWANI_CUSTOMER_HOST||'customer.localhost:60279';
const ids=String(__ENV.ORDER_IDS||'').split(',').map(Number);
if(!/^http:\/\/(127\.0\.0\.1|localhost)(:[0-9]+)?$/.test(base)||
 !/^customer\.localhost:[0-9]+$/.test(host)||!__ENV.BTHWANI_COOKIE||
 ids.length<1||ids.length>50||new Set(ids).size!==ids.length||
 ids.some(id=>!Number.isSafeInteger(id)||id<1)){
 throw new Error('Provide local host, synthetic session cookie and unique order IDs');
}
export const options={vus:2,duration:'5s',maxRedirects:0,
 thresholds:{checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000']}};
export default function(){
 const r=http.post(base+'/me/order-safety/status',JSON.stringify({orderIds:ids}),{
  headers:{Host:host,Origin:'http://'+host,Cookie:__ENV.BTHWANI_COOKIE,'Content-Type':'application/json',Accept:'application/json'},timeout:'2s'});
 check(r,{'authorized safety batch':v=>{
  try{const items=v.json().items;return v.status===200&&items.length===ids.length&&
   items.every((item,i)=>item.orderId===ids[i]&&typeof item.active==='boolean'&&Object.keys(item).length===2)}
  catch{return false}
 }});
 sleep(.1);
}
