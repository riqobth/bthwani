import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';

export type OfferAlert={itemId:number;storeId:number;title:string;measured:boolean;withdrawn:boolean;subscribed:boolean;notified:boolean;read:boolean};

export function offerAlertOperations({api,writeHeaders,bounded}:ClientContext){
 function id(value:number){if(!storeId(value))throw new ServiceError(400)}
 function parse(value:unknown,target?:number):OfferAlert{
  if(!record(value)||Object.keys(value).length!==8||!storeId(value.itemId)||!storeId(value.storeId)||
   (target!==undefined&&value.itemId!==target)||typeof value.subscribed!=='boolean'||
   typeof value.measured!=='boolean'||typeof value.withdrawn!=='boolean'||typeof value.notified!=='boolean'||typeof value.read!=='boolean'||
   (value.notified&&!value.subscribed)||(value.read&&!value.notified))throw new ServiceError(503);
  return {itemId:value.itemId,storeId:value.storeId,title:trimmedText(value.title,243,503),
   measured:value.measured,withdrawn:value.withdrawn,subscribed:value.subscribed,notified:value.notified,read:value.read};
 }
 return {
  offerAlerts:(s:Session)=>bounded(async(signal)=>{
   const r=await api.GET('/me/offer-alerts',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const items=r.data.map((v:unknown)=>parse(v));
   if(items.some((v,i)=>!v.subscribed||(i>0&&(items[i-1]?.itemId??0)<=v.itemId)))throw new ServiceError(503);
   return items;
  }),
  offerAlert:(s:Session,target:number)=>bounded(async(signal)=>{
   id(target);const r=await api.GET('/me/offer-alerts/{id}',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,target);
  }),
  setOfferAlert:(s:Session,target:number,subscribed:boolean)=>bounded(async(signal)=>{
   id(target);const options={signal,headers:writeHeaders(s),params:{path:{id:target}}};
   const r=subscribed?await api.PUT('/me/offer-alerts/{id}',options):await api.DELETE('/me/offer-alerts/{id}',options);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parse(r.data,target);if(result.subscribed!==subscribed)throw new ServiceError(503);return result;
  }),
  readOfferAlert:(s:Session,target:number)=>bounded(async(signal)=>{
   id(target);const r=await api.PUT('/me/offer-alerts/{id}/read',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parse(r.data,target);if(!result.read)throw new ServiceError(503);return result;
  })
 };
}
