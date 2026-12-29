import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';
import {parseOffer} from './catalog-validation';
import {parseVariableOffer,type VariableOffer} from './measured-quantity';
import type {Offer} from './contracts';

export type ComplementCandidate={id:number;productId:number;title:string};
export type OfferComplements={storeId:number;itemId:number;revision:string;selected:ComplementCandidate[];candidates:ComplementCandidate[]};
export type OfferComplementsInput={revision:string;items:number[]};
export type PublicComplement={kind:'fixed';offer:Offer}|{kind:'measured';offer:VariableOffer};

function candidates(value:unknown,max:number):ComplementCandidate[]{
 if(!Array.isArray(value)||value.length>max)throw new ServiceError(503);
 const seen=new Set<number>();
 return value.map(row=>{
  if(!record(row)||Object.keys(row).length!==3||!storeId(row.id)||!storeId(row.productId)||seen.has(row.id))throw new ServiceError(503);
  seen.add(row.id);
  return {id:row.id,productId:row.productId,title:trimmedText(row.title,243,503)};
 });
}
function state(value:unknown,store:number,item:number):OfferComplements{
 if(!record(value)||Object.keys(value).length!==5||value.storeId!==store||value.itemId!==item||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 return {storeId:store,itemId:item,revision:value.revision,selected:candidates(value.selected,6),candidates:candidates(value.candidates,50)};
}
export function offerComplementOperations({api,contexts,headers,writeHeaders,bounded}:ClientContext){
 const valid=(store:number,item:number)=>storeId(store)&&storeId(item);
 return {
  offerComplements:(s:Session,store:number,item:number,after=0)=>bounded(async signal=>{
   if(!contexts.has(s)||!valid(store,item)||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/complements',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store,itemId:item},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return state(r.data,store,item);
  }),
  setOfferComplements:(s:Session,store:number,item:number,input:OfferComplementsInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!valid(store,item)||!/^[1-9][0-9]{0,18}$/.test(input.revision)||!Array.isArray(input.items)||
    input.items.length>6||new Set(input.items).size!==input.items.length||input.items.some(id=>!storeId(id)||id===item))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/items/{itemId}/complements',{signal,headers:writeHeaders(s),params:{path:{id:store,itemId:item}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=state(r.data,store,item);
   if(JSON.stringify(result.selected.map(c=>c.id))!==JSON.stringify(input.items))throw new ServiceError(503);
   return result;
  }),
  publicOfferComplements:(store:number,item:number)=>bounded(async signal=>{
   if(!valid(store,item))throw new ServiceError(400);
   const r=await api.GET('/public/stores/{id}/items/{itemId}/complements',{signal,cache:'no-store',params:{path:{id:store,itemId:item}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>6)throw new ServiceError(503);
   const seen=new Set<number>();
   return r.data.map((entry):PublicComplement=>{
    if(!record(entry)||Object.keys(entry).length!==2)throw new ServiceError(503);
    if(entry.kind==='fixed'){
     const offer=parseOffer(entry.offer);
     if(offer.storeId!==store||offer.id===item||seen.has(offer.id))throw new ServiceError(503);
     seen.add(offer.id);return {kind:'fixed',offer};
    }
    if(entry.kind==='measured'){
     const offer=parseVariableOffer(entry.offer,store);
     if(offer.itemId===item||seen.has(offer.itemId))throw new ServiceError(503);
     seen.add(offer.itemId);return {kind:'measured',offer};
    }
    throw new ServiceError(503);
   });
  }),
 };
}
