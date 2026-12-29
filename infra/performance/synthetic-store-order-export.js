import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL,identity=__ENV.BTHWANI_IDENTITY_URL,store=__ENV.BTHWANI_STORE_ID;
export const options={vus:4,duration:'10s',thresholds:{
 http_req_failed:['rate<0.01'],iteration_duration:['p(95)<2000'],
}};
export function setup(){
 if(!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api||'')||
  !/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(identity||'')||!/^\d+$/.test(store||''))
  throw Error('Local synthetic endpoints and Store required');
 const flow=http.get(`${identity}/self-service/login/api`);
 const login=http.post(`${identity}/self-service/login?flow=${flow.json('id')}`,JSON.stringify({
  method:'password',identifier:__ENV.BTHWANI_LOGIN_IDENTIFIER,password:__ENV.BTHWANI_LOGIN_PASSWORD,
 }),{headers:{'Content-Type':'application/json'}});
 if(login.status!==200)throw Error('Synthetic login failed');
 return {token:login.json('session_token')};
}
export default function(data){
 let before,valid=true;
 for(;;){
  const url=`${api}/stores/${store}/orders/page?state=all${before===undefined?'':`&before=${before}`}`;
  const response=http.get(url,{headers:{'X-Session-Token':data.token}});
  if(response.status!==200){valid=false;break}
  const page=response.json();
  if(!Array.isArray(page.items)||typeof page.more!=='boolean'){valid=false;break}
  if(!page.more)break;
  const next=page.items.at(-1)?.id;
  if(!Number.isSafeInteger(next)||(before!==undefined&&next>=before)){valid=false;break}
  before=next;
 }
 check(valid,{'complete authorized order pages':v=>v});
}
