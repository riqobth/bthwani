import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validDraftText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type S=components['schemas'];
export type StoreCustodyReturn=S['StoreCustodyReturn'];
export type StoreCustodyReturnReceipt=S['StoreCustodyReturnReceipt'];
export type StoreCustodyReturnCommand=S['StoreCustodyReturnCommand'];
const invalid=():never=>{throw new ServiceError(503)};
const id=(n:number)=>{if(!storeId(n))throw new ServiceError(400)};
const key=(v:unknown)=>isNonNilUuid(v)&&v===String(v).toLowerCase();
const reason=(v:unknown)=>typeof v==='string'&&v.length>0&&v===v.trim()&&Array.from(v).length<=1000&&validDraftText(v);
function receipt(v:unknown,order:number,store?:number):StoreCustodyReturnReceipt {
 if(!record(v)||Object.keys(v).length!==8||v.orderId!==order||!storeId(v.storeId)||
  (store!==undefined&&v.storeId!==store)||!storeId(v.revision)||!storeId(v.actorId)||!key(v.requestId)||
  !['request','confirm'].includes(String(v.action))||!reason(v.reason)||!isTimestamp(v.createdAt))return invalid();
 return v as StoreCustodyReturnReceipt;
}
function status(v:unknown,order:number,store?:number):StoreCustodyReturn {
 if(!record(v)||Object.keys(v).length!==5||v.orderId!==order||!storeId(v.revision))return invalid();
 if(v.state==='none'){if(v.request!==null||v.confirmation!==null)return invalid()}
 else if(v.state==='requested'||v.state==='returned'){
  const req=receipt(v.request,order,store);
  if(req.action!=='request'||req.revision>v.revision)return invalid();
  if(v.state==='requested'){if(v.confirmation!==null)return invalid()}
  else {
   const conf=receipt(v.confirmation,order,req.storeId);
   if(conf.action!=='confirm'||conf.revision<=req.revision||conf.revision>v.revision||conf.requestId===req.requestId)return invalid();
  }
 } else return invalid();
 return v as StoreCustodyReturn;
}
function checkCommand(b:StoreCustodyReturnCommand,action:'request'|'confirm'){
 if(!record(b)||Object.keys(b).length!==4||!key(b.requestId)||!nonnegativeMinor(b.expectedRevision)||
  b.expectedRevision<1||b.expectedRevision>=Number.MAX_SAFE_INTEGER||b.action!==action||!reason(b.reason))throw new ServiceError(400);
}
function commandReceipt(v:unknown,order:number,store:number|undefined,b:StoreCustodyReturnCommand){
 const c=receipt(v,order,store);
 if(c.revision!==b.expectedRevision+1||c.requestId!==b.requestId||c.action!==b.action||c.reason!==b.reason)return invalid();
 return c;
}
export function storeCustodyReturnOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  captainStoreCustodyReturn:(s:Session,order:number)=>bounded(async signal=>{
   id(order);const r=await api.GET('/captain/orders/{id}/safety/custody-return',{signal,cache:'no-store',headers:headers(s),params:{path:{id:order}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return status(r.data,order);
  }),
  commandCaptainStoreCustodyReturn:(s:Session,order:number,b:StoreCustodyReturnCommand)=>bounded(async signal=>{
   id(order);checkCommand(b,'request');const r=await api.POST('/captain/orders/{id}/safety/custody-return',{signal,headers:writeHeaders(s),params:{path:{id:order}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);return commandReceipt(r.data,order,undefined,b);
  }),
  merchantStoreCustodyReturn:(s:Session,store:number,order:number)=>bounded(async signal=>{
   id(store);id(order);const r=await api.GET('/stores/{id}/orders/{orderId}/safety/custody-return',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store,orderId:order}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return status(r.data,order,store);
  }),
  commandMerchantStoreCustodyReturn:(s:Session,store:number,order:number,b:StoreCustodyReturnCommand)=>bounded(async signal=>{
   id(store);id(order);checkCommand(b,'confirm');const r=await api.POST('/stores/{id}/orders/{orderId}/safety/custody-return',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:order}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);return commandReceipt(r.data,order,store,b);
  }),
 };
}
