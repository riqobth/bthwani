import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import type {components} from '../../generated/api.generated';
import {isNonNilUuid,record,storeId,trimmedText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type LotExpiryPreference=components['schemas']['LotExpiryPreference'];
export type LotExpiryAlert=components['schemas']['LotExpiryAlert'];
export type LotExpiryAlertPage=components['schemas']['LotExpiryAlertPage'];
const revision=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)&&BigInt(v)<=9223372036854775807n;
const date=(v:unknown):v is string=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&
 Number.isFinite(Date.parse(`${v}T00:00:00Z`))&&new Date(`${v}T00:00:00Z`).toISOString().slice(0,10)===v&&v>='1900-01-01'&&v<='2090-12-31';
function preference(v:unknown):LotExpiryPreference{
 if(!record(v)||Object.keys(v).length!==2||!revision(v.revision)||
  !(v.days===null||(Number.isInteger(v.days)&&Number(v.days)>=1&&Number(v.days)<=90)))throw new ServiceError(503);
 return v as LotExpiryPreference;
}
function alert(v:unknown):LotExpiryAlert{
 if(!record(v)||Object.keys(v).length!==12||!isNonNilUuid(v.balanceId)||!isNonNilUuid(v.lotId)||
  !isNonNilUuid(v.stockId)||!storeId(v.itemId)||!date(v.expiresOn)||
  !Number.isSafeInteger(v.quantity)||Number(v.quantity)<1||typeof v.measured!=='boolean'||typeof v.read!=='boolean')
  throw new ServiceError(503);
 try{trimmedText(v.title,120,1200);trimmedText(v.locationName,120,1200);trimmedText(v.unit,40,400);trimmedText(v.code,80,800)}
 catch{throw new ServiceError(503)}
 return v as LotExpiryAlert;
}
export function lotExpiryOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const check=(store:number)=>{if(!storeId(store))throw new ServiceError(400)};
 return {
  lotExpiryPreference:(s:Session,store:number)=>bounded(async signal=>{
   check(store);const r=await api.GET('/stores/{id}/lot-expiry-preference',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return preference(r.data);
  }),
  setLotExpiryPreference:(s:Session,store:number,input:LotExpiryPreference)=>bounded(async signal=>{
   check(store);try{preference(input)}catch{throw new ServiceError(400)}
   if(BigInt(input.revision)>=9223372036854775807n)throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/lot-expiry-preference',{signal,headers:writeHeaders(s),params:{path:{id:store}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=preference(r.data);
   if(result.days!==input.days||BigInt(result.revision)!==BigInt(input.revision)+1n)throw new ServiceError(503);
   return result;
  }),
  lotExpiryAlerts:(s:Session,store:number,after?:string)=>bounded(async signal=>{
   check(store);if(after!==undefined&&!isNonNilUuid(after))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/lot-expiry-alerts',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>50||(v.next!==null&&!isNonNilUuid(v.next)))throw new ServiceError(503);
   const items=v.items.map(alert);
   if(items.some((a,i)=>a.balanceId<=(i?items[i-1]?.balanceId??'':after??''))||
    (v.next!==null&&(items.length!==50||v.next!==items.at(-1)?.balanceId)))throw new ServiceError(503);
   return {items,next:v.next} as LotExpiryAlertPage;
  }),
  readLotExpiryAlert:(s:Session,store:number,balance:string,expiry:string)=>bounded(async signal=>{
   check(store);if(!isNonNilUuid(balance)||!date(expiry))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/lot-expiry-alerts/{balanceId}/read',{signal,headers:writeHeaders(s),
    params:{path:{id:store,balanceId:balance},query:{expiry}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=alert(r.data);if(result.balanceId!==balance||result.expiresOn!==expiry||!result.read)throw new ServiceError(503);
   return result;
  }),
 };
}
