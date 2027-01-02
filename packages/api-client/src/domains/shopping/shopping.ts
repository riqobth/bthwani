import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {InsufficientWalletBalanceError,ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validCurrencyCode} from '../../validation/primitives';

type Schemas=components['schemas'];
export type ShoppingRequest=Schemas['ShoppingRequest'];
export type ShoppingSite=Schemas['ShoppingSite'];
export type ShoppingSiteCreate=Schemas['ShoppingSiteCreate'];
export type ShoppingSiteUpdate=Schemas['ShoppingSiteUpdate'];
export type ShoppingQuote=Schemas['ShoppingQuote'];
export type CreateShoppingRequestInput=Schemas['CreateShoppingRequestInput'];
export type IssueShoppingQuoteInput=Schemas['IssueShoppingQuoteInput'];
export type AcceptShoppingQuoteInput=Schemas['AcceptShoppingQuoteInput'];
export type ShoppingRequestMutation=Schemas['ShoppingRequestMutationResult'];
export type ShoppingPurchaseRecord=Schemas['ShoppingPurchaseRecord'];
export type ShoppingPurchaseIntentInput=Schemas['ShoppingPurchaseIntentInput'];
export type ShoppingPurchaseOutcomeInput=Schemas['ShoppingPurchaseOutcomeInput'];
export type ShoppingDestinationInput=Schemas['ShoppingDestinationInput'];
export type ShoppingDestination=Schemas['ShoppingDestination'];
export type AttachShoppingDestinationInput=Schemas['AttachShoppingDestinationInput'];
export type ShoppingHubRequest=Schemas['ShoppingHubRequest'];
export type ShoppingHubReceiptInput=Schemas['ShoppingHubReceiptInput'];
const states=['draft','quoted','accepted','purchasing','purchase_unknown','purchased','received_hub','grouped_assigned','delivered','cancelled'];
const fail=():never=>{throw new ServiceError(503)};
const bad=():never=>{throw new ServiceError(400)};
const keys=(v:Record<string,unknown>,expected:string[])=>Object.keys(v).length===expected.length&&expected.every(k=>k in v);
function quote(v:unknown,status=503):ShoppingQuote {
 const invalid=status===400?bad:fail;
 if(!record(v)||!keys(v,['revision','currency','productMinor','internationalShipMinor','dutiesFeesMinor','localDeliveryMinor','expiresAt','estimatedDeliveryAt',...('initialMinor' in v?['initialMinor']:[]),...('paidMinor' in v?['paidMinor']:[])])||
  ('initialMinor' in v && !storeId(v.initialMinor))||('paidMinor' in v && !nonnegativeMinor(v.paidMinor))||
  !storeId(v.revision)||!validCurrencyCode(v.currency)||!storeId(v.productMinor)||
  !nonnegativeMinor(v.internationalShipMinor)||!nonnegativeMinor(v.dutiesFeesMinor)||!nonnegativeMinor(v.localDeliveryMinor)||
  !isTimestamp(v.expiresAt)||(v.estimatedDeliveryAt!==null&&!isTimestamp(v.estimatedDeliveryAt))||
  !Number.isSafeInteger(v.productMinor+v.internationalShipMinor+v.dutiesFeesMinor+v.localDeliveryMinor))return invalid();
 return v as ShoppingQuote;
}
const text=(v:unknown,max:number)=>typeof v==='string'&&v.trim()===v&&v.length>0&&Array.from(v).length<=max&&
 Array.from(v).every(c=>{const n=c.codePointAt(0)??0;return n>=32&&(n<127||n>159)});
function coordinates(v:Record<string,unknown>):boolean {
 const {latitude,longitude}=v;
 return latitude===undefined&&longitude===undefined||
  typeof latitude==='number'&&Number.isFinite(latitude)&&Math.abs(latitude)<=90&&
  typeof longitude==='number'&&Number.isFinite(longitude)&&Math.abs(longitude)<=180;
}
function destinationInput(v:unknown) {
 if(!record(v))return bad();
 if(v.kind==='saved'){
  if(!keys(v,['kind','addressId','addressRevision'])||!storeId(v.addressId)||typeof v.addressRevision!=='string'||
   !/^[1-9][0-9]{0,18}$/.test(v.addressRevision)||BigInt(v.addressRevision)>9223372036854775807n)bad();
 }else if(v.kind==='manual'){
  const fields=['kind','serviceAreaId','address','recipientName'];
  if(v.latitude!==undefined||v.longitude!==undefined)fields.push('latitude','longitude');
  if(!keys(v,fields)||!storeId(v.serviceAreaId)||!text(v.address,240)||!text(v.recipientName,100)||!coordinates(v))bad();
 }else bad();
}
function destination(v:unknown,customer:boolean) {
 if(v===null)return;
 const fields=['serviceAreaId','serviceAreaName','cityId','cityName'];
 if(!record(v))return fail();
 if(customer){fields.push('address','recipientName');if(v.latitude!==undefined||v.longitude!==undefined)fields.push('latitude','longitude')}
 if(!keys(v,fields)||!storeId(v.serviceAreaId)||!storeId(v.cityId)||!text(v.serviceAreaName,200)||!text(v.cityName,200)||
  customer&&(!text(v.address,240)||!text(v.recipientName,100)||!coordinates(v)))fail();
}
function request(v:unknown,customer:boolean):ShoppingRequest {
 if(!record(v)||!keys(v,['id','productUrl','optionsText','quantity','state','quote','acceptedQuoteRevision','revision','createdAt','updatedAt','destination',...('siteName' in v?['siteName']:[])])||
  !storeId(v.id)||!storeId(v.quantity)||!storeId(v.revision)||typeof v.productUrl!=='string'||
  !/^https?:\/\//.test(v.productUrl)||v.productUrl.length>2048||typeof v.optionsText!=='string'||Array.from(v.optionsText).length>500||
  typeof v.state!=='string'||!states.includes(v.state)||!isTimestamp(v.createdAt)||!isTimestamp(v.updatedAt)||
  (v.acceptedQuoteRevision!==null&&!storeId(v.acceptedQuoteRevision)))return fail();
 if(v.siteName!==undefined&&v.siteName!==null&&(typeof v.siteName!=='string'||!v.siteName.trim()))return fail();
 destination(v.destination,customer);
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
function hubRequest(v:unknown):ShoppingHubRequest {
 if(!record(v)||!storeId(v.id)||!storeId(v.quantity)||!storeId(v.revision)||
  typeof v.productUrl!=='string'||!/^https?:\/\//.test(v.productUrl)||v.productUrl.length>2048||
  typeof v.optionsText!=='string'||Array.from(v.optionsText).length>500||
  typeof v.state!=='string'||!['purchased','received_hub','grouped_assigned','delivered'].includes(v.state)||
  typeof v.purchaseVerified!=='boolean'||(v.purchaseVerified&&v.purchaseRef===null)||
  (v.purchaseRef!==null&&(typeof v.purchaseRef!=='string'||!v.purchaseRef.trim()||Array.from(v.purchaseRef).length>128)))return fail();
 const hasReceipt='receipt' in v;
 if(!keys(v,['id','productUrl','optionsText','quantity','state','revision','purchaseRef','purchaseVerified',...(hasReceipt?['receipt']:[])]))return fail();
 if((v.state==='purchased')===hasReceipt)return fail();
 if(hasReceipt){
  const r=v.receipt;
  if(!record(r)||!keys(r,['conditionNote','receivedAt','fromRevision'])||typeof r.conditionNote!=='string'||
   Array.from(r.conditionNote).length>500||!isTimestamp(r.receivedAt)||(r.fromRevision!==null&&!storeId(r.fromRevision)))return fail();
 }
 return v as ShoppingHubRequest;
}
function outcomeInput(b:ShoppingPurchaseOutcomeInput){
 if(!record(b)||!isNonNilUuid(b.commandId)||!storeId(b.revision)||!['confirmed','failed','unknown'].includes(b.outcome))bad();
 const text=(v:unknown,max:number)=>typeof v==='string'&&!!v.trim()&&Array.from(v).length<=max;
 if((b.externalRef!==undefined&&!text(b.externalRef,128))||(b.diagnosticCode!==undefined&&!text(b.diagnosticCode,256))||
  (b.outcome==='confirmed'?!text(b.externalRef,128):b.externalRef!==undefined||!text(b.diagnosticCode,256)))bad();
}
function page(v:unknown,customer:boolean,before?:number):ShoppingRequest[] {
 if(!record(v)||!keys(v,['items'])||!Array.isArray(v.items)||v.items.length>50)return fail();
 const items=v.items.map(v=>request(v,customer));
 if(items.some((r,i)=>(before!==undefined&&r.id>=before)||(i>0&&r.id>=(items[i-1]?.id??0))))return fail();
 return items;
}
function result(r:{response:Response;data?:unknown}):unknown {
 if(!r.response.ok)throw new ServiceError(r.response.status);
 return r.data;
}
function id(v:unknown){if(!storeId(v))bad()}
function cursor(v?:number){if(v!==undefined)id(v)}
function site(v:unknown):ShoppingSite {
 if(!record(v)||!keys(v,['id','name','domain','active','revision'])||!storeId(v.id)||typeof v.name!=='string'||!v.name.trim()||
 typeof v.domain!=='string'||!(/^[a-z0-9.-]+$/).test(v.domain)||typeof v.active!=='boolean'||typeof v.revision!=='string'||!(/^[1-9][0-9]*$/).test(v.revision))return fail();
 return v as ShoppingSite;
}
function sites(v:unknown):ShoppingSite[]{if(!Array.isArray(v)||v.length>100)return fail();return v.map(site)}
export function shoppingOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  shoppingSites:()=>bounded(async signal=>sites(result(await api.GET('/shopping/sites',{signal})))),
  operatorShoppingSites:(s:Session)=>bounded(async signal=>sites(result(await api.GET('/operator/shopping/sites',{signal,headers:headers(s)})))),
  createOperatorShoppingSite:(s:Session,b:ShoppingSiteCreate)=>bounded(async signal=>site(result(await api.POST('/operator/shopping/sites',{signal,headers:writeHeaders(s),body:b})))),
  updateOperatorShoppingSite:(s:Session,id:number,b:ShoppingSiteUpdate)=>bounded(async signal=>{if(!storeId(id))bad();return site(result(await api.PUT('/operator/shopping/sites/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:b})))}),
  operatorShoppingHubRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);
   const v=result(await api.GET('/operator/shopping/hub-requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}}));
   if(!record(v)||!keys(v,['items'])||!Array.isArray(v.items)||v.items.length>50)return fail();
   const items=v.items.map(hubRequest);
   if(items.some((r,i)=>(before!==undefined&&r.id>=before)||(i>0&&r.id>=(items[i-1]?.id??0))))return fail();
   return items;
  }),
  recordShoppingHubReceipt:(s:Session,key:number,b:ShoppingHubReceiptInput)=>bounded(async signal=>{
   id(key);if(!record(b))bad();id(b.revision);
   if(typeof b.conditionNote!=='string'||!b.conditionNote.trim()||Array.from(b.conditionNote).length>500||
    Array.from(b.conditionNote,c=>c.codePointAt(0)??0).some(n=>n<32||(n>=127&&n<=159)))bad();
   return mutation(result(await api.POST('/operator/shopping/requests/{id}/hub-receipt',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'received_hub',b.revision+1);
  }),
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
   cursor(before);return page(result(await api.GET('/shopping/requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}})),true,before);
  }),
  operatorShoppingRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);return page(result(await api.GET('/operator/shopping/requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}})),false,before);
  }),
  customerShoppingRequestByKey:(s:Session,key:string)=>bounded(async signal=>{
   if(!isNonNilUuid(key))bad();
   return request(result(await api.GET('/shopping/requests/by-key/{requestId}',{signal,headers:headers(s),params:{path:{requestId:key}}})),true);
  }),
  createShoppingRequest:(s:Session,b:CreateShoppingRequestInput)=>bounded(async signal=>{
   if(!record(b)||!isNonNilUuid(b.requestId)||!storeId(b.siteId)||typeof b.productUrl!=='string'||b.productUrl.length>2048||
    !/^https:\/\//i.test(b.productUrl)||!storeId(b.quantity)||(b.optionsText!==undefined&&
     (typeof b.optionsText!=='string'||Array.from(b.optionsText).length>500)))bad();
   destinationInput(b.destination);
   return mutation(result(await api.POST('/shopping/requests',{signal,headers:writeHeaders(s),body:b})));
  }),
  attachShoppingDestination:(s:Session,key:number,b:AttachShoppingDestinationInput)=>bounded(async signal=>{
   id(key);id(b.revision);destinationInput(b.destination);
   return mutation(result(await api.POST('/shopping/requests/{id}/destination',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'draft',b.revision+1);
  }),
  cancelShoppingRequest:(s:Session,key:number,revision:number)=>bounded(async signal=>{
   id(key);id(revision);
   return mutation(result(await api.POST('/shopping/requests/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:{revision}})),key,'cancelled',revision+1);
  }),
  payShoppingBalance:(s:Session,key:number,b:{revision:number;amountMinor:number})=>bounded(async signal=>{
   id(key);id(b.revision);id(b.amountMinor);
   const r=await api.POST('/shopping/requests/{id}/pay-balance',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b});
   if(r.response.status===402)throw new InsufficientWalletBalanceError();
   return mutation(result(r),key,'received_hub',b.revision+1);
  }),
  acceptShoppingQuote:(s:Session,key:number,b:AcceptShoppingQuoteInput)=>bounded(async signal=>{
   id(key);id(b.revision);id(b.quoteRevision);
   const r=await api.POST('/shopping/requests/{id}/accept-quote',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b});
   if(r.response.status===402)throw new InsufficientWalletBalanceError();
   return mutation(result(r),key,'accepted',b.revision+1);
  }),
  issueShoppingQuote:(s:Session,key:number,b:IssueShoppingQuoteInput)=>bounded(async signal=>{
   id(key);id(b.revision);quote(b.quote,400);if(!b.quote.estimatedDeliveryAt)bad();
   return mutation(result(await api.POST('/operator/shopping/requests/{id}/quote',{signal,headers:writeHeaders(s),params:{path:{id:key}},body:b})),key,'quoted',b.revision+1);
  }),
 };
}
