import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isTimestamp,record,storeId,trimmedText} from '../../validation/primitives';

export type StoreOfferFollow={storeId:number;following:boolean;published:boolean;marketingEnabled:boolean};
export type FollowedOfferStore={storeId:number;name:string;published:boolean};
export type StoreOfferInboxPage={items:StoreOfferMessage[];more:boolean;unreadCount:number};
export type StoreOfferMessage={itemId:number;storeId:number;storeName:string;title:string;withdrawn:boolean;read:boolean;measured:boolean;deliveredAt:string};

export function storeOfferMarketingOperations({api,writeHeaders,bounded}:ClientContext){
 function id(value:number){if(!storeId(value))throw new ServiceError(400)}
 function follow(value:unknown,target:number):StoreOfferFollow{
  if(!record(value)||Object.keys(value).length!==4||value.storeId!==target||
   typeof value.following!=='boolean'||typeof value.published!=='boolean'||typeof value.marketingEnabled!=='boolean')
   throw new ServiceError(503);
  return {storeId:target,following:value.following,published:value.published,marketingEnabled:value.marketingEnabled};
 }
 function message(value:unknown,target?:number):StoreOfferMessage{
  if(!record(value)||Object.keys(value).length!==8||!storeId(value.itemId)||!storeId(value.storeId)||
   (target!==undefined&&value.itemId!==target)||typeof value.withdrawn!=='boolean'||typeof value.read!=='boolean'||typeof value.measured!=='boolean'||
   !isTimestamp(value.deliveredAt))throw new ServiceError(503);
  return {itemId:value.itemId,storeId:value.storeId,storeName:trimmedText(value.storeName,100,503),
   title:trimmedText(value.title,243,503),withdrawn:value.withdrawn,read:value.read,measured:value.measured,deliveredAt:value.deliveredAt};
 }
 return {
  storeOfferFollow:(s:Session,target:number)=>bounded(async(signal)=>{
   id(target);const r=await api.GET('/me/store-offer-follows/{id}',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return follow(r.data,target);
  }),
  setStoreOfferFollow:(s:Session,target:number,following:boolean)=>bounded(async(signal)=>{
   id(target);const options={signal,headers:writeHeaders(s),params:{path:{id:target}}};
   const r=following?await api.PUT('/me/store-offer-follows/{id}',options):await api.DELETE('/me/store-offer-follows/{id}',options);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=follow(r.data,target);if(result.following!==following)throw new ServiceError(503);return result;
  }),
  followedOfferStores:(s:Session)=>bounded(async(signal)=>{
   const r=await api.GET('/me/store-offer-follows',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   return r.data.map((v:unknown,i):FollowedOfferStore=>{
    if(!record(v)||Object.keys(v).length!==3||!storeId(v.storeId)||typeof v.published!=='boolean'||
     (i>0&&(!r.data||(r.data[i-1]?.storeId??0)<=v.storeId)))throw new ServiceError(503);
    return {storeId:v.storeId,name:trimmedText(v.name,100,503),published:v.published};
   });
  }),
  storeOfferInbox:(s:Session,before?:number)=>bounded(async(signal)=>{
   if(before!==undefined)id(before);
   const r=await api.GET('/me/store-offer-inbox',{signal,headers:writeHeaders(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==3||!Array.isArray(r.data.items)||r.data.items.length>50||
    typeof r.data.more!=='boolean'||(r.data.more&&r.data.items.length!==50)||
    !Number.isSafeInteger(r.data.unreadCount)||r.data.unreadCount<0)throw new ServiceError(503);
   const items=r.data.items.map((v:unknown)=>message(v));
   if(new Set(items.map(item=>item.itemId)).size!==items.length||items.some((v,i)=>{
     const prior=items[i-1];
     return (before!==undefined&&v.itemId===before)||(prior!==undefined&&
      (Date.parse(prior.deliveredAt)<Date.parse(v.deliveredAt)||
       (prior.deliveredAt===v.deliveredAt&&prior.itemId<=v.itemId)));
    })||items.filter(item=>!item.read).length>r.data.unreadCount)throw new ServiceError(503);
   return {items,more:r.data.more,unreadCount:r.data.unreadCount} as StoreOfferInboxPage;
  }),
  readStoreOfferMessage:(s:Session,target:number)=>bounded(async(signal)=>{
   id(target);const r=await api.PUT('/me/store-offer-inbox/{id}/read',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=message(r.data,target);if(!result.read)throw new ServiceError(503);return result;
  })
 };
}
