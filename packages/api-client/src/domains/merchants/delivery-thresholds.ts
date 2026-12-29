import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid, nonnegativeMinor, record, storeId} from '../../validation/primitives';

type Schemas=components['schemas'];
export type DeliveryThresholdReview=Schemas['DeliveryThresholdReview'];
export type PublicStoreDeliveryThresholds=Schemas['PublicStoreDeliveryThresholds'];
export type DeliveryThresholdPolicy=Schemas['DeliveryThresholdPolicy'];
export type PublishDeliveryThresholdPolicyInput=Schemas['PublishDeliveryThresholdPolicyInput'];
export type StoreDeliveryThresholds=Schemas['StoreDeliveryThresholds'];
export type SaveStoreDeliveryThresholdsInput=Schemas['SaveStoreDeliveryThresholdsInput'];

const invalid=():never=>{throw new ServiceError(503)};
const version=(v:unknown):v is number=>nonnegativeMinor(v);
const amount=(v:unknown)=>v===null||nonnegativeMinor(v);
const currency=(v:unknown)=>typeof v==='string'&&/^[A-Z]{3}$/.test(v);
const key=(v:unknown)=>isNonNilUuid(v)&&v===String(v).toLowerCase();
function policy(v:unknown):DeliveryThresholdPolicy{
 if(!record(v)||Object.keys(v).length!==3||!version(v.version)||
  typeof v.allowStoreMinimum!=='boolean'||typeof v.allowStoreFreeThreshold!=='boolean'||
  (v.version===0&&(v.allowStoreMinimum||v.allowStoreFreeThreshold)))return invalid();
 return v as DeliveryThresholdPolicy;
}
function thresholds(v:unknown,id:number):StoreDeliveryThresholds{
 if(!record(v)||Object.keys(v).length!==10||v.storeId!==id||!version(v.version)||!version(v.platformVersion)||
  typeof v.allowStoreMinimum!=='boolean'||typeof v.allowStoreFreeThreshold!=='boolean'||
  !amount(v.minimumMinor)||!amount(v.freeThresholdMinor)||!amount(v.effectiveMinimumMinor)||!amount(v.effectiveFreeThresholdMinor)||
  ((v.minimumMinor===null&&v.freeThresholdMinor===null)?v.currency!==null:!currency(v.currency))||
  (v.version===0&&(v.minimumMinor!==null||v.freeThresholdMinor!==null))||
  (v.version>0&&v.platformVersion===0)||
  (v.platformVersion===0&&(v.allowStoreMinimum||v.allowStoreFreeThreshold))||
  (v.effectiveMinimumMinor!==null&&(!v.allowStoreMinimum||v.effectiveMinimumMinor!==v.minimumMinor))||
  (v.effectiveFreeThresholdMinor!==null&&(!v.allowStoreFreeThreshold||v.effectiveFreeThresholdMinor!==v.freeThresholdMinor)))return invalid();
 return v as StoreDeliveryThresholds;
}
export function validSaveStoreDeliveryThresholdsInput(b:unknown):b is SaveStoreDeliveryThresholdsInput{
 return record(b)&&Object.keys(b).length===6&&key(b.requestId)&&version(b.expectedVersion)&&
  b.expectedVersion<Number.MAX_SAFE_INTEGER&&version(b.expectedPlatformVersion)&&
  amount(b.minimumMinor)&&amount(b.freeThresholdMinor)&&
  ((b.minimumMinor===null&&b.freeThresholdMinor===null)?b.currency===null:currency(b.currency));
}
export function validPublishDeliveryThresholdPolicyInput(b:unknown):b is PublishDeliveryThresholdPolicyInput{
 return record(b)&&Object.keys(b).length===4&&key(b.requestId)&&version(b.expectedVersion)&&
  b.expectedVersion<Number.MAX_SAFE_INTEGER&&typeof b.allowStoreMinimum==='boolean'&&
  typeof b.allowStoreFreeThreshold==='boolean';
}
export function deliveryThresholdOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  publicStoreDeliveryThresholds:(id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/delivery-thresholds/public',{signal,params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||Object.keys(v).length!==7||v.storeId!==id||!version(v.version)||!version(v.platformVersion)||
    typeof v.requiresReview!=='boolean'||!amount(v.minimumMinor)||!amount(v.freeThresholdMinor)||
    (v.currency!==null&&!currency(v.currency))||(v.currency===null&&(v.minimumMinor!==null||v.freeThresholdMinor!==null))||
    (v.version===0&&(v.currency!==null||v.requiresReview))||(v.version>0&&v.platformVersion===0))return invalid();
   return v as PublicStoreDeliveryThresholds;
  }),
  operatorDeliveryThresholdPolicy:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/merchants/delivery-threshold-policy',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return policy(r.data);
  }),
  publishOperatorDeliveryThresholdPolicy:(s:Session,b:PublishDeliveryThresholdPolicyInput)=>bounded(async signal=>{
   if(!validPublishDeliveryThresholdPolicyInput(b))throw new ServiceError(400);
   const r=await api.POST('/operator/merchants/delivery-threshold-policy',{signal,headers:writeHeaders(s),body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=policy(r.data);
   if(p.version<=b.expectedVersion||p.allowStoreMinimum!==b.allowStoreMinimum||
    p.allowStoreFreeThreshold!==b.allowStoreFreeThreshold)return invalid();
   return p;
  }),
  storeDeliveryThresholds:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/delivery-thresholds',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return thresholds(r.data,id);
  }),
  saveStoreDeliveryThresholds:(s:Session,id:number,b:SaveStoreDeliveryThresholdsInput)=>bounded(async signal=>{
   if(!storeId(id)||!validSaveStoreDeliveryThresholdsInput(b))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/delivery-thresholds',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=thresholds(r.data,id);
   if(p.version!==b.expectedVersion+1||p.currency!==b.currency||p.minimumMinor!==b.minimumMinor||
    p.freeThresholdMinor!==b.freeThresholdMinor)return invalid();
   return p;
  }),
 };
}
