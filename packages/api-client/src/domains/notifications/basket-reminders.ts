import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,record,storeId} from '../../validation/primitives';

export type BasketReminderItem={storeId:number;itemId:number;quantity:number};
export type BasketReminder={id:number;requestId:string;items:BasketReminderItem[];state:'pending'|'delivered'|'cancelled'|'unavailable';createdAt:string;dueAt:string;deliveredAt:string|null;read:boolean};

export function canonicalBasketItems(items:readonly BasketReminderItem[]):BasketReminderItem[]|null{
 if(!Array.isArray(items)||!items.length||items.length>400)return null;
 const keys=new Set<string>(),counts=new Map<number,number>();
 for(const item of items){
  if(!item||!storeId(item.storeId)||!storeId(item.itemId)||!Number.isSafeInteger(item.quantity)||item.quantity<1||item.quantity>10000)return null;
  const key=`${item.storeId}.${item.itemId}`;
  if(keys.has(key))return null;
  keys.add(key);counts.set(item.storeId,(counts.get(item.storeId)??0)+1);
  if(counts.size>10||(counts.get(item.storeId)??0)>50)return null;
 }
 return items.map(({storeId,itemId,quantity})=>({storeId,itemId,quantity})).sort((a,b)=>a.storeId-b.storeId||a.itemId-b.itemId);
}
const same=(a:BasketReminderItem[],b:BasketReminderItem[])=>a.length===b.length&&a.every((item,i)=>{
 const other=b[i];return !!other&&item.storeId===other.storeId&&item.itemId===other.itemId&&item.quantity===other.quantity;
});
function parse(value:unknown):BasketReminder{
 if(!record(value)||Object.keys(value).length!==8||!storeId(value.id)||!isNonNilUuid(value.requestId)||
  !Array.isArray(value.items)||value.items.some((i:unknown)=>!record(i)||Object.keys(i).length!==3)||
  typeof value.state!=='string'||!['pending','delivered','cancelled','unavailable'].includes(value.state)||
  !isTimestamp(value.createdAt)||!isTimestamp(value.dueAt)||Date.parse(value.dueAt)<=Date.parse(value.createdAt)||
  typeof value.read!=='boolean')throw new ServiceError(503);
 const items=canonicalBasketItems(value.items);
 if(!items||!same(items,value.items))throw new ServiceError(503);
 if(value.state==='delivered'){
  if(!isTimestamp(value.deliveredAt)||Date.parse(value.deliveredAt)<Date.parse(value.dueAt))throw new ServiceError(503);
 }else if(value.deliveredAt!==null||value.read)throw new ServiceError(503);
 return {id:value.id,requestId:value.requestId,items,state:value.state as BasketReminder['state'],createdAt:value.createdAt,
  dueAt:value.dueAt,deliveredAt:value.deliveredAt as string|null,read:value.read};
}
export function basketReminderOperations({api,writeHeaders,bounded}:ClientContext){
 function id(n:number){if(!storeId(n))throw new ServiceError(400)}
 function basket(items:BasketReminderItem[]){const result=canonicalBasketItems(items);if(!result)throw new ServiceError(400);return result}
 function result(value:unknown,target?:number){const r=parse(value);if(target!==undefined&&r.id!==target)throw new ServiceError(503);return r}
 return {
  basketReminder:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/me/basket-reminder',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data===null)return null;
   const value=result(r.data);if(value.state!=='pending')throw new ServiceError(503);return value;
  }),
  setBasketReminder:(s:Session,requestId:string,items:BasketReminderItem[])=>bounded(async signal=>{
   if(!isNonNilUuid(requestId))throw new ServiceError(400);
   const canonical=basket(items);
   const r=await api.POST('/me/basket-reminder',{signal,headers:writeHeaders(s),body:{requestId,consent:true,items:canonical}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=result(r.data);if(value.requestId!==requestId||!same(value.items,canonical))throw new ServiceError(503);return value;
  }),
  cancelBasketReminder:(s:Session,target:number)=>bounded(async signal=>{
   id(target);const r=await api.POST('/me/basket-reminder/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=result(r.data,target);if(value.state==='pending')throw new ServiceError(503);return value;
  }),
  reconcileBasketReminder:(s:Session,target:number,items:BasketReminderItem[])=>bounded(async signal=>{
   id(target);const canonical=basket(items);
   const r=await api.POST('/me/basket-reminder/{id}/reconcile',{signal,headers:writeHeaders(s),params:{path:{id:target}},body:{items:canonical}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=result(r.data,target);if(!same(value.items,canonical))throw new ServiceError(503);return value;
  }),
  basketReminderHistory:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined)id(before);
   const r=await api.GET('/me/basket-reminder/history',{signal,headers:writeHeaders(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==2||!Array.isArray(r.data.items)||r.data.items.length>20||
    typeof r.data.more!=='boolean'||(r.data.more&&r.data.items.length!==20))throw new ServiceError(503);
   const items=r.data.items.map((v:unknown)=>result(v));
   if(items.some((v,i)=>v.state!=='delivered'||(i===0?before!==undefined&&v.id>=before:v.id>=(items[i-1]?.id??0))))throw new ServiceError(503);
   return {items,more:r.data.more};
  }),
  readBasketReminder:(s:Session,target:number)=>bounded(async signal=>{
   id(target);const r=await api.POST('/me/basket-reminder/{id}/read',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=result(r.data,target);if(value.state!=='delivered'||!value.read)throw new ServiceError(503);return value;
  })
 };
}
