import type {ReturnInspectionInput} from '@bthwani/api-client';
import type {StockLocationActions} from '../catalog/StockTransferPanel';
import { nativeStockTransferEnvironment, stockTransferSlot, StockTransferStorageError } from '../catalog/stock-transfer-slot';
import { nativeStockTransferStorage, webStockTransferStorage } from '../catalog/stock-transfer-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../request-id';
import { useEffect,useMemo,useState,useRef } from 'react';
import { layout } from '@bthwani/design-tokens';
import { AppState,Platform,ScrollView,useWindowDimensions } from 'react-native';
import { Button,Title,SectionTitle,Field,Body,Stack,Loading } from '@bthwani/ui-expo/components';
import { productClient as merchantClient,ServiceError,type ActiveServiceArea,type CatalogItem,type CreateCatalogItemInput,type CreateSharedOfferInput,type DraftProfile,type Order,type OrderPageFilter,type OrderTransitionInput,type Session,type SetStoreAvailabilityInput,type Store,type StoreAvailability,type StoreCaptain,type StoreBranchInput,type StoreDraft,type UpdateCatalogItemInput,type WalletBalance,type MerchantAgreementVersion } from '@bthwani/api-client';
import { AgreementPanel } from '../finance/AgreementPanel';
import { CaptainsPanel } from '../captains/CaptainsPanel';
import { CatalogPanel } from '../catalog/CatalogPanel';
import type { OfferUpdateOutcome } from '../catalog/OfferEditForm';
import { type CatalogAttempt,visibleCatalogAttempt,canRestoreCatalogAttempt,sameCatalogAttempt,reconcileCreatedItem } from '../catalog/catalog-attempt';
import { BranchesPanel, type BranchSave } from '../stores/BranchesPanel';
import { AvailabilityPanel } from '../stores/AvailabilityPanel';
import { DraftEditor } from '../stores/DraftEditor';
import { OrdersPanel } from '../orders/OrdersPanel';
import type { StockInspection, ReadStockHistory } from '../catalog/StockDetailPanel';
import { StoreList } from '../stores/StoreList';
import { MerchantSignIn } from '../auth/MerchantSignIn';
import { restoreBrowserSession } from '../auth/browser-session';
import { EnrollmentPanel } from '@bthwani/ui-expo/enrollment';
import { readAccount,performEnrollment,type AccountState,type EnrollmentAction } from '@bthwani/ui-expo/enrollment';
import { nativeDevelopmentSession } from '@bthwani/ui-expo/dev-session';
const storedSession=nativeDevelopmentSession('merchant');
const nativeApi=process.env.EXPO_PUBLIC_API_URL;
const nativeIdentity=process.env.EXPO_PUBLIC_IDENTITY_URL;
type Intent={scope:string;draft:StoreDraft};
type Edit={scope:string;id:number;profile:DraftProfile};
type ScreenProps={
 edit:Edit|null;
 rememberEdit:(edit:Edit|null)=>void;
 identifier:string;
 setIdentifier:(value:string)=>void;
 initial:Session|null;
 remember:(session:Session|null)=>void;
 unresolved:Intent|null;
 retain:(intent:Intent|null)=>void;
 catalogueAttempt:CatalogAttempt|null;
 retainCatalogueAttempt:(attempt:CatalogAttempt|null)=>void;
 retryLogout:boolean;
 markLogout:(pending:boolean)=>void;
};
export default function Merchant(){
 const [identifier,setIdentifier]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: restore session only on client/mode/attempt change
 useEffect(()=>{
 },[]);
 const [visible,setVisible]=useState(true);
 const [revision,setRevision]=useState(0);
 const generation=useRef(0);
 const [edit,setEdit]=useState<Edit|null>(null);
 const [intent,setIntent]=useState<Intent|null>(null);
 const [catalogueAttempt,setCatalogueAttempt]=useState<CatalogAttempt|null>(null);
 const [retryLogout,setRetryLogout]=useState(false);
 const [nativeSession,setNativeSession]=useState<Session|null>(storedSession.read);
 // biome-ignore lint/correctness/useExhaustiveDependencies: restore session only on client/mode/attempt change
 useEffect(()=>{
  const hide=()=>{generation.current++;setVisible(false)};
  const resume=()=>{setRevision(++generation.current);setVisible(true)};
  if(Platform.OS==='web'){
   const changed=()=>document.hidden?hide():resume();
   document.addEventListener('visibilitychange',changed);
   window.addEventListener('focus',resume);
   return ()=>{
    document.removeEventListener('visibilitychange',changed);
    window.removeEventListener('focus',resume);
   };
  }
  const sub=AppState.addEventListener('change',state=>state==='active'?resume():hide());
  return ()=>sub.remove();
 },[]);
 // Remount on return so pending reads cannot repopulate a different account.
 function current<T>(update:(v:T)=>void){
  return (value:T)=>{if(revision===generation.current)update(value)};
 }
 return visible?<MerchantScreen key={revision} edit={edit} rememberEdit={current<Edit|null>(setEdit)} identifier={identifier}
  setIdentifier={current<string>(setIdentifier)} initial={nativeSession}
  remember={current<Session|null>(session=>{storedSession.remember(session);setNativeSession(session)})} unresolved={intent}
  retain={current<Intent|null>(setIntent)} catalogueAttempt={catalogueAttempt} retainCatalogueAttempt={current<CatalogAttempt|null>(setCatalogueAttempt)} retryLogout={retryLogout}
  markLogout={current<boolean>(setRetryLogout)}/>:null;
}
function MerchantScreen({edit,rememberEdit,identifier,setIdentifier,initial,remember,unresolved,retain,catalogueAttempt,retainCatalogueAttempt,retryLogout,markLogout}:ScreenProps){
 const wide=useWindowDimensions().width>=layout.workspace.breakpoint;
 const isWeb=Platform.OS==='web';
 const client=useMemo(()=>{
  try{
   if(isWeb)return typeof window==='undefined'?null:merchantClient(window.location.origin,window.location.origin,'browser');
   return nativeApi&&nativeIdentity?merchantClient(nativeApi,nativeIdentity,'native'):null;
  }catch(e){if(e instanceof ServiceError&&e.status===400)return null;throw e;}
 },[isWeb]);
 const [password,setPassword]=useState('');
 const [session,setSession]=useState<Session|null>(initial);
 const [stores,setStores]=useState<Store[]>([]);
 const [account,setAccount]=useState<AccountState>(undefined);
 const [selected,setSelected]=useState<Store|null>(null);
 const [profile,setProfile]=useState<DraftProfile|null>(null);
 const [availability,setAvailability]=useState<StoreAvailability|null>(null);
 const [activeServiceAreas,setActiveServiceAreas]=useState<ActiveServiceArea[]|null>(null);
 const [items,setItems]=useState<CatalogItem[]|null>(null);
 const [stockDetail,setStockDetail]=useState<StockInspection|null>(null);
 const [orders,setOrders]=useState<Order[]|null|'unavailable'>(null);
 const [orderFilter,setOrderFilter]=useState<OrderPageFilter>('all');
 const [orderLookup,setOrderLookup]=useState<number|null>(null);
 const [orderCutoffs,setOrderCutoffs]=useState<number[]>([]);
 const [moreOrders,setMoreOrders]=useState(false);
 const [captains,setCaptains]=useState<StoreCaptain[]|null>(null);
 const [wallets,setWallets]=useState<WalletBalance[]>([]);
 const [agreements,setAgreements]=useState<{storeId:number;versions:MerchantAgreementVersion[]}|null>(null);
 const [notice,setNotice]=useState('');
 const [draftName,setDraftName]=useState('');
 const catalogueRef=useRef<CatalogAttempt|null>(catalogueAttempt);
 function rememberCatalogue(attempt:CatalogAttempt|null){
  catalogueRef.current=attempt;
  retainCatalogueAttempt(attempt);
 }
 function beginCatalogue(attempt:CatalogAttempt):boolean{
  if(catalogueRef.current&&!sameCatalogAttempt(catalogueRef.current,attempt)){
   setError('توجد محاولة إنشاء غير مؤكدة. أعد تأكيدها قبل طلب آخر.');
   return false;
  }
  rememberCatalogue(attempt);
  return true;
 }

 const [pending,setLocalPending]=useState<StoreDraft|null>(null);
 function setPending(draft:StoreDraft|null){
  const scope=session&&client?.context(session);
  retain(scope&&draft?{scope,draft}:null);
  setLocalPending(draft);
 }
 async function loadActiveServiceAreas(api:NonNullable<typeof client>){
  try{setActiveServiceAreas(await api.listActiveServiceAreas())}catch{setActiveServiceAreas(null)}
 }
 async function reloadActiveServiceAreas(){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);
  try{await loadActiveServiceAreas(client)}finally{setBusy(false)}
 }
 async function restoreWork(s:Session,rows:Store[]){
  const scope=client?.context(s);
  if(catalogueRef.current&&!canRestoreCatalogAttempt(catalogueRef.current,scope,rows))rememberCatalogue(null);
  if(edit&&client){
   const store=rows.find(row=>row.id===edit.id);
   if(edit.scope!==scope||!store)rememberEdit(null);
   else{
    const fresh=await client.profile(s,store.id);
    if(fresh.revision===edit.profile.revision&&fresh.stage==='draft'){
     setProfile(edit.profile);
     setNotice('استعدنا تعديلاتك غير المحفوظة.');
    }else{
     rememberEdit(null);
     setProfile(fresh);
     setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
    }
    setSelected(store);
    try{setAvailability(await client.storeAvailability(s,store.id))}catch{}
    await loadActiveServiceAreas(client);
   }
  }
  if(!unresolved)return;
  if(client?.context(s)!==unresolved.scope){retain(null);return}
  setLocalPending(unresolved.draft);
  setDraftName(unresolved.draft.name);
 }
 const [query,setQuery]=useState('');
 const [busy,setBusy]=useState(isWeb);
 const [error,setError]=useState('');
 const [logoutPending,setLocalLogout]=useState(retryLogout);
 function setLogoutPending(value:boolean){
  if(!isWeb)markLogout(value);
  setLocalLogout(value);
 }
 const [restoreState,setRestoreState]=useState<'checking'|'unavailable'|'done'>(isWeb?'checking':'done');
 const [restoreAttempt,setRestoreAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: restore session only on client/mode/attempt change
 useEffect(()=>{
  if(!client){setBusy(false);return;}
  if(!isWeb){
   if(initial&&!retryLogout)void refresh();
   return;
  }
  let active=true;
  setRestoreState('checking');setBusy(true);setError('');
  setSession(null);setAccount(undefined);setWallets([]);setStores([]);setSelected(null);setQuery('');
  void restoreBrowserSession(client.list).then(async result=>{
   if(!active)return;
   if(result.state==='authenticated'){
    setIdentifier('');setSession(result.session);
    try{
     const profile=await readAccount(client,result.session);
     if(!active)return;
     setAccount(profile);
     if(profile){
      setStores(result.stores);
      try{const balances=await client.merchantWallets(result.session);if(active)setWallets(balances)}catch{}
      if(active)await restoreWork(result.session,result.stores);
      if(result.denied&&active)setError('الحساب غير مخوّل لإدارة المتاجر.');
     }
    }catch(e){if(active){setAccount(undefined);setError(explain(e))}}
   }
   if(result.state==='signed-out'){retain(null);rememberEdit(null);rememberCatalogue(null)}
   setRestoreState(result.state==='unavailable'?'unavailable':'done');
   setBusy(false);
  });
  return ()=>{active=false};
 },[client,isWeb,restoreAttempt]);
 function clearSelection(){rememberEdit(null);setSelected(null);setProfile(null);setAvailability(null);setItems(null);setStockDetail(null);resetOrders();setCaptains(null);setAgreements(null);setNotice('')}
 function clearData(){setStores([]);clearSelection()}
 function clearSession(){rememberCatalogue(null);setAccount(undefined);setPending(null);setDraftName('');remember(null);setSession(null);setWallets([]);clearData();setQuery('');setLogoutPending(false)}
 function explain(e:unknown){
  if(e instanceof ServiceError){
   if(e.status===401){clearSession();return 'انتهت الجلسة أو بيانات الدخول غير صحيحة.';}
   if(e.status===403){rememberCatalogue(null);clearData();setWallets([]);setQuery('');return 'الحساب غير مخوّل لإدارة المتاجر.';}
   if(e.status===404){clearData();return 'المتجر غير متاح لهذا الحساب. حدّث القائمة.';}
   if(e.status===400)return 'تحقق من بيانات تسجيل الدخول ثم أعد المحاولة.';
  }
  return 'تعذر الاتصال بالخدمة. أعد المحاولة.';
 }
 async function loadAccount(s:Session){
  if(!client)return;
  setAccount(undefined);setWallets([]);
  const profile=await readAccount(client,s);
  setAccount(profile);
  if(!profile)return;
  const rows=await client.list(s);setStores(rows);
  try{setWallets(await client.merchantWallets(s))}catch{}
  await restoreWork(s,rows);
 }
 async function signIn(register=false){
  if(!client||busy)return;setBusy(true);setError('');clearData();setAccount(undefined);setWallets([]);setQuery('');
  try{
   const s=await (register?client.register(identifier.trim(),password):client.login(identifier.trim(),password));
   if(s.mode==='native')remember(s);setIdentifier('');setSession(s);
   try{await loadAccount(s)}catch(e){setError(explain(e))}
  }catch(e){setError(register?'تعذر تأكيد إنشاء الحساب. جرّب تسجيل الدخول أولًا قبل إعادة التسجيل.':explain(e))}
  finally{setPassword('');setBusy(false)}
 }
 async function enroll(action:EnrollmentAction){
  if(!client||!session||busy||logoutPending)return;
  setBusy(true);setError('');setAccount(undefined);clearData();setWallets([]);
  try{await performEnrollment(client,session,'merchant',action);await loadAccount(session)}
  catch(e){setError(explain(e))}
  finally{setBusy(false)}
 }
 async function refresh(){
  if(!client||!session||busy||logoutPending)return;setBusy(true);setError('');setStores([]);setSelected(null);setProfile(null);setAvailability(null);setItems(null);setStockDetail(null);resetOrders();setCaptains(null);setAgreements(null);setNotice('');
  try{await loadAccount(session)}catch(e){setError(explain(e))}finally{setBusy(false)}
 }
 async function detail(id:number){
  if(!client||!session||busy||logoutPending)return;setBusy(true);setError('');clearSelection();
  try{
   const store=await client.detail(session,id);
   try{
    setProfile(await client.profile(session,id));
    setAvailability(await client.storeAvailability(session,id));
    await loadActiveServiceAreas(client);
    setItems(await client.items(session,id));
    try{await readOrderPage(client,session,id,'all',[],null)}catch{setOrders('unavailable')}
    setCaptains(await client.storeCaptains(session,id));
   }
   catch(e){if(!(e instanceof ServiceError&&e.status===404))throw e}
   setSelected(store);
  }catch(e){setError(explain(e))}finally{setBusy(false)}
 }
 async function loadAgreements(){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);setError('');setAgreements(null);
  try{setAgreements({storeId:selected.id,versions:await client.merchantAgreementVersions(session,selected.id)})}
  catch(e){setError(explain(e))}
  finally{setBusy(false)}
 }
 async function consentAgreement(versionId:string){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);setError('');setNotice('');setAgreements(null);
  try{
   await client.consentMerchantAgreementVersion(session,selected.id,versionId);
   const rows=await client.merchantAgreementVersions(session,selected.id);
   if(!rows.some(v=>v.versionId===versionId&&v.consented))throw new ServiceError(503);
   setAgreements({storeId:selected.id,versions:rows});setNotice('تم تسجيل الموافقة التجريبية؛ تحقق من حالة المراجعة والتفعيل المعروضة.');
  }catch(e){
   if(e instanceof ServiceError&&[401,403,404].includes(e.status))setError(explain(e));
   else if(e instanceof ServiceError&&e.status===409)setError('النسخة منتهية أو الموافقة متعارضة. حدّث الاتفاقيات.');
   else setError('لم يتم تأكيد نتيجة الموافقة. حدّث الاتفاقيات للتحقق قبل إعادة المحاولة.');
  }finally{setBusy(false)}
 }
 async function setStoreCaptain(personId:number,active:boolean):Promise<boolean>{
  if(!client||!session||!selected||busy||logoutPending)return false;
  setBusy(true);setError('');setNotice('');
  try{
   const saved=await client.setStoreCaptain(session,selected.id,personId,{active});
   setCaptains(rows=>rows?[...rows.filter(r=>r.personId!==saved.personId),saved].sort((a,b)=>a.personId-b.personId):[saved]);
   setNotice(saved.active?'تم تفعيل الكابتن على المتجر.':'تم إيقاف الكابتن على المتجر.');
   return true;
  }catch(e){
   if(e instanceof ServiceError&&e.status===404)setError('الكابتن غير مسجل أو غير موجود.');
   else if(e instanceof ServiceError&&e.status===409)setError('لا يمكن تفعيل هذا الكابتن على المتجر حاليًا.');
   else if(e instanceof ServiceError&&e.status===400)setError('تحقق من رقم الكابتن.');
   else setError(explain(e));
   return false;
  }finally{setBusy(false)}
 }
 async function readBranches(){
  if(!client||!session||!selected||busy||logoutPending)return null;
  setBusy(true);setError('');
  try{return await client.storeBranches(session,selected.id)}
  catch(e){if(e instanceof ServiceError&&[401,403,404].includes(e.status))setError(explain(e));return null}
  finally{setBusy(false)}
 }
 async function saveBranch(branchId:string,input:StoreBranchInput):Promise<BranchSave>{
  if(!client||!session||!selected||busy||logoutPending)return 'unknown';
  setBusy(true);setError('');
  try{return await client.saveStoreBranch(session,selected.id,branchId,input)}
  catch(e){
   if(e instanceof ServiceError){
    if([401,403,404].includes(e.status)){setError(explain(e));return 'rejected'}
    if(e.status===409)return 'conflict';
    if(e.status===400)return 'rejected';
   }
   return 'unknown';
  }finally{setBusy(false)}
 }
 async function loadStock(itemId:number){
  if(!client||!session||!selected||busy||logoutPending)return;
  const storeId=selected.id;
  setBusy(true);setError('');setStockDetail({storeId,itemId,result:'loading'});
  try{setStockDetail({storeId,itemId,result:await client.stockDetail(session,storeId,itemId)})}
  catch(e){
   if(e instanceof ServiceError&&[401,403,404].includes(e.status))setError(explain(e));
   setStockDetail({storeId,itemId,result:'unavailable'});
  }finally{setBusy(false)}
 }
 async function readOlderStock<Page>(itemId:number,read:(api:NonNullable<typeof client>,s:NonNullable<typeof session>,storeId:number)=>Promise<Page>):Promise<Page|null>{
  if(!client||!session||!selected||busy||logoutPending||stockDetail?.storeId!==selected.id||stockDetail.itemId!==itemId)return null;
  setBusy(true);setError('');
  try{return await read(client,session,selected.id)}
  catch(e){
   if(e instanceof ServiceError&&[401,403,404].includes(e.status)){
    setError(explain(e));
    setStockDetail({storeId:selected.id,itemId,result:'unavailable'});
   }
   return null;
  }finally{setBusy(false)}
 }
 const stockHistory:ReadStockHistory={
  movements:(itemId,stockId,before)=>readOlderStock(itemId,(api,s,storeId)=>api.stockMovements(s,storeId,itemId,stockId,before)),
  reservations:(itemId,stockId,before)=>readOlderStock(itemId,(api,s,storeId)=>api.stockReservations(s,storeId,itemId,stockId,before)),
 };
 function attemptSlot(stockId:string){
  const scope=client&&session?client.context(session):undefined;
  if(!scope)return null;
  if(isWeb)return stockTransferSlot(scope,stockId,webStockTransferStorage);
  if(!nativeApi||!nativeIdentity)return null;
  return stockTransferSlot(scope,stockId,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
 }
 const stockLocations:StockLocationActions={
  recovery:(itemId,stockId)=>{
   const slot=attemptSlot(stockId);
   if(!slot)return 'unverified';
   const pending=slot.read();
   if(pending==='unavailable')return 'unavailable';
   if(!pending)return null;
   return pending.storeId===selected?.id&&pending.itemId===itemId?pending.input:'different-offer';
  },
  read:async itemId=>{
   if(!client||!session||!selected||logoutPending||stockDetail?.storeId!==selected.id||stockDetail.itemId!==itemId)throw new ServiceError(403);
   return client.stockLocations(session,selected.id,itemId);
  },
  transfer:async(itemId,stockId,input)=>{
   if(!client||!session||!selected||busy||logoutPending||stockDetail?.storeId!==selected.id||stockDetail.itemId!==itemId)throw new ServiceError(403);
   const storeId=selected.id;
   if(typeof stockDetail.result!=='object'||stockDetail.result.stockId!==stockId)throw new ServiceError(403);
   const slot=attemptSlot(stockId);
   if(!slot)throw new ServiceError(403);
   const previous=slot.read();
   if(previous==='unavailable')throw new StockTransferStorageError();
   if(previous&&(previous.storeId!==storeId||previous.itemId!==itemId||
     previous.input.requestId!==input.requestId||previous.input.branchId!==input.branchId||
     previous.input.direction!==input.direction||previous.input.quantity!==input.quantity||
     previous.input.revision!==input.revision))throw new ServiceError(403);
   if(!previous&&!slot.write({storeId,itemId,input}))throw new StockTransferStorageError();
   const finish=()=>slot.remove(input.requestId);
   setBusy(true);setError('');
   try{
    const result=await client.transferStock(session,storeId,itemId,stockId,input);
    finish();
    const [offers,snapshot]=await Promise.allSettled([client.items(session,storeId),client.stockDetail(session,storeId,itemId)]);
    if(offers.status==='fulfilled')setItems(offers.value);
    else setError('سُجّل النقل؛ حدّث المتجر قبل تعديل كميات الكتالوج.');
    if(snapshot.status==='fulfilled')setStockDetail({storeId,itemId,result:snapshot.value});
    return result;
   }catch(e){
    if(e instanceof ServiceError&&[400,409].includes(e.status))finish();
    throw e;
   }finally{setBusy(false)}
  },
 };
 function resetOrders(){setOrders(null);setOrderFilter('all');setOrderLookup(null);setOrderCutoffs([]);setMoreOrders(false)}
 async function fetchOrderPage(api:ReturnType<typeof merchantClient>,s:Session,storeId:number,filter:OrderPageFilter,cutoffs:number[],lookup:number|null){
  if(lookup===null)return api.storeOrderPage(s,storeId,filter,cutoffs.at(-1));
  const order=await api.storeOrderByID(s,storeId,lookup);
  return {items:order?[order]:[],more:false};
 }
 async function readOrderPage(api:ReturnType<typeof merchantClient>,s:Session,storeId:number,filter=orderFilter,cutoffs=orderCutoffs,lookup=orderLookup){
  const page=await fetchOrderPage(api,s,storeId,filter,cutoffs,lookup);
  setOrders(page.items);setMoreOrders(page.more);
  return page.items;
 }
 async function readOrderBoard(api:ReturnType<typeof merchantClient>,s:Session,storeId:number,filter=orderFilter,cutoffs=orderCutoffs,lookup=orderLookup){
  const [page,methods]=await Promise.all([fetchOrderPage(api,s,storeId,filter,cutoffs,lookup),api.storeAvailability(s,storeId)]);
  setAvailability(methods);setOrders(page.items);setMoreOrders(page.more);
  return page.items;
 }
 async function refreshOrders(filter=orderFilter,cutoffs=orderCutoffs,includeMethods=true,lookup=orderLookup){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);setError('');setNotice('');setStockDetail(null);
  setOrderFilter(filter);setOrderCutoffs(cutoffs);setOrderLookup(lookup);setOrders('unavailable');setMoreOrders(false);
  try{
   if(includeMethods)await readOrderBoard(client,session,selected.id,filter,cutoffs,lookup);
   else await readOrderPage(client,session,selected.id,filter,cutoffs,lookup);
  }catch(e){
   if(e instanceof ServiceError&&[401,403,404].includes(e.status))setError(explain(e));
  }finally{setBusy(false)}
 }
 // A resolved item can leave the filtered page. Only an exact owned
 // order read can establish the outcome of a command whose reply was lost.
 async function recoverReviewOrder(api:ReturnType<typeof merchantClient>,s:Session,storeId:number,orderId:number){
  if(orderLookup===orderId)return (await readOrderPage(api,s,storeId))[0];
  const [order]=await Promise.allSettled([api.storeOrderByID(s,storeId,orderId),readOrderPage(api,s,storeId)]);
  if(order.status==='rejected')throw order.reason;
  return order.value??undefined;
 }
 async function refreshFollowUp(api:ReturnType<typeof merchantClient>,s:Session,storeId:number){
  if(orderLookup!==null||orderFilter!=='follow_up')return;
  try{await readOrderPage(api,s,storeId)}catch{setOrders('unavailable')}
 }
 async function acknowledgeReview(orderId:number){
  if(!client||!session||!selected||busy||logoutPending)return;
  const storeId=selected.id;
  setBusy(true);setError('');setNotice('');
  try{
   const review=await client.acknowledgeAfterDeliveryReview(session,storeId,orderId);
   setOrders(rows=>Array.isArray(rows)?rows.map(row=>row.id===orderId?{...row,afterDeliveryReview:review}:row):rows);
   setNotice('أكّدت استلام البلاغ دون تغيير الطلب أو الدفع.');
   await refreshFollowUp(client,session,storeId);
  }catch{
   setOrders('unavailable');
   try{
    const current=await recoverReviewOrder(client,session,storeId,orderId);
    if(current?.afterDeliveryReview?.acknowledgedAt)setNotice('تم التحقق من استلام البلاغ.');
    else setError('تعذّر تأكيد استلام البلاغ. راجع الطلب قبل المحاولة مجددًا.');
   }catch{setError('تعذّر التحقق من البلاغ. حدّث الطلبات قبل المحاولة مجددًا.')}
  }finally{setBusy(false)}
 }
 async function recordReturn(orderId:number,itemId:number,input:ReturnInspectionInput){
  if(!client||!session||!selected||busy||logoutPending)return;
  const storeId=selected.id;
  setBusy(true);setError('');setNotice('');
  try{
   const saved=await client.recordReturnInspection(session,storeId,orderId,itemId,input);
   setOrders(rows=>Array.isArray(rows)?rows.map(row=>row.id===orderId?{...row,
    returnedItems:[...(row.returnedItems??[]).filter(item=>item.itemId!==itemId),saved]}:row):rows);
   setNotice(input.action==='receive'?'تم تسجيل استلام المرتجع.':'تم تسجيل نتيجة الفحص.');
   await refreshFollowUp(client,session,storeId);
  }catch{
   setOrders('unavailable');
   try{
    const current=await recoverReviewOrder(client,session,storeId,orderId);
    const row=current?.returnedItems?.find(item=>item.itemId===itemId);
    if(row&&(input.action==='receive'?row.quantity===input.quantity:row.condition===input.condition))setNotice('تم التحقق من السجل بعد إعادة القراءة.');
    else setError('تعذّر تأكيد الإجراء. راجع حالة المرتجع قبل المحاولة مجددًا.');
   }catch{setError('تعذّر التحقق من سجل المرتجع. حدّث الطلبات قبل المحاولة.')}
  }finally{setBusy(false)}
 }
 async function readOrderStock(api:ReturnType<typeof merchantClient>,s:Session,storeId:number){
  try{setItems(await api.items(s,storeId))}
  catch{setItems(null)}
 }
 async function refreshOrderStock(){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);
  try{await readOrderStock(client,session,selected.id)}
  finally{setBusy(false)}
 }
 async function transitionStoreOrder(orderId:number,input:OrderTransitionInput){
  if(!client||!session||!selected||busy||logoutPending)return;
  const storeId=selected.id;
  setBusy(true);setError('');setNotice('');setStockDetail(null);
  try{
   const saved=await client.transitionStoreOrder(session,storeId,orderId,input);
   setOrders(rows=>Array.isArray(rows)?rows.flatMap(r=>r.id!==saved.id?[r]:
    orderLookup===null&&orderFilter==='active'&&['completed','cancelled','rejected'].includes(saved.status)?[]:[saved]):rows);
   if(orderLookup===null&&orderFilter==='active'&&['completed','cancelled','rejected'].includes(saved.status)){
    try{await readOrderPage(client,session,storeId)}catch{setOrders('unavailable')}
   }
   setNotice('تم تحديث حالة الطلب.');
  }catch(e){
   setOrders('unavailable');
   try{
    // A rejected or lost reply may leave an obsolete revision on screen.
    // Only read the current Store board; never repeat the write.
    const rows=await readOrderBoard(client,session,storeId);
    if(input.action==='reoffer'&&rows.some(row=>row.id===orderId&&row.deliveryStatus==='offered')){
     setNotice('المهمة معروضة مجددًا. بانتظار قبول كابتن.');
    }else{
     setError(e instanceof ServiceError&&e.status===409?
      'تغيّرت حالة الطلب. راجع الحالة المحدّثة.':
      'لم يتأكد الرد على الإجراء. راجع حالة الطلب المحدّثة قبل تكراره.');
    }
   }catch(readError){
    if(readError instanceof ServiceError&&[401,403,404].includes(readError.status))setError(explain(readError));
    else setError('لم يتأكد الرد على الإجراء. حدّث الطلبات للتحقق قبل تكراره.');
   }
  }finally{
   // A rejected order can release stock even when its response was lost.
   // Never retry the write or leave a previous quantity editable on read failure.
   if(input.action==='reject')await readOrderStock(client,session,storeId);
   setBusy(false);
  }
 }
 async function createCatalogItem(input:CreateCatalogItemInput):Promise<'confirmed'|'rejected'|'unknown'>{
  if(!client||!session||!selected||busy||logoutPending)return 'unknown';
  const scope=client.context(session);
  if(!scope){setError('لم يتم تأكيد سياق الحساب. حدّث المتاجر.');return 'unknown'}
  if(!beginCatalogue({kind:'private',scope,storeId:selected.id,input}))return 'unknown';
  setBusy(true);setError('');setNotice('');setStockDetail(null);
  try{
   const created=await client.createItem(session,selected.id,input);
   rememberCatalogue(null);
   setItems(rows=>reconcileCreatedItem(rows,created));
   setNotice('تمت إضافة المنتج.');
   return 'confirmed';
  }catch(e){
   if(e instanceof ServiceError&&e.status===400){rememberCatalogue(null);setError('تحقق من بيانات المنتج.');return 'rejected'}
   if(e instanceof ServiceError&&e.status===409){
    setError('تعارض في الطلب. قد تكون نتيجة المحاولة السابقة موجودة؛ تحقّق من القائمة قبل إنشاء طلب آخر.');
    try{setItems(await client.items(session,selected.id))}catch{}
    return 'unknown';
   }
   setError(explain(e));return 'unknown';
  }finally{setBusy(false)}
 }
 async function createSharedOffer(itemId:number,input:CreateSharedOfferInput):Promise<'confirmed'|'rejected'|'unknown'>{
  if(!client||!session||!selected||busy||logoutPending)return 'unknown';
  const scope=client.context(session);
  if(!scope){setError('لم يتم تأكيد سياق الحساب. حدّث المتاجر.');return 'unknown'}
  if(!beginCatalogue({kind:'shared',scope,storeId:selected.id,sourceItemId:itemId,input}))return 'unknown';
  setBusy(true);setError('');setNotice('');setStockDetail(null);
  try{
   await client.createSharedOffer(session,selected.id,itemId,input);
   // The immutable receipt confirms the command even if list refresh fails.
   rememberCatalogue(null);
   setNotice('تم إنشاء العرض المشترك دون إضافة مخزون.');
   try{setItems(await client.items(session,selected.id))}
   catch(e){
    if(e instanceof ServiceError&&[401,403,404].includes(e.status))setError(explain(e));
    else setError('تم إنشاء العرض، لكن تعذر تحديث الكتالوج. حدّث المتجر.');
   }
   return 'confirmed';
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    rememberCatalogue(null);
    setError(e.status===409?'تغيّر الصنف أو تعارض الطلب. حدّث المتجر قبل إنشاء عرض جديد.':'تحقق من سعر العرض.');
    if(e.status===409)try{setItems(await client.items(session,selected.id))}catch{}
    return 'rejected';
   }
   if(e instanceof ServiceError&&[401,403,404].includes(e.status)){setError(explain(e));return 'unknown'}
   setError('تعذر تأكيد إنشاء العرض. أعد تأكيد الطلب نفسه.');
   return 'unknown';
  }finally{setBusy(false)}
 }
 async function updateCatalogItem(itemId:number,input:UpdateCatalogItemInput):Promise<OfferUpdateOutcome>{
  if(!client||!session||!selected||busy||logoutPending||!client.context(session))return 'unknown';
  setBusy(true);setError('');setNotice('');setStockDetail(null);
  try{
   await client.updateItem(session,selected.id,itemId,input);
   setNotice('تم تحديث المنتج.');
   try{setItems(await client.items(session,selected.id))}
   catch(e){
    if(e instanceof ServiceError&&[401,403,404].includes(e.status))clearData();
    else setItems(null);
    setError('تم تأكيد الحفظ، لكن تعذر تحديث الكتالوج. حدّث المتجر لقراءة النسخة الحالية.');
   }
   return 'confirmed';
  }catch(e){
   if(e instanceof ServiceError&&[401,403,404].includes(e.status)){
    clearData();setError(explain(e));return 'unknown';
   }
   if(e instanceof ServiceError&&e.status===400){setError('تحقق من بيانات المنتج.');return 'rejected'}
   if(e instanceof ServiceError&&e.status===409){
    setError('لم يُقبل التعديل. راجع النسخة الحالية وشروط المخزون.');
    try{setItems(await client.items(session,selected.id))}
    catch(readError){if(readError instanceof ServiceError&&[401,403,404].includes(readError.status))clearData()}
    return 'conflict';
   }
   setError('تعذر تأكيد نتيجة الحفظ. أعد تأكيد التعديل نفسه أو اقرأ الحالة الحالية.');
   return 'unknown';
  }finally{setBusy(false)}
 }
 async function saveProfile(input:DraftProfile){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);setError('');setNotice('');
  try{
   const saved=await client.saveProfile(session,selected.id,profile?.stage==='submitted'?input:{...input,name:input.name.trim(),
    activity:input.activity.trim(),city:input.city.trim(),address:input.address.trim()});
   rememberEdit(null);setProfile(saved);
   setSelected({...selected,name:saved.name});
   setStores(rows=>rows.map(row=>row.id===selected.id?{...row,name:saved.name}:row));
   setQuery('');
   setNotice(saved.stage==='submitted'?'تم إرسال المسودة للمراجعة.':'تم حفظ المسودة.');
  }catch(e){
   if(e instanceof ServiceError&&e.status===409){
    clearData();setError('تغيّرت المسودة. حدّث قائمة المتاجر وافتح النسخة الحالية.');
   }else if(e instanceof ServiceError&&e.status===400)setError('تحقق من بيانات المسودة.');
   else setError(explain(e));
  }finally{setBusy(false)}
 }
 async function saveAvailability(input:SetStoreAvailabilityInput){
  if(!client||!session||!selected||busy||logoutPending||
     (input.serviceAreaIds!==undefined&&activeServiceAreas===null))return;
  setBusy(true);setError('');setNotice('');
  const wasAccepting=availability?.acceptingOrders;
  try{
   const saved=await client.setStoreAvailability(session,selected.id,input);
   setAvailability(saved);
   setNotice(input.serviceAreaIds!==undefined?'تم حفظ مناطق التوصيل المخدومة.':input.closedDates!==undefined?'تم حفظ تواريخ الإغلاق الاستثنائية.':input.scheduleEnabled!==undefined?'تم حفظ ساعات العمل الأسبوعية.':
    saved.acceptingOrders!==wasAccepting?(saved.acceptingOrders?'تم فتح استقبال الطلبات.':'تم إيقاف استقبال الطلبات مؤقتًا.'):'تم تحديث طرق الخدمة المتاحة.');
  }catch(e){
   if(e instanceof ServiceError&&e.status===409){
    setError('تغيّرت حالة استقبال الطلبات أو مناطق الخدمة المتاحة. نعرض النسخة الحالية.');
    try{setAvailability(await client.storeAvailability(session,selected.id))}catch{}
    await loadActiveServiceAreas(client);
   }else if(e instanceof ServiceError&&e.status===400){
    setError('تحقق من سبب الإيقاف المؤقت وطرق الخدمة.');
   }else{
    setError(explain(e));
   }
  }finally{setBusy(false)}
 }
 const canCreate=!!(session&&client?.context(session)&&account?.merchantState==='active')&&(!unresolved||!!pending);
 async function createDraft(){
  if(!client||!session||busy||logoutPending||!canCreate)return;
  setBusy(true);setError('');clearData();setQuery('');
  try{
   const draft=pending??{name:draftName.trim(),requestId:merchantRequestId()};
   setPending(draft);
   const saved=await client.createDraft(session,draft);
   setPending(null);setDraftName('');
   const current=await client.list(session);
   setStores(current);
   const store=current.find(row=>row.id===saved.id);
   if(store){setProfile(await client.profile(session,saved.id));setAvailability(await client.storeAvailability(session,saved.id));await loadActiveServiceAreas(client);setItems(await client.items(session,saved.id));try{await readOrderPage(client,session,saved.id,'all',[],null)}catch{setOrders('unavailable')}setCaptains(await client.storeCaptains(session,saved.id));setSelected(store)}
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,409].includes(e.status)){
    setPending(null);
    setError(e.status===400?'تحقق من اسم المتجر.':e.status===409?'تعذر تكرار الطلب. حدّث القائمة للتحقق من المتاجر.':explain(e));
   }else setError('تعذر تأكيد النتيجة. حدّث القائمة قبل إنشاء مسودة أخرى.');
  }finally{setBusy(false)}
 }
 async function logout(){
  if(!client||!session||busy)return;setBusy(true);setError('');clearData();setQuery('');setLogoutPending(true);setPending(null);rememberCatalogue(null);setAccount(undefined);setWallets([]);
  storedSession.remember(null);
  try{await client.logout(session);clearSession()}
  catch{setError('تعذر تأكيد إبطال الجلسة. أعد محاولة تسجيل الخروج.')}
  finally{setBusy(false)}
 }
 return <Stack flex={1} background="canvas" direction="rtl">
 <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{flexGrow:1,justifyContent:session?'flex-start':'center'}}>
 <Stack width="100%" maxWidth={session?layout.workspace.maxContent:layout.workspace.splitAuthWidth} alignSelf="center" padding={wide?'xxl':'lg'} gap="xl"
  flexDirection={wide&&!session?'row':'column'} alignItems={wide&&!session?'center':'stretch'}>
 <Stack gap="sm" {...(wide&&!session?{flex:1}:{})}>
  <Title align="right">بثواني للأعمال</Title>
  <Body align="right">{session?'إدارة المتاجر المصرح بها':'سجّل الدخول لعرض متاجرك وإنشاء مسودة متجر جديد.'}</Body>
 </Stack>
 <Stack gap="lg" padding={wide?'xl':'lg'} borderWidth={1} borderColor="border" radius="card"
  {...(wide&&!session?{flex:1}:{})}>
  {!client?<Body align="right">عناوين الخدمات غير مضبوطة أو غير آمنة.</Body>:
   restoreState==='checking'?<Body align="right">جارٍ التحقق من الجلسة.</Body>:
   restoreState==='unavailable'?<Stack gap="md">
    <Body align="right" accessibilityRole="alert">تعذر التحقق من الجلسة. لم يتم تأكيد انتهاء تسجيل الدخول.</Body>
    <Button disabled={busy} onPress={()=>{setBusy(true);setRestoreState('checking');setRestoreAttempt(n=>n+1)}}>إعادة التحقق من الجلسة</Button>
   </Stack>:
   !session?<MerchantSignIn identifier={identifier} password={password} setIdentifier={setIdentifier}
    setPassword={setPassword} isWeb={isWeb} busy={busy} onSignIn={signIn}/>:<Stack gap="lg">
    <Stack flexDirection="row" gap="sm">
     {!logoutPending?<Button flex={1} disabled={busy} onPress={refresh}>تحديث المتاجر</Button>:null}
     <Button disabled={busy} onPress={logout}>تسجيل الخروج</Button>
    </Stack>
    {!logoutPending?(
     // biome-ignore lint/a11y/useValidAriaRole: EnrollmentPanel role is an enrollment domain prop, not an ARIA role
     <EnrollmentPanel account={account} role="merchant" busy={busy} onEnroll={enroll}/>
    ):null}
    {!logoutPending&&wallets.length>0?<Body align="right">رصيد التاجر: {wallets.map(w=>`${w.balanceMinor} ${w.currency}`).join(' · ')}</Body>:null}
    {!logoutPending&&account?<Stack gap="xl" flexDirection={wide?'row':'column'}>
    <Stack gap="md" {...(wide?{flex:1}:{})}>
    {selected?<Stack gap="sm">
     <Body align="right">معرف المتجر: {selected.id}</Body>
     {profile?<DraftEditor profile={profile} busy={busy} change={next=>{
      const scope=client?.context(session);
      if(scope)rememberEdit({scope,id:selected.id,profile:next});
      setProfile(next);setNotice('');
     }} save={saveProfile}/>:
      <><SectionTitle align="right">{selected.name}</SectionTitle><Body align="right">لا توجد مسودة قابلة للتعديل لهذا الحساب.</Body></>}
     {notice?<Body align="right" accessibilityRole="alert">{notice}</Body>:null}
     {availability?<AvailabilityPanel key={`availability-${selected.id}-${availability.revision}`} availability={availability} activeServiceAreas={activeServiceAreas} busy={busy} onRetryAreas={reloadActiveServiceAreas} onSave={saveAvailability}/>:null}
     {availability?<BranchesPanel key={selected.id} busy={busy} areas={activeServiceAreas} onRead={readBranches} onSave={saveBranch} onReloadAreas={reloadActiveServiceAreas}/>:null}
     {items?<CatalogPanel key={"catalogue-"+selected.id} items={items} busy={busy} pending={visibleCatalogAttempt(catalogueAttempt,client?.context(session),selected.id)} creationBlocked={!client?.context(session)||!!catalogueAttempt&&!visibleCatalogAttempt(catalogueAttempt,client?.context(session),selected.id)} onCreateShared={createSharedOffer} detail={stockDetail?.storeId===selected.id?stockDetail:null} onStock={loadStock} onCloseStock={()=>setStockDetail(null)} stockHistory={stockHistory} stockLocations={stockLocations} onCreate={createCatalogItem} onUpdate={updateCatalogItem}/>:null}
     {!items&&orders?<Stack gap="sm">
      <Body align="right" role="alert" color="warning">تعذّر تحديث المنتجات والمخزون. أعد المحاولة قبل تعديل الكميات.</Body>
      <Button disabled={busy} onPress={refreshOrderStock}>تحديث المنتجات والمخزون</Button>
     </Stack>:null}
     {orders?<OrdersPanel key={`${selected.id}:${orderFilter}:${orderCutoffs.at(-1)??''}`} orders={orders==='unavailable'?null:orders}
      filter={orderFilter} onFilter={filter=>refreshOrders(filter,[],false,null)}
      lookup={orderLookup} onLookup={id=>refreshOrders(orderFilter,orderCutoffs,false,id)}
      onCloseLookup={()=>refreshOrders(orderFilter,orderCutoffs,false,null)}
      onNewer={orderLookup===null&&orderCutoffs.length?()=>refreshOrders(orderFilter,orderCutoffs.slice(0,-1),false):undefined}
      onOlder={orderLookup===null&&moreOrders&&Array.isArray(orders)&&orders.length?()=>{const last=orders.at(-1)?.id;if(last!==undefined)void refreshOrders(orderFilter,[...orderCutoffs,last],false)}:undefined}
      pickupEnabled={availability?.pickupEnabled} busy={busy} onRefresh={refreshOrders} onTransition={transitionStoreOrder} onAcknowledgeReview={acknowledgeReview} onRecordReturn={recordReturn}/>:null}
     {profile?<AgreementPanel key={"agreement-"+selected.id} versions={agreements?.storeId===selected.id?agreements.versions:null} busy={busy} onLoad={loadAgreements} onConsent={consentAgreement}/>:null}
     {captains?<CaptainsPanel captains={captains} busy={busy} onSetCaptain={setStoreCaptain}/>:null}
     <Button disabled={busy} onPress={clearSelection}>العودة إلى المتاجر</Button>
    </Stack>:<>
    {account.merchantState==='active'&&supportsMerchantRequestId()?<Stack gap="sm">
     <Body align="right">مسودة متجر جديد غير منشور</Body>
     <Field align="right" aria-label="اسم المتجر الجديد" value={draftName} onChangeText={setDraftName} maxLength={100} disabled={busy||!!pending} placeholder="اسم المتجر"/>
     <Button disabled={busy||!canCreate||!draftName.trim()} onPress={createDraft}>{pending?'إعادة تأكيد الطلب نفسه':'إنشاء مسودة'}</Button>
    </Stack>:account.merchantState==='active'?<Body align="right">إنشاء المسودات غير متاح على هذا الجهاز.</Body>:null}
    </>}
    </Stack>
    <StoreList stores={stores} query={query} wide={wide} busy={busy} error={error}
     onQueryChange={value=>{setQuery(value);clearSelection()}}
     onClearQuery={()=>{setQuery('');clearSelection()}} onSelect={detail}/>
    </Stack>:null}
   </Stack>}
   {busy?<Loading aria-label="جارٍ التحميل"/>:null}
   {error?<Body accessibilityRole="alert" align="right">{error}</Body>:null}
 </Stack>
 </Stack>
 </ScrollView>
 </Stack>
}
