import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,trimmedText,validCurrencyCode} from '../../validation/primitives';

type Schemas=components['schemas'];
export type OrderDeliveryReschedule=NonNullable<Schemas['OrderDeliveryReschedule']>;
export type ProposeOrderDeliveryRescheduleInput=Schemas['ProposeOrderDeliveryRescheduleInput'];
export type CoordinateOrderDeliveryRescheduleInput=Schemas['CoordinateOrderDeliveryRescheduleInput'];
export type DecideOrderDeliveryRescheduleInput=Schemas['DecideOrderDeliveryRescheduleInput'];

const MAX_MINOR=9007199254740991;
const invalid=():never=>{throw new ServiceError(503)};
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const revision=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<=9223372036854775807n;
const signedMinor=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=-MAX_MINOR&&v<=MAX_MINOR;
const isoDate=(v:unknown):v is string=>typeof v==='string'&&v.length>0&&!Number.isNaN(Date.parse(v));

function textField(v:unknown,status:number):string{
 if(typeof v!=='string'||v.includes('\uFFFD'))throw new ServiceError(status);
 return trimmedText(v,240,status);
}

function parse(v:unknown,id:number,nullable:boolean):OrderDeliveryReschedule|null{
 if(v===null&&nullable)return null;
 if(!record(v)||Object.keys(v).length!==16||v.orderId!==id||!uuid(v.proposalId)||!revision(v.expectedRevision)||
  !isoDate(v.proposedWindowStart)||!isoDate(v.proposedWindowEnd)||
  Date.parse(v.proposedWindowEnd)<=Date.parse(v.proposedWindowStart)||
  ((v.originalWindowStart===null)!==(v.originalWindowEnd===null))||
  (v.originalWindowStart!==null&&(!isoDate(v.originalWindowStart)||!isoDate(v.originalWindowEnd)))||
  !signedMinor(v.feeDeltaMinor)||!validCurrencyCode(v.currency)||
  typeof v.requiresDeliveryCoordination!=='boolean'||typeof v.deliveryCoordinated!=='boolean'||
  !['pending','stale','accepted','rejected'].includes(String(v.state)))return invalid();
 try{textField(v.reason,503)}catch{return invalid()}
 if(v.coordinationNote!==null){
  try{textField(v.coordinationNote,503)}catch{return invalid()}
 }
 if(v.state==='accepted'||v.state==='rejected'){
  if(!revision(v.resultRevision)||BigInt(v.resultRevision)!==BigInt(v.expectedRevision)+(v.state==='accepted'?1n:0n))return invalid();
  if(v.state==='rejected'&&v.rejectionPath!=='cancellation_policy'&&v.rejectionPath!=='support_review')return invalid();
  if(v.state==='accepted'&&v.rejectionPath!==null)return invalid();
 }else if(v.resultRevision!==null||v.rejectionPath!==null)return invalid();
 return v as OrderDeliveryReschedule;
}

function checkId(id:number){if(!storeId(id))throw new ServiceError(400)}
function checkCommon(b:unknown):asserts b is Record<string,unknown>{
 if(!record(b)||!uuid(b.requestId)||!revision(b.expectedRevision))throw new ServiceError(400);
}

export function orderDeliveryRescheduleOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  readOrderDeliveryReschedule:(s:Session,id:number)=>bounded(async signal=>{
   checkId(id);
   const r=await api.GET('/orders/{id}/delivery-reschedule/proposal',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,id,true);
  }),
  readStoreOrderDeliveryReschedule:(s:Session,store:number,id:number)=>bounded(async signal=>{
   checkId(store);checkId(id);
   const r=await api.GET('/stores/{id}/orders/{orderId}/delivery-reschedule',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,id,true);
  }),
  proposeStoreOrderDeliveryReschedule:(s:Session,store:number,id:number,b:ProposeOrderDeliveryRescheduleInput)=>bounded(async signal=>{
   checkId(store);checkId(id);checkCommon(b);
   if(Object.keys(b).length!==6||!isoDate(b.proposedWindowStart)||!isoDate(b.proposedWindowEnd)||
    Date.parse(b.proposedWindowEnd)<=Date.parse(b.proposedWindowStart)||!signedMinor(b.feeDeltaMinor))throw new ServiceError(400);
   textField(b.reason,400);
   const r=await api.POST('/stores/{id}/orders/{orderId}/delivery-reschedule',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=parse(r.data,id,false);
   if(!p||p.proposalId!==b.requestId||p.expectedRevision!==b.expectedRevision||p.feeDeltaMinor!==b.feeDeltaMinor||p.reason!==b.reason)return invalid();
   return p;
  }),
  coordinateOrderDeliveryReschedule:(s:Session,store:number,id:number,b:CoordinateOrderDeliveryRescheduleInput)=>bounded(async signal=>{
   checkId(store);checkId(id);checkCommon(b);
   const keys=Object.keys(b);
   if((keys.length!==4&&keys.length!==5)||!uuid(b.proposalId)||typeof b.confirmed!=='boolean')throw new ServiceError(400);
   if(b.note!==undefined&&b.note!==null)textField(b.note,400);
   const r=await api.POST('/stores/{id}/orders/{orderId}/delivery-reschedule/coordinate',{signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=parse(r.data,id,false);
   if(!p||p.proposalId!==b.proposalId||p.expectedRevision!==b.expectedRevision)return invalid();
   return p;
  }),
  decideOrderDeliveryReschedule:(s:Session,id:number,b:DecideOrderDeliveryRescheduleInput)=>bounded(async signal=>{
   checkId(id);checkCommon(b);
   if(Object.keys(b).length!==5||!uuid(b.proposalId)||typeof b.accept!=='boolean'||typeof b.acceptFeeDelta!=='boolean')throw new ServiceError(400);
   const r=await api.POST('/orders/{id}/delivery-reschedule/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=parse(r.data,id,false);
   if(!p||p.proposalId!==b.proposalId||p.expectedRevision!==b.expectedRevision||p.state!==(b.accept?'accepted':'rejected'))return invalid();
   return p;
  }),
 };
}
