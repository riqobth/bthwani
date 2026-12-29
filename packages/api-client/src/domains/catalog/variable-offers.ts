import type {ClientContext} from '../../client-context';
import {
 parseVariableOffer,validBaseAmount,validMeasurementKind,validOfferRevision,
 type CreateVariableOfferInput,type UpdateVariableOfferInput,type OwnerVariableOffer,type VariableOffer,
} from './measured-quantity';
import {canonicalGtin} from './gtin-validation';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,nonnegativeMinor,record,storeId,validCurrencyCode} from '../../validation/primitives';

export function validVariableOfferInput(value:unknown,update=false):boolean{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==(update?6:7)||
  !isNonNilUuid(value.requestId)||!validMeasurementKind(value.kind)||!nonnegativeMinor(value.rateMinor)||value.rateMinor<1||
  !validCurrencyCode(value.currency)||typeof value.available!=='boolean')return false;
 return update?validOfferRevision(value.revision):storeId(value.variantId)&&validBaseAmount(value.availableBase,true);
}
function page(value:unknown,store:number,after:number,owner:true):OwnerVariableOffer[];
function page(value:unknown,store:number,after:number,owner:false):VariableOffer[];
function page(value:unknown,store:number,after:number,owner:boolean):(VariableOffer|OwnerVariableOffer)[]{
 if(!Array.isArray(value)||value.length>24)throw new ServiceError(503);
 let cursor=after;
 return value.map(row=>{
  const item=owner?parseVariableOffer(row,store,true):parseVariableOffer(row,store);
  if(item.itemId<=cursor)throw new ServiceError(503);
  cursor=item.itemId;return item;
 });
}
export function variableOfferOperations({api,contexts,headers,bounded}:ClientContext){
 const validPage=(id:number,after:number)=>storeId(id)&&Number.isSafeInteger(after)&&after>=0;
 return {
  publicVariableOffers:(id:number,after=0,gtin?:string,q?:string)=>bounded(async signal=>{
   if(!validPage(id,after)||(gtin!==undefined&&canonicalGtin(gtin)!==gtin)||
    (q!==undefined&&(typeof q!=='string'||!q.trim()||[...q].length>120||/[\p{Cc}]/u.test(q))))throw new ServiceError(400);
   const r=await api.GET('/public/stores/{id}/variable-offers',{signal,cache:'no-store',params:{path:{id},query:{after,...(gtin?{gtin}:{}),...(q!==undefined?{q:q.trim()}:{})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return page(r.data,id,after,false);
  }),
  discoveryVariableBarcode:(gtin:string,after=0)=>bounded(async signal=>{
   if(canonicalGtin(gtin)!==gtin||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/public/discovery/variable-barcode-offers',{signal,cache:'no-store',params:{query:{gtin,after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
   let cursor=after;
   return r.data.map(row=>{
    if(!record(row)||!storeId(row.storeId))throw new ServiceError(503);
    const offer=parseVariableOffer(row,row.storeId);
    if(offer.itemId<=cursor)throw new ServiceError(503);
    cursor=offer.itemId;return offer;
   });
  }),
  ownerVariableOffers:(s:Parameters<typeof headers>[0],id:number,after=0)=>bounded(async signal=>{
   if(!contexts.has(s)||!validPage(id,after))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/variable-offers',{signal,cache:'no-store',headers:headers(s),params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return page(r.data,id,after,true);
  }),
  createVariableOffer:(s:Parameters<typeof headers>[0],id:number,input:CreateVariableOfferInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id)||!validVariableOfferInput(input))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/variable-offers',{signal,headers:headers(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==4||v.storeId!==id||!storeId(v.itemId)||v.variantId!==input.variantId||
    v.requestId!==input.requestId.toLowerCase())throw new ServiceError(503);
   return {storeId:id,itemId:v.itemId,variantId:input.variantId,requestId:v.requestId};
  }),
  updateVariableOffer:(s:Parameters<typeof headers>[0],id:number,itemId:number,input:UpdateVariableOfferInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id)||!storeId(itemId)||!validVariableOfferInput(input,true))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/variable-offers/{itemId}',{signal,headers:headers(s),params:{path:{id,itemId}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==4||v.storeId!==id||v.itemId!==itemId||
    v.requestId!==input.requestId.toLowerCase()||!validOfferRevision(v.revision))throw new ServiceError(503);
   return {storeId:id,itemId,requestId:v.requestId,revision:v.revision};
  }),
 };
}
