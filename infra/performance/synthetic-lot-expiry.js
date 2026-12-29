import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL,identity=__ENV.BTHWANI_IDENTITY_URL;
const store=__ENV.BTHWANI_STORE_ID;
export const options={vus:8,duration:'10s',thresholds:{http_req_failed:['rate<0.01'],http_req_duration:['p(95)<500']}};
function headers(token){return {'Content-Type':'application/json','X-Session-Token':token}}
export function setup(){
 if(!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api||'')||
  !/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(identity||'')||!/^\d+$/.test(store||''))
  throw new Error('Local synthetic endpoints and Store required');
 const flow=http.get(identity+'/self-service/login/api');
 const login=http.post(identity+'/self-service/login?flow='+flow.json('id'),JSON.stringify({
  method:'password',identifier:__ENV.BTHWANI_LOGIN_IDENTIFIER,password:__ENV.BTHWANI_LOGIN_PASSWORD
 }),{headers:{'Content-Type':'application/json'}});
 if(login.status!==200)throw new Error('Synthetic login failed');
 const token=login.json('session_token'),url=api+'/stores/'+store+'/lot-expiry-preference';
 const pref=http.get(url,{headers:headers(token)});
 if(pref.status!==200)throw new Error('Preference unavailable');
 const initial=pref.json();
 const saved=http.put(url,JSON.stringify({days:7,revision:initial.revision}),{headers:headers(token)});
 if(saved.status!==200)throw new Error('Preference update failed');
 return {token,initial};
}
export default function(data){
 const response=http.get(api+'/stores/'+store+'/lot-expiry-alerts',{headers:headers(data.token)});
 check(response,{'authorized alert list':r=>r.status===200&&Array.isArray(r.json('items'))});
}
export function teardown(data){
 const url=api+'/stores/'+store+'/lot-expiry-preference';
 const current=http.get(url,{headers:headers(data.token)});
 if(current.status===200){
  const restored=http.put(url,JSON.stringify({days:data.initial.days,revision:current.json('revision')}),{headers:headers(data.token)});
  check(restored,{'preference restored':r=>r.status===200});
 }
}
