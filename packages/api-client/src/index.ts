import createClient from 'openapi-fetch';
import type { paths,components } from './generated/api.generated';
import { ServiceError } from './service-error';
import type { Store,StoreDraft,DraftProfile,StoreAvailability,SetStoreAvailabilityInput,WeeklyHours,CreateCatalogItemInput,CatalogItemCreationReceipt,CreateSharedOfferInput,SharedOfferReceipt,UpdateCatalogItemInput,DeliveryInput,Checkout,ReviewedCheckout,Order,OrderTransitionInput,StoreReviewDecision,CreditWalletInput,SetMerchantStateInput,SetCaptainStateInput,SetStoreCaptainInput,SetStoreCommissionInput,Session,City,CreateCityInput,UpdateCityInput,CreateServiceAreaInput,UpdateServiceAreaInput,OperatorServiceArea,ServiceArea,CustomerAddress,CreateCustomerAddressInput,UpdateCustomerAddressInput } from './contracts';
import { record,storeId,nonnegativeMinor,validDraftText,isNonNilUuid,validToken,serviceOrigin,optionalTrimmedText } from './validation/primitives';
import { parseStore,parseStores,parseProfile,parseStoreSubmission,parseStoreSubmissions,parsePublished,parseStoreAvailability,isValidWeeklyHours,isValidScheduleClosureDates,isValidServiceAreaIds,parseActiveServiceArea } from './validation/stores';
import { parseCustomerAddress,parseCustomerAddresses,validateCreateAddressInput,validateUpdateAddressInput } from './validation/geography';
import { merchantStates,parseMerchantAccount,parseMerchantAccounts,parseCaptainAccount,parseCaptainAccounts,parseAccountProfile } from './validation/identity';
import { parseStoreBranch, parseStoreBranches, validateStoreBranchInput } from './validation/branches';
import type { StoreBranchInput,StockTransferInput,AfterDeliveryReason,ReturnInspectionInput,CustomerOrderFilter,OrderPageFilter,OrderPage } from './contracts';
import { parseStockDetail, parseStockMovementPage, parseStockReservationPage, parseStockLocationBalances, parseStockTransferReceipt, validStockTransferInput, validStockMovementCursor } from './validation/stock';
import { parseOffer,parseCatalogItem,parseCatalogItems,validateCatalogInput } from './validation/catalog';
import { parseReturnPaymentEvidence,parseReturnEvidenceAttestation,validReturnEvidenceVersion,parseLedgerEntrySummary,parseLedgerAccounts,parseLedgerEntrySummaries,isValidBps,parseStoreCommission,parseStoreCommissions,parseUnsettledOrders,parseWallets,parseMerchantAgreementVersions,parseAgreementConsentReceipt } from './validation/finance';
import { parseOrder,customerOrder,parseOrders,parseReviewedCheckout,isReviewReason,parseAfterDeliveryReview,parseReturnInspection,validReturnCondition } from './validation/commerce';
import { parseStoreCaptain,parseStoreCaptains,proofPattern,parseTasks } from './validation/fulfillment';

export type * from './contracts';
export function nativeSessionFromToken(token:unknown):Extract<Session,{mode:'native'}>|null{
 return validToken(token)?{mode:'native',token}:null;
}

export { ServiceError } from './service-error';
export { validStockTransferInput } from './validation/stock';
export { validDraftText } from './validation/primitives';
export { parseIntegerInput } from './validation/integer-input';
export { parseHandoffProofInput } from './validation/fulfillment';
export { MAX_STORE_SERVICE_AREAS,isValidScheduleClosureDates,isValidServiceAreaIds,isValidWeeklyHours } from './validation/stores';

function reviewedOrder(value:unknown,body:Checkout):Order{
 const order=customerOrder(value);
 if(order.handoverMethod!==body.handoverMethod)throw new ServiceError(503);
 if((body.pickupSelection===undefined)!==(order.pickupLocation===undefined)||
    body.pickupSelection&&order.pickupLocation&&(body.pickupSelection.branchId!==order.pickupLocation.branchId||
      body.pickupSelection.revision!==order.pickupLocation.revision))throw new ServiceError(503);
 const expectedSource=body.deliverySource??(body.handoverMethod==='delivery'?'store':undefined);
 if(order.deliverySource!==expectedSource)throw new ServiceError(503);
 if((body.deliveryDestination===undefined)!==(order.deliveryDestination===undefined))throw new ServiceError(503);
 if(body.deliveryDestination&&order.deliveryDestination&&(
  order.deliveryDestination.serviceAreaId!==body.deliveryDestination.serviceAreaId||
  order.deliveryDestination.address!==body.deliveryDestination.address||
  order.deliveryDestination.recipientName!==body.deliveryDestination.recipientName
 ))throw new ServiceError(503);
 if(order.storeId!==body.storeId||order.items.length!==body.items.length||order.items.some(line=>{
  const item=body.items.find(i=>i.itemId===line.itemId);
  return !item?.expected||item.quantity!==line.quantity||item.expected.currency!==order.currency||
   item.expected.title!==line.title||item.expected.unit!==line.unit||item.expected.priceMinor!==line.unitPriceMinor;
 }))throw new ServiceError(503);
 return order;
}

function exactRecord(value:unknown,keys:string[]):value is Record<string,unknown>{
 return record(value)&&Object.keys(value).length===keys.length&&keys.every(key=>Object.hasOwn(value,key));
}
function boundedText(value:unknown,max:number):value is string{
 return typeof value==='string'&&value.length>0&&Array.from(value).length<=max&&
  !/^\p{White_Space}|\p{White_Space}$/u.test(value)&&validDraftText(value);
}
const revisionPattern=/^[1-9][0-9]{0,18}$/;
function parseCity(value:unknown,id?:number):City{
 if(!exactRecord(value,['id','countryCode','name','active','revision'])||!Number.isSafeInteger(value.id)||Number(value.id)<1||
  (id!==undefined&&value.id!==id)||typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||
  !boundedText(value.name,100)||typeof value.active!=='boolean'||typeof value.revision!=='string'||!revisionPattern.test(value.revision))throw new ServiceError(503);
 return value as unknown as City;
}
function parseOperatorArea(value:unknown):OperatorServiceArea{
 if(!exactRecord(value,['cityId','countryCode','cityName','cityActive','cityRevision','serviceAreaId','serviceAreaName','serviceAreaActive','serviceAreaRevision'])||
  !Number.isSafeInteger(value.cityId)||Number(value.cityId)<1||typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||
  !boundedText(value.cityName,100)||typeof value.cityActive!=='boolean'||typeof value.cityRevision!=='string'||!revisionPattern.test(value.cityRevision)||
  (value.serviceAreaId!==null&&(!Number.isSafeInteger(value.serviceAreaId)||Number(value.serviceAreaId)<1))||
  (value.serviceAreaName!==null&&!boundedText(value.serviceAreaName,100))||
  (value.serviceAreaActive!==null&&typeof value.serviceAreaActive!=='boolean')||
  (value.serviceAreaRevision!==null&&(typeof value.serviceAreaRevision!=='string'||!revisionPattern.test(value.serviceAreaRevision))))throw new ServiceError(503);
 return value as unknown as OperatorServiceArea;
}

function sameWeeklyHours(left:WeeklyHours,right:WeeklyHours):boolean{
 return left.length===right.length&&left.every((day,index)=>day.length===right[index]!.length&&day.every((period,periodIndex)=>
  period.opensAt===right[index]![periodIndex]!.opensAt&&period.closesAt===right[index]![periodIndex]!.closesAt));
}

export function productClient(apiUrl:string,identityUrl:string,mode:Session['mode']){
 apiUrl=serviceOrigin(apiUrl);identityUrl=serviceOrigin(identityUrl);
 if(mode==='browser'&&(apiUrl!==identityUrl||(typeof window!=='undefined'&&window.location.origin!==apiUrl)))throw new ServiceError(400);
 const credentials:RequestCredentials=mode==='browser'?'same-origin':'omit';
 const api=createClient<paths>({baseUrl:apiUrl,credentials,redirect:'error',fetch:async request=>{
  // Native implementations can reject with Error rather than TypeError.
  // No response means an unavailable read or uncertain write, not an auth denial.
  // The transport never retries or changes the original command.
  try{return await fetch(request)}catch{throw new ServiceError(503)}
 }});
 function requireSession(s:Session){
  if(s.mode!==mode||(s.mode==='native'&&!validToken(s.token)))throw new ServiceError(401);
 }
 const headers=(s:Session)=>{requireSession(s);return s.mode==='native'?{'X-Session-Token':s.token}:{}};
 const contexts=new WeakMap<Session,string>();
 function writeHeaders(s:Session){
  const scope=contexts.get(s);
  return {...headers(s),...(scope?{'X-Merchant-Context':scope}:{})};
 }
 // One deadline includes all flow steps and response body consumption.
 async function bounded<T>(run:(signal:AbortSignal)=>Promise<T>):Promise<T>{
  const controller=new AbortController();
  const timer=setTimeout(()=>controller.abort(),10000);
  try{return await run(controller.signal)}
  catch(error){if(controller.signal.aborted)throw new ServiceError(503);throw error}
  finally{clearTimeout(timer)}
 }
 async function readCreationReceipt(s:Session,id:number,body:CreateCatalogItemInput,signal:AbortSignal):Promise<CatalogItemCreationReceipt>{
  if(!storeId(id)||!isNonNilUuid(body.requestId))throw new ServiceError(400);
  validateCatalogInput(body);
  const r=await api.GET('/stores/{id}/item-creations/{requestId}',{signal,headers:headers(s),params:{path:{id,requestId:body.requestId}}});
  if(!r.response.ok)throw new ServiceError(r.response.status);
  const v:unknown=r.data;
  if(!record(v)||Object.keys(v).length!==9||v.storeId!==id||!storeId(v.itemId)||
   v.requestId!==body.requestId||v.title!==body.title||v.unit!==body.unit||v.priceMinor!==body.priceMinor||
   v.currency!==body.currency||v.stockQty!==body.stockQty||v.available!==body.available)throw new ServiceError(503);
  return v as unknown as CatalogItemCreationReceipt;
 }
 async function list(s:Session,signal:AbortSignal):Promise<Store[]>{
  const r=await api.GET('/stores',{signal,headers:headers(s)});
  if(!r.response.ok)throw new ServiceError(r.response.status);
  const rows=parseStores(r.data);
  const scope=r.response.headers.get('X-Merchant-Context');
  if(contexts.has(s)&&contexts.get(s)!==scope)throw new ServiceError(401);
  if(scope&&/^[a-f0-9]{64}$/.test(scope))contexts.set(s,scope);
  return rows;
 }
 async function submitAuthFlow(kind:'login'|'registration',payload:Record<string,unknown>,signal:AbortSignal):Promise<Session>{
   const flow=await fetch(identityUrl+'/self-service/'+kind+'/'+(mode==='browser'?'browser':'api'),{signal,credentials,redirect:'error',headers:{Accept:'application/json'}});
   if(!flow.ok)throw new ServiceError(flow.status);
   const data:unknown=await flow.json();
   if(!record(data)||typeof data.id!=='string')throw new ServiceError(503);
   const body:Record<string,unknown>={...payload};
   if(mode==='browser'){
    if(!record(data.ui)||!Array.isArray(data.ui.nodes))throw new ServiceError(503);
    const node=data.ui.nodes.find((n:unknown)=>record(n)&&record(n.attributes)&&n.attributes.name==='csrf_token');
    if(!record(node)||!record(node.attributes)||typeof node.attributes.value!=='string')throw new ServiceError(503);
    body.csrf_token=node.attributes.value;
   }
   const r=await fetch(identityUrl+'/self-service/'+kind+'?flow='+encodeURIComponent(data.id),{signal,method:'POST',credentials,redirect:'manual',headers:{Accept:'application/json','Content-Type':'application/json'},body:JSON.stringify(body)});
   if(mode==='browser'){
    if(!r.ok&&r.type!=='opaqueredirect')throw new ServiceError(r.status);
    return {mode:'browser'};
   }
   if(!r.ok)throw new ServiceError(r.status);
   const v:unknown=await r.json();
   const native=record(v)?nativeSessionFromToken(v.session_token):null;
   if(!native)throw new ServiceError(503);
   return native;
  }
  async function login(identifier:string,password:string,signal:AbortSignal):Promise<Session>{
   return submitAuthFlow('login',{method:'password',identifier,password},signal);
  }
  async function register(email:string,password:string,signal:AbortSignal):Promise<Session>{
   return submitAuthFlow('registration',{method:'password',password,traits:{email}},signal);
  }
  async function detail(s:Session,id:number,signal:AbortSignal):Promise<Store>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const store=parseStore(r.data);
   if(store.id!==id)throw new ServiceError(503);
   return store;
  }
  async function logout(s:Session,signal:AbortSignal):Promise<void>{
   requireSession(s);
   if(s.mode==='native'){
    const r=await fetch(identityUrl+'/self-service/logout/api',{signal,method:'DELETE',credentials,redirect:'error',headers:{'Content-Type':'application/json'},body:JSON.stringify({session_token:s.token})});
    if(r.status!==204&&r.status!==401)throw new ServiceError(r.status);
    return;
   }
   const flow=await fetch(identityUrl+'/self-service/logout/browser',{signal,credentials,redirect:'error',headers:{Accept:'application/json'}});
   if(flow.status!==401){
    if(!flow.ok)throw new ServiceError(flow.status);
    const v:unknown=await flow.json();
    if(!record(v)||typeof v.logout_url!=='string')throw new ServiceError(503);
    const target=new URL(v.logout_url,identityUrl);
    if(target.origin!==new URL(identityUrl).origin||target.pathname!=='/self-service/logout')throw new ServiceError(503);
    const r=await fetch(target.toString(),{signal,credentials,redirect:'manual'});
    if(!r.ok&&r.type!=='opaqueredirect')throw new ServiceError(r.status);
   }
   try{await list(s,signal)}catch(e){if(e instanceof ServiceError&&e.status===401)return;throw e;}
   throw new ServiceError(503);
  }
 return {
  context:(s:Session)=>contexts.get(s),
  profile:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/draft',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseProfile(r.data);
  }),
  saveProfile:(s:Session,id:number,body:DraftProfile)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   if(![body.name,body.city,body.address,body.activity].every(validDraftText))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/draft',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseProfile(r.data);
   if(saved.revision===body.revision||saved.stage!==body.stage||saved.name!==body.name||
    saved.city!==body.city||saved.address!==body.address||saved.activity!==body.activity)throw new ServiceError(503);
   return saved;
  }),
  createDraft:(s:Session,body:StoreDraft)=>bounded(async signal=>{
   if(!validDraftText(body.name))throw new ServiceError(400);
   const r=await api.POST('/stores',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const store=parseStore(r.data);
   if(store.name!==body.name)throw new ServiceError(503);
   return store;
  }),
  items:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=parseCatalogItems(r.data);
   if(rows.some(item=>item.storeId!==id))throw new ServiceError(503);
   return rows;
  }),
  stockDetail:(s:Session,id:number,itemId:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock',{signal,headers:headers(s),params:{path:{id,itemId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const detail=parseStockDetail(r.data);
   if(detail.storeId!==id||detail.itemId!==itemId)throw new ServiceError(503);
   return detail;
  }),
  stockMovements:(s:Session,id:number,itemId:number,stockId:string,before:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||!validStockMovementCursor(before))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock/movements',{signal,headers:headers(s),params:{path:{id,itemId},query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const page=parseStockMovementPage(r.data,before);
   if(page.storeId!==id||page.itemId!==itemId||page.stockId!==stockId)throw new ServiceError(503);
   return page;
  }),
  stockReservations:(s:Session,id:number,itemId:number,stockId:string,before:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock/reservations',{signal,headers:headers(s),params:{path:{id,itemId},query:{before:String(before)}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const page=parseStockReservationPage(r.data,before);
   if(page.storeId!==id||page.itemId!==itemId||page.stockId!==stockId)throw new ServiceError(503);
   return page;
  }),
  stockLocations:(s:Session,id:number,itemId:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock/locations',{signal,headers:headers(s),params:{path:{id,itemId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const current=parseStockLocationBalances(r.data);
   if(current.storeId!==id||current.itemId!==itemId)throw new ServiceError(503);
   return current;
  }),
  transferStock:(s:Session,id:number,itemId:number,stockId:string,body:StockTransferInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||!validStockTransferInput(body))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/items/{itemId}/stock/locations',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const receipt=parseStockTransferReceipt(r.data);
   if(receipt.storeId!==id||receipt.itemId!==itemId||receipt.stockId!==stockId||receipt.requestId!==body.requestId||
      receipt.branchId!==body.branchId||receipt.direction!==body.direction||receipt.quantity!==body.quantity)throw new ServiceError(503);
   return receipt;
  }),
  createSharedOffer:(s:Session,id:number,itemId:number,body:CreateSharedOfferInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(body.requestId)||!nonnegativeMinor(body.priceMinor)||
    typeof body.currency!=='string'||!/^[A-Z]{3}$/.test(body.currency)||
    typeof body.sourceRevision!=='string'||!/^[1-9][0-9]{0,18}$/.test(body.sourceRevision)||
    typeof body.available!=='boolean')throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/items/{itemId}/shared-offers',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==8||v.storeId!==id||v.sourceItemId!==itemId||!storeId(v.itemId)||v.itemId===itemId||
    v.requestId!==body.requestId||v.sourceRevision!==body.sourceRevision||v.priceMinor!==body.priceMinor||
    v.currency!==body.currency||v.available!==body.available)throw new ServiceError(503);
   return v as unknown as SharedOfferReceipt;
  }),
  itemCreationReceipt:(s:Session,id:number,body:CreateCatalogItemInput)=>bounded(signal=>readCreationReceipt(s,id,body,signal)),
  createItem:(s:Session,id:number,body:CreateCatalogItemInput)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   validateCatalogInput(body);
   const r=await api.POST('/stores/{id}/items',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCatalogItem(r.data);
   if(saved.storeId!==id)throw new ServiceError(503);
   if(saved.title!==body.title||saved.unit!==body.unit||saved.priceMinor!==body.priceMinor||
    saved.currency!==body.currency||saved.stockQty!==body.stockQty||saved.available!==body.available){
    // An exact original receipt, not equal mutable fields, establishes replay.
    const receipt=await readCreationReceipt(s,id,body,signal);
    if(receipt.itemId!==saved.id)throw new ServiceError(503);
   }
   return saved;
  }),
  updateItem:(s:Session,id:number,itemId:number,body:UpdateCatalogItemInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId))throw new ServiceError(400);
   validateCatalogInput(body);
   const r=await api.PUT('/stores/{id}/items/{itemId}',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCatalogItem(r.data);
   if(saved.id!==itemId||saved.storeId!==id||saved.revision===body.revision||
    saved.title!==body.title||saved.unit!==body.unit||
    saved.priceMinor!==body.priceMinor||saved.currency!==body.currency||
    saved.stockQty!==body.stockQty||saved.available!==body.available)throw new ServiceError(503);
   return saved;
  }),
  storeOrders:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/orders',{signal,headers:headers(s),params:{path:{id},query:{includeAfterDeliveryReview:true,includeReturnInspection:true}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=parseOrders(r.data);
   if(rows.some(order=>order.storeId!==id))throw new ServiceError(503);
   return rows;
  }),
  storeOrderPage:(s:Session,id:number,state:OrderPageFilter,before?:number)=>bounded(async(signal):Promise<OrderPage>=>{
   if(!storeId(id)||!['all','active','past','follow_up'].includes(state)||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/orders/page',{signal,headers:headers(s),params:{path:{id},query:{state,...(before===undefined?{}:{before})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const page=parseOrderPage(r.data,state,before,parseOrder);
   if(page.items.some(order=>order.storeId!==id))throw new ServiceError(503);
   return page;
  }),
  storeOrderByID:(s:Session,id:number,orderId:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(orderId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/orders/{orderId}',{signal,headers:headers(s),params:{path:{id,orderId}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const order=parseOrder(r.data);
   if(order.id!==orderId||order.storeId!==id)throw new ServiceError(503);
   return order;
  }),
  transitionStoreOrder:(s:Session,id:number,orderId:number,body:OrderTransitionInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(orderId)||!/^[1-9][0-9]{0,18}$/.test(body.revision)||
    !['accept','reject','mark_ready','complete','authorize','reoffer'].includes(body.action))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/orders/{orderId}/transition',{signal,headers:writeHeaders(s),params:{path:{id,orderId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseOrder(r.data);
   if(saved.id!==orderId||saved.storeId!==id)throw new ServiceError(503);
   return saved;
  }),
  marketplace:()=>bounded(async signal=>{
   const r=await api.GET('/public/stores',{signal,params:{query:{includeServiceAreas:true,includeDeliverySources:true}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data))throw new ServiceError(503);
   const stores=r.data.map(parsePublished);
   if(new Set(stores.map(s=>s.id)).size!==stores.length)throw new ServiceError(503);
   return stores;
  }),
  shop:(id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const params={path:{id}};
   const [profile,items]=await Promise.all([api.GET('/public/stores/{id}',{signal,params:{...params,query:{includeServiceAreas:true,includeDeliverySources:true,includePickupLocations:true}}}),api.GET('/public/stores/{id}/items',{signal,params:{...params,query:{includePickupStock:true}}})]);
   for(const r of [profile,items])if(!r.response.ok)throw new ServiceError(r.response.status);
   const store=parsePublished(profile.data);
   if(store.id!==id||!Array.isArray(items.data))throw new ServiceError(503);
   const offers=items.data.map(parseOffer);
   if(offers.some(i=>i.storeId!==id)||new Set(offers.map(i=>i.id)).size!==offers.length)throw new ServiceError(503);
   return {store,offers};
  }),
  activeCheckoutAttempt:(s:Session)=>bounded(async signal=>{
   if(!contexts.has(s))throw new ServiceError(400);
   const r=await api.GET('/orders/checkout-attempt',{signal,headers:writeHeaders(s),params:{query:{includeHandover:true}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseReviewedCheckout(r.data);
  }),
  listCheckoutAttempts:(s:Session)=>bounded(async signal=>{
   if(!contexts.has(s))throw new ServiceError(400);
   const headers=writeHeaders(s);
   const r=await api.GET('/orders/checkout-attempts',{signal,headers});
   // An older API may run during deployment. Recover its legacy attempt
   // without replaying any write or extending the read deadline.
   if(r.response.status===404){
    const legacy=await api.GET('/orders/checkout-attempt',{signal,headers,params:{query:{includeHandover:true}}});
    if(legacy.response.status===404)return [];
    if(!legacy.response.ok)throw new ServiceError(legacy.response.status);
    return [parseReviewedCheckout(legacy.data)];
   }
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>20)throw new ServiceError(503);
   const attempts=r.data.map(value=>parseReviewedCheckout(value));
   if(new Set(attempts.map(a=>a.storeId)).size!==attempts.length||
      new Set(attempts.map(a=>a.requestId)).size!==attempts.length)throw new ServiceError(503);
   return attempts;
  }),
  checkoutJourney:(s:Session,journeyId?:string)=>bounded(async signal=>{
   if(!contexts.has(s)||(journeyId!==undefined&&!isNonNilUuid(journeyId)))throw new ServiceError(400);
   const r=await api.GET('/orders/checkout-journey',{signal,headers:writeHeaders(s),
    params:{query:journeyId===undefined?{}:{journeyId}}});
   if(r.response.status===404||r.response.status===400&&journeyId===undefined)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const raw=record(r.data)?r.data:undefined;
   if(!raw||!isNonNilUuid(raw.journeyId)||journeyId!==undefined&&raw.journeyId!==journeyId.toLowerCase()||
      !Array.isArray(raw.stores)||raw.stores.length>40)throw new ServiceError(503);
   const stores=raw.stores.map(value=>{
    if(!record(value)||!isNonNilUuid(value.requestId)||!storeId(value.storeId)||
       value.state!=='pending'&&value.state!=='closed'&&value.state!=='recorded'||
       (value.state==='recorded'?!storeId(value.orderId):value.orderId!==null))throw new ServiceError(503);
    return {requestId:value.requestId,storeId:value.storeId,state:value.state,orderId:value.orderId};
   });
   if(new Set(stores.map(value=>value.requestId)).size!==stores.length)throw new ServiceError(503);
   return {journeyId:raw.journeyId,stores};
  }),
  checkoutJourneyHistory:(s:Session,beforeJourneyId?:string)=>bounded(async signal=>{
   if(!contexts.has(s))throw new ServiceError(400);
   if(beforeJourneyId!==undefined&&!isNonNilUuid(beforeJourneyId))throw new ServiceError(400);
   const r=await api.GET('/orders/checkout-journeys',{signal,headers:writeHeaders(s),params:{query:{limit:20,...(beforeJourneyId?{beforeJourneyId}:{})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>20)throw new ServiceError(503);
   return r.data.map(value=>{
    if(!record(value)||!isNonNilUuid(value.journeyId)||typeof value.createdAt!=='string'||!Number.isFinite(Date.parse(value.createdAt))||!Array.isArray(value.stores)||value.stores.length>40)throw new ServiceError(503);
    const stores=value.stores.map(store=>{
     if(!record(store)||!isNonNilUuid(store.requestId)||!storeId(store.storeId)||store.state!=='pending'&&store.state!=='closed'&&store.state!=='recorded'||(store.state==='recorded'?!storeId(store.orderId):store.orderId!==null))throw new ServiceError(503);
     return {requestId:store.requestId,storeId:store.storeId,state:store.state,orderId:store.orderId};
    });
    if(new Set(stores.map(store=>store.requestId)).size!==stores.length)throw new ServiceError(503);
    return {journeyId:value.journeyId,createdAt:value.createdAt,stores};
   });
  }),
  saveCheckoutAttempt:(s:Session,body:ReviewedCheckout,journeyId?:string)=>bounded(async signal=>{
   if(!contexts.has(s)||(journeyId!==undefined&&!isNonNilUuid(journeyId)))throw new ServiceError(400);
   const reviewed=parseReviewedCheckout(body,400);
   const headers=writeHeaders(s);
   const r=journeyId===undefined?
    await api.PUT('/orders/checkout-attempt',{signal,headers,body:reviewed}):
    await api.PUT('/orders/checkout-journey',{signal,headers,body:reviewed,params:{query:{journeyId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseReviewedCheckout(r.data);
   if(JSON.stringify(saved)!==JSON.stringify(reviewed))throw new ServiceError(503);
   return saved;
  }),
  closeCheckoutAttempt:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!contexts.has(s)||!isNonNilUuid(requestId))throw new ServiceError(400);
   const r=await api.POST('/orders/checkout-attempt/{requestId}/close',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==1||r.data.requestId!==requestId.toLowerCase())throw new ServiceError(503);
  }),
  checkout:(s:Session,body:Checkout)=>bounded(async signal=>{
   if(!contexts.has(s)||!body.items.length||body.items.some(i=>!i.expected))throw new ServiceError(400);
   const reviewed=parseReviewedCheckout(body,400);
   const r=await api.POST('/orders',{signal,headers:writeHeaders(s),body:reviewed});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return reviewedOrder(r.data,reviewed);
  }),
  checkoutReceipt:(s:Session,body:Checkout)=>bounded(async signal=>{
   if(!contexts.has(s)||!isNonNilUuid(body.requestId)||!body.items.length||body.items.some(i=>!i.expected))throw new ServiceError(400);
   const reviewed=parseReviewedCheckout(body,400);
   const r=await api.GET('/orders/requests/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId:reviewed.requestId}}});
   // Absence is not proof of noncommit. Only the exact original command may be replayed.
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const receipt:unknown=r.data;
   if(!record(receipt)||Object.keys(receipt).length!==2||receipt.requestId!==reviewed.requestId)throw new ServiceError(503);
   return reviewedOrder(receipt.order,reviewed);
  }),
  wallet:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/wallet',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseWallets(r.data);
  }),
  pay:(s:Session,order:Order,requestId:string)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(order.id)||order.paymentStatus!=='unpaid')throw new ServiceError(400);
   const r=await api.POST('/orders/{id}/pay',{signal,headers:writeHeaders(s),params:{path:{id:order.id}},body:{requestId}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const entry=r.data;
   if(!entry||!storeId(entry.entryId)||entry.referenceType!=='order_hold'||entry.referenceId!==order.id||
    entry.amountMinor!==order.totalMinor||entry.currency!==order.currency)throw new ServiceError(503);
  }),
  cancel:(s:Session,order:Order)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(order.id))throw new ServiceError(400);
   const r=await api.POST('/orders/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id:order.id}},body:{revision:order.revision}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=customerOrder(r.data);
   if(saved.id!==order.id||saved.status!=='cancelled')throw new ServiceError(503);
  }),
  customerOrders:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/orders',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseOrders(r.data,customerOrder);
  }),
  customerOrderPage:(s:Session,state:CustomerOrderFilter,before?:number)=>bounded(async(signal):Promise<OrderPage>=>{
   if(!contexts.has(s)||!['all','active','past'].includes(state)||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
   const r=await api.GET('/orders/page',{signal,headers:writeHeaders(s),params:{query:{state,...(before===undefined?{}:{before})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseOrderPage(r.data,state,before,customerOrder);
  }),
  customerOrderByID:(s:Session,id:number,includeAfterDeliveryReview=false,includeReturnInspection=false)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/orders/{id}',{signal,headers:writeHeaders(s),params:{path:{id},...(includeAfterDeliveryReview||includeReturnInspection?{query:{includeAfterDeliveryReview,includeReturnInspection}}:{})}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const order=customerOrder(r.data);
   if(order.id!==id)throw new ServiceError(503);
   return order;
  }),
  reportAfterDeliveryReview:(s:Session,id:number,reason:AfterDeliveryReason)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id)||!isReviewReason(reason))throw new ServiceError(400);
   const r=await api.PUT('/orders/{id}/after-delivery-review',{signal,headers:writeHeaders(s),params:{path:{id}},body:{reason}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const info=parseAfterDeliveryReview(r.data);
   if(info.orderId!==id||info.reason!==reason)throw new ServiceError(503);
   return info;
  }),
  acknowledgeAfterDeliveryReview:(s:Session,id:number,orderId:number)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id)||!storeId(orderId))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/orders/{orderId}/after-delivery-review',{signal,headers:writeHeaders(s),params:{path:{id,orderId}},body:{action:'acknowledge'}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const info=parseAfterDeliveryReview(r.data);
   if(info.orderId!==orderId||info.acknowledgedAt===null)throw new ServiceError(503);
   return info;
  }),
  recordReturnInspection:(s:Session,id:number,orderId:number,itemId:number,body:ReturnInspectionInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!storeId(id)||!storeId(orderId)||!storeId(itemId)||
    (body.action==='receive'?(!Number.isInteger(body.quantity)||body.quantity<1||body.quantity>10000):!validReturnCondition(body.condition)))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/orders/{orderId}/returns/{itemId}',{signal,headers:writeHeaders(s),params:{path:{id,orderId,itemId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=parseReturnInspection(r.data);
   if(row.orderId!==orderId||row.itemId!==itemId||
      (body.action==='receive'?row.quantity!==body.quantity:row.condition!==body.condition))throw new ServiceError(503);
   return row;
  }),
  availability:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/captain/availability',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=r.data;
   if(!value||Object.keys(value).length!==2||typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
      !Number.isSafeInteger(value.remainingSeconds)||value.remainingSeconds<0)throw new ServiceError(503);
   return value;
  }),
  setAvailability:(s:Session,body:components['schemas']['AvailabilityInput'])=>bounded(async signal=>{
   if(!contexts.has(s)||!Number.isInteger(body.minutes)||body.minutes<0||body.minutes>1440||
      !/^[1-9][0-9]{0,18}$/.test(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/captain/availability',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data?.revision!==String(BigInt(body.revision)+BigInt(1)))throw new ServiceError(503);
  }),
  captainTasks:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/orders/deliveries',{signal,headers:writeHeaders(s),params:{query:{includeDeliverySource:true}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseTasks(r.data);
  }),
  delivery:(s:Session,id:number,body:DeliveryInput)=>bounded(async signal=>{
   if(!storeId(id)||!/^[1-9][0-9]{0,18}$/.test(body.revision)||
      !['claim','decline','pickup','request','withdraw','receive'].includes(body.action)||
      (body.action==='receive'?!proofPattern.test(body.handoffCode??''):body.handoffCode!==undefined))
    throw new ServiceError(400);
   const r=await api.POST('/orders/{id}/delivery',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data?.revision!==String(BigInt(body.revision)+BigInt(1)))throw new ServiceError(503);
   return r.data.revision;
  }),
  merchantWallets:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/merchant/wallets',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseWallets(r.data);
  }),
  storeBranches:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/branches',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreBranches(r.data,id);
  }),
  saveStoreBranch:(s:Session,id:number,branchId:string,input:StoreBranchInput)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(branchId))throw new ServiceError(400);
   const body=validateStoreBranchInput(input);
   const r=await api.PUT('/stores/{id}/branches/{branchId}',{signal,headers:headers(s),params:{path:{id,branchId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseStoreBranch(r.data,id);
   if(saved.id!==branchId.toLowerCase()||saved.name!==body.name||saved.address!==body.address||
      saved.serviceAreaId!==body.serviceAreaId||saved.enabled!==body.enabled||
      body.pickupPublic!==undefined&&saved.pickupPublic!==body.pickupPublic||
      (saved.revision!==body.revision&&saved.revision!==String(BigInt(body.revision)+BigInt(1))))throw new ServiceError(503);
   return saved;
  }),
  storeAvailability:(s:Session,id:number):Promise<StoreAvailability>=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/availability',{signal,headers:headers(s),params:{path:{id},query:{includeServiceAreas:true,includeDeliverySources:true}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreAvailability(r.data);
  }),
  setStoreAvailability:(s:Session,id:number,body:SetStoreAvailabilityInput):Promise<StoreAvailability>=>bounded(async signal=>{
   const hasWeeklySettings=body.scheduleEnabled!==undefined||body.weeklyHours!==undefined;
   const hasClosureSettings=body.closedDates!==undefined;
   const hasServiceAreas=body.serviceAreaIds!==undefined;
   const hasStoreDelivery=body.storeDeliveryEnabled!==undefined;
   const hasPlatformDelivery=body.platformDeliveryEnabled!==undefined;
   if(!storeId(id)||typeof body.acceptingOrders!=='boolean'||
    typeof body.pickupEnabled!=='boolean'||typeof body.deliveryEnabled!=='boolean'||
    (!body.pickupEnabled&&!body.deliveryEnabled)||
    (hasStoreDelivery&&typeof body.storeDeliveryEnabled!=='boolean')||
    (hasPlatformDelivery&&typeof body.platformDeliveryEnabled!=='boolean')||
    (body.deliveryEnabled&&body.storeDeliveryEnabled===false&&body.platformDeliveryEnabled===false)||
    (hasWeeklySettings&&(typeof body.scheduleEnabled!=='boolean'||!isValidWeeklyHours(body.weeklyHours)))||
    (hasClosureSettings&&!isValidScheduleClosureDates(body.closedDates))||
    (hasServiceAreas&&!isValidServiceAreaIds(body.serviceAreaIds))||
    typeof body.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(body.revision))throw new ServiceError(400);
   const closedDates=body.closedDates?.slice().sort((left,right)=>left.localeCompare(right,'en'));
   const serviceAreaIds=body.serviceAreaIds?.slice().sort((left,right)=>left-right);
   const reason=optionalTrimmedText(body.pauseReason,200,false,400);
   if(body.acceptingOrders&&reason!=='')throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/availability',{signal,headers:writeHeaders(s),params:{path:{id},query:{includeServiceAreas:true,includeDeliverySources:true}},body:{
    acceptingOrders:body.acceptingOrders,pauseReason:reason,
    pickupEnabled:body.pickupEnabled,deliveryEnabled:body.deliveryEnabled,revision:body.revision,
    ...(hasWeeklySettings?{scheduleEnabled:body.scheduleEnabled,weeklyHours:body.weeklyHours}:{}),
    ...(hasClosureSettings?{closedDates}:{}),
    ...(hasServiceAreas?{serviceAreaIds}:{}),
    ...(hasStoreDelivery?{storeDeliveryEnabled:body.storeDeliveryEnabled}:{}),
    ...(hasPlatformDelivery?{platformDeliveryEnabled:body.platformDeliveryEnabled}:{}),
   }});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(hasServiceAreas&&(!r.data||!Object.hasOwn(r.data,'serviceAreas')))throw new ServiceError(503);
   if((hasStoreDelivery||hasPlatformDelivery)&&(!r.data||!Object.hasOwn(r.data,'storeDeliveryEnabled')||!Object.hasOwn(r.data,'platformDeliveryEnabled')))throw new ServiceError(503);
   const saved=parseStoreAvailability(r.data);
   if(saved.acceptingOrders!==body.acceptingOrders||saved.pauseReason!==reason||
    saved.pickupEnabled!==body.pickupEnabled||saved.deliveryEnabled!==body.deliveryEnabled||
    (hasStoreDelivery&&saved.storeDeliveryEnabled!==body.storeDeliveryEnabled)||
    (hasPlatformDelivery&&saved.platformDeliveryEnabled!==body.platformDeliveryEnabled)||
    (hasWeeklySettings&&(saved.scheduleEnabled!==body.scheduleEnabled||!body.weeklyHours||!sameWeeklyHours(saved.weeklyHours,body.weeklyHours)))||
    (hasClosureSettings&&JSON.stringify(saved.closedDates)!==JSON.stringify(closedDates))||
    (hasServiceAreas&&JSON.stringify(saved.serviceAreas.map(area=>area.serviceAreaId).sort((left,right)=>left-right))!==JSON.stringify(serviceAreaIds))||
    saved.revision!==String(BigInt(body.revision)+BigInt(1)))throw new ServiceError(503);
   return saved;
  }),
  merchantAgreementVersions:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/agreement-versions',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMerchantAgreementVersions(r.data,id);
  }),
  consentMerchantAgreementVersion:(s:Session,id:number,versionId:string)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(versionId))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/agreement-versions/{versionId}/consent',{signal,headers:writeHeaders(s),params:{path:{id,versionId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseAgreementConsentReceipt(r.data,versionId);
  }),
  storeSubmissions:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/store-submissions',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreSubmissions(r.data);
  }),
  listActiveServiceAreas:()=>bounded(async signal=>{
   const r=await api.GET('/public/service-areas',{signal});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data))throw new ServiceError(503);
   return r.data.map(parseActiveServiceArea);
  }),
  operatorServiceAreas:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/service-areas',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data))throw new ServiceError(503);
   return r.data.map(parseOperatorArea);
  }),
  createCity:(s:Session,body:CreateCityInput)=>bounded(async signal=>{
   if(!boundedText(body.name,100)||typeof body.countryCode!=='string'||!/^[A-Z]{2}$/.test(body.countryCode))throw new ServiceError(400);
   const r=await api.POST('/operator/cities',{signal,headers:headers(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCity(r.data);if(saved.name!==body.name||saved.countryCode!==body.countryCode)throw new ServiceError(503);return saved;
  }),
  updateCity:(s:Session,id:number,body:UpdateCityInput)=>bounded(async signal=>{
   if(!storeId(id)||!boundedText(body.name,100)||typeof body.countryCode!=='string'||!/^[A-Z]{2}$/.test(body.countryCode)||typeof body.active!=='boolean'||!/^[1-9][0-9]{0,18}$/.test(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/operator/cities/{id}',{signal,headers:headers(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=parseCity(r.data,id);if(v.name!==body.name||v.countryCode!==body.countryCode||v.active!==body.active||v.revision===body.revision)throw new ServiceError(503);return v;
  }),
  createServiceArea:(s:Session,cityId:number,body:CreateServiceAreaInput)=>bounded(async signal=>{
   if(!storeId(cityId)||!boundedText(body.name,100))throw new ServiceError(400);
   const r=await api.POST('/operator/cities/{cityId}/service-areas',{signal,headers:headers(s),params:{path:{cityId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;if(!exactRecord(v,['id','cityId','name','active','revision'])||!Number.isSafeInteger(v.id)||v.id<1||v.cityId!==cityId||v.name!==body.name||v.active!==true||typeof v.revision!=='string'||!revisionPattern.test(v.revision))throw new ServiceError(503);
   return v as unknown as ServiceArea;
  }),
  updateServiceArea:(s:Session,id:number,body:UpdateServiceAreaInput)=>bounded(async signal=>{
   if(!storeId(id)||!boundedText(body.name,100)||typeof body.active!=='boolean'||!/^[1-9][0-9]{0,18}$/.test(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/operator/service-areas/{id}',{signal,headers:headers(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;if(!exactRecord(v,['id','cityId','name','active','revision'])||v.id!==id||!Number.isSafeInteger(v.cityId)||Number(v.cityId)<1||v.name!==body.name||v.active!==body.active||typeof v.revision!=='string'||!revisionPattern.test(v.revision)||v.revision===body.revision)throw new ServiceError(503);
   return v as unknown as ServiceArea;
  }),
  decideStoreSubmission:(s:Session,id:number,body:StoreReviewDecision)=>bounded(async signal=>{
   if(!storeId(id)||(body.decision!=='publish'&&body.decision!=='publish_direct'&&body.decision!=='return_to_draft')||
    typeof body.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(body.revision)||
    typeof body.note!=='string'||/^\p{White_Space}|\p{White_Space}$/u.test(body.note)||
    Array.from(body.note).length>240||!validDraftText(body.note)||
    (body.decision==='return_to_draft'&&body.note.trim().length===0))throw new ServiceError(400);
   const r=await api.POST('/operator/store-submissions/{id}/decision',{signal,headers:headers(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseStoreSubmission(r.data);
   if(saved.id!==id||saved.revision===body.revision)throw new ServiceError(503);
   return saved;
  }),
  creditCustomerWallet:(s:Session,body:CreditWalletInput)=>bounded(async signal=>{
   if(!isNonNilUuid(body.requestId)||!storeId(body.personId)||!storeId(body.amountMinor)||
    typeof body.currency!=='string'||!/^[A-Z]{3}$/.test(body.currency))throw new ServiceError(400);
   const r=await api.POST('/operator/wallets/credit',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseLedgerEntrySummary(r.data);
   if(saved.referenceType!=='topup'||saved.referenceId!==body.personId||
    saved.amountMinor!==body.amountMinor||saved.currency!==body.currency)throw new ServiceError(503);
   return saved;
  }),
  operatorMerchants:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/merchants',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMerchantAccounts(r.data);
  }),
  setMerchantState:(s:Session,personId:number,body:SetMerchantStateInput)=>bounded(async signal=>{
   if(!storeId(personId)||!merchantStates.has(body.state))throw new ServiceError(400);
   const r=await api.PUT('/operator/merchants/{personId}',{signal,headers:headers(s),params:{path:{personId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseMerchantAccount(r.data);
   if(saved.personId!==personId||saved.state!==body.state)throw new ServiceError(503);
   return saved;
  }),
  operatorCaptains:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/captains',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseCaptainAccounts(r.data);
  }),
  setCaptainState:(s:Session,personId:number,body:SetCaptainStateInput)=>bounded(async signal=>{
   if(!storeId(personId)||typeof body.active!=='boolean')throw new ServiceError(400);
   const r=await api.PUT('/operator/captains/{personId}',{signal,headers:headers(s),params:{path:{personId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCaptainAccount(r.data);
   if(saved.personId!==personId||saved.active!==body.active)throw new ServiceError(503);
   return saved;
  }),
  storeCaptains:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/captains',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreCaptains(r.data);
  }),
  setStoreCaptain:(s:Session,id:number,personId:number,body:SetStoreCaptainInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(personId)||typeof body.active!=='boolean')throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/captains/{personId}',{signal,headers:writeHeaders(s),params:{path:{id,personId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseStoreCaptain(r.data);
   if(saved.personId!==personId||saved.active!==body.active)throw new ServiceError(503);
   return saved;
  }),
  operatorLedgerAccounts:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/ledger/accounts',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseLedgerAccounts(r.data);
  }),
  operatorLedgerEntries:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/ledger/entries',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseLedgerEntrySummaries(r.data);
  }),
  operatorStoreCommissions:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/commissions',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreCommissions(r.data);
  }),
  setStoreCommission:(s:Session,id:number,body:SetStoreCommissionInput)=>bounded(async signal=>{
   if(!storeId(id)||!isValidBps(body.commissionBps))throw new ServiceError(400);
   const r=await api.PUT('/operator/stores/{id}/commission',{signal,headers:headers(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseStoreCommission(r.data);
   if(saved.storeId!==id||saved.commissionBps!==body.commissionBps)throw new ServiceError(503);
   return saved;
  }),
  operatorReturnPaymentEvidence:(s:Session,before?:{orderId:number;itemId:number},includeAttestation=false)=>bounded(async signal=>{
   if(before&&(!storeId(before.orderId)||!storeId(before.itemId)))throw new ServiceError(400);
   const r=await api.GET('/operator/returns/payment-evidence',{signal,headers:headers(s),
    ...((before||includeAttestation)?{params:{query:{...(before?{beforeOrder:before.orderId,beforeItem:before.itemId}:{}),...(includeAttestation?{includeAttestation:true}:{})}}}:{})});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const page=parseReturnPaymentEvidence(r.data);
   if(before&&page.items.some(row=>row.orderId===before.orderId&&row.itemId===before.itemId))throw new ServiceError(503);
   return page;
  }),
  attestReturnPaymentEvidence:(s:Session,id:number,itemId:number,version:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!validReturnEvidenceVersion(version))throw new ServiceError(400);
   const r=await api.PUT('/operator/returns/{id}/items/{itemId}/evidence-attestation',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body:{version}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const receipt=parseReturnEvidenceAttestation(r.data);
   if(receipt.version!==version||receipt.state!=='recorded')throw new ServiceError(503);
   return receipt;
  }),
  operatorUnsettledOrders:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/orders/unsettled',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseUnsettledOrders(r.data);
  }),
  operatorSettlementReceipt:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/orders/{id}/settle',{signal,headers:headers(s),params:{path:{id}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseLedgerEntrySummary(r.data);
   if(saved.referenceType!=='order_settle'||saved.referenceId!==id)throw new ServiceError(503);
   return saved;
  }),
  settleOperatorOrder:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.POST('/operator/orders/{id}/settle',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseLedgerEntrySummary(r.data);
   if(saved.referenceType!=='order_settle'||saved.referenceId!==id)throw new ServiceError(503);
   return saved;
  }),
  register:(email:string,password:string)=>bounded(signal=>register(email,password,signal)),
  me:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/me',{signal,headers:writeHeaders(s)});
   if(r.response.ok||r.response.status===404){
    const scope=r.response.headers.get('X-Merchant-Context');
    if(contexts.has(s)&&contexts.get(s)!==scope)throw new ServiceError(401);
    if(scope&&/^[a-f0-9]{64}$/.test(scope))contexts.set(s,scope);
   }
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseAccountProfile(r.data);
  }),
  registerPerson:(s:Session)=>bounded(async signal=>{
   const r=await api.POST('/me/register',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseAccountProfile(r.data);
  }),
  applyMerchant:(s:Session)=>bounded(async signal=>{
   const r=await api.POST('/me/merchant-application',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseAccountProfile(r.data);
  }),
  applyCaptain:(s:Session)=>bounded(async signal=>{
   const r=await api.POST('/me/captain-application',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseAccountProfile(r.data);
  }),
  customerAddresses:(s:Session):Promise<CustomerAddress[]>=>bounded(async signal=>{
   const r=await api.GET('/me/addresses',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseCustomerAddresses(r.data);
  }),
  createCustomerAddress:(s:Session,body:CreateCustomerAddressInput):Promise<CustomerAddress>=>bounded(async signal=>{
   const valid=validateCreateAddressInput(body);
   const r=await api.POST('/me/addresses',{signal,headers:writeHeaders(s),body:valid});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseCustomerAddress(r.data);
  }),
  updateCustomerAddress:(s:Session,id:number,body:UpdateCustomerAddressInput):Promise<CustomerAddress>=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const valid=validateUpdateAddressInput(body);
   const r=await api.PUT('/me/addresses/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:valid});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCustomerAddress(r.data);
   if(saved.id!==id||saved.revision!==String(BigInt(valid.revision)+BigInt(1)))throw new ServiceError(503);
   return saved;
  }),
  deleteCustomerAddress:(s:Session,id:number,revision:string):Promise<void>=>bounded(async signal=>{
   if(!storeId(id)||typeof revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(revision))throw new ServiceError(400);
   const r=await api.DELETE('/me/addresses/{id}',{signal,headers:writeHeaders(s),params:{path:{id},query:{revision}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
  }),
  login:(identifier:string,password:string)=>bounded(signal=>login(identifier,password,signal)),
  list:(s:Session)=>bounded(signal=>list(s,signal)),
  detail:(s:Session,id:number)=>bounded(signal=>detail(s,id,signal)),
  logout:(s:Session)=>bounded(signal=>logout(s,signal))
 };
}

function parseOrderPage(value:unknown,state:OrderPageFilter,before:number|undefined,parse:(value:unknown)=>Order):OrderPage {
 if(!record(value)||Object.keys(value).length!==2||typeof value.more!=='boolean')throw new ServiceError(503);
 const items=parseOrders(value.items,parse);
 if(items.length>20||(value.more&&items.length!==20))throw new ServiceError(503);
 let previous=before;
 for(const order of items){
  const active=order.status==='pending'||order.status==='accepted'||order.status==='ready';
  if((previous!==undefined&&order.id>=previous)||(state==='active'&&!active)||(state==='past'&&active)||
     (state==='follow_up'&&!(order.afterDeliveryReview?.acknowledgedAt===null||order.returnedItems?.some(row=>row.inspectedAt===null))))throw new ServiceError(503);
  previous=order.id;
 }
 return {items,more:value.more};
}
