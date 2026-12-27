import { PwaInstall } from '@bthwani/ui-expo/pwa';
import { WalletChangePanel } from '@bthwani/ui-expo/wallet-change';
import { useDesignAppearance } from '@bthwani/ui-expo/theme';
import { productClient as merchantClient, ServiceError, type ActiveServiceArea, type CatalogItem, type DraftProfile, type Session, type Store, type StoreBranchInput, type StoreCaptain } from '@bthwani/api-client';
import { layout } from '@bthwani/design-tokens';
import { Banner, Body, Button, Field, Loading, SectionTitle, Stack, Title } from '@bthwani/ui-expo/components';
import { nativeDevelopmentSession } from '@bthwani/ui-expo/dev-session';
import { EnrollmentPanel, performEnrollment, readAccount, type AccountState, type EnrollmentAction } from '@bthwani/ui-expo/enrollment';
import { PushDeviceRegistration, unlinkPushDevice } from '@bthwani/ui-expo/push-devices';
import { ForegroundAlertMonitor } from '@bthwani/ui-expo/foreground-alerts';
import { OrderNotifications, clearOrderConversationDrafts } from '@bthwani/ui-expo/order-conversation';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { router, useGlobalSearchParams, usePathname } from 'expo-router';
import { AppState, Platform, ScrollView, useWindowDimensions } from 'react-native';
import { MerchantPayoutPanel } from '../agreements/MerchantPayoutPanel';
import { useMerchantFinance } from '../agreements/useMerchantFinance';
import { MerchantSignIn } from '../auth/MerchantSignIn';
import { useMerchantSessionRestore } from '../auth/useMerchantSessionRestore';
import { canRestoreCatalogAttempt, sameCatalogAttempt, type CatalogAttempt } from '../catalog/catalog-attempt';
import type { StockReviewFilter } from '../catalog/catalog-list';
import { useMerchantCatalog } from '../catalog/useMerchantCatalog';
import type { StockInspection } from '../inventory/contracts';
import { useMerchantOrders } from '../orders/useMerchantOrders';
import { supportsMerchantRequestId } from '../request-id';
import type { BranchSave } from '../stores/BranchesPanel';
import { readStoreWorkspace } from '../stores/read-store-workspace';
import { StoreList } from '../stores/StoreList';
import { useStoreAvailability } from '../stores/useStoreAvailability';
import { useStoreDraft, type DraftIntent } from '../stores/useStoreDraft';
import { MerchantAccountModals } from './MerchantAccountModals';
import { MerchantHeader } from './MerchantHeader';
import { MerchantWorkspaceSections } from './MerchantWorkspaceSections';
import type { StoreSettingsSection } from './StoreSettingsNavigation';
import { useStoreOrderSummary } from './useStoreOrderSummary';
import { WorkspaceNavigation, StoreChooserNavigation, workspaceSections, type WorkspaceSection } from './WorkspaceNavigation';

const validWorkspaceSections = new Set<string>(workspaceSections.map(([id]) => id));
const storedSession = nativeDevelopmentSession('merchant');
const nativeApi = process.env.EXPO_PUBLIC_API_URL;
const nativeIdentity = process.env.EXPO_PUBLIC_IDENTITY_URL;
type Edit = {scope: string; id: number; profile: DraftProfile};
type ScreenProps = {
 edit: Edit | null;
 rememberEdit: (edit: Edit | null) => void;
 identifier: string;
 setIdentifier: (value: string) => void;
 initial: Session | null;
 remember: (session: Session | null) => void;
 unresolved: DraftIntent | null;
 retain: (intent: DraftIntent | null) => void;
 catalogueAttempt: CatalogAttempt | null;
 retainCatalogueAttempt: (attempt: CatalogAttempt | null) => void;
 retryLogout: boolean;
 markLogout: (pending: boolean) => void;
};

export default function Merchant() {
 const [identifier, setIdentifier] = useState('');
 const [visible, setVisible] = useState(true);
 const [revision, setRevision] = useState(0);
 const generation = useRef(0);
 const [edit, setEdit] = useState<Edit | null>(null);
 const [intent, setIntent] = useState<DraftIntent | null>(null);
 const [catalogueAttempt, setCatalogueAttempt] = useState<CatalogAttempt | null>(null);
 const [retryLogout, setRetryLogout] = useState(false);
 const [nativeSession, setNativeSession] = useState<Session | null>(storedSession.read);
 // biome-ignore lint/correctness/useExhaustiveDependencies: restore session only on client/mode/attempt change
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
  const sub = AppState.addEventListener('change', state => state === 'active' ? resume() : hide());
  return () => sub.remove();
 }, []);
 // Remount on return so pending reads cannot repopulate a different account.
 function current<T>(update: (v: T) => void) {
  return (value: T) => {if (revision === generation.current) update(value);};
 }
 return visible ? (
  <MerchantScreen
   key={revision}
   edit={edit}
   rememberEdit={current<Edit | null>(setEdit)}
   identifier={identifier}
   setIdentifier={current<string>(setIdentifier)}
   initial={nativeSession}
   remember={current<Session | null>(session => {storedSession.remember(session); setNativeSession(session);})}
   unresolved={intent}
   retain={current<DraftIntent | null>(setIntent)}
   catalogueAttempt={catalogueAttempt}
   retainCatalogueAttempt={current<CatalogAttempt | null>(setCatalogueAttempt)}
   retryLogout={retryLogout}
   markLogout={current<boolean>(setRetryLogout)}
  />
 ) : null;
}

function MerchantScreen({edit, rememberEdit, identifier, setIdentifier, initial, remember, unresolved, retain, catalogueAttempt, retainCatalogueAttempt, retryLogout, markLogout}: ScreenProps) {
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

 const [stores, setStores] = useState<Store[]>([]);
 const [account, setAccount] = useState<AccountState>(undefined);
 const [selected, setSelected] = useState<Store | null>(null);
 const [profile, setProfile] = useState<DraftProfile | null>(null);
 const [workspaceIncomplete, setWorkspaceIncomplete] = useState(false);
 const [activeServiceAreas, setActiveServiceAreas] = useState<ActiveServiceArea[] | null>(null);
 const [items, setItems] = useState<CatalogItem[] | null>(null);
 const [stockDetail, setStockDetail] = useState<StockInspection | null>(null);
 const [captains, setCaptains] = useState<StoreCaptain[] | null>(null);
 const [notice, setNotice] = useState('');
 const [catalogStockRequest, setCatalogStockRequest] = useState<{scope: string; storeId: number; itemId: number | StockReviewFilter} | null>(null);
 const [settingsSection, setSettingsSection] = useState<StoreSettingsSection>('details');
 const [securityOpen, setSecurityOpen] = useState(false);
 const [walletScope, setWalletScope] = useState<{client: ReturnType<typeof merchantClient>; session: Session; scope: string; view: 'wallet' | 'payout'}>();
 const [pendingSwitch, setPendingSwitch] = useState<number | null>(null);
 const autoSelected = useRef<string | null>(null);
 const preferredStore = useRef<number | null>(null);
 const [query, setQuery] = useState('');
 const [busy, setBusy] = useState(isWeb);
 const [error, setError] = useState('');
 const [logoutPending, setLocalLogout] = useState(retryLogout);
 const catalogueRef = useRef<CatalogAttempt | null>(catalogueAttempt);

 function rememberCatalogue(attempt: CatalogAttempt | null) {
  catalogueRef.current = attempt;
  retainCatalogueAttempt(attempt);
 }
 function beginCatalogue(attempt: CatalogAttempt): boolean {
  if (catalogueRef.current && !sameCatalogAttempt(catalogueRef.current, attempt)) {
   setError('توجد محاولة إنشاء غير مؤكدة. أعد تأكيدها قبل طلب آخر.');
   return false;
  }
  rememberCatalogue(attempt);
  return true;
 }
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
  if ((next === 'overview' && rawSectionRef.current === undefined) || rawSectionRef.current === next) return;
  // Sections share one authenticated workspace. Update its search param without
  // replacing the route and losing the selected Store's current readback state.
  router.setParams({section: next === 'overview' ? undefined : next});
 }, []);

 const clearCatalogAccess = useCallback(() => {
  setItems(null); setStockDetail(null); setCatalogStockRequest(null);
 }, []);

 const finance = useMerchantFinance({client, session, selected, busy, logoutPending, setBusy, setError, setNotice, explain});
 const availabilityOps = useStoreAvailability({
  client, session, selected, activeServiceAreas, busy, logoutPending, setBusy, setError, setNotice,
  onSessionExpired: clearSession, onStoreDenied: clearData,
 });
 const orderSummary = useStoreOrderSummary(client, session, selected?.id, !logoutPending);
 const orderOps = useMerchantOrders({
  client, session, selected, busy, logoutPending, setBusy, setError, setNotice,
  setAvailability: availabilityOps.setVerifiedAvailability,
  invalidateAvailability: availabilityOps.invalidateAvailability,
  clearStockDetail: () => setStockDetail(null), explain, readOrderStock, onOrderChanged: orderSummary.refresh,
 });
 const catalog = useMerchantCatalog({
  client, session, selected, busy, logoutPending, isWeb, nativeApi, nativeIdentity, setBusy, setError, setNotice, setItems,
  stockDetail, setStockDetail, beginCatalogue, rememberCatalogue, explain, clearData,
 });

 function clearSelection(preserveSection = false, preserveEdit = false) {
  setWorkspaceIncomplete(false); setActiveServiceAreas(null); setCatalogStockRequest(null);
  if (!preserveSection) setSection('overview');
  if (!preserveEdit) rememberEdit(null);
  setSelected(null); setProfile(null); availabilityOps.clearAvailability();
  setItems(null); setStockDetail(null); orderOps.resetOrders(); setCaptains(null);
  finance.clearAgreementAccess(); setNotice('');
 }
 function clearData() {setStores([]); clearSelection();}
 function clearSession() {
  autoSelected.current = null; preferredStore.current = null; setPersonalOpen(false); setPersonalSaving(false);
  setSecurityOpen(false); setWalletScope(undefined); rememberCatalogue(null); setAccount(undefined);
  draftOps.clearDraft(); remember(null); setSession(null); finance.clearWallets();
  clearData(); setQuery(''); setLogoutPending(false);
 }
 function explain(e: unknown) {
  if (e instanceof ServiceError) {
   if (e.status === 401) {clearSession(); return 'انتهت الجلسة أو بيانات الدخول غير صحيحة.';}
   if (e.status === 403) {rememberCatalogue(null); clearData(); finance.clearWallets(); setQuery(''); return 'الحساب غير مخوّل لإدارة المتاجر.';}
   if (e.status === 404) {clearData(); return 'المتجر غير متاح لهذا الحساب. حدّث القائمة.';}
   if (e.status === 400) return 'تحقق من بيانات تسجيل الدخول ثم أعد المحاولة.';
  }
  return 'تعذر الاتصال بالخدمة. أعد المحاولة.';
 }

 function applyWorkspace(workspace: Awaited<ReturnType<typeof readStoreWorkspace>>, savedEdit: Edit | null = null) {
  const {store, profile: fresh, availability: settings, areas, items: catalogue, orders: page, captains: roster} = workspace;
  if (savedEdit && fresh) {
   if (fresh.stage === 'draft' && fresh.revision === savedEdit.profile.revision) {
    setProfile(savedEdit.profile); setNotice('استعدنا تعديلاتك غير المحفوظة.');
   } else {
    rememberEdit(null); setProfile(fresh); setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
   }
  } else setProfile(fresh);
  availabilityOps.setVerifiedAvailability(settings);
  setActiveServiceAreas(areas);
  setItems(catalogue);
  orderOps.applyOrderPage(page);
  setCaptains(roster);
  setWorkspaceIncomplete([fresh, settings, areas, catalogue, page, roster].some(value => value === null));
  preferredStore.current = store.id;
  setSelected(store);
 }

 const draftOps = useStoreDraft({
  client, session, account, busy, logoutPending, unresolved, retain, setBusy, setError, setQuery,
  setStores, clearData, explain, setPreferredStore: id => {preferredStore.current = id;}, applyWorkspace,
 });

 async function restoreWork(s: Session, rows: Store[]) {
  const scope = client?.context(s);
  if (catalogueRef.current && !canRestoreCatalogAttempt(catalogueRef.current, scope, rows)) rememberCatalogue(null);
  if (edit && client) {
   const store = rows.find(row => row.id === edit.id);
   if (edit.scope !== scope || !store) rememberEdit(null);
   else {
    applyWorkspace(await readStoreWorkspace(client, s, store.id), edit);
    setSection('store'); setSettingsSection('details');
   }
  }
  draftOps.restorePendingDraft(s);
 }

 const {restoreState, retryRestore} = useMerchantSessionRestore({
  client, isWeb, initial, retryLogout, setBusy, setError, setSession, setAccount,
  setWallets: finance.setWallets, setStores, setSelected, setQuery, setIdentifier, refresh, restoreWork, explain, retain, rememberEdit, rememberCatalogue,
 });

 async function loadAccount(s: Session) {
  if (!client) return;
  setAccount(undefined); finance.clearWallets();
  const nextAccount = await readAccount(client, s);
  setAccount(nextAccount);
  if (!nextAccount) return;
  const rows = await client.list(s); setStores(rows);
  await finance.loadWallets(client, s);
  await restoreWork(s, rows);
 }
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
  autoSelected.current = null; setBusy(true); setError(''); setStores([]); clearSelection(true, true);
  try {await loadAccount(session);} catch (e) {setError(explain(e));} finally {setBusy(false);}
 }
 async function detail(id: number, preserveSection = false) {
  if (!client || !session || busy || logoutPending) return;
  const savedEdit = edit?.id === id && edit.scope === client.context(session) ? edit : null;
  setBusy(true); setError(''); clearSelection(preserveSection, savedEdit !== null);
  try {applyWorkspace(await readStoreWorkspace(client, session, id), savedEdit);}
  catch (e) {setError(explain(e));}
  finally {setBusy(false);}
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
 async function reloadActiveServiceAreas() {
  if (!client || !session || !selected || busy || logoutPending) return;
  setBusy(true);
  try {setActiveServiceAreas(await client.listActiveServiceAreas());}
  catch {setActiveServiceAreas(null);}
  finally {setBusy(false);}
 }
 async function setStoreCaptain(personId: number, active: boolean): Promise<boolean> {
  if (!client || !session || !selected || busy || logoutPending) return false;
  setBusy(true); setError(''); setNotice('');
  try {
   const saved = await client.setStoreCaptain(session, selected.id, personId, {active});
   setCaptains(rows => rows ? [...rows.filter(r => r.personId !== saved.personId), saved].sort((a, b) => a.personId - b.personId) : [saved]);
   setNotice(saved.active ? 'تم تفعيل الكابتن على المتجر.' : 'تم إيقاف الكابتن على المتجر.');
   return true;
  } catch (e) {
   if (e instanceof ServiceError && e.status === 404) setError('الكابتن غير مسجل أو غير موجود.');
   else if (e instanceof ServiceError && e.status === 409) setError('لا يمكن تفعيل هذا الكابتن على المتجر حاليًا.');
   else if (e instanceof ServiceError && e.status === 400) setError('تحقق من رقم الكابتن.');
   else setError(explain(e));
   return false;
  } finally {setBusy(false);}
 }
 async function readBranches() {
  if (!client || !session || !selected || busy || logoutPending) return null;
  setBusy(true); setError('');
  try {return await client.storeBranches(session, selected.id);}
  catch (e) {if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) setError(explain(e)); return null;}
  finally {setBusy(false);}
 }
 async function saveBranch(branchId: string, input: StoreBranchInput): Promise<BranchSave> {
  if (!client || !session || !selected || busy || logoutPending) return 'unknown';
  setBusy(true); setError('');
  try {return await client.saveStoreBranch(session, selected.id, branchId, input);}
  catch (e) {
   if (e instanceof ServiceError) {
    if ([401, 403, 404].includes(e.status)) {setError(explain(e)); return 'rejected';}
    if (e.status === 409) return 'conflict';
    if (e.status === 400) return 'rejected';
   }
   return 'unknown';
  } finally {setBusy(false);}
 }
 async function readOrderStock(api: ReturnType<typeof merchantClient>, s: Session, storeId: number) {
  try {setItems(await api.items(s, storeId));} catch {setItems(null);}
 }
 async function refreshOrderStock() {
  if (!client || !session || !selected || busy || logoutPending) return;
  setBusy(true);
  try {await readOrderStock(client, session, selected.id);} finally {setBusy(false);}
 }
 async function openCatalog(itemId: number | StockReviewFilter | null) {
  if (!client || !session || !selected || busy || logoutPending) return false;
  const scope = client.context(session);
  if (!scope) return false;
  setBusy(true); setError('');
  try {
   const current = await client.items(session, selected.id);
   if (rawSectionRef.current && rawSectionRef.current !== 'overview') return false;
   setItems(current); setCatalogStockRequest(itemId === null ? null : {scope, storeId: selected.id, itemId}); setSection('catalog');
   return true;
  } catch (err) {
   if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) clearCatalogAccess();
   if (!rawSectionRef.current || rawSectionRef.current === 'overview') setError('تعذر تحديث الكتالوج. أعد المحاولة قبل فتح المخزون.');
   return false;
  } finally {setBusy(false);}
 }
 async function refreshIntake(nextSection: StoreSettingsSection) {
  if (!client || !session || !selected || busy || logoutPending) return false;
  setBusy(true); setError('');
  try {
   const [profileResult, availabilityResult] = await Promise.allSettled([
    client.profile(session, selected.id), client.storeAvailability(session, selected.id),
   ]);
   const denied = [profileResult, availabilityResult].some(r => r.status === 'rejected' && r.reason instanceof ServiceError && [401, 403, 404].includes(r.reason.status));
   if (denied) {setProfile(null); availabilityOps.invalidateAvailability(); clearCatalogAccess(); setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.'); return false;}
   if (profileResult.status === 'fulfilled') {
    const savedProfile = profileResult.value;
    if (edit?.id === selected.id && edit.scope === client.context(session) && savedProfile.stage === 'draft' && edit.profile.revision === savedProfile.revision) {
     setProfile(edit.profile);
    } else {
     if (edit?.id === selected.id && edit.scope === client.context(session)) {rememberEdit(null); setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');}
     setProfile(savedProfile);
    }
   } else setProfile(null);
   if (availabilityResult.status === 'fulfilled') availabilityOps.setVerifiedAvailability(availabilityResult.value);
   else availabilityOps.invalidateAvailability();
   if ((nextSection === 'details' ? profileResult : availabilityResult).status === 'rejected') {setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.'); return false;}
   return true;
  } catch (err) {
   if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) {setProfile(null); availabilityOps.invalidateAvailability(); clearCatalogAccess();}
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
   return false;
  } finally {setBusy(false);}
 }
 async function saveProfile(input: DraftProfile) {
  if (!client || !session || !selected || busy || logoutPending) return;
  setBusy(true); setError(''); setNotice('');
  try {
   const saved = await client.saveProfile(session, selected.id, profile?.stage === 'submitted' ? input : {...input, name: input.name.trim(), activity: input.activity.trim(), city: input.city.trim(), address: input.address.trim()});
   rememberEdit(null); setProfile(saved); setSelected({...selected, name: saved.name});
   setStores(rows => rows.map(row => row.id === selected.id ? {...row, name: saved.name} : row));
   setQuery(''); setNotice(saved.stage === 'submitted' ? 'تم إرسال المسودة للمراجعة.' : 'تم حفظ المسودة.');
  } catch (e) {
   if (e instanceof ServiceError && e.status === 409) {clearData(); setError('تغيّرت المسودة. حدّث قائمة المتاجر وافتح النسخة الحالية.');}
   else if (e instanceof ServiceError && e.status === 400) setError('تحقق من بيانات المسودة.');
   else setError(explain(e));
  } finally {setBusy(false);}
 }
 async function logout() {
  if (!client || !session || busy) return;
  setBusy(true); setError(''); clearData(); setQuery(''); setLogoutPending(true); draftOps.setPending(null);
  rememberCatalogue(null); setAccount(undefined); finance.clearWallets();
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
   wide={wide} stores={stores} selected={selected} busy={busy}
   onSelect={id => {setWalletScope(undefined); switchStore(id);}}
   onManage={() => {setWalletScope(undefined); switchStore(0);}}
   onSecurity={() => setSecurityOpen(true)} onPersonalAppearance={() => setPersonalOpen(true)}
   onWallet={account?.merchantState === 'active' && client ? () => void openWallet() : undefined}
   onPayout={account?.merchantState === 'active' && client ? () => void openWallet('payout') : undefined}
   onRefresh={refresh} onLogout={logout}
   notifications={selected && client ? close => <OrderNotifications client={client} session={session} storeId={selected.id} busy={busy} onOpen={id => {close(); setSection('orders'); void orderOps.refreshOrders(orderOps.orderFilter, [], false, id);}} /> : undefined}
  />
 ) : null;
 const pendingOrderCount = orderSummary.summary ? orderSummary.summary.pending + orderSummary.summary.accepted + orderSummary.summary.ready : 0;

 return (
  <Stack flex={1} background="canvas">
   {session && client && !logoutPending ? <PushDeviceRegistration appRole="merchant" client={client} session={session} /> : null}
   {session && client && selected && !logoutPending ? <ForegroundAlertMonitor appRole="merchant" client={client} session={session} storeId={selected.id} /> : null}
   <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{flexGrow: 1, justifyContent: session ? 'flex-start' : 'center'}}>
    <Stack width="100%" maxWidth={session ? undefined : layout.workspace.splitAuthWidth} alignSelf="center" padding={session ? (wide ? 'xl' : 'md') : (wide ? 'xxl' : 'lg')} gap={session ? 'lg' : 'xl'}>
     <PwaInstall label="تثبيت بثواني للتجار" />
     {!session ? <Stack gap="sm"><Title>بثواني للأعمال</Title><Body>سجّل الدخول لعرض متاجرك وإنشاء مسودة متجر جديد.</Body></Stack> : null}
     <Stack gap="lg" padding={session ? 'none' : wide ? 'xl' : 'lg'} borderWidth={session ? 0 : 1} borderColor="border" radius={session ? 'none' : 'card'}>
      {!client ? <Body>عناوين الخدمات غير مضبوطة أو غير آمنة.</Body> :
       restoreState === 'checking' ? <Body>جارٍ التحقق من الجلسة.</Body> :
       restoreState === 'unavailable' ? <Stack gap="md">
        <Body accessibilityRole="alert">تعذر التحقق من الجلسة. لم يتم تأكيد انتهاء تسجيل الدخول.</Body>
        <Button disabled={busy} onPress={retryRestore}>إعادة التحقق من الجلسة</Button>
       </Stack> :
       !session ? <MerchantSignIn identifier={identifier} password={password} setIdentifier={setIdentifier} setPassword={setPassword} busy={busy} onSignIn={signIn} /> :
       <Stack gap="lg">
        {!logoutPending ? (
         // biome-ignore lint/a11y/useValidAriaRole: EnrollmentPanel role is an enrollment domain prop, not an ARIA role
         <EnrollmentPanel account={account} role="merchant" busy={busy} onEnroll={enroll} />
        ) : null}
        {!logoutPending && account ? <Stack gap="lg">
         <Stack flexDirection={wide ? 'row' : 'column'} minHeight={wide ? Math.max(480, height - 40) : undefined} gap="lg">
          {wide ? (selected ? <WorkspaceNavigation section={section} onChange={next => {setWalletScope(undefined); setSection(next);}} wide disabled={busy} pendingOrderCount={pendingOrderCount} /> : <StoreChooserNavigation />) : null}
          <Stack {...(wide ? {flex: 1} : {})} gap="lg">
           {header}
           {account.merchantState === 'active' && client && session && walletScope?.client === client && walletScope.session === session ? <Stack gap="md">
            <Button variant="ghost" onPress={() => setWalletScope(undefined)}>{walletScope.view === 'wallet' ? 'إغلاق تغيير المحفظة' : 'إغلاق السحب'}</Button>
            {walletScope.view === 'wallet' ? <WalletChangePanel key={walletScope.scope} scope={walletScope.scope} walletOwner="merchant" client={client} session={session} /> : <MerchantPayoutPanel key={walletScope.scope} scope={walletScope.scope} client={client} session={session} />}
           </Stack> : selected ? (
            <MerchantWorkspaceSections
             client={client} session={session} selected={selected} section={section}
             settingsSection={settingsSection} onChangeSettingsSection={setSettingsSection} onSetSection={setSection}
             wide={wide} busy={busy} logoutPending={logoutPending} workspaceIncomplete={workspaceIncomplete}
             onReloadWorkspace={() => void detail(selected.id, true)}
             profile={profile} onProfileChange={next => {const scope = client?.context(session); if (scope) rememberEdit({scope, id: selected.id, profile: next}); setProfile(next); setNotice('');}}
             onSaveProfile={saveProfile} activeServiceAreas={activeServiceAreas} onReloadAreas={reloadActiveServiceAreas}
             availabilityOps={availabilityOps} onReadBranches={readBranches} onSaveBranch={saveBranch}
             items={items} catalogStockRequest={catalogStockRequest} onStockRequestHandled={() => setCatalogStockRequest(null)}
             catalogueAttempt={catalogueAttempt} stockDetail={stockDetail} onCloseStock={() => setStockDetail(null)}
             catalog={catalog} orderSummary={orderSummary} orderOps={orderOps}
             onOpenCatalog={openCatalog} onClearCatalogAccess={clearCatalogAccess} onRefreshOrderStock={refreshOrderStock}
             onRefreshIntake={refreshIntake} rawSectionIsOverview={() => !rawSectionRef.current || rawSectionRef.current === 'overview'}
             wallets={finance.wallets} walletState={finance.walletState} onRefreshWallets={finance.refreshWallets}
             agreements={finance.agreements} onLoadAgreements={finance.loadAgreements} onConsentAgreement={finance.consentAgreement}
             onClearAgreementAccess={finance.clearAgreementAccess} captains={captains} onSetStoreCaptain={setStoreCaptain}
            />
           ) : <>
            <StoreList stores={stores} query={query} wide={wide} busy={busy} error={error} onQueryChange={value => {setQuery(value); clearSelection();}} onSelect={detail} />
            {account.merchantState === 'active' && supportsMerchantRequestId() ? <Stack gap="sm" maxWidth={wide ? 480 : undefined}>
             <SectionTitle>متجر جديد</SectionTitle>
             <Field aria-label="اسم المتجر الجديد" value={draftOps.pending?.name ?? draftOps.draftName} onChangeText={draftOps.setDraftName} maxLength={100} disabled={busy || !!draftOps.pending} placeholder="اسم المتجر" returnKeyType="done" onSubmitEditing={() => {if (!busy && draftOps.canCreate && (draftOps.pending || draftOps.draftName.trim())) void draftOps.createDraft();}} />
             <Button variant="primary" disabled={busy || !draftOps.canCreate || (!draftOps.pending && !draftOps.draftName.trim())} onPress={draftOps.createDraft}>{draftOps.pending ? 'إعادة تأكيد الطلب نفسه' : 'إنشاء مسودة'}</Button>
            </Stack> : account.merchantState === 'active' ? <Body>إنشاء المسودات غير متاح على هذا الجهاز.</Body> : null}
           </>}
          </Stack>
         </Stack>
         {selected && notice ? <Banner tone="success">{notice}</Banner> : null}
        </Stack> : null}
        <MerchantAccountModals logoutPending={logoutPending} client={client} session={session} personalOpen={personalOpen} personalSaving={personalSaving} onClosePersonal={() => setPersonalOpen(false)} onPersonalBusyChange={setPersonalSaving} securityOpen={securityOpen} onCloseSecurity={() => setSecurityOpen(false)} pendingSwitch={pendingSwitch} onConfirmSwitch={performSwitch} onCancelSwitch={() => setPendingSwitch(null)} />
       </Stack>}
      {busy ? <Loading aria-label="جارٍ التحميل" /> : null}
      {error ? <Banner tone="warning">{error}</Banner> : null}
     </Stack>
    </Stack>
   </ScrollView>
   {selected && !wide && !logoutPending ? <WorkspaceNavigation section={section} onChange={next => {setWalletScope(undefined); setSection(next);}} wide={false} disabled={busy} pendingOrderCount={pendingOrderCount} /> : null}
  </Stack>
 );
}
