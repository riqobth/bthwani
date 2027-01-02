import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId} from '../../validation/primitives';

type Schemas=components['schemas'];
export type ParcelPolicy=Schemas['ParcelPolicy'];
export type PublishParcelPolicyInput=Schemas['PublishParcelPolicyInput'];
export type ParcelReturnReason=ParcelPolicy['returnReasons'][number];
// A null snapshot belongs to a parcel created before policy publication.
export function parcelReturnAllowed(reason:ParcelReturnReason|null|undefined,allowed:ParcelReturnReason[]|null|undefined):boolean{
 return allowed===null||(Array.isArray(allowed)&&reason!=null&&allowed.includes(reason));
}
const invalid=():never=>{throw new ServiceError(503)};
const items=['documents','food','electronics','clothing','other'];
const sizes=['small','medium','large','oversized'];
const reasons=['recipient_unavailable','invalid_address','recipient_refused','damaged','other'];
function choices(value:unknown,allowed:string[],required:boolean):boolean{
 return Array.isArray(value)&&value.length<=(allowed.length)&&(!required||value.length>0)&&
  value.every(v=>typeof v==='string'&&allowed.includes(v))&&new Set(value).size===value.length;
}
function weight(value:unknown):boolean{return typeof value==='number'&&Number.isInteger(value)&&value>=1&&value<=500000}
function sameChoices(a:string[],b:string[]):boolean{return JSON.stringify([...a].sort())===JSON.stringify([...b].sort())}
function rules(v:Record<string,unknown>):boolean{
 return choices(v.allowedItemTypes,items,true)&&choices(v.allowedSizeClasses,sizes,true)&&
  weight(v.maxWeightGrams)&&typeof v.allowFragile==='boolean'&&choices(v.returnReasons,reasons,false);
}
function policy(v:unknown):ParcelPolicy|null{
 if(v===null)return null;
 if(!record(v)||Array.isArray(v)||Object.keys(v).length!==7||!storeId(v.version)||!rules(v)||!isTimestamp(v.publishedAt))return invalid();
 return v as ParcelPolicy;
}
export function parcelPolicyOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  customerParcelPolicy:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/logistics/parcel-policy',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return policy(r.data);
  }),
  operatorParcelPolicy:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/logistics/parcel-policy',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return policy(r.data);
  }),
  publishOperatorParcelPolicy:(s:Session,b:PublishParcelPolicyInput)=>bounded(async signal=>{
   if(!record(b)||Object.keys(b).length!==7||!isNonNilUuid(b.requestId)||b.requestId!==b.requestId.toLowerCase()||
    !nonnegativeMinor(b.expectedVersion)||b.expectedVersion>=Number.MAX_SAFE_INTEGER||!rules(b))throw new ServiceError(400);
   const r=await api.POST('/operator/logistics/parcel-policy',{signal,headers:writeHeaders(s),body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=policy(r.data);
   if(!p||p.version<=b.expectedVersion||
    !sameChoices(p.allowedItemTypes,b.allowedItemTypes)||
    !sameChoices(p.allowedSizeClasses,b.allowedSizeClasses)||
    p.maxWeightGrams!==b.maxWeightGrams||!sameChoices(p.returnReasons,b.returnReasons))return invalid();
   return p;
  }),
 };
}
