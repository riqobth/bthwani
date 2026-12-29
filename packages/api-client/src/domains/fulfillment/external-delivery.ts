import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,trimmedText,validCurrencyCode} from '../../validation/primitives';

type Schemas=components['schemas'];
export type ExternalDelivery=Schemas['ExternalDelivery'];
export type QuoteExternalDeliveryInput=Schemas['QuoteExternalDeliveryInput'];
export type ConfirmExternalDeliveryInput=Schemas['ConfirmExternalDeliveryInput'];
export type CancelExternalDeliveryInput=Schemas['CancelExternalDeliveryInput'];

const MAX_SAFE_INT=9007199254740991;
const MAX_DISTANCE_METERS=200000;
const QUOTE_INPUT_KEYS=new Set([
 'requestId','pickupStoreName','pickupCity','pickupAddress',
 'recipientName','recipientPhone','dropoffAddress',
 'dropoffLat','dropoffLng','distanceMeters','currency',
]);
const QUOTE_REQUIRED_KEYS=[
 'requestId','pickupCity','pickupAddress',
 'recipientName','recipientPhone','dropoffAddress','distanceMeters',
] as const;
const CONFIRM_INPUT_KEYS=new Set(['expectedRevision','consentConfirmed']);
const CANCEL_INPUT_KEYS=new Set(['expectedRevision','reason']);
const RESPONSE_KEYS=new Set([
 'id','requestId','storeId','merchantPersonId',
 'pickupStoreName','pickupCity','pickupAddress',
 'recipientName','recipientPhone','dropoffAddress',
 'dropoffLat','dropoffLng','distanceMeters',
 'quotedFeeMinor','currency','state','revision',
 'consentConfirmed','consentConfirmedAt','cancelReason',
 'createdAt','updatedAt',
]);

const invalid=():never=>{throw new ServiceError(503)};
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const positiveSafeInt=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=1&&v<=MAX_SAFE_INT;
const nonNegativeSafeInt=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=0&&v<=MAX_SAFE_INT;
const isoDate=(v:unknown):v is string=>typeof v==='string'&&v.length>0&&!Number.isNaN(Date.parse(v));

function hasOnlyKeys(obj:Record<string,unknown>,allowed:Set<string>):boolean{
 for(const key of Object.keys(obj)){
  if(!allowed.has(key))return false;
 }
 return true;
}

function textField(v:unknown,minLen:number,maxLen:number,status:number):string{
 if(typeof v!=='string'||v.includes('\uFFFD'))throw new ServiceError(status);
 const t=trimmedText(v,maxLen,status);
 if(Array.from(t).length<minLen)throw new ServiceError(status);
 return t;
}

function checkCoord(v:unknown,min:number,max:number):v is number{
 return typeof v==='number'&&Number.isFinite(v)&&v>=min&&v<=max;
}

function parseExternalDelivery(v:unknown,expectedStoreId:number,expectedId?:number):ExternalDelivery{
 if(!record(v)||!hasOnlyKeys(v,RESPONSE_KEYS)||Object.keys(v).length!==RESPONSE_KEYS.size)return invalid();
 if(!positiveSafeInt(v.id)||(expectedId!==undefined&&v.id!==expectedId))return invalid();
 if(!uuid(v.requestId)||v.storeId!==expectedStoreId||!positiveSafeInt(v.merchantPersonId))return invalid();
 if((v.dropoffLat===null)!==(v.dropoffLng===null))return invalid();
 if(v.dropoffLat!==null&&(!checkCoord(v.dropoffLat,-90,90)||!checkCoord(v.dropoffLng,-180,180)))return invalid();
 if(typeof v.distanceMeters!=='number'||!Number.isInteger(v.distanceMeters)||v.distanceMeters<0||v.distanceMeters>MAX_DISTANCE_METERS)return invalid();
 if(!nonNegativeSafeInt(v.quotedFeeMinor)||!validCurrencyCode(v.currency))return invalid();
 if(v.state!=='quoted'&&v.state!=='confirmed'&&v.state!=='cancelled')return invalid();
 if(!positiveSafeInt(v.revision)||typeof v.consentConfirmed!=='boolean')return invalid();
 if(v.consentConfirmedAt!==null&&!isoDate(v.consentConfirmedAt))return invalid();
 if(v.state==='confirmed'&&(!v.consentConfirmed||v.consentConfirmedAt===null))return invalid();
 if(!isoDate(v.createdAt)||!isoDate(v.updatedAt))return invalid();
 try{
  textField(v.pickupStoreName,1,120,503);
  textField(v.pickupCity,1,80,503);
  textField(v.pickupAddress,1,240,503);
  textField(v.recipientName,1,120,503);
  textField(v.recipientPhone,6,32,503);
  textField(v.dropoffAddress,1,240,503);
  if(v.cancelReason!==null)textField(v.cancelReason,1,240,503);
 }catch{return invalid()}
 return v as ExternalDelivery;
}

function checkId(id:number){if(!storeId(id))throw new ServiceError(400)}

export function externalDeliveryOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  quoteExternalDelivery:(s:Session,targetStoreId:number,b:QuoteExternalDeliveryInput)=>bounded(async signal=>{
   checkId(targetStoreId);
   if(!record(b)||!hasOnlyKeys(b,QUOTE_INPUT_KEYS))throw new ServiceError(400);
   for(const key of QUOTE_REQUIRED_KEYS){
    if(!(key in b))throw new ServiceError(400);
   }
   if(!uuid(b.requestId))throw new ServiceError(400);
   if(b.pickupStoreName!==undefined){
    textField(b.pickupStoreName,0,120,400);
   }
   textField(b.pickupCity,1,80,400);
   textField(b.pickupAddress,1,240,400);
   textField(b.recipientName,1,120,400);
   textField(b.recipientPhone,6,32,400);
   textField(b.dropoffAddress,1,240,400);
   const hasLat=b.dropoffLat!==undefined&&b.dropoffLat!==null;
   const hasLng=b.dropoffLng!==undefined&&b.dropoffLng!==null;
   if(hasLat!==hasLng)throw new ServiceError(400);
   if(hasLat&&(!checkCoord(b.dropoffLat,-90,90)||!checkCoord(b.dropoffLng,-180,180)))throw new ServiceError(400);
   if(typeof b.distanceMeters!=='number'||!Number.isInteger(b.distanceMeters)||b.distanceMeters<0||b.distanceMeters>MAX_DISTANCE_METERS)throw new ServiceError(400);
   if(b.currency!==undefined&&!validCurrencyCode(b.currency))throw new ServiceError(400);
   const r=await api.POST('/fulfillment/stores/{storeId}/external-deliveries/quote',{
    signal,
    headers:writeHeaders(s),
    params:{path:{storeId:targetStoreId}},
    body:b,
   });
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const parsed=parseExternalDelivery(r.data,targetStoreId);
   if(parsed.requestId!==b.requestId)return invalid();
   return parsed;
  }),
  readExternalDelivery:(s:Session,targetStoreId:number,id:number)=>bounded(async signal=>{
   checkId(targetStoreId);checkId(id);
   const r=await api.GET('/fulfillment/stores/{storeId}/external-deliveries/{id}',{
    signal,
    headers:writeHeaders(s),
    params:{path:{storeId:targetStoreId,id}},
   });
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseExternalDelivery(r.data,targetStoreId,id);
  }),
  confirmExternalDelivery:(s:Session,targetStoreId:number,id:number,b:ConfirmExternalDeliveryInput)=>bounded(async signal=>{
   checkId(targetStoreId);checkId(id);
   if(!record(b)||!hasOnlyKeys(b,CONFIRM_INPUT_KEYS)||Object.keys(b).length!==2)throw new ServiceError(400);
   if(!positiveSafeInt(b.expectedRevision)||b.consentConfirmed!==true)throw new ServiceError(400);
   const r=await api.POST('/fulfillment/stores/{storeId}/external-deliveries/{id}/confirm',{
    signal,
    headers:writeHeaders(s),
    params:{path:{storeId:targetStoreId,id}},
    body:b,
   });
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const parsed=parseExternalDelivery(r.data,targetStoreId,id);
   if(parsed.state!=='confirmed'||!parsed.consentConfirmed)return invalid();
   return parsed;
  }),
  cancelExternalDelivery:(s:Session,targetStoreId:number,id:number,b:CancelExternalDeliveryInput)=>bounded(async signal=>{
   checkId(targetStoreId);checkId(id);
   if(!record(b)||!hasOnlyKeys(b,CANCEL_INPUT_KEYS)||!('expectedRevision' in b))throw new ServiceError(400);
   if(!positiveSafeInt(b.expectedRevision))throw new ServiceError(400);
   if(b.reason!==undefined&&b.reason!==null)textField(b.reason,0,240,400);
   const r=await api.POST('/fulfillment/stores/{storeId}/external-deliveries/{id}/cancel',{
    signal,
    headers:writeHeaders(s),
    params:{path:{storeId:targetStoreId,id}},
    body:b,
   });
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const parsed=parseExternalDelivery(r.data,targetStoreId,id);
   if(parsed.state!=='cancelled')return invalid();
   return parsed;
  }),
 };
}
