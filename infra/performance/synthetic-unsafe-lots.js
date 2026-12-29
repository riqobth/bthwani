import http from 'k6/http';
import {check} from 'k6';

const api=__ENV.BTHWANI_API_URL,identity=__ENV.BTHWANI_IDENTITY_URL;
const store=__ENV.BTHWANI_STORE_ID,item=__ENV.BTHWANI_ITEM_ID;
export const options={vus:4,duration:'10s',thresholds:{
 checks:['rate==1'],http_req_failed:['rate==0'],http_req_duration:['p(95)<500']
}};
export function setup(){
 const local=v=>/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(v||'');
 if(!local(api)||!local(identity)||!/^\d+$/.test(store||'')||!/^\d+$/.test(item||''))throw Error('Local synthetic endpoints required');
 const flow=http.get(identity+'/self-service/login/api');
 const login=http.post(identity+'/self-service/login?flow='+flow.json('id'),JSON.stringify({
  method:'password',identifier:__ENV.BTHWANI_LOGIN_IDENTIFIER,password:__ENV.BTHWANI_LOGIN_PASSWORD
 }),{headers:{'Content-Type':'application/json'}});
 if(login.status!==200)throw Error('Synthetic login failed');
 return {token:login.json('session_token')};
}
export default function(data){
 const r=http.get(api+'/stores/'+store+'/items/'+item+'/stock/lot-balances',{
  headers:{'X-Session-Token':data.token}});
 check(r,{'authorized lot status read':v=>{
  try{return v.status===200&&v.json().some(l=>l.code==='UNSAFE-DEMO'&&l.stopped===true)}catch{return false}
 }});
}
