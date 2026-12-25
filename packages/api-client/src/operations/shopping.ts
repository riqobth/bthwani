import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validCurrencyCode} from '../validation/primitives';

type Schemas=components['schemas'];
export type ShoppingRequest=Schemas['ShoppingRequest'];
export type ShoppingQuote=Schemas['ShoppingQuote'];
export type CreateShoppingRequestInput=Schemas['CreateShoppingRequestInput'];
export type IssueShoppingQuoteInput=Schemas['IssueShoppingQuoteInput'];
export type AcceptShoppingQuoteInput=Schemas['AcceptShoppingQuoteInput'];
export type ShoppingRequestMutation=Schemas['ShoppingRequestMutationResult'];
export type ShoppingPurchaseRecord=Schemas['ShoppingPurchaseRecord'];
export type ShoppingPurchaseIntentInput=Schemas['ShoppingPurchaseIntentInput'];
export type ShoppingPurchaseOutcomeInput=Schemas['ShoppingPurchaseOutcomeInput'];
const states=['draft','quoted','accepted','purchasing','purchase_unknown','purchased','received_hub','grouped_assigned','delivered','cancelled'];
const fail=():never=>{throw new ServiceError(503)};
const bad=():never=>{throw new ServiceError(400)};
const keys=(v:Record<string,unknown>,expected:string[])=>Object.keys(v).length===expected.length&&expected.every(k=>k in v);
function quote(v:unknown,status=503):ShoppingQuote {
 const invalid=status===400?bad:fail;
 if(!record(v)||!keys(v,['revision','currency','productMinor','internationalShipMinor','dutiesFeesMinor','localDeliveryMinor','expiresAt','estimatedDeliveryAt'])||
  !storeId(v.revision)||!validCurrencyCode(v.currency)||!storeId(v.productMinor)||
  !nonnegativeMinor(v.internationalShipMinor)||!nonnegativeMinor(v.dutiesFeesMinor)||!nonnegativeMinor(v.localDeliveryMinor)||
  !isTimestamp(v.expiresAt)||(v.estimatedDeliveryAt!==null&&!isTimestamp(v.estimatedDeliveryAt))||
  !Number.isSafeInteger(v.productMinor+v.internationalShipMinor+v.dutiesFeesMinor+v.localDeliveryMinor))return invalid();
 return v as ShoppingQuote;
}
function request(v:unknown):ShoppingRequest {
 if(!record(v)||!keys(v,['id','productUrl','optionsText','quantity','state','quote','acceptedQuoteRevision','revision','createdAt','updatedAt'])||
  !storeId(v.id)||!storeId(v.quantity)||!storeId(v.revision)||typeof v.productUrl!=='string'||
  !/^https?:\/\//.test(v.productUrl)||v.productUrl.length>2048||typeof v.optionsText!=='string'||Array.from(v.optionsText).length>500||
  typeof v.state!=='string'||!states.includes(v.state)||!isTimestamp(v.createdAt)||!isTimestamp(v.updatedAt)||
  (v.acceptedQuoteRevision!==null&&!storeId(v.acceptedQuoteRevision)))return fail();
 const q=v.quote===null?null:quote(v.quote);
 if(v.state==='quoted'&&!q)return fail();
 if(['accepted','purchasing','purchase_unknown','purchased','received_hub','grouped_assigned','delivered'].includes(v.state)&&
  (!q||q.revision!==v.acceptedQuoteRevision))return fail();
 return v as ShoppingRequest;
}
function mutation(v:unknown,id?:number,state?:string,revision?:number):ShoppingRequestMutation {
 if(!record(v)||!keys(v,['id','state','revision'])||!storeId(v.id)||!storeId(v.revision)||
  typeof v.state!=='string'||!states.includes(v.state)||(id!==undefined&&v.id!==id)||
  (state!==undefined&&v.state!==state)||(revision!==undefined&&v.revision!==revision))return fail();
 return v as ShoppingRequestMutation;
}
function purchase(v:unknown):ShoppingPurchaseRecord {
 if(!record(v)||!keys(v,['commandId','status','externalRef','diagnosticCode'])||!isNonNilUuid(v.commandId)||
  typeof v.status!=='string'||!['pending','confirmed','failed','unknown'].includes(v.status)||
  (v.externalRef!==null&&(typeof v.externalRef!=='string'||!v.externalRef.trim()||Array.from(v.externalRef).length>128))||
  (v.diagnosticCode!==null&&(typeof v.diagnosticCode!=='string'||!v.diagnosticCode.trim()||Array.from(v.diagnosticCode).length>256))||
  (v.status==='confirmed'&&v.externalRef===null)||(v.status!=='confirmed'&&v.externalRef!==null)||
  (['failed','unknown'].includes(v.status)&&v.diagnosticCode===null)||(v.status==='pending'&&v.diagnosticCode!==null))return fail();
 return v as ShoppingPurchaseRecord;
}
function outcomeInput(b:ShoppingPurchaseOutcomeInput){
 if(!record(b)||!isNonNilUuid(b.commandId)||!storeId(b.revision)||!['confirmed','failed','unknown'].includes(b.outcome))bad();
 const text=(v:unknown,max:number)=>typeof v==='string'&&!!v.trim()&&Array.from(v).length<=max;
 if((b.externalRef!==undefined&&!text(b.externalRef,128))||(b.diagnosticCode!==undefined&&!text(b.diagnosticCode,256))||
  (b.outcome==='confirmed'?!text(b.externalRef,128):b.externalRef!==undefined||!text(b.diagnosticCode,256)))bad();
}
function page(v:unknown,before?:number):ShoppingRequest[] {
 if(!record(v)||!keys(v,['items'])||!Array.isArray(v.items)||v.items.length>50)return fail();
 const items=v.items.map(request);
 if(items.some((r,i)=>(before!==undefined&&r.id>=before)||(i>0&&r.id>=items[i-1]!.id)))return fail();
 return items;
}
function result(r:{response:Response;data?:unknown}):unknown {
 if(!r.response.ok)throw new ServiceError(r.response.status);
 return r.data;
}
function id(v:unknown){if(!storeId(v))bad()}
function cursor(v?:number){if(v!==undefined)id(v)}
export function shoppingOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorShoppingPurchase:(s:Session,key:number)=>bounded(async signal=>{
   id(key);return purchase(result(await api.GET('/operator/shopping/requests/{id}/purchase',{signal,headers:headers(s),params:{path:{id:key}}})));
  }),
  beginShoppingPurchase:(s:Session,key:number,b:ShoppingPurchaseIntentInput)=>bounded(async signal=>{
   id(key);if(!record(b)||!isNonNilUuid(b.commandId))bad();id(b.revision);
   return mutation(result(await api.POST('/operator/shopping/requests/{id}/purchase-intent',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'purchasing',b.revision+1);
  }),
  recordShoppingPurchaseOutcome:(s:Session,key:number,b:ShoppingPurchaseOutcomeInput)=>bounded(async signal=>{
   id(key);outcomeInput(b);
   const state=b.outcome==='confirmed'?'purchased':b.outcome==='failed'?'accepted':'purchase_unknown';
   return mutation(result(await api.POST('/operator/shopping/requests/{id}/purchase-outcome',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,state,b.revision+1);
  }),
  customerShoppingRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);return page(result(await api.GET('/shopping/requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}})),before);
  }),
  operatorShoppingRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);return page(result(await api.GET('/operator/shopping/requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}})),before);
  }),
  customerShoppingRequestByKey:(s:Session,key:string)=>bounded(async signal=>{
   if(!isNonNilUuid(key))bad();
   return request(result(await api.GET('/shopping/requests/by-key/{requestId}',{signal,headers:headers(s),params:{path:{requestId:key}}})));
  }),
  createShoppingRequest:(s:Session,b:CreateShoppingRequestInput)=>bounded(async signal=>{
   if(!record(b)||!isNonNilUuid(b.requestId)||typeof b.productUrl!=='string'||b.productUrl.length>2048||
    !/^https?:\/\//.test(b.productUrl)||!storeId(b.quantity)||(b.optionsText!==undefined&&
     (typeof b.optionsText!=='string'||Array.from(b.optionsText).length>500)))bad();
   return mutation(result(await api.POST('/shopping/requests',{signal,headers:writeHeaders(s),body:b})));
  }),
  cancelShoppingRequest:(s:Session,key:number,revision:number)=>bounded(async signal=>{
   id(key);id(revision);
   return mutation(result(await api.POST('/shopping/requests/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:{revision}})),key,'cancelled',revision+1);
  }),
  acceptShoppingQuote:(s:Session,key:number,b:AcceptShoppingQuoteInput)=>bounded(async signal=>{
   id(key);id(b.revision);id(b.quoteRevision);
   return mutation(result(await api.POST('/shopping/requests/{id}/accept-quote',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'accepted',b.revision+1);
  }),
  issueShoppingQuote:(s:Session,key:number,b:IssueShoppingQuoteInput)=>bounded(async signal=>{
   id(key);id(b.revision);quote(b.quote,400);if(!b.quote.estimatedDeliveryAt)bad();
   return mutation(result(await api.POST('/operator/shopping/requests/{id}/quote',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'quoted',b.revision+1);
  }),
 };
}
