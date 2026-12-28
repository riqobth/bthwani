import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,record,storeId,validCurrencyCode} from '../../validation/primitives';

export type CaptainTipKind='delivery'|'ride';
export type CaptainTipContext={currency:string;tip:null|{id:number;amountMinor:number;currency:string;createdAt:string}};
function parseContext(value:unknown):CaptainTipContext{
 if(!record(value)||Object.keys(value).length!==2||!validCurrencyCode(value.currency))throw new ServiceError(503);
 const tip=value.tip;
 if(tip!==null&&(!record(tip)||Object.keys(tip).length!==4||!storeId(tip.id)||!storeId(tip.amountMinor)||
   tip.currency!==value.currency||!isTimestamp(tip.createdAt)))throw new ServiceError(503);
 return value as CaptainTipContext;
}
function validTarget(kind:CaptainTipKind,id:number){return (kind==='delivery'||kind==='ride')&&storeId(id)}
export function captainTipOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  customerCaptainTip:(s:Session,kind:CaptainTipKind,id:number)=>bounded(async signal=>{
   if(!validTarget(kind,id))throw new ServiceError(400);
   const r=await api.GET('/me/captain-tips/{kind}/{id}',{signal,headers:headers(s),params:{path:{kind,id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseContext(r.data);
  }),
  giveCustomerCaptainTip:(s:Session,kind:CaptainTipKind,id:number,requestId:string,amountMinor:number,currency:string)=>bounded(async signal=>{
   if(!validTarget(kind,id)||!isNonNilUuid(requestId)||!storeId(amountMinor)||!validCurrencyCode(currency))throw new ServiceError(400);
   const r=await api.POST('/me/captain-tips/{kind}/{id}',{signal,headers:writeHeaders(s),params:{path:{kind,id}},
    body:{requestId,amountMinor,currency}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseContext(r.data);
   if(result.currency!==currency||result.tip?.amountMinor!==amountMinor)throw new ServiceError(503);
   return result;
  }),
 };
}
