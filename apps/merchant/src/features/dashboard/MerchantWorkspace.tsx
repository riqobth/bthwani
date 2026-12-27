import { StoreAgreementReadiness } from '../agreements/StoreAgreementReadiness';
import { useStoreOrderSummary } from './useStoreOrderSummary';
import { PwaInstall } from '@bthwani/ui-expo/pwa';
import { MerchantAccountModals } from './MerchantAccountModals';
import { WalletChangePanel } from '@bthwani/ui-expo/wallet-change';
import { MerchantHeader } from './MerchantHeader';
import { MerchantOverview } from './MerchantOverview';
import type { StoreSettingsSection } from './StoreSettingsNavigation';
import { useDesignAppearance } from '@bthwani/ui-expo/theme';
import { WorkspaceNavigation, StoreChooserNavigation, workspaceSections, type WorkspaceSection } from './WorkspaceNavigation';
import { productClient as merchantClient, ServiceError, validStoreAvailabilityInput, matchesStoreAvailabilityInput, type ActiveServiceArea, type CatalogItem, type DraftProfile, type MerchantAgreementVersion, type Session, type SetStoreAvailabilityInput, type Store, type StoreAvailability, type StoreBranchInput, type StoreCaptain, type StoreDraft, type WalletBalance } from '@bthwani/api-client';
import { layout } from '@bthwani/design-tokens';
import { Banner, Body, Button, Field, Loading, SectionTitle, Stack, Title } from '@bthwani/ui-expo/components';
import { nativeDevelopmentSession } from '@bthwani/ui-expo/dev-session';
import { EnrollmentPanel, performEnrollment, readAccount, type AccountState, type EnrollmentAction } from '@bthwani/ui-expo/enrollment';
import { PushDeviceRegistration, unlinkPushDevice } from '@bthwani/ui-expo/push-devices';
import { ForegroundAlertMonitor } from '@bthwani/ui-expo/foreground-alerts';
import { OrderNotifications, clearOrderConversationDrafts } from '@bthwani/ui-expo/order-conversation';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { router, useGlobalSearchParams, usePathname } from 'expo-router';
import { AppState, Platform, ScrollView, View, useWindowDimensions } from 'react-native';
import { FinancePanel } from '../agreements/FinancePanel';
import { MerchantPayoutPanel } from '../agreements/MerchantPayoutPanel';
import { MerchantSignIn } from '../auth/MerchantSignIn';
import { useMerchantSessionRestore } from '../auth/useMerchantSessionRestore';
import { CaptainsPanel } from '../captains/CaptainsPanel';
import { MarketingWorkspace } from '../promotions/MarketingWorkspace';
import { StoreStaffPanel } from '../staff/StoreStaffPanel';
import { CatalogPanel } from '../catalog/CatalogPanel';
import type { StockReviewFilter } from '../catalog/catalog-list';
import { canRestoreCatalogAttempt, sameCatalogAttempt, visibleCatalogAttempt, type CatalogAttempt } from '../catalog/catalog-attempt';
import { useMerchantCatalog } from '../catalog/useMerchantCatalog';
import type { StockInspection } from '../inventory/contracts';
import { OrdersPanel } from '../orders/OrdersPanel';
import { useMerchantOrders } from '../orders/useMerchantOrders';
import { merchantRequestId, supportsMerchantRequestId } from '../request-id';
import type { BranchSave } from '../stores/BranchesPanel';
import { readStoreWorkspace } from '../stores/read-store-workspace';
import { StoreList } from '../stores/StoreList';
import { StoreSettingsPanel } from '../stores/StoreSettingsPanel';
import { availabilityCommandSlot, retainCurrentAvailability } from '../stores/availability-command';
import { AvailabilityRecovery } from '../stores/AvailabilityRecovery';
const validWorkspaceSections=new Set<string>(workspaceSections.map(([id])=>id));
function SectionContent({active,children}:{active:boolean;children:React.ReactNode}){
 return <View style={{display:active?'flex':'none'}} accessibilityElementsHidden={!active}
  importantForAccessibility={active?'auto':'no-hide-descendants'}>{children}</View>;
}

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
 const {setPersonalAccent}=useDesignAppearance();
 const {width,height}=useWindowDimensions();
 const wide=width>=layout.workspace.breakpoint;
 const isWeb=Platform.OS==='web';
 const client=useMemo(()=>{
  try{
   if(isWeb)return typeof window==='undefined'?null:merchantClient(window.location.origin,window.location.origin,'browser');
   return nativeApi&&nativeIdentity?merchantClient(nativeApi,nativeIdentity,'native'):null;
  }catch(e){if(e instanceof ServiceError&&e.status===400)return null;throw e;}
 },[isWeb]);
 const [password,setPassword]=useState('');
 const [session,setSession]=useState<Session|null>(initial);
 const [personalOpen,setPersonalOpen]=useState(false);
 const [personalSaving,setPersonalSaving]=useState(false);
 useEffect(()=>{
  let live=true;setPersonalAccent(null);
  if(client&&session)void client.personalAppearance(session).then(v=>{if(live)setPersonalAccent(v.accent)},()=>{});
  return ()=>{live=false;setPersonalAccent(null)};
 },[client,session,setPersonalAccent]);
 const [stores,setStores]=useState<Store[]>([]);
 const [account,setAccount]=useState<AccountState>(undefined);
 const [selected,setSelected]=useState<Store|null>(null);
 const [profile,setProfile]=useState<DraftProfile|null>(null);
 const [availability,setAvailability]=useState<StoreAvailability|null>(null);
 const [availabilityVerified,setAvailabilityVerified]=useState(true);
 const availabilityScope=client&&session?client.context(session):undefined;
 const selectedId=selected?.id;
 const availabilitySlot=useMemo(()=>availabilityCommandSlot(availabilityScope,selectedId),[availabilityScope,selectedId]);
 const storedAvailability=useMemo(()=>availabilitySlot?.read()??null,[availabilitySlot]);
 const [availabilityCommand,setAvailabilityCommand]=useState<{
  slot:NonNullable<typeof availabilitySlot>;value:SetStoreAvailabilityInput|'unavailable'|null
 }>();
 const pendingAvailability=availabilityCommand?.slot===availabilitySlot?availabilityCommand.value:storedAvailability;
 const availabilityLock=useRef(false);
 const [workspaceIncomplete,setWorkspaceIncomplete]=useState(false);
 const [activeServiceAreas,setActiveServiceAreas]=useState<ActiveServiceArea[]|null>(null);
 const [items,setItems]=useState<CatalogItem[]|null>(null);
 const [stockDetail,setStockDetail]=useState<StockInspection|null>(null);
 const [captains,setCaptains]=useState<StoreCaptain[]|null>(null);
 const [wallets,setWallets]=useState<WalletBalance[]>([]);
 const [walletState,setWalletState]=useState<'ready'|'unavailable'>('unavailable');
 const [agreements,setAgreements]=useState<{storeId:number;versions:MerchantAgreementVersion[]}|null>(null);
 const agreementReads=useRef(0);
 const clearAgreementAccess=useCallback(()=>{agreementReads.current++;setAgreements(null)},[]);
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
    const workspace=await readStoreWorkspace(client,s,store.id);
    applyWorkspace(workspace,edit);
    setSection('store');
    setSettingsSection('details');
   }
  }
  if(!unresolved)return;
  if(client?.context(s)!==unresolved.scope){retain(null);return}
  setLocalPending(unresolved.draft);
  setDraftName(unresolved.draft.name);
 }
 const pathname=usePathname();
 const pathSection=pathname.split('/').filter(Boolean)[0];
 const {section:querySection}=useGlobalSearchParams<{section?:string}>();
 const rawSection=querySection??pathSection;
 const section:WorkspaceSection=rawSection&&validWorkspaceSections.has(rawSection)?(rawSection as WorkspaceSection):'overview';
 const rawSectionRef=useRef(rawSection);
 rawSectionRef.current=rawSection;
 const [catalogStockRequest,setCatalogStockRequest]=useState<{scope:string;storeId:number;itemId:number|StockReviewFilter}|null>(null);
 const clearCatalogAccess=useCallback(()=>{
  setItems(null);setStockDetail(null);setCatalogStockRequest(null);
 },[]);
 const setSection=useCallback((next:WorkspaceSection)=>{
  if(next!=='catalog')setCatalogStockRequest(null);
  if((next==='overview'&&rawSectionRef.current===undefined)||rawSectionRef.current===next)return;
  // Sections share one authenticated workspace. Update its search param without
  // replacing the route and losing the selected Store's current readback state.
  router.setParams({section:next==='overview'?undefined:next});
 },[]);
 const [settingsSection,setSettingsSection]=useState<StoreSettingsSection>('details');
 const [securityOpen,setSecurityOpen]=useState(false);
 const [walletScope,setWalletScope]=useState<{client:ReturnType<typeof merchantClient>;session:Session;scope:string;view:'wallet'|'payout'}>();
 const [pendingSwitch,setPendingSwitch]=useState<number|null>(null);
 const autoSelected=useRef<string|null>(null);
 const preferredStore=useRef<number|null>(null);
 const [query,setQuery]=useState('');
 const [busy,setBusy]=useState(isWeb);
 const [error,setError]=useState('');
 const [logoutPending,setLocalLogout]=useState(retryLogout);
 function setLogoutPending(value:boolean){
  if(!isWeb)markLogout(value);
  setLocalLogout(value);
 }
 const orderSummary=useStoreOrderSummary(client,session,selected?.id,!logoutPending);
 const {orders,applyOrderPage,orderFilter,orderLookup,orderCutoffs,moreOrders,resetOrders,refreshOrders,acknowledgeReview,recordReturn,transitionStoreOrder,dispatchCaptain}=useMerchantOrders({
  client,session,selected,busy,logoutPending,setBusy,setError,setNotice,
  setAvailability:value=>{setAvailability(value);setAvailabilityVerified(true)},
  invalidateAvailability:()=>{setAvailability(null);setAvailabilityVerified(false)},
  clearStockDetail:()=>setStockDetail(null),explain,readOrderStock,onOrderChanged:orderSummary.refresh
 });
 const {loadStock,stockHistory,stockLocations,stockCounts,stockReceiving,purchases,purchaseBatches,shipments,createSharedOffer,updateCatalogItem,refreshSharedCatalogue}=useMerchantCatalog({
  client,session,selected,busy,logoutPending,isWeb,nativeApi,nativeIdentity,setBusy,setError,setNotice,setItems,
  stockDetail,setStockDetail,beginCatalogue,rememberCatalogue,explain,clearData
 });
 const {restoreState,retryRestore}=useMerchantSessionRestore({client,isWeb,initial,retryLogout,setBusy,setError,setSession,setAccount,
  setWallets,setStores,setSelected,setQuery,setIdentifier,refresh,restoreWork,explain,retain,rememberEdit,rememberCatalogue});
 function clearSelection(preserveSection=false,preserveEdit=false){setWorkspaceIncomplete(false);setActiveServiceAreas(null);setCatalogStockRequest(null);if(!preserveSection)setSection('overview');if(!preserveEdit)rememberEdit(null);setSelected(null);setProfile(null);setAvailability(null);setAvailabilityVerified(true);setItems(null);setStockDetail(null);resetOrders();setCaptains(null);clearAgreementAccess();setNotice('')}
 function clearData(){setStores([]);clearSelection()}
 function clearSession(){autoSelected.current=null;preferredStore.current=null;setPersonalOpen(false);setPersonalSaving(false);setSecurityOpen(false);setWalletScope(undefined);rememberCatalogue(null);setAccount(undefined);setPending(null);setDraftName('');remember(null);setSession(null);setWallets([]);setWalletState('unavailable');clearData();setQuery('');setLogoutPending(false)}
 function explain(e:unknown){
  if(e instanceof ServiceError){
   if(e.status===401){clearSession();return 'انتهت الجلسة أو بيانات الدخول غير صحيحة.';}
   if(e.status===403){rememberCatalogue(null);clearData();setWallets([]);setWalletState('unavailable');setQuery('');return 'الحساب غير مخوّل لإدارة المتاجر.';}
   if(e.status===404){clearData();return 'المتجر غير متاح لهذا الحساب. حدّث القائمة.';}
   if(e.status===400)return 'تحقق من بيانات تسجيل الدخول ثم أعد المحاولة.';
  }
  return 'تعذر الاتصال بالخدمة. أعد المحاولة.';
 }
 async function loadAccount(s:Session){
  if(!client)return;
  setAccount(undefined);setWallets([]);setWalletState('unavailable');
  const profile=await readAccount(client,s);
  setAccount(profile);
  if(!profile)return;
  const rows=await client.list(s);setStores(rows);
  try{setWallets(await client.merchantWallets(s));setWalletState('ready')}catch{setWallets([]);setWalletState('unavailable')}
  await restoreWork(s,rows);
 }
 async function signIn(register=false){
  if(!client||busy)return;setBusy(true);setError('');clearData();setAccount(undefined);setWallets([]);setWalletState('unavailable');setQuery('');
  try{
   const s=await (register?client.register(identifier.trim(),password):client.login(identifier.trim(),password));
   if(s.mode==='native')remember(s);setIdentifier('');setSession(s);
   try{await loadAccount(s)}catch(e){setError(explain(e))}
  }catch(e){setError(register?'تعذر تأكيد إنشاء الحساب. جرّب تسجيل الدخول أولًا قبل إعادة التسجيل.':explain(e))}
  finally{setPassword('');setBusy(false)}
 }
 async function enroll(action:EnrollmentAction){
  if(!client||!session||busy||logoutPending)return;
  setBusy(true);setError('');setAccount(undefined);clearData();setWallets([]);setWalletState('unavailable');
  try{await performEnrollment(client,session,'merchant',action);await loadAccount(session)}
  catch(e){setError(explain(e))}
  finally{setBusy(false)}
 }
 async function refresh(){
  if(!client||!session||busy||logoutPending)return;autoSelected.current=null;setBusy(true);setError('');setStores([]);clearSelection(true,true);
  try{await loadAccount(session)}catch(e){setError(explain(e))}finally{setBusy(false)}
 }
 function applyWorkspace(workspace:Awaited<ReturnType<typeof readStoreWorkspace>>,savedEdit:Edit|null=null){
  const {store,profile:fresh,availability:settings,areas,items:catalogue,orders:page,captains:roster}=workspace;
  if(savedEdit&&fresh){
   if(fresh.stage==='draft'&&fresh.revision===savedEdit.profile.revision){
    setProfile(savedEdit.profile);
    setNotice('استعدنا تعديلاتك غير المحفوظة.');
   }else{
    rememberEdit(null);
    setProfile(fresh);
    setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
   }
  }else setProfile(fresh);
  setAvailability(settings);
  setAvailabilityVerified(settings!==null);
  setActiveServiceAreas(areas);
  setItems(catalogue);
  applyOrderPage(page);
  setCaptains(roster);
  setWorkspaceIncomplete([fresh,settings,areas,catalogue,page,roster].some(value=>value===null));
  preferredStore.current=store.id;
  setSelected(store);
 }
 async function detail(id:number,preserveSection=false){
  if(!client||!session||busy||logoutPending)return;
  const savedEdit=edit?.id===id&&edit.scope===client.context(session)?edit:null;
  setBusy(true);setError('');clearSelection(preserveSection,savedEdit!==null);
  try{applyWorkspace(await readStoreWorkspace(client,session,id),savedEdit)}
  catch(e){setError(explain(e))}
  finally{setBusy(false)}
 }
 // Select an authorized store once per session, and retain the user's choice on refresh.
 // biome-ignore lint/correctness/useExhaustiveDependencies: detail uses the current authenticated workspace
 useEffect(()=>{
  // Recover an uncertain creation before opening a Store from the refreshed list.
  if(!client||!session||!account||busy||selected||unresolved||pending||!stores.length)return;
  const scope=client.context(session)??null;
  if(!scope)return;
  if(autoSelected.current===scope)return;
  autoSelected.current=scope;
  const target=stores.find(store=>store.id===preferredStore.current)??stores[0];
  if(target)void detail(target.id,true);
 },[client,session,account,busy,selected,stores,unresolved,pending]);
 function switchStore(id:number){
  if(busy||id===selected?.id)return;
  if(edit&&selected&&edit.id===selected.id){setPendingSwitch(id);return;}
  performSwitch(id);
 }
 function performSwitch(id:number){
  setPendingSwitch(null);
  if(id===0){clearSelection();return;}
  preferredStore.current=id;
  void detail(id);
 }
 async function refreshWallets(){
  if(!client||!session||busy||logoutPending)return;
  setBusy(true);
  try{setWallets(await client.merchantWallets(session));setWalletState('ready')}
  catch{setWallets([]);setWalletState('unavailable')}
  finally{setBusy(false)}
 }
 async function loadAgreements(){
  if(!client||!session||!selected||busy||logoutPending)return;
  const read=++agreementReads.current;
  setBusy(true);setError('');setAgreements(null);
  try{
   const versions=await client.merchantAgreementVersions(session,selected.id);
   if(read===agreementReads.current)setAgreements({storeId:selected.id,versions});
  }
  catch(e){if(read===agreementReads.current)setError(explain(e))}
  finally{setBusy(false)}
 }
 async function consentAgreement(versionId:string){
  if(!client||!session||!selected||busy||logoutPending)return;
  const read=++agreementReads.current;
  setBusy(true);setError('');setNotice('');setAgreements(null);
  try{
   await client.consentMerchantAgreementVersion(session,selected.id,versionId);
   if(read!==agreementReads.current)return;
   const rows=await client.merchantAgreementVersions(session,selected.id);
   if(read!==agreementReads.current)return;
   if(!rows.some(v=>v.versionId===versionId&&v.consented))throw new ServiceError(503);
   setAgreements({storeId:selected.id,versions:rows});setNotice('تم تسجيل الموافقة التجريبية؛ تحقق من حالة المراجعة والتفعيل المعروضة.');
  }catch(e){
   if(read!==agreementReads.current)return;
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
 async function openCatalog(itemId:number|StockReviewFilter|null){
  if(!client||!session||!selected||busy||logoutPending)return false;
  const scope=client.context(session);
  if(!scope)return false;
  setBusy(true);setError('');
  try{
   const current=await client.items(session,selected.id);
   // Browser navigation may have moved away while the catalogue was loading.
   if(rawSectionRef.current&&rawSectionRef.current!=='overview')return false;
   setItems(current);setCatalogStockRequest(itemId===null?null:{scope,storeId:selected.id,itemId});setSection('catalog');
   return true;
  }catch(error){
   if(error instanceof ServiceError&&[401,403,404].includes(error.status))clearCatalogAccess();
   if(!rawSectionRef.current||rawSectionRef.current==='overview')setError('تعذر تحديث الكتالوج. أعد المحاولة قبل فتح المخزون.');
   return false;
  }
  finally{setBusy(false)}
 }
 async function refreshIntake(section:StoreSettingsSection){
  if(!client||!session||!selected||busy||logoutPending)return false;
  setBusy(true);setError('');
  try{
   const [profileResult,availabilityResult]=await Promise.allSettled([
    client.profile(session,selected.id),client.storeAvailability(session,selected.id)
   ]);
   const denied=[profileResult,availabilityResult].some(result=>result.status==='rejected'&&
    result.reason instanceof ServiceError&&[401,403,404].includes(result.reason.status));
   if(denied){setProfile(null);setAvailability(null);setAvailabilityVerified(false);clearCatalogAccess();
    setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');return false}
   if(profileResult.status==='fulfilled'){
    const savedProfile=profileResult.value;
    if(edit?.id===selected.id&&edit.scope===client.context(session)&&savedProfile.stage==='draft'&&edit.profile.revision===savedProfile.revision){
     setProfile(edit.profile);
    }else{
     if(edit?.id===selected.id&&edit.scope===client.context(session)){
      rememberEdit(null);setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
     }
     setProfile(savedProfile);
    }
   }else setProfile(null);
   if(availabilityResult.status==='fulfilled'){
    setAvailability(availabilityResult.value);setAvailabilityVerified(true);
   }else{setAvailability(null);setAvailabilityVerified(false)}
   if((section==='details'?profileResult:availabilityResult).status==='rejected'){
    setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');return false
   }
   return true;
  }catch(error){
   if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
    setProfile(null);setAvailability(null);clearCatalogAccess();
   }
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
   return false;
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
 function forgetAvailability(input:SetStoreAvailabilityInput){
  if(!availabilitySlot)return;
  availabilitySlot.remove(input.revision);
  setAvailabilityCommand({slot:availabilitySlot,value:availabilitySlot.read()});
 }
 function resolveAvailability(current:StoreAvailability,input:SetStoreAvailabilityInput,normal=false){
  setAvailability(current);setAvailabilityVerified(true);
  if(BigInt(current.revision)<=BigInt(input.revision))return false;
  forgetAvailability(input);
  if(!matchesStoreAvailabilityInput(input,current)){
   setError('تغيّرت إعدادات الاستقبال. نعرض النسخة الحالية لمراجعتها.');return true;
  }
  setError('');
  setNotice(!normal?'تم التحقق من الإعدادات الحالية المطابقة للتغيير.':
   input.platformCityId!==undefined||input.outsidePlatformHoursPolicy!==undefined?'تم حفظ مدينة المتجر وسياسة الإغلاق.':
   input.serviceAreaIds!==undefined?'تم حفظ مناطق التوصيل المخدومة.':
   input.closedDates!==undefined?'تم حفظ تواريخ الإغلاق الاستثنائية.':
   input.scheduleEnabled!==undefined?'تم حفظ ساعات العمل الأسبوعية.':
   current.acceptingOrders!==availability?.acceptingOrders?(current.acceptingOrders?'تم فتح استقبال الطلبات.':'تم إيقاف استقبال الطلبات مؤقتًا.'):'تم تحديث طرق الخدمة المتاحة.');
  return true;
 }
 function denyAvailabilityAccess(error:unknown){
  if(!(error instanceof ServiceError)||![401,403,404].includes(error.status))return false;
  // A denied Store read invalidates the cached workspace as well as settings.
  // The scoped command stays in its device slot for a later authorized read.
  if(error.status===401){clearSession();setError('انتهت الجلسة. سجّل الدخول مجددًا.');}
  else{
   clearData();
   setError('لم يعد الوصول إلى المتجر متاحًا. حدّث قائمة المتاجر للتحقق من صلاحيتك.');
  }
  return true;
 }
 async function readAvailability(){
  if(!client||!session||!selected)return null;
  try{return await client.storeAvailability(session,selected.id)}
  catch(error){
   setAvailabilityVerified(false);
   if(denyAvailabilityAccess(error))return null;
   setError('تعذّر التحقق من إعدادات الاستقبال. احتفظنا بالمحاولة للمراجعة.');return null;
  }
 }
 async function sendAvailability(input:SetStoreAvailabilityInput,initial:boolean,original=input,retaining=false){
  if(!client||!session||!selected)return;
  try{
   const saved=await client.setStoreAvailability(session,selected.id,input);
   if(retaining&&BigInt(saved.revision)>BigInt(original.revision)){
    setAvailability(saved);setAvailabilityVerified(true);forgetAvailability(original);setNotice('انتهت المحاولة. نعرض الإعدادات الحالية.');
   }else if(!resolveAvailability(saved,original,initial))setError('لم تتأكد نتيجة التغيير. تحقق من المحاولة.');
  }catch(error){
   // A response can fail after the write, and a previous send may still be
   // running. Only an advanced revision resolves the retained command.
   const current=await readAvailability();
   if(current&&!resolveAvailability(current,original))setError(error instanceof ServiceError&&[400,409].includes(error.status)?
    'رفض الخادم هذا الإرسال. راجع المحاولة واحتفظ بالإعدادات الحالية لإنهائها.':
    'لم تتأكد نتيجة التغيير. تحقق من المحاولة أو أعد إرسالها.');
  }
 }
 async function saveAvailability(input:SetStoreAvailabilityInput){
  if(!client||!session||!selected||!availabilityVerified||busy||logoutPending||availabilityLock.current||
     (input.serviceAreaIds!==undefined&&activeServiceAreas===null))return;
  if(!validStoreAvailabilityInput(input)){setError('تحقق من إعدادات الاستقبال.');return}
  if(!availabilitySlot||pendingAvailability||!availabilitySlot.write(input)){
   setError('تعذّر حفظ مرجع آمن للتغيير. لم يُرسل الطلب.');return;
  }
  setAvailabilityCommand({slot:availabilitySlot,value:input});
  availabilityLock.current=true;setBusy(true);setError('');setNotice('');
  try{await sendAvailability(input,true)}finally{availabilityLock.current=false;setBusy(false)}
 }
 async function recoverAvailability(action:'check'|'retry'|'retain'){
  if(!client||!session||!selected||!availabilitySlot||!pendingAvailability||pendingAvailability==='unavailable'||busy||logoutPending||availabilityLock.current)return;
  const input=pendingAvailability;
  availabilityLock.current=true;setBusy(true);setError('');setNotice('');
  try{
   const current=await readAvailability();
   if(!current||resolveAvailability(current,input))return;
   if(current.revision!==input.revision){setError('تعذّر التحقق من تسلسل الإعدادات. أعد المحاولة.');return}
   if(action==='check'){setNotice('ما زالت نتيجة التغيير غير محسومة. أعد إرسال التغيير نفسه أو احتفظ بالإعدادات الحالية.');return}
   // Advancing the same revision with the current settings fences a delayed
   // original command. The revision check allows only one write to commit.
   await sendAvailability(action==='retry'?input:retainCurrentAvailability(current),false,input,action==='retain');
  }finally{availabilityLock.current=false;setBusy(false)}
 }
 async function reloadAvailability(){
  if(!client||!session||!selected||busy||logoutPending)return;
  setBusy(true);setError('');
  try{setAvailability(await client.storeAvailability(session,selected.id));setAvailabilityVerified(true)}
  catch(error){
   setAvailabilityVerified(false);
   if(denyAvailabilityAccess(error))return;
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
  }finally{setBusy(false)}
 }
 const canCreate=!!(session&&client?.context(session)&&account?.merchantState==='active')&&(!unresolved||!!pending);
 async function createDraft(){
  if(!client||!session||busy||logoutPending||!canCreate)return;
  setBusy(true);setError('');clearData();setQuery('');
  let created=false;
  try{
   const draft=pending??{name:draftName.trim(),requestId:merchantRequestId()};
   setPending(draft);
   const saved=await client.createDraft(session,draft);
   created=true;
   preferredStore.current=saved.id;
   setPending(null);setDraftName('');
   const current=await client.list(session);
   setStores(current);
   if(!current.some(row=>row.id===saved.id))throw new ServiceError(404);
   applyWorkspace(await readStoreWorkspace(client,session,saved.id));
  }catch(e){
   if(created){
    if(e instanceof ServiceError&&[401,403,404].includes(e.status))explain(e);
    setError('تم إنشاء المسودة. حدّث قائمة المتاجر لفتحها.');
    return;
   }
   if(e instanceof ServiceError&&[400,401,403,409].includes(e.status)){
    setPending(null);
    setError(e.status===400?'تحقق من اسم المتجر.':e.status===409?'تعذر تكرار الطلب. حدّث القائمة للتحقق من المتاجر.':explain(e));
   }else setError('تعذر تأكيد النتيجة. حدّث القائمة قبل إنشاء مسودة أخرى.');
  }finally{setBusy(false)}
 }
 async function logout(){
  if(!client||!session||busy)return;setBusy(true);setError('');clearData();setQuery('');setLogoutPending(true);setPending(null);rememberCatalogue(null);setAccount(undefined);setWallets([]);setWalletState('unavailable');
  clearOrderConversationDrafts();
  storedSession.remember(null);
  try{await unlinkPushDevice(client,session,'merchant');await client.logout(session);clearSession()}
  catch{setError('تعذر تأكيد إبطال الجلسة. أعد محاولة تسجيل الخروج.')}
  finally{setBusy(false)}
 }
 async function openWallet(view:'wallet'|'payout'='wallet'){
  if(!client||!session||busy)return;
  try{
   let scope=client.context(session);
   if(!scope){await client.list(session);scope=client.context(session)}
   if(!scope)throw new Error('Merchant account scope unavailable');
   setWalletScope({client,session,scope,view});
  }catch(cause){setError(explain(cause))}
 }
 const header=session&&!logoutPending?<MerchantHeader wide={wide} stores={stores} selected={selected} busy={busy}
  onSelect={id=>{setWalletScope(undefined);switchStore(id)}} onManage={()=>{setWalletScope(undefined);switchStore(0)}} onSecurity={()=>setSecurityOpen(true)} onPersonalAppearance={()=>setPersonalOpen(true)}
  onWallet={account?.merchantState==='active'&&client?()=>void openWallet():undefined}
  onPayout={account?.merchantState==='active'&&client?()=>void openWallet('payout'):undefined}
  onRefresh={refresh} onLogout={logout}
  notifications={selected&&client?close=><OrderNotifications client={client} session={session} storeId={selected.id} busy={busy}
   onOpen={id=>{close();setSection('orders');void refreshOrders(orderFilter,[],false,id)}}/>:undefined}/>:null;
 const pendingOrderCount=orderSummary.summary?orderSummary.summary.pending+orderSummary.summary.accepted+orderSummary.summary.ready:0;
 return <Stack flex={1} background="canvas">
 {session&&client&&!logoutPending?<PushDeviceRegistration appRole="merchant" client={client} session={session}/>:null}
 {session&&client&&selected&&!logoutPending?<ForegroundAlertMonitor appRole="merchant" client={client} session={session} storeId={selected.id}/>:null}
 <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{flexGrow:1,justifyContent:session?'flex-start':'center'}}>
 <Stack width="100%" maxWidth={session?undefined:layout.workspace.splitAuthWidth} alignSelf="center"
  padding={session?(wide?'xl':'md'):(wide?'xxl':'lg')} gap={session?'lg':'xl'}>
 <PwaInstall label="تثبيت بثواني للتجار"/>
 {!session?<Stack gap="sm">
  <Title>بثواني للأعمال</Title>
  <Body>سجّل الدخول لعرض متاجرك وإنشاء مسودة متجر جديد.</Body>
 </Stack>:null}
 <Stack gap="lg" padding={session?'none':wide?'xl':'lg'} borderWidth={session?0:1} borderColor="border" radius={session?'none':'card'}>
  {!client?<Body>عناوين الخدمات غير مضبوطة أو غير آمنة.</Body>:
   restoreState==='checking'?<Body>جارٍ التحقق من الجلسة.</Body>:
   restoreState==='unavailable'?<Stack gap="md">
    <Body accessibilityRole="alert">تعذر التحقق من الجلسة. لم يتم تأكيد انتهاء تسجيل الدخول.</Body>
    <Button disabled={busy} onPress={retryRestore}>إعادة التحقق من الجلسة</Button>
   </Stack>:
   !session?<MerchantSignIn identifier={identifier} password={password} setIdentifier={setIdentifier}
    setPassword={setPassword} busy={busy} onSignIn={signIn}/>:<Stack gap="lg">

    {!logoutPending?(
     // biome-ignore lint/a11y/useValidAriaRole: EnrollmentPanel role is an enrollment domain prop, not an ARIA role
     <EnrollmentPanel account={account} role="merchant" busy={busy} onEnroll={enroll}/>
    ):null}
    {!logoutPending&&account?<Stack gap="lg">
     <Stack flexDirection={wide?'row':'column'} minHeight={wide?Math.max(480,height-40):undefined} gap="lg">
      {wide?(selected?<WorkspaceNavigation section={section} onChange={next=>{setWalletScope(undefined);setSection(next)}} wide disabled={busy} pendingOrderCount={pendingOrderCount}/>:<StoreChooserNavigation/>):null}
      <Stack {...(wide?{flex:1}:{})} gap="lg">
       {header}
       {account.merchantState==='active'&&client&&session&&walletScope?.client===client&&walletScope.session===session?<Stack gap="md">
        <Button variant="ghost" onPress={()=>setWalletScope(undefined)}>{walletScope.view==='wallet'?'إغلاق تغيير المحفظة':'إغلاق السحب'}</Button>
        {walletScope.view==='wallet'?<WalletChangePanel key={walletScope.scope} scope={walletScope.scope} walletOwner="merchant" client={client} session={session}/>:<MerchantPayoutPanel key={walletScope.scope} scope={walletScope.scope} client={client} session={session}/>}
       </Stack>:selected?<>
        {workspaceIncomplete?<Banner tone="warning">
         <Stack gap="sm">
          <Body>تعذّر تحديث بعض بيانات هذا المتجر.</Body>
          <Button disabled={busy} onPress={()=>void detail(selected.id,true)}>إعادة تحميل بيانات المتجر</Button>
         </Stack>
        </Banner>:null}
        {section==='overview'&&client&&session&&profile?.stage==='published'?<StoreAgreementReadiness
         client={client} session={session} storeId={selected.id} active onDenied={clearAgreementAccess}
         onOpen={()=>{setSection('finance');void loadAgreements()}}/>:null}
        {section==='overview'&&client&&session?<MerchantOverview client={client} session={session} storeId={selected.id} wide={wide} orders={orders} summary={orderSummary.summary} attentionRevision={orderSummary.revision} onRefreshSummary={orderSummary.refresh}
         onOpenCatalog={openCatalog} onCatalogDenied={clearCatalogAccess}
         onSettings={async next=>{
          const refreshed=await refreshIntake(next);
          if(refreshed&&(!rawSectionRef.current||rawSectionRef.current==='overview')){setSettingsSection(next);setSection('store');return true}
          return false;
         }}
         busy={busy} onOrders={()=>{setSection('orders');void refreshOrders('all',[],false,null)}}
         onActiveOrders={()=>{setSection('orders');void refreshOrders('active',[],false,null)}} onPendingOrders={()=>{setSection('orders');void refreshOrders('pending',[],false,null)}}
         onPastOrders={()=>{setSection('orders');void refreshOrders('past',[],false,null)}} onOrder={id=>{
          setSection('orders');void refreshOrders(orderFilter,[],false,id);
         }}/>:null}
        <SectionContent active={section==='store'}>
         <StoreSettingsPanel key={client&&session?`${client.context(session)??'unverified'}:${selected.id}`:`unavailable:${selected.id}`}
          client={client} session={session} store={selected} settingsSection={settingsSection}
          onChangeSection={setSettingsSection} profile={profile} availability={availability} activeServiceAreas={activeServiceAreas}
          availabilityVerified={!!availability&&availabilityVerified} availabilityBlocked={!!pendingAvailability||!availabilityVerified} availabilityRecovery={<AvailabilityRecovery
           pending={pendingAvailability} verified={!!availability&&availabilityVerified} busy={busy}
           onRecover={action=>void recoverAvailability(action)} onReload={()=>void reloadAvailability()}/>}
          busy={busy} onProfileChange={next=>{
           const scope=client?.context(session);
           if(scope)rememberEdit({scope,id:selected.id,profile:next});
           setProfile(next);setNotice('');
          }} onSaveProfile={saveProfile} onReloadAreas={reloadActiveServiceAreas} onSaveAvailability={saveAvailability}
          onReadBranches={readBranches} onSaveBranch={saveBranch}/>
        </SectionContent>
        <SectionContent active={section==='catalog'}>
         {items&&client&&session?<CatalogPanel key={"catalogue-"+selected.id} items={items} gtinAccess={{client,session,storeId:selected.id,active:section==='catalog'&&!logoutPending}} busy={busy} pending={visibleCatalogAttempt(catalogueAttempt,client?.context(session),selected.id)} creationBlocked={!client?.context(session)||!!catalogueAttempt&&!visibleCatalogAttempt(catalogueAttempt,client?.context(session),selected.id)} onCreateShared={createSharedOffer} onCatalogueChanged={refreshSharedCatalogue} detail={stockDetail?.storeId===selected.id?stockDetail:null} onStock={loadStock} active={section==='catalog'&&!logoutPending}
          stockRequest={catalogStockRequest?.scope===client.context(session)&&catalogStockRequest?.storeId===selected.id?catalogStockRequest.itemId:null}
          onStockRequestHandled={()=>setCatalogStockRequest(null)} onCloseStock={()=>setStockDetail(null)} stockHistory={stockHistory} stockLocations={stockLocations} stockCounts={stockCounts} stockReceiving={stockReceiving} purchases={purchases} purchaseBatches={purchaseBatches} shipments={shipments} onUpdate={updateCatalogItem}/>:<Stack gap="sm">
          <Body color="warning" role="alert">تعذّر تحديث المنتجات والمخزون.</Body>
          <Button disabled={busy} onPress={refreshOrderStock}>تحديث المنتجات والمخزون</Button>
         </Stack>}
        </SectionContent>
        <SectionContent active={section==='orders'}>
         <Stack gap="lg">
          {orders&&client&&session?<OrdersPanel client={client} session={session} storeId={selected.id} key={selected.id} orders={orders==='unavailable'?null:orders} attentionRevision={orderSummary.revision} attentionActive={section==='orders'&&!logoutPending}
           filter={orderFilter} onFilter={filter=>refreshOrders(filter,[],false,null)}
           lookup={orderLookup} onLookup={id=>refreshOrders(orderFilter,orderCutoffs,false,id)}
           onCloseLookup={()=>refreshOrders(orderFilter,orderCutoffs,false,null)}
           onNewer={orderLookup===null&&orderCutoffs.length?()=>refreshOrders(orderFilter,orderCutoffs.slice(0,-1),false):undefined}
           onOlder={orderLookup===null&&moreOrders&&Array.isArray(orders)&&orders.length?()=>{const last=orders.at(-1)?.id;if(last!==undefined)void refreshOrders(orderFilter,[...orderCutoffs,last],false)}:undefined}
           pickupEnabled={availabilityVerified?availability?.pickupEnabled:undefined} busy={busy} onRefresh={()=>{orderSummary.refresh();void refreshOrders()}} onDispatchCaptain={dispatchCaptain} onTransition={transitionStoreOrder} onAcknowledgeReview={acknowledgeReview} onRecordReturn={recordReturn}/>:null}
         </Stack>
        </SectionContent>
        <SectionContent active={section==='promotions'}>
         {client&&session?<MarketingWorkspace key={"marketing-"+selected.id} active={section==='promotions'&&!logoutPending} client={client} session={session} storeId={selected.id} storeName={selected.name} disabled={busy} onOpenStock={id=>{void openCatalog(id)}} onOpenOrders={()=>{setSection('orders');void refreshOrders('all',[],false,null)}}/>:null}
        </SectionContent>
        <SectionContent active={section==='finance'}>
         {client&&session&&profile?.stage==='published'?<StoreAgreementReadiness
          client={client} session={session} storeId={selected.id} active={section==='finance'} onDenied={clearAgreementAccess}/>:null}
         <FinancePanel key={"finance-"+selected.id} wallets={wallets} walletState={walletState} busy={busy} onWallets={refreshWallets}
          versions={agreements?.storeId===selected.id?agreements.versions:null} onLoad={loadAgreements} onConsent={consentAgreement}/>
        </SectionContent>
        <SectionContent active={section==='staff'}>
         {client&&session?<StoreStaffPanel key={"staff-"+selected.id} active={section==='staff'&&!logoutPending} client={client} session={session} storeId={selected.id} disabled={busy}/>:null}
        </SectionContent>
        <SectionContent active={section==='captains'}>
         {captains?<CaptainsPanel captains={captains} busy={busy} onSetCaptain={setStoreCaptain}/>:null}
        </SectionContent>
       </>:<>
      <StoreList stores={stores} query={query} wide={wide} busy={busy} error={error}
       onQueryChange={value=>{setQuery(value);clearSelection()}} onSelect={detail}/>
      {account.merchantState==='active'&&supportsMerchantRequestId()?<Stack gap="sm" maxWidth={wide?480:undefined}>
       <SectionTitle>متجر جديد</SectionTitle>
       <Field aria-label="اسم المتجر الجديد" value={pending?.name??draftName} onChangeText={setDraftName} maxLength={100} disabled={busy||!!pending} placeholder="اسم المتجر" returnKeyType="done" onSubmitEditing={()=>{if(!busy&&canCreate&&(pending||draftName.trim()))void createDraft()}}/>
       <Button variant="primary" disabled={busy||!canCreate||(!pending&&!draftName.trim())} onPress={createDraft}>{pending?'إعادة تأكيد الطلب نفسه':'إنشاء مسودة'}</Button>
      </Stack>:account.merchantState==='active'?<Body>إنشاء المسودات غير متاح على هذا الجهاز.</Body>:null}
       </>}
      </Stack>
     </Stack>
     {selected&&notice?<Banner tone="success">{notice}</Banner>:null}
    </Stack>:null}
    <MerchantAccountModals logoutPending={logoutPending} client={client} session={session}
     personalOpen={personalOpen} personalSaving={personalSaving} onClosePersonal={()=>setPersonalOpen(false)}
     onPersonalBusyChange={setPersonalSaving}
     securityOpen={securityOpen} onCloseSecurity={()=>setSecurityOpen(false)}
     pendingSwitch={pendingSwitch} onConfirmSwitch={performSwitch} onCancelSwitch={()=>setPendingSwitch(null)}/>
   </Stack>}
   {busy?<Loading aria-label="جارٍ التحميل"/>:null}
   {error?<Banner tone="warning">{error}</Banner>:null}
 </Stack>
 </Stack>
 </ScrollView>
 {selected&&!wide&&!logoutPending?<WorkspaceNavigation section={section} onChange={next=>{setWalletScope(undefined);setSection(next)}} wide={false} disabled={busy} pendingOrderCount={pendingOrderCount}/>:null}
 </Stack>
}
