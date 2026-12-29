import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,nonnegativeMinor,record,storeId,trimmedText,validCurrencyCode} from '../../validation/primitives';

type Schemas=components['schemas'];
export type OrderItemRemoval=NonNullable<Schemas['OrderItemRemoval']>;
export type ProposeOrderItemRemovalInput=Schemas['ProposeOrderItemRemovalInput'];
export type DecideOrderItemRemovalInput=Schemas['DecideOrderItemRemovalInput'];
const invalid=():never=>{throw new ServiceError(503)};
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const revision=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<=9223372036854775807n;
const items=(v:unknown):v is number[]=>Array.isArray(v)&&v.length>0&&v.length<=100&&v.every((id,i)=>storeId(id)&&(i===0||v[i-1]<id));
function reason(v:unknown,status:number):string{
 if(typeof v!=='string'||v.includes('\uFFFD'))throw new ServiceError(status);
 return trimmedText(v,240,status);
}
const quoteFields=['currentTotalMinor','newTotalMinor','subtotalMinor','discountMinor','currentWalletMinor','newWalletMinor','currentCashMinor','newCashMinor','walletReleaseMinor'] as const;
function parse(v:unknown,id:number,nullable:boolean):OrderItemRemoval|null{
 if(v===null&&nullable)return null;
 if(!record(v)||Object.keys(v).length!==8||v.orderId!==id||!uuid(v.proposalId)||!revision(v.expectedRevision)||
  !items(v.itemIds)||!['pending','stale','accepted','rejected'].includes(String(v.state))||!record(v.quote))return invalid();
 try{reason(v.reason,503)}catch{return invalid()}
 if(v.state==='accepted'||v.state==='rejected'){
  if(!revision(v.resultRevision)||BigInt(v.resultRevision)!==BigInt(v.expectedRevision)+(v.state==='accepted'?1n:0n))return invalid();
 }else if(v.resultRevision!==null)return invalid();
 const q=v.quote;
 if(Object.keys(q).length!==10||!validCurrencyCode(q.currency)||!quoteFields.every(k=>nonnegativeMinor(q[k])))return invalid();
 const n=q as unknown as Schemas['OrderItemRemovalQuote'];
 if(n.currentTotalMinor!==n.currentWalletMinor+n.currentCashMinor||n.newTotalMinor!==n.newWalletMinor+n.newCashMinor||
  n.newTotalMinor>n.currentTotalMinor||n.newWalletMinor>n.currentWalletMinor||n.newCashMinor>n.currentCashMinor||
  (n.walletReleaseMinor!==0&&n.walletReleaseMinor!==n.currentWalletMinor-n.newWalletMinor))return invalid();
 return v as OrderItemRemoval;
}
function checkId(id:number){if(!storeId(id))throw new ServiceError(400)}
function checkCommon(b:unknown):asserts b is Record<string,unknown>{
 if(!record(b)||!uuid(b.requestId)||!revision(b.expectedRevision))throw new ServiceError(400);
}
export function orderItemRemovalOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  readOrderItemRemoval:(s:Session,id:number)=>bounded(async signal=>{
   checkId(id);
   const r=await api.GET('/orders/{id}/item-removal/proposal',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,id,true);
  }),
  readStoreOrderItemRemoval:(s:Session,store:number,id:number)=>bounded(async signal=>{
   checkId(store);checkId(id);
   const r=await api.GET('/stores/{id}/orders/{orderId}/item-removal',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,id,true);
  }),
  proposeStoreOrderItemRemoval:(s:Session,store:number,id:number,b:ProposeOrderItemRemovalInput)=>bounded(async signal=>{
   checkId(store);checkId(id);checkCommon(b);
   if(Object.keys(b).length!==4||!items(b.itemIds))throw new ServiceError(400);
   reason(b.reason,400);
   const r=await api.POST('/stores/{id}/orders/{orderId}/item-removal',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=parse(r.data,id,false);
   if(!p||p.proposalId!==b.requestId||p.expectedRevision!==b.expectedRevision||p.reason!==b.reason||
    p.itemIds.length!==b.itemIds.length||p.itemIds.some((v,i)=>v!==b.itemIds[i]))return invalid();
   return p;
  }),
  decideOrderItemRemoval:(s:Session,id:number,b:DecideOrderItemRemovalInput)=>bounded(async signal=>{
   checkId(id);checkCommon(b);
   if(Object.keys(b).length!==4||!uuid(b.proposalId)||typeof b.accept!=='boolean')throw new ServiceError(400);
   const r=await api.POST('/orders/{id}/item-removal/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=parse(r.data,id,false);
   if(!p||p.proposalId!==b.proposalId||p.expectedRevision!==b.expectedRevision||p.state!==(b.accept?'accepted':'rejected'))return invalid();
   return p;
  }),
 };
}
