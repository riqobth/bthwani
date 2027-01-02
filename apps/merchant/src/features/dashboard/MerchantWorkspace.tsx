import { PwaInstall } from '@bthwani/ui/pwa';
import { WalletChangePanel } from '@bthwani/ui/wallet-change';
import { DevicePrivacyGate, DevicePrivacyProvider } from '@bthwani/ui/device-privacy';
import { useDesignAppearance } from '@bthwani/ui/theme';
import { productClient as merchantClient, ServiceError, type ActiveServiceArea, type CatalogItem, type Session, type Store } from '@bthwani/api-client';
import { layout } from '@bthwani/design-system';
import { Banner, Body, Button, Field, Loading, Row, SectionTitle, Stack, Title } from '@bthwani/ui/components';
import { developmentLoginCredentials,nativeDevelopmentSession,useDevelopmentAutoLogin } from '@bthwani/ui/dev-session';
import { EnrollmentPanel, performEnrollment, readAccount, type AccountState, type EnrollmentAction } from '@bthwani/ui/enrollment';
import { PushDeviceRegistration, unlinkPushDevice } from '@bthwani/ui/push-devices';
import { ForegroundAlertMonitor } from '@bthwani/ui/foreground-alerts';
import { OrderNotifications, clearOrderConversationDrafts } from '@bthwani/ui/order-conversation';
import { ReservationNotifications } from '@bthwani/ui/reservation-notifications';
import {InquiryNotifications} from '@bthwani/ui/store-inquiry';
import { LotExpiryNotifications } from '../inventory/LotExpiryNotifications';
import { ReorderNotifications } from '@bthwani/ui/reorder-notifications';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { router, useGlobalSearchParams, usePathname } from 'expo-router';
import { AppState, Platform, ScrollView, useWindowDimensions } from 'react-native';
import { MerchantPayoutPanel } from '../agreements/MerchantPayoutPanel';
import { useMerchantFinance } from '../agreements/useMerchantFinance';
import { MerchantSignIn } from '../auth/MerchantSignIn';
import { useMerchantSessionRestore } from '../auth/useMerchantSessionRestore';
import type { CatalogStockRequest } from '../catalog/catalog-list';
import { useMerchantCatalog } from '../catalog/useMerchantCatalog';
import type { StockInspection } from '../inventory/contracts';
import { useMerchantOrders } from '../orders/useMerchantOrders';
import { supportsMerchantRequestId } from '../../commands/request-id';
import { readStoreWorkspace } from '../stores/read-store-workspace';
import { createStoreScopeFence } from '../stores/store-scope-fence';
import { StoreList } from '../stores/StoreList';
import { useStoreAvailability } from '../stores/availability/useStoreAvailability';
import { useStoreDraft, type DraftIntent } from '../stores/settings/useStoreDraft';
import { useStoreOperations, type ProfileEdit } from '../stores/useStoreOperations';
import { MerchantAccountModals } from './MerchantAccountModals';
import { MerchantHeader } from './MerchantHeader';
import {useMerchantNotifications} from './useMerchantNotifications';
import { StaffWorkspace } from '../staff/StaffWorkspace';
import {readWorkspaceAccess,type WorkspaceAccess} from '../staff/workspace-access';
import { StoreInvitationInbox } from '../staff/StoreInvitationInbox';
import { MerchantWorkspaceSections } from './MerchantWorkspaceSections';
import type { StoreSettingsSection } from './StoreSettingsNavigation';
import { useStoreOrderSummary } from './useStoreOrderSummary';
import { WorkspaceNavigation, StoreChooserNavigation, workspaceSections, type WorkspaceSection } from './WorkspaceNavigation';

const validWorkspaceSections = new Set<string>(workspaceSections.map(([id]) => id));
const storedSession = nativeDevelopmentSession('merchant');
const nativeApi = process.env.EXPO_PUBLIC_API_URL;
const nativeIdentity = process.env.EXPO_PUBLIC_IDENTITY_URL;
type ScreenProps = {
 edit: ProfileEdit | null;
 rememberEdit: (edit: ProfileEdit | null) => void;
 identifier: string;
 setIdentifier: (value: string) => void;
 initial: Session | null;
 remember: (session: Session | null) => void;
 unresolved: DraftIntent | null;
 retain: (intent: DraftIntent | null) => void;
 retryLogout: boolean;
 markLogout: (pending: boolean) => void;
};

export default function Merchant() {
 const [identifier, setIdentifier] = useState('');
 const [visible, setVisible] = useState(true);
 const [revision, setRevision] = useState(0);
 const generation = useRef(0);
 const [edit, setEdit] = useState<ProfileEdit | null>(null);
 const [intent, setIntent] = useState<DraftIntent | null>(null);
 const [retryLogout, setRetryLogout] = useState(false);
 const [nativeSession, setNativeSession] = useState<Session | null>(storedSession.read);
 useEffect(() => {
  const hide = () => {generation.current++; setVisible(false);};
  const resume = () => {setRevision(++generation.current); setVisible(true);};
  if (Platform.OS === 'web') {
   const changed = () => document.hidden ? hide() : resume();
   document.addEventListener('visibilitychange', changed);
   window.addEventListener('focus', resume);
   return () => {
    document.removeEventListener('visibilitychange', changed);
    window.removeEventListener('focus', resume);
   };
  }
  let suspended = false;
  const sub = AppState.addEventListener('change', state => {
   if (state === 'background' && !suspended) {suspended = true; hide();}
   else if (state === 'active' && suspended) {suspended = false; resume();}
  });
  return () => sub.remove();
 }, []);
 // Remount on return so pending reads cannot repopulate a different account.
 function current<T>(update: (v: T) => void) {
  return (value: T) => {if (revision === generation.current) update(value);};
 }
 return <DevicePrivacyProvider appRole="merchant" hasSession={!!nativeSession}>{visible ? (
  <MerchantScreen
   key={revision}
   edit={edit}
   rememberEdit={current<ProfileEdit | null>(setEdit)}
   identifier={identifier}
   setIdentifier={current<string>(setIdentifier)}
   initial={nativeSession}
   remember={current<Session | null>(session => {storedSession.remember(session); setNativeSession(session);})}
   unresolved={intent}
   retain={current<DraftIntent | null>(setIntent)}
   retryLogout={retryLogout}
   markLogout={current<boolean>(setRetryLogout)}
  />
 ) : null}</DevicePrivacyProvider>;
}

function MerchantScreen({edit, rememberEdit, identifier, setIdentifier, initial, remember, unresolved, retain, retryLogout, markLogout}: ScreenProps) {
 const {setPersonalAccent} = useDesignAppearance();
 const {width, height} = useWindowDimensions();
 const wide = width >= layout.workspace.breakpoint;
 const isWeb = Platform.OS === 'web';
 const client = useMemo(() => {
  try {
   if (isWeb) return typeof window === 'undefined' ? null : merchantClient(window.location.origin, window.location.origin, 'browser');
   return nativeApi && nativeIdentity ? merchantClient(nativeApi, nativeIdentity, 'native') : null;
  } catch (e) {
   if (e instanceof ServiceError && e.status === 400) return null;
   throw e;
  }
 }, [isWeb]);
 const automaticCredentials=useMemo(()=>developmentLoginCredentials('merchant'),[]);
 const [password, setPassword] = useState('');
 const [session, setSession] = useState<Session | null>(initial);
 const [personalOpen, setPersonalOpen] = useState(false);
 const [personalSaving, setPersonalSaving] = useState(false);
 useEffect(() => {
  let live = true;
  setPersonalAccent(null);
  if (client && session) void client.personalAppearance(session).then(v => {if (live) setPersonalAccent(v.accent);}, () => {});
  return () => {live = false; setPersonalAccent(null);};
 }, [client, session, setPersonalAccent]);

 const accessRef=useRef(new Map<number,WorkspaceAccess>());
 const [access,setAccess]=useState(new Map<number,WorkspaceAccess>());
 const listWorkspaces=useCallback(async(s:Session):Promise<Store[]>=>{
  if(!client)return [];
  try{await client.me(s);}catch(e){if(e instanceof ServiceError&&e.status===404){
   accessRef.current=new Map();setAccess(new Map());return [];
  }throw e;}
  const rows=await client.storeWorkspaces(s);
  const {access:next,stores}=readWorkspaceAccess(rows);
  accessRef.current=next;setAccess(next);
  return stores;
 },[client]);
 const [stores, setStores] = useState<Store[]>([]);
 const [account, setAccount] = useState<AccountState>(undefined);
 const [selected, setSelected] = useState<Store | null>(null);
 const [reservationEligibility, setReservationEligibility] = useState<{storeId:number;eligible:boolean;shoppingEnabled:boolean;hasHistory:boolean}|null>(null);
 const [pendingReservationCount, setPendingReservationCount] = useState<number>(0);
 const [inquiryRequest,setInquiryRequest]=useState<{storeId:number;id:number;revision:number}>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: A pending thread belongs to the selected Store and session.
 useEffect(()=>{setInquiryRequest(undefined)},[selected?.id,session]);
 const hasNotifications=useMerchantNotifications(client,session,selected&&access.get(selected.id)==='owner'?selected.id:undefined);
 const [activeServiceAreas, setActiveServiceAreas] = useState<ActiveServiceArea[] | null>(null);
 const [workspaceIncomplete, setWorkspaceIncomplete] = useState(false);
 const [items, setItems] = useState<CatalogItem[] | null>(null);
 const [stockDetail, setStockDetail] = useState<StockInspection | null>(null);
 const [notice, setNotice] = useState('');
 const [catalogStockRequest, setCatalogStockRequest] = useState<{scope: string; storeId: number; itemId: CatalogStockRequest} | null>(null);
 const [settingsSection, setSettingsSection] = useState<StoreSettingsSection>('details');
 const [securityOpen, setSecurityOpen] = useState(false);
 const [walletScope, setWalletScope] = useState<{client: ReturnType<typeof merchantClient>; session: Session; scope: string; view: 'wallet' | 'payout'}>();
 const [pendingSwitch, setPendingSwitch] = useState<number | null>(null);
 const autoSelected = useRef<string | null>(null);
 const preferredStore = useRef<number | null>(null);
 const [query, setQuery] = useState('');
 const [busy, setBusy] = useState(isWeb||(!initial&&!retryLogout&&!!automaticCredentials));
 const [error, setError] = useState('');
 const [logoutPending, setLocalLogout] = useState(retryLogout);
 const [storeScopeFence] = useState(createStoreScopeFence);
 const selectionRead = useRef(0);
 const automaticLoginAttempt=useRef(false);
 const mounted = useRef(true);
 useEffect(() => {
  mounted.current = true;
  return () => {mounted.current = false;};
 }, []);
 const captureSelection = useCallback(() => {
  const revision = selectionRead.current;
  return () => mounted.current && revision === selectionRead.current;
 }, []);
 storeScopeFence.bind(client, session, selected?.id, logoutPending);
 const storeScopeCurrent = storeScopeFence.capture();
 const isCurrentStoreScope = () => mounted.current && storeScopeCurrent();

 function setLogoutPending(value: boolean) {
  if (!isWeb) markLogout(value);
  setLocalLogout(value);
 }

 const pathname = usePathname();
 const pathSection = pathname.split('/').filter(Boolean)[0];
 const {section: querySection} = useGlobalSearchParams<{section?: string}>();
 const rawSection = querySection ?? pathSection;
 const section: WorkspaceSection = rawSection && validWorkspaceSections.has(rawSection) ? (rawSection as WorkspaceSection) : 'overview';
 const rawSectionRef = useRef(rawSection);
 rawSectionRef.current = rawSection;
 const setSection = useCallback((next: WorkspaceSection) => {
  if (next !== 'catalog') setCatalogStockRequest(null);
  if (next !== 'inquiries') setInquiryRequest(undefined);
  if ((next === 'overview' && rawSectionRef.current === undefined) || rawSectionRef.current === next) return;
  router.setParams({section: next === 'overview' ? undefined : next});
 }, []);
 const reservationEligible=!!selected&&reservationEligibility?.storeId===selected.id&&(reservationEligibility.eligible||reservationEligibility.hasHistory);
 const reservationEligibilityLoading=!!selected&&(access.get(selected.id)==='owner'||access.get(selected.id)==='manager')&&reservationEligibility?.storeId!==selected.id;
 const shoppingEnabled = !(selected && reservationEligibility?.storeId === selected.id && !reservationEligibility.shoppingEnabled);
 useEffect(()=>{
  let live=true;
  const storeId=selected?.id;
  const role=storeId===undefined?undefined:access.get(storeId);
  setReservationEligibility(null);
  setPendingReservationCount(0);
  if(!client||!session||storeId===undefined||(role!=='owner'&&role!=='manager'))return ()=>{live=false;};
  void client.merchantReservationWorkspace(session,storeId).then(workspace=>{
   if(live)setReservationEligibility({storeId,eligible:workspace.eligible,shoppingEnabled:workspace.shoppingEnabled,hasHistory:workspace.reservations.length>0||workspace.offers.length>0});
  },()=>{if(live)setReservationEligibility({storeId,eligible:false,shoppingEnabled:true,hasHistory:false});});
  return ()=>{live=false;};
 },[client,session,selected?.id,access]);
 useEffect(()=>{
  let live=true;
  const storeId=selected?.id;
  if(!client||!session||storeId===undefined||!reservationEligible){setPendingReservationCount(0);return ()=>{live=false;};}
  void client.merchantReservationAttention(session,storeId).then(res=>{
   if(live)setPendingReservationCount(res.pendingCount);
  },()=>{if(live)setPendingReservationCount(0);});
  return ()=>{live=false;};
 },[client,session,selected?.id,reservationEligible]);
 useEffect(()=>{
  if(section==='reservations'&&reservationEligibility?.storeId===selected?.id&&!reservationEligible)setSection('overview');
  if(!shoppingEnabled&&['catalog','captains'].includes(section))setSection('overview');
 },[section,selected?.id,reservationEligibility?.storeId,reservationEligible,shoppingEnabled,setSection]);

 const clearCatalogAccess = useCallback(() => {
  setItems(null); setStockDetail(null); setCatalogStockRequest(null);
 }, []);

 const finance = useMerchantFinance({client, session, selected, busy, logoutPending, active: section === 'finance' && !!selected && access.get(selected.id) === 'owner', isCurrentScope: isCurrentStoreScope, setBusy, setError, setNotice, explain});
 const availabilityOps = useStoreAvailability({
  client, session, selected, activeServiceAreas, busy, logoutPending, isCurrentScope: isCurrentStoreScope, setBusy, setError, setNotice,
  onSessionExpired: clearSession, onStoreDenied: clearData,
 });
 const storeOps = useStoreOperations({
  client, session, selected, busy, logoutPending, isCurrentScope: isCurrentStoreScope, edit, rememberEdit, setBusy, setError, setNotice, setQuery,
  setSelected, setStores, setActiveServiceAreas, setVerifiedAvailability: availabilityOps.setVerifiedAvailability,
  invalidateAvailability: availabilityOps.invalidateAvailability, clearCatalogAccess, clearData, explain,
 });
 const orderSummary = useStoreOrderSummary(client, session, selected?.id, !logoutPending && !!selected && access.get(selected.id)==='owner',
  isCurrentStoreScope, error => {if (isCurrentStoreScope()) setError(explain(error));});
 const orderOps = useMerchantOrders({
  client, session, selected, busy, logoutPending, isCurrentScope: isCurrentStoreScope, setBusy, setError, setNotice,
  setAvailability: availabilityOps.setVerifiedAvailability,
  invalidateAvailability: availabilityOps.invalidateAvailability,
  clearStockDetail: () => setStockDetail(null), explain, readOrderStock, onOrderChanged: orderSummary.refresh,
 });
 const catalog = useMerchantCatalog({
  client, session, selected, busy, logoutPending, isCurrentScope: isCurrentStoreScope, isWeb, nativeApi, nativeIdentity, setBusy, setError, setNotice, setItems,
  stockDetail, setStockDetail, explain,
 });

 function clearSelection(preserveSection = false, preserveEdit = false) {
  storeScopeFence.invalidate(); selectionRead.current++;
  setWorkspaceIncomplete(false); setActiveServiceAreas(null); setCatalogStockRequest(null);
  if (!preserveSection) setSection('overview');
  if (!preserveEdit) rememberEdit(null);
  setSelected(null); storeOps.setProfile(null); availabilityOps.clearAvailability();
  setItems(null); setStockDetail(null); orderOps.resetOrders(); storeOps.setCaptains(null);
  finance.clearAgreementAccess(); setNotice('');
 }
 function clearData() {setStores([]); clearSelection();}
 function clearSession() {
  autoSelected.current = null; preferredStore.current = null; accessRef.current=new Map();setAccess(new Map());setPersonalOpen(false); setPersonalSaving(false);
  setSecurityOpen(false); setWalletScope(undefined); setAccount(undefined);
  draftOps.clearDraft(); remember(null); setSession(null); finance.clearWallets();
  clearData(); setQuery(''); setLogoutPending(false); setBusy(false);
 }
 function explain(e: unknown) {
  if (e instanceof ServiceError) {
   if (e.status === 401) {clearSession(); return 'انتهت الجلسة أو بيانات الدخول غير صحيحة.';}
   if (e.status === 403) { clearData(); finance.clearWallets(); setQuery(''); setBusy(false); return 'الحساب غير مخوّل لإدارة المتاجر.';}
   if (e.status === 404) {clearData(); setBusy(false); return 'المتجر غير متاح لهذا الحساب. حدّث القائمة.';}
   if (e.status === 400) return 'تحقق من بيانات تسجيل الدخول ثم أعد المحاولة.';
  }
  return 'تعذر الاتصال بالخدمة. أعد المحاولة.';
 }

 function applyWorkspace(workspace: Awaited<ReturnType<typeof readStoreWorkspace>>, savedEdit: ProfileEdit | null = null) {
  const {store, profile: fresh, availability: settings, areas, items: catalogue, orders: page, captains: roster} = workspace;
  if(!accessRef.current.has(store.id)){
   const next=new Map(accessRef.current);next.set(store.id,'owner');accessRef.current=next;setAccess(next);
  }
  if (savedEdit && fresh) {
   if (fresh.stage === 'draft' && fresh.revision === savedEdit.profile.revision) {
    storeOps.setProfile(savedEdit.profile); setNotice('استعدنا تعديلاتك غير المحفوظة.');
   } else {
    rememberEdit(null); storeOps.setProfile(fresh); setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
   }
  } else storeOps.setProfile(fresh);
  availabilityOps.setVerifiedAvailability(settings);
  setActiveServiceAreas(areas);
  setItems(catalogue);
  orderOps.applyOrderPage(page);
  storeOps.setCaptains(roster);
  setWorkspaceIncomplete([fresh, settings, areas, catalogue, page, roster].some(value => value === null));
  preferredStore.current = store.id;
  setSelected(store);
 }

 const draftOps = useStoreDraft({
  client, session, account, busy, logoutPending, unresolved, retain, setBusy, setError, setQuery,
  setStores, listWorkspaces, clearData, captureSelection, explain, setPreferredStore: id => {preferredStore.current = id;},
  applyWorkspace: workspace => {
   applyWorkspace(workspace);
   setSection('store'); setSettingsSection('details');
  },
 });

 async function restoreWork(s: Session, rows: Store[]) {
  const current = captureSelection();
  const scope = client?.context(s);
  if(client&&[...accessRef.current.values()].includes('owner'))await finance.loadWallets(client,s);
  if (edit && client) {
   const store = accessRef.current.get(edit.id)==='owner'?rows.find(row => row.id === edit.id):undefined;
   if (edit.scope !== scope || !store) rememberEdit(null);
   else {
    let workspace: Awaited<ReturnType<typeof readStoreWorkspace>>;
    try {workspace = await readStoreWorkspace(client, s, store.id);}
    catch (error) {if (current()) throw error; return;}
    if (!current()) return;
    applyWorkspace(workspace, edit);
    setSection('store'); setSettingsSection('details');
   }
  }
  if (current()) draftOps.restorePendingDraft(s);
 }

 const {restoreState, retryRestore} = useMerchantSessionRestore({
  client, isWeb, initial, retryLogout, setBusy, setError, setSession, setAccount,
  setWallets: finance.setWallets, listWorkspaces, setStores, setSelected, setQuery, setIdentifier, refresh, restoreWork, explain, retain, rememberEdit,
 });

 const rememberAutomaticSession=useCallback((signedIn:Session)=>{remember(signedIn);setSession(signedIn)},[remember]);
 const automaticLoginFailure=useCallback(()=>setError('تعذّر تسجيل الدخول بالحساب التجريبي. تحقّق من اتصال بيئة التطوير.'),[]);

 async function loadAccount(s: Session) {
  if (!client) return;
  const current = captureSelection();
  setAccount(undefined); finance.clearWallets();
  try {
   const nextAccount = await readAccount(client, s);
   if (!current()) return;
   setAccount(nextAccount);
   if (!nextAccount) return;
   const rows = await listWorkspaces(s);
   if (!current()) return;
   setStores(rows);
   if (current()) await restoreWork(s, rows);
  } catch (error) {if (current()) throw error;}
 }
 const acceptAutomaticSession=async(signedIn:Session)=>{
  rememberAutomaticSession(signedIn);
  setIdentifier('');
  try{await loadAccount(signedIn)}catch{setError('تعذّر تحميل بيانات الحساب التجريبي.')}
 };
 useDevelopmentAutoLogin('merchant',client,session,!retryLogout&&!automaticLoginAttempt.current&&(!isWeb||restoreState==='done'),
  acceptAutomaticSession,setBusy,automaticLoginFailure);

 async function signIn(register = false) {
  if (!client || busy) return;
  setBusy(true); setError(''); clearData(); setAccount(undefined); finance.clearWallets(); setQuery('');
  try {
   const s = await (register ? client.register(identifier.trim(), password) : client.login(identifier.trim(), password));
   if (s.mode === 'native') remember(s);
   setIdentifier(''); setSession(s);
   try {await loadAccount(s);} catch (e) {setError(explain(e));}
  } catch (e) {
   setError(register ? 'تعذر تأكيد إنشاء الحساب. جرّب تسجيل الدخول أولًا قبل إعادة التسجيل.' : explain(e));
  } finally {setPassword(''); setBusy(false);}
 }
 async function enroll(action: EnrollmentAction) {
  if (!client || !session || busy || logoutPending) return;
  setBusy(true); setError(''); setAccount(undefined); clearData(); finance.clearWallets();
  try {await performEnrollment(client, session, 'merchant', action); await loadAccount(session);}
  catch (e) {setError(explain(e));}
  finally {setBusy(false);}
 }
 async function refresh() {
  if (!client || !session || busy || logoutPending) return;
  autoSelected.current = null; accessRef.current=new Map();setAccess(new Map());setWalletScope(undefined);
  setBusy(true); setError(''); setStores([]); clearSelection(true, true);
  try {await loadAccount(session);} catch (e) {setError(explain(e));} finally {setBusy(false);}
 }
 async function detail(id: number, preserveSection = false) {
  if (!client || !session || busy || logoutPending) return;
  const savedEdit = edit?.id === id && edit.scope === client.context(session) ? edit : null;
  setBusy(true); setError(''); clearSelection(preserveSection, savedEdit !== null);
  const request = selectionRead.current;
  const permission=accessRef.current.get(id);
  if(permission&&permission!=='owner'){
   const store=stores.find(row=>row.id===id);
   if(store&&mounted.current&&request===selectionRead.current){preferredStore.current=id;setSelected(store);}
   setBusy(false);return;
  }
  if(permission!=='owner'){setBusy(false);setError('لم يعد المتجر متاحًا لهذا الحساب.');return;}
  try {
   const workspace = await readStoreWorkspace(client, session, id);
   if (mounted.current && request === selectionRead.current) {
    applyWorkspace(workspace, savedEdit);
    if (!preserveSection && workspace.profile?.stage === 'draft') {
     setSection('store'); setSettingsSection('details');
    }
   }
  }
  catch (e) {if (mounted.current && request === selectionRead.current) setError(explain(e));}
  finally {if (mounted.current && request === selectionRead.current) setBusy(false);}
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: detail uses the current authenticated workspace
 useEffect(() => {
  if (!client || !session || !account || busy || selected || unresolved || draftOps.pending || !stores.length) return;
  const scope = client.context(session) ?? null;
  if (!scope || autoSelected.current === scope) return;
  autoSelected.current = scope;
  const target = stores.find(store => store.id === preferredStore.current) ?? stores[0];
  if (target) void detail(target.id, true);
 }, [client, session, account, busy, selected, stores, unresolved, draftOps.pending]);

 function switchStore(id: number) {
  if (busy || id === selected?.id) return;
  if (edit && selected && edit.id === selected.id) {setPendingSwitch(id); return;}
  performSwitch(id);
 }
 function performSwitch(id: number) {
  setPendingSwitch(null);
  if (id === 0) {clearSelection(); return;}
  preferredStore.current = id;
  void detail(id);
 }
 async function readOrderStock(api: ReturnType<typeof merchantClient>, s: Session, storeId: number) {
  try {
   const items = await api.items(s, storeId);
   if (isCurrentStoreScope()) setItems(items);
  } catch (error) {
   if (!isCurrentStoreScope()) return;
   setItems(null);
   if (error instanceof ServiceError && [401, 403, 404].includes(error.status)) setError(explain(error));
  }
 }
 async function refreshOrderStock() {
  if (!client || !session || !selected || busy || logoutPending) return;
  setBusy(true);
  try {await readOrderStock(client, session, selected.id);} finally {if (isCurrentStoreScope()) setBusy(false);}
 }
 async function openCatalog(itemId: CatalogStockRequest | null) {
  if (!client || !session || !selected || busy || logoutPending) return false;
  const scope = client.context(session);
  if (!scope) return false;
  const origin = rawSectionRef.current;
  setBusy(true); setError('');
  try {
   const current = await client.items(session, selected.id);
   if (!isCurrentStoreScope()) return false;
   if (rawSectionRef.current !== origin) return false;
   setItems(current); setCatalogStockRequest(itemId === null ? null : {scope, storeId: selected.id, itemId}); setSection('catalog');
   return true;
  } catch (err) {
   if (!isCurrentStoreScope()) return false;
   if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) setError(explain(err));
   else if (rawSectionRef.current === origin) setError('تعذر تحديث الكتالوج. أعد المحاولة قبل فتح المخزون.');
   return false;
  } finally {if (isCurrentStoreScope()) setBusy(false);}
 }
 async function logout() {
  if (!client || !session || busy) return;
  automaticLoginAttempt.current=true;
  setBusy(true); setError(''); clearData(); setQuery(''); setLogoutPending(true); draftOps.setPending(null);
  setAccount(undefined); finance.clearWallets();
  clearOrderConversationDrafts(); storedSession.remember(null);
  try {await unlinkPushDevice(client, session, 'merchant'); await client.logout(session); clearSession();}
  catch {setError('تعذر تأكيد إبطال الجلسة. أعد محاولة تسجيل الخروج.');}
  finally {setBusy(false);}
 }
 async function openWallet(view: 'wallet' | 'payout' = 'wallet') {
  if (!client || !session || busy) return;
  try {
   let scope = client.context(session);
   if (!scope) {await client.list(session); scope = client.context(session);}
   if (!scope) throw new Error('Merchant account scope unavailable');
   setWalletScope({client, session, scope, view});
  } catch (cause) {setError(explain(cause));}
 }

 const header = session && !logoutPending ? (
  <MerchantHeader
   wide={wide} stores={stores} selected={selected} busy={busy} hasNotifications={hasNotifications}
   reservationEligible={reservationEligible} shoppingEnabled={shoppingEnabled}
   onSelectSection={selected && access.get(selected.id)==='owner' ? next => {setWalletScope(undefined); setSection(next);} : undefined}
   onSelect={id => {setWalletScope(undefined); switchStore(id);}}
   onManage={() => {setWalletScope(undefined); switchStore(0);}}
   onSecurity={() => setSecurityOpen(true)} onPersonalAppearance={() => setPersonalOpen(true)}
   onWallet={account?.merchantState === 'active' && (!selected?[...access.values()].includes('owner'):access.get(selected.id)==='owner') && client ? () => void openWallet() : undefined}
   onPayout={account?.merchantState === 'active' && (!selected?[...access.values()].includes('owner'):access.get(selected.id)==='owner') && client ? () => void openWallet('payout') : undefined}
   onRefresh={refresh} onLogout={logout}
   notifications={selected && access.get(selected.id)==='owner' && client ? close => <>
    <OrderNotifications client={client} session={session} storeId={selected.id} busy={busy}
     onOpen={id=>{close();setSection('orders');void orderOps.refreshOrders('all',[],false,id)}}
     onMessageOpen={id=>{close();setSection('orders');void orderOps.refreshOrders('all',[],false,id,true)}} />
    {reservationEligible ? <ReservationNotifications client={client} session={session} storeId={selected.id} busy={busy}
     onOpen={()=>{close();setSection('reservations')}} /> : null}
    <InquiryNotifications client={client} session={session} storeId={selected.id} busy={busy} onOpen={(storeId,id)=>{
     if(storeId!==selected.id)return;
     setInquiryRequest(previous=>({storeId,id,revision:(previous?.revision??0)+1}));close();setSection('inquiries');
    }}/>
    <LotExpiryNotifications key={selected.id} client={client} session={session} storeId={selected.id} busy={busy}
     onOpen={alert=>{close();void openCatalog({itemId:alert.itemId,stockId:alert.stockId,measured:alert.measured})}}/>
    <ReorderNotifications key={selected.id} client={client} session={session} storeId={selected.id} busy={busy}
     onOpen={alert=>{close();void openCatalog({itemId:alert.itemId,stockId:alert.stockId,measured:alert.measured})}}/>
   </> : undefined}
  />
 ) : null;
 // biome-ignore lint/a11y/useValidAriaRole: EnrollmentPanel role is an enrollment domain prop.
 const enrollment=![...access.values()].some(role=>role!=='owner')?<EnrollmentPanel account={account} role="merchant" busy={busy} onEnroll={enroll}/>:null;
 const pendingOrderCount = orderSummary.summary ? orderSummary.summary.pending : 0;

 return (
  <DevicePrivacyGate onRecover={logout}>
  <Stack flex={1} background="canvas">
   {session && client && !logoutPending && (!selected||access.get(selected.id)==='owner') && [...access.values()].includes('owner') ? <PushDeviceRegistration appRole="merchant" client={client} session={session} /> : null}
   {session && client && selected && access.get(selected.id)==='owner' && !logoutPending ? <ForegroundAlertMonitor appRole="merchant" client={client} session={session} storeId={selected.id} /> : null}
   {session && !logoutPending && account && client ? (
    <Stack flex={1} width="100%" maxWidth={wide ? 1360 : undefined} alignSelf="center" padding={wide ? 'md' : 'sm'} gap="sm">
     <PwaInstall label="تثبيت بثواني للتجار" />
     {enrollment}
     <Stack flex={1} flexDirection={wide ? 'row' : 'column'} gap="md" width="100%">
      {wide&&(!selected||access.get(selected.id)==='owner') ? (selected ? <WorkspaceNavigation key={account.personId} personId={account.personId} section={section} onChange={next => {setWalletScope(undefined); setSection(next);}} wide disabled={busy} pendingOrderCount={pendingOrderCount} pendingReservationCount={pendingReservationCount} reservationEligible={reservationEligible} shoppingEnabled={shoppingEnabled} /> : <StoreChooserNavigation />) : null}
      <Stack flex={1} gap="sm">
       {header}
       <ScrollView style={{flex: 1}} keyboardShouldPersistTaps="handled" contentContainerStyle={{gap: 12, paddingBottom: wide ? 24 : 16}}>
        {(!selected || access.get(selected.id) !== 'owner' || section === 'staff') ? (
         <Row gap="sm" flexWrap="wrap">
          <StoreInvitationInbox key={'invitation:'+account.personId} client={client} session={session} disabled={busy} onChanged={()=>void refresh()}/>
         </Row>
        ) : null}
        {account.merchantState === 'active' && (!selected?[...access.values()].includes('owner'):access.get(selected.id)==='owner') && walletScope?.client === client && walletScope.session === session ? <Stack gap="md">
         <Button variant="ghost" onPress={() => setWalletScope(undefined)}>{walletScope.view === 'wallet' ? 'إغلاق تغيير المحفظة' : 'إغلاق السحب'}</Button>
         {walletScope.view === 'wallet' ? <WalletChangePanel key={walletScope.scope} scope={walletScope.scope} walletOwner="merchant" client={client} session={session} /> : <MerchantPayoutPanel key={walletScope.scope} scope={walletScope.scope} client={client} session={session} />}
        </Stack> : selected&&access.get(selected.id)!=='owner' ? (
         <StaffWorkspace key={selected.id+':'+access.get(selected.id)} client={client} session={session}
          store={selected} access={access.get(selected.id)} onRefresh={()=>void refresh()} busy={busy} reservationEligible={reservationEligible} shoppingEnabled={shoppingEnabled}/>
        ) : selected ? (
         <MerchantWorkspaceSections
          client={client} session={session} selected={selected} section={section} reservationEligible={reservationEligible} reservationEligibilityLoading={reservationEligibilityLoading} shoppingEnabled={shoppingEnabled} pendingReservationCount={pendingReservationCount}
          inquiryRequest={inquiryRequest?.storeId===selected.id?inquiryRequest:undefined}
          settingsSection={settingsSection} onChangeSettingsSection={setSettingsSection} onSetSection={setSection}
          wide={wide} busy={busy} logoutPending={logoutPending} workspaceIncomplete={workspaceIncomplete}
          onReloadWorkspace={() => void detail(selected.id, true)}
          profile={storeOps.profile} onProfileChange={next => {const scope = client?.context(session); if (scope) rememberEdit({scope, id: selected.id, profile: next}); storeOps.setProfile(next); setNotice('');}}
          onSaveProfile={storeOps.saveProfile} activeServiceAreas={activeServiceAreas} onReloadAreas={storeOps.reloadActiveServiceAreas}
          availabilityOps={availabilityOps} onReadBranches={storeOps.readBranches} onSaveBranch={storeOps.saveBranch}
          items={items} catalogStockRequest={catalogStockRequest} onStockRequestHandled={() => setCatalogStockRequest(null)}
          stockDetail={stockDetail} onCloseStock={() => setStockDetail(null)}
          catalog={catalog} orderSummary={orderSummary} orderOps={orderOps}
          onOpenCatalog={openCatalog} onClearCatalogAccess={clearCatalogAccess} onRefreshOrderStock={refreshOrderStock}
          onRefreshIntake={storeOps.refreshIntake} rawSectionIsOverview={() => !rawSectionRef.current || rawSectionRef.current === 'overview'}
          wallets={finance.wallets} walletState={finance.walletState} onRefreshWallets={finance.refreshWallets}
          agreements={finance.agreements} agreementFailure={finance.agreementFailure} onLoadAgreements={finance.loadAgreements} onConsentAgreement={finance.consentAgreement}
          onClearAgreementAccess={finance.clearAgreementAccess} captains={storeOps.captains} onSetStoreCaptain={storeOps.setStoreCaptain}
         />
        ) : <>
         <StoreList stores={stores} query={query} wide={wide} busy={busy} error={error} onQueryChange={value => {setQuery(value); clearSelection();}} onSelect={detail} />
         {account.merchantState === 'active' && supportsMerchantRequestId() && (![...access.values()].some(role=>role!=='owner')||[...access.values()].includes('owner')) ? <Stack gap="sm" maxWidth={wide ? 480 : undefined}>
          <SectionTitle>متجر جديد</SectionTitle>
          <Field aria-label="اسم المتجر الجديد" value={draftOps.pending?.name ?? draftOps.draftName} onChangeText={draftOps.setDraftName} maxLength={100} disabled={busy || !!draftOps.pending} placeholder="اسم المتجر" returnKeyType="done" onSubmitEditing={() => {if (!busy && draftOps.canCreate && (draftOps.pending || draftOps.draftName.trim())) void draftOps.createDraft();}} />
          <Button variant="primary" disabled={busy || !draftOps.canCreate || (!draftOps.pending && !draftOps.draftName.trim())} onPress={draftOps.createDraft}>{draftOps.pending ? 'إعادة تأكيد الطلب نفسه' : 'إنشاء مسودة'}</Button>
         </Stack> : account.merchantState === 'active' ? <Body>إنشاء المسودات غير متاح على هذا الجهاز.</Body> : null}
        </>}
        {selected && notice ? <Banner tone="success">{notice}</Banner> : null}
        {busy ? <Loading aria-label="جارٍ التحميل" /> : null}
        {error ? <Banner tone="warning">{error}</Banner> : null}
       </ScrollView>
      </Stack>
     </Stack>
     <MerchantAccountModals logoutPending={logoutPending} client={client} session={session} personalOpen={personalOpen} personalSaving={personalSaving} onClosePersonal={() => setPersonalOpen(false)} onPersonalBusyChange={setPersonalSaving} securityOpen={securityOpen} onCloseSecurity={() => setSecurityOpen(false)} pendingSwitch={pendingSwitch} onConfirmSwitch={performSwitch} onCancelSwitch={() => setPendingSwitch(null)} />
    </Stack>
   ) : (
    <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{flexGrow: 1, justifyContent: session ? 'flex-start' : 'center'}}>
     <Stack width="100%" maxWidth={session ? (wide ? 1280 : undefined) : layout.workspace.splitAuthWidth} alignSelf="center" padding={session ? (wide ? 'xl' : 'md') : (wide ? 'xxl' : 'lg')} gap={session ? 'lg' : 'xl'}>
      <PwaInstall label="تثبيت بثواني للتجار" />
      {!session ? <Stack gap="sm"><Title>بثواني للأعمال</Title><Body>سجّل الدخول لعرض متاجرك وإنشاء مسودة متجر جديد.</Body></Stack> : null}
      <Stack gap="lg" padding={session ? 'none' : wide ? 'xl' : 'lg'} borderWidth={session ? 0 : 1} borderColor="border" radius={session ? 'none' : 'card'}>
       {!client ? <Body>عناوين الخدمات غير مضبوطة أو غير آمنة.</Body> :
        restoreState === 'checking' ? <Body>جارٍ التحقق من الجلسة.</Body> :
        restoreState === 'unavailable' ? <Stack gap="md">
         <Body accessibilityRole="alert">تعذر التحقق من الجلسة. لم يتم تأكيد انتهاء تسجيل الدخول.</Body>
         <Button disabled={busy} onPress={retryRestore}>إعادة التحقق من الجلسة</Button>
        </Stack> :
        !session ? busy&&automaticCredentials?<Body>جارٍ الدخول إلى حساب التطوير التجريبي...</Body>:<MerchantSignIn identifier={identifier} password={password} setIdentifier={setIdentifier} setPassword={setPassword} busy={busy} onSignIn={signIn} /> :
        <Stack gap="lg">
         {!logoutPending ? enrollment : null}
         <MerchantAccountModals logoutPending={logoutPending} client={client} session={session} personalOpen={personalOpen} personalSaving={personalSaving} onClosePersonal={() => setPersonalOpen(false)} onPersonalBusyChange={setPersonalSaving} securityOpen={securityOpen} onCloseSecurity={() => setSecurityOpen(false)} pendingSwitch={pendingSwitch} onConfirmSwitch={performSwitch} onCancelSwitch={() => setPendingSwitch(null)} />
        </Stack>}
       {busy ? <Loading aria-label="جارٍ التحميل" /> : null}
       {error ? <Banner tone="warning">{error}</Banner> : null}
      </Stack>
     </Stack>
    </ScrollView>
   )}
   {selected && access.get(selected.id)==='owner' && !wide && !logoutPending ? <WorkspaceNavigation section={section} onChange={next => {setWalletScope(undefined); setSection(next);}} wide={false} disabled={busy} pendingOrderCount={pendingOrderCount} pendingReservationCount={pendingReservationCount} reservationEligible={reservationEligible} shoppingEnabled={shoppingEnabled} /> : null}
  </Stack>
  </DevicePrivacyGate>
 );
}
