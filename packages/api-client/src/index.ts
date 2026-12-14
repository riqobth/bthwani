import createClient from 'openapi-fetch';
import type { paths, components } from './generated/api.generated';
export type Store=components['schemas']['Store'];
export type StoreDraft=components['schemas']['StoreDraftInput'];
export type DraftProfile=components['schemas']['DraftProfile'];
export type CatalogItem=components['schemas']['CatalogItem'];
export type CreateCatalogItemInput=components['schemas']['CreateCatalogItemInput'];
export type UpdateCatalogItemInput=components['schemas']['UpdateCatalogItemInput'];
export type Availability=components['schemas']['CaptainAvailability'];
export type CaptainTask=components['schemas']['CaptainTask'];
export type DeliveryInput=components['schemas']['DeliveryInput'];
export type PublishedStore=components['schemas']['PublishedStore'];
export type Offer=components['schemas']['PublicCatalogItem'];
export type Checkout=components['schemas']['CreateOrderInput'];
export type Order=components['schemas']['Order'];
export type OrderLineItem=components['schemas']['OrderLineItem'];
export type OrderTransitionInput=components['schemas']['OrderTransitionInput'];
export type WalletBalance=components['schemas']['WalletBalance'];
export type StoreSubmission=components['schemas']['StoreSubmission'];
export type StoreReviewDecision=components['schemas']['StoreReviewDecision'];
export type CreditWalletInput=components['schemas']['CreditWalletInput'];
export type LedgerEntrySummary=components['schemas']['LedgerEntrySummary'];
export type MerchantAccount=components['schemas']['MerchantAccount'];
export type SetMerchantStateInput=components['schemas']['SetMerchantStateInput'];
export type CaptainAccount=components['schemas']['CaptainAccount'];
export type SetCaptainStateInput=components['schemas']['SetCaptainStateInput'];
export type StoreCaptain=components['schemas']['StoreCaptain'];
export type SetStoreCaptainInput=components['schemas']['SetStoreCaptainInput'];
export type LedgerAccount=components['schemas']['LedgerAccount'];
export type StoreCommission=components['schemas']['StoreCommission'];
export type SetStoreCommissionInput=components['schemas']['SetStoreCommissionInput'];
export type UnsettledOrder=components['schemas']['UnsettledOrder'];
export type AccountProfile=components['schemas']['AccountProfile'];
export type Session={mode:'native';token:string}|{mode:'browser'};
export class ServiceError extends Error{constructor(public readonly status:number){super('request failed')}}
function record(v:unknown):v is Record<string,unknown>{return typeof v==='object'&&v!==null}
// Generated types describe the wire contract, but cannot validate untrusted JSON.
function storeId(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=1}
function parseStore(v:unknown):Store{
 if(!record(v)||Array.isArray(v)||!storeId(v.id)||typeof v.name!=='string'||v.name.length===0||Object.keys(v).some(k=>k!=='id'&&k!=='name'))throw new ServiceError(503);
 return {id:v.id,name:v.name};
}
function parseStores(v:unknown):Store[]{
 if(!Array.isArray(v))throw new ServiceError(503);
 const stores=v.map(parseStore);
 if(new Set(stores.map(s=>s.id)).size!==stores.length)throw new ServiceError(503);
 return stores;
}
export function validDraftText(value:string){
 return !/[\x00-\x1f\x7f-\x9f\uFFFD]/.test(value);
}
function parseProfile(value:unknown):DraftProfile{
 if(!record(value)||Object.keys(value).length!==6||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 // Match Go TrimSpace. ECMAScript trim also strips U+FEFF from saved names.
 function field(v:unknown,max:number,required:boolean){
  if(typeof v!=='string'||(required&&!v)||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(503);
  return v;
 }
 const complete=value.stage==='submitted'||value.stage==='published';
 return {name:field(value.name,100,true),city:field(value.city,80,complete),
  address:field(value.address,240,complete),activity:field(value.activity,80,complete),
  stage:value.stage,revision:value.revision};
}
function trimmedText(v:unknown,max:number,status:number){
 if(typeof v!=='string'||!v||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(status);
 return v;
}
function optionalTrimmedText(v:unknown,max:number,required:boolean,status:number){
 if(typeof v!=='string'||(required&&!v)||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(status);
 return v;
}
function parseStoreSubmission(value:unknown):StoreSubmission{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||!storeId(value.id)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 const complete=value.stage==='submitted'||value.stage==='published';
 return {
  id:value.id,
  name:optionalTrimmedText(value.name,100,true,503),
  city:optionalTrimmedText(value.city,80,complete,503),
  address:optionalTrimmedText(value.address,240,complete,503),
  activity:optionalTrimmedText(value.activity,80,complete,503),
  stage:value.stage,
  revision:value.revision,
  reviewNote:optionalTrimmedText(value.reviewNote,240,false,503)
 };
}
function parseStoreSubmissions(value:unknown):StoreSubmission[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreSubmission);
 if(new Set(rows.map(s=>s.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
const ledgerReferenceTypes=new Set(['topup','order_hold','order_release','order_settle']);
function parseLedgerEntrySummary(value:unknown):LedgerEntrySummary{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !storeId(value.entryId)||
  typeof value.referenceType!=='string'||!ledgerReferenceTypes.has(value.referenceType)||
  typeof value.referenceId!=='number'||!Number.isSafeInteger(value.referenceId)||value.referenceId<0||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.amountMinor))throw new ServiceError(503);
 return {
  entryId:value.entryId,
  referenceType:value.referenceType as LedgerEntrySummary['referenceType'],
  referenceId:value.referenceId,
  currency:value.currency,
  amountMinor:value.amountMinor
 };
}
const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function isNonNilUuid(value:unknown):value is string{
 return typeof value==='string'&&uuidPattern.test(value)&&value!=='00000000-0000-0000-0000-000000000000';
}
const merchantStates=new Set(['pending','active','suspended']);
function parseMerchantAccount(value:unknown):MerchantAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.id)||!storeId(value.personId)||
  typeof value.state!=='string'||!merchantStates.has(value.state))throw new ServiceError(503);
 return {id:value.id,personId:value.personId,state:value.state as MerchantAccount['state']};
}
function parseMerchantAccounts(value:unknown):MerchantAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseMerchantAccount);
 if(new Set(rows.map(m=>m.id)).size!==rows.length||new Set(rows.map(m=>m.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseCaptainAccount(value:unknown):CaptainAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  !storeId(value.personId)||typeof value.active!=='boolean')throw new ServiceError(503);
 return {personId:value.personId,active:value.active};
}
function parseCaptainAccounts(value:unknown):CaptainAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCaptainAccount);
 if(new Set(rows.map(c=>c.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseStoreCaptain(value:unknown):StoreCaptain{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.personId)||typeof value.active!=='boolean'||typeof value.captainActive!=='boolean')throw new ServiceError(503);
 return {personId:value.personId,active:value.active,captainActive:value.captainActive};
}
function parseStoreCaptains(value:unknown):StoreCaptain[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreCaptain);
 if(new Set(rows.map(c=>c.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
const ledgerOwnerTypes=new Set(['platform','customer','merchant','captain']);
const ledgerAccountKinds=new Set(['available','escrow','clearing','revenue']);
function parseLedgerAccount(value:unknown):LedgerAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6||
  !storeId(value.id)||
  typeof value.ownerType!=='string'||!ledgerOwnerTypes.has(value.ownerType)||
  typeof value.ownerId!=='number'||!Number.isSafeInteger(value.ownerId)||value.ownerId<0||
  typeof value.accountKind!=='string'||!ledgerAccountKinds.has(value.accountKind)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.balanceMinor!=='number'||!Number.isSafeInteger(value.balanceMinor))throw new ServiceError(503);
 return {
  id:value.id,
  ownerType:value.ownerType as LedgerAccount['ownerType'],
  ownerId:value.ownerId,
  accountKind:value.accountKind as LedgerAccount['accountKind'],
  currency:value.currency,
  balanceMinor:value.balanceMinor
 };
}
function parseLedgerAccounts(value:unknown):LedgerAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseLedgerAccount);
 if(new Set(rows.map(a=>a.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseLedgerEntrySummaries(value:unknown):LedgerEntrySummary[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseLedgerEntrySummary);
 if(new Set(rows.map(e=>e.entryId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function isValidBps(v:unknown):v is number{
 return typeof v==='number'&&Number.isInteger(v)&&v>=0&&v<=5000;
}
function parseStoreCommission(value:unknown):StoreCommission{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.storeId)||!isValidBps(value.commissionBps))throw new ServiceError(503);
 return {
  storeId:value.storeId,
  storeName:trimmedText(value.storeName,100,503),
  commissionBps:value.commissionBps
 };
}
function parseStoreCommissions(value:unknown):StoreCommission[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreCommission);
 if(new Set(rows.map(c=>c.storeId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseUnsettledOrder(value:unknown):UnsettledOrder{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !storeId(value.orderId)||!storeId(value.storeId)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.totalMinor)||!isValidBps(value.commissionBps))throw new ServiceError(503);
 return {
  orderId:value.orderId,
  storeId:value.storeId,
  currency:value.currency,
  totalMinor:value.totalMinor,
  commissionBps:value.commissionBps
 };
}
function parseUnsettledOrders(value:unknown):UnsettledOrder[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseUnsettledOrder);
 if(new Set(rows.map(o=>o.orderId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
const accountMerchantStates=new Set(['none','pending','active','suspended']);
const accountCaptainStates=new Set(['none','pending','active','inactive']);
function parseAccountProfile(value:unknown):AccountProfile{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||
  !storeId(value.personId)||
  typeof value.merchantState!=='string'||!accountMerchantStates.has(value.merchantState)||
  typeof value.captainState!=='string'||!accountCaptainStates.has(value.captainState)||
  typeof value.isOperator!=='boolean')throw new ServiceError(503);
 return {
  personId:value.personId,
  merchantState:value.merchantState as AccountProfile['merchantState'],
  captainState:value.captainState as AccountProfile['captainState'],
  isOperator:value.isOperator
 };
}
function parseOffer(value:unknown):Offer{
 if(!record(value)||Object.keys(value).length!==7||!storeId(value.id)||!storeId(value.storeId)||
  !storeId(value.priceMinor)||typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.stockQty)||value.stockQty>2147483647)throw new ServiceError(503);
 return {id:value.id,storeId:value.storeId,title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),priceMinor:value.priceMinor,currency:value.currency,stockQty:value.stockQty};
}
function parsePublished(value:unknown):PublishedStore{
 if(!record(value)||Object.keys(value).length!==5||!storeId(value.id))throw new ServiceError(503);
 return {id:value.id,name:trimmedText(value.name,100,503),address:trimmedText(value.address,240,503),
  activity:trimmedText(value.activity,80,503),city:trimmedText(value.city,80,503)};
}
function parseCatalogItem(value:unknown):CatalogItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==9||
  !storeId(value.id)||!storeId(value.storeId)||!storeId(value.priceMinor)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.stockQty!=='number'||!Number.isInteger(value.stockQty)||value.stockQty<0||value.stockQty>2147483647||
  typeof value.available!=='boolean'||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 return {
  id:value.id,
  storeId:value.storeId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  priceMinor:value.priceMinor,
  currency:value.currency,
  stockQty:value.stockQty,
  available:value.available,
  revision:value.revision
 };
}
function parseCatalogItems(value:unknown):CatalogItem[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCatalogItem);
 if(new Set(rows.map(item=>item.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function validateCatalogInput(body:CreateCatalogItemInput|UpdateCatalogItemInput){
 trimmedText(body.title,120,400);
 trimmedText(body.unit,40,400);
 if(!/^[A-Z]{3}$/.test(body.currency)||!storeId(body.priceMinor)||
  !Number.isInteger(body.stockQty)||body.stockQty<0||body.stockQty>2147483647||
  typeof body.available!=='boolean')throw new ServiceError(400);
}
const orderStatuses=new Set(['pending','accepted','ready','completed','cancelled','rejected']);
function parseOrderLineItem(value:unknown):OrderLineItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6||
  !storeId(value.itemId)||!storeId(value.unitPriceMinor)||!storeId(value.lineTotalMinor)||
  typeof value.quantity!=='number'||!Number.isInteger(value.quantity)||value.quantity<1||value.quantity>10000)throw new ServiceError(503);
 return {
  itemId:value.itemId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  unitPriceMinor:value.unitPriceMinor,
  quantity:value.quantity,
  lineTotalMinor:value.lineTotalMinor
 };
}
function parseOrder(value:unknown):Order{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const delivery=value.deliveryStatus;
 if(delivery!==undefined&&(
  typeof delivery!=='string'||!['offered','assigned','authorized','picked_up','delivered','expired'].includes(delivery)||
  value.status!==(delivery==='delivered'?'completed':'ready')
 ))throw new ServiceError(503);
 const payment=value.paymentStatus;
 if(payment!==undefined&&(typeof payment!=='string'||!['unpaid','held','released','settled'].includes(payment)))throw new ServiceError(503);
 if(Object.keys(value).length!==7+Number(delivery!==undefined)+Number(payment!==undefined)||
  !storeId(value.id)||!storeId(value.storeId)||!storeId(value.totalMinor)||
  typeof value.status!=='string'||!orderStatuses.has(value.status)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  !Array.isArray(value.items))throw new ServiceError(503);
 return {
  id:value.id,
  storeId:value.storeId,
  status:value.status as Order['status'],
  ...(payment===undefined?{}:{paymentStatus:payment as NonNullable<Order['paymentStatus']>}),
  ...(delivery===undefined?{}:{deliveryStatus:delivery as NonNullable<Order['deliveryStatus']>}),
  currency:value.currency,
  totalMinor:value.totalMinor,
  revision:value.revision,
  items:value.items.map(parseOrderLineItem)
 };
}
function customerOrder(value:unknown){
 const order=parseOrder(value);
 if(!order.paymentStatus||!order.items.length||new Set(order.items.map(i=>i.itemId)).size!==order.items.length||
    order.items.some(i=>i.unitPriceMinor*i.quantity!==i.lineTotalMinor)||
    order.items.reduce((sum,i)=>sum+i.lineTotalMinor,0)!==order.totalMinor)throw new ServiceError(503);
 return order;
}
function parseOrders(value:unknown,parse=parseOrder):Order[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parse);
 if(new Set(rows.map(o=>o.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseWalletBalance(value:unknown):WalletBalance{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.accountId)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.balanceMinor!=='number'||!Number.isSafeInteger(value.balanceMinor)||value.balanceMinor<0)throw new ServiceError(503);
 return {accountId:value.accountId,currency:value.currency,balanceMinor:value.balanceMinor};
}
function parseWallets(value:unknown):WalletBalance[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 return value.map(parseWalletBalance);
}
const proofPattern=/^[0-9a-f]{8}$/;
function parseTasks(value:unknown):CaptainTask[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const seen=new Set<number>();
 return value.map((v:unknown)=>{
  if(!record(v)||!storeId(v.orderId)||!storeId(v.storeId)||seen.has(v.orderId)||
     typeof v.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(v.revision)||
     typeof v.stage!=='string'||!['offered','assigned','authorized','picked_up'].includes(v.stage)||
     Object.keys(v).length!==((v.stage==='picked_up'||v.stage==='offered')?5:4))throw new ServiceError(503);
  seen.add(v.orderId);
  const task:CaptainTask={orderId:v.orderId,storeId:v.storeId,revision:v.revision,stage:v.stage as CaptainTask['stage']};
  if(task.stage==='offered'){
   if(!storeId(v.offerSeconds)||v.offerSeconds>2147483647)throw new ServiceError(503);
   task.offerSeconds=v.offerSeconds;
  }
  if(task.stage==='picked_up'){
   if(typeof v.handoffCode!=='string'||!proofPattern.test(v.handoffCode))throw new ServiceError(503);
   task.handoffCode=v.handoffCode;
  }
  return task;
 });
}
function validToken(v:unknown):v is string{
 return typeof v==='string'&&v.length>0&&v.length<=4096&&!/[,\s\x00-\x1f\x7f]/.test(v);
}
// Credentials may travel over HTTP only to a canonical same-device loopback origin.
function serviceOrigin(value:string):string{
 let u:URL;
 try{u=new URL(value)}catch{throw new ServiceError(400)}
 if((value!==u.origin&&value!==u.origin+'/')||!u.hostname||u.username||u.password||u.search||u.hash||
  (u.protocol!=='https:'&&(u.protocol!=='http:'||u.hostname!=='127.0.0.1'||!u.port||u.port==='0')))throw new ServiceError(400);
 return u.origin;
}
export function productClient(apiUrl:string,identityUrl:string,mode:Session['mode']){
 apiUrl=serviceOrigin(apiUrl);identityUrl=serviceOrigin(identityUrl);
 if(mode==='browser'&&(apiUrl!==identityUrl||(typeof window!=='undefined'&&window.location.origin!==apiUrl)))throw new ServiceError(400);
 const credentials:RequestCredentials=mode==='browser'?'same-origin':'omit';
 const api=createClient<paths>({baseUrl:apiUrl,credentials,redirect:'error'});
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
   if(!record(v)||!validToken(v.session_token))throw new ServiceError(503);
   return {mode:'native',token:v.session_token};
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
  createItem:(s:Session,id:number,body:CreateCatalogItemInput)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   validateCatalogInput(body);
   const r=await api.POST('/stores/{id}/items',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parseCatalogItem(r.data);
   if(saved.storeId!==id||saved.title!==body.title||saved.unit!==body.unit||
    saved.priceMinor!==body.priceMinor||saved.currency!==body.currency||
    saved.stockQty!==body.stockQty||saved.available!==body.available)throw new ServiceError(503);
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
   const r=await api.GET('/stores/{id}/orders',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=parseOrders(r.data);
   if(rows.some(order=>order.storeId!==id))throw new ServiceError(503);
   return rows;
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
   const r=await api.GET('/public/stores',{signal});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data))throw new ServiceError(503);
   const stores=r.data.map(parsePublished);
   if(new Set(stores.map(s=>s.id)).size!==stores.length)throw new ServiceError(503);
   return stores;
  }),
  shop:(id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const params={path:{id}};
   const [profile,items]=await Promise.all([api.GET('/public/stores/{id}',{signal,params}),api.GET('/public/stores/{id}/items',{signal,params})]);
   for(const r of [profile,items])if(!r.response.ok)throw new ServiceError(r.response.status);
   const store=parsePublished(profile.data);
   if(store.id!==id||!Array.isArray(items.data))throw new ServiceError(503);
   const offers=items.data.map(parseOffer);
   if(offers.some(i=>i.storeId!==id)||new Set(offers.map(i=>i.id)).size!==offers.length)throw new ServiceError(503);
   return {store,offers};
  }),
  checkout:(s:Session,body:Checkout)=>bounded(async signal=>{
   if(!contexts.has(s)||!body.items.length||body.items.some(i=>!i.expected))throw new ServiceError(400);
   const r=await api.POST('/orders',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const order=customerOrder(r.data);
   if(order.storeId!==body.storeId||order.items.length!==body.items.length||order.items.some(line=>{
    const item=body.items.find(i=>i.itemId===line.itemId);
    return !item?.expected||item.quantity!==line.quantity||item.expected.currency!==order.currency||
     item.expected.title!==line.title||item.expected.unit!==line.unit||item.expected.priceMinor!==line.unitPriceMinor;
   }))throw new ServiceError(503);
   return order;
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
   const r=await api.GET('/orders/deliveries',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseTasks(r.data);
  }),
  delivery:(s:Session,id:number,body:DeliveryInput)=>bounded(async signal=>{
   if(!storeId(id)||!/^[1-9][0-9]{0,18}$/.test(body.revision)||
      !['claim','pickup','request','withdraw','receive'].includes(body.action)||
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
  storeSubmissions:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/store-submissions',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseStoreSubmissions(r.data);
  }),
  decideStoreSubmission:(s:Session,id:number,body:StoreReviewDecision)=>bounded(async signal=>{
   if(!storeId(id)||(body.decision!=='publish'&&body.decision!=='return_to_draft')||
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
   const r=await api.POST('/operator/wallets/credit',{signal,headers:headers(s),body});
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
  operatorUnsettledOrders:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/orders/unsettled',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseUnsettledOrders(r.data);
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
  login:(identifier:string,password:string)=>bounded(signal=>login(identifier,password,signal)),
  list:(s:Session)=>bounded(signal=>list(s,signal)),
  detail:(s:Session,id:number)=>bounded(signal=>detail(s,id,signal)),
  logout:(s:Session)=>bounded(signal=>logout(s,signal))
 };
}
