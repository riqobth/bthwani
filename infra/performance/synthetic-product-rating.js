import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL,offer=__ENV.BTHWANI_OFFER_ID;
export const options={vus:4,duration:'10s',maxRedirects:0,thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 if(!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api||'')||!/^[1-9][0-9]*$/.test(offer||''))
  throw Error('Local synthetic API and offer required');
}
export default function(){
 const response=http.get(api+'/public/offers/'+offer+'/product-rating',{timeout:'2s'});
 check(response,{'public product aggregate':r=>{
  try{const v=r.json();return r.status===200&&String(v.offerId)===offer&&v.productId>0&&
   v.count>=1&&v.total>=v.count&&v.total<=5*v.count&&Object.keys(v).length===4;}catch{return false}
 }});
}
