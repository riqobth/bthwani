import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL;
const store=__ENV.BTHWANI_STORE_ID;
const items=String(__ENV.BTHWANI_ITEM_IDS||'').split(',');
export const options={vus:4,duration:'10s',thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 if(!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api||'')||!/^\d+$/.test(store||'')||
  items.length!==3||items.some(id=>!/^\d+$/.test(id)))throw Error('Local synthetic endpoints required');
}
export default function(){
 const responses=http.batch(items.map(id=>['GET',`${api}/public/stores/${store}/items/${id}/comparison`]));
 responses.forEach((response,index)=>{check(response,{'current public comparison':r=>{
  try{const value=r.json();return r.status===200&&String(value.itemId)===items[index]&&
   String(value.storeId)===store&&value.attributes!==undefined&&!('stockQty' in value)}catch{return false}
 }});});
}
