import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL, identity=__ENV.BTHWANI_IDENTITY_URL, store=__ENV.BTHWANI_STORE_ID;
const local=/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/;
export const options={vus:2,duration:'5s',maxRedirects:0,thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<1000'],
}};
export function setup(){
 if(!local.test(api||'')||!local.test(identity||'')||!/^[1-9][0-9]*$/.test(store||'')||
  !__ENV.BTHWANI_LOGIN_IDENTIFIER||!__ENV.BTHWANI_LOGIN_PASSWORD)throw Error('Local synthetic account and Store required');
 const flow=http.get(identity+'/self-service/login/api');
 if(flow.status!==200)throw Error('Synthetic login flow failed');
 const login=http.post(identity+'/self-service/login?flow='+flow.json('id'),JSON.stringify({
  method:'password',identifier:__ENV.BTHWANI_LOGIN_IDENTIFIER,password:__ENV.BTHWANI_LOGIN_PASSWORD,
 }),{headers:{'Content-Type':'application/json'}});
 if(login.status!==200)throw Error('Synthetic staff login failed');
 return {token:login.json('session_token')};
}
export default function(data){
 const headers={'X-Session-Token':data.token};
 const orders=http.get(api+'/stores/'+store+'/orders/page?state=all',{headers});
 check(orders,{'scoped orders omit private delivery data':r=>{
  try{return r.status===200&&Array.isArray(r.json('items'))&&r.json('items').every(o=>
   !o.deliveryDestination&&!o.assignedVehicle&&!o.paymentSplit&&!o.afterDeliveryReview);
  }catch{return false;}
 }});
 const items=http.get(api+'/stores/'+store+'/items',{headers});
 check(items,{'scoped catalogue readable':r=>{try{return r.status===200&&Array.isArray(r.json());}catch{return false;}}});
}
