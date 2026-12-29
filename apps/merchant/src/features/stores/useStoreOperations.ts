import {
 type ActiveServiceArea,
 type DraftProfile,
 type productClient,
 ServiceError,
 type Session,
 type Store,
 type StoreAvailability,
 type StoreBranchInput,
 type StoreCaptain,
} from '@bthwani/api-client';
import { useCallback, useState } from 'react';
import type { StoreSettingsSection } from '../dashboard/StoreSettingsNavigation';
import type { BranchSave } from './locations/BranchesPanel';

export type ProfileEdit = {scope: string; id: number; profile: DraftProfile};

type Client = ReturnType<typeof productClient> | null;

type Options = {
 client: Client;
 session: Session | null;
 selected: Store | null;
 busy: boolean;
 logoutPending: boolean;
 isCurrentScope: () => boolean;
 edit: ProfileEdit | null;
 rememberEdit: (edit: ProfileEdit | null) => void;
 setBusy: (busy: boolean) => void;
 setError: (message: string) => void;
 setNotice: (message: string) => void;
 setQuery: (query: string) => void;
 setSelected: (store: Store | null) => void;
 setStores: (update: (rows: Store[]) => Store[]) => void;
 setActiveServiceAreas: (areas: ActiveServiceArea[] | null) => void;
 setVerifiedAvailability: (settings: StoreAvailability | null) => void;
 invalidateAvailability: () => void;
 clearCatalogAccess: () => void;
 clearData: () => void;
 explain: (error: unknown) => string;
};

export function useStoreOperations({
 client,
 session,
 selected,
 busy,
 logoutPending,
 isCurrentScope,
 edit,
 rememberEdit,
 setBusy,
 setError,
 setNotice,
 setQuery,
 setSelected,
 setStores,
 setActiveServiceAreas,
 setVerifiedAvailability,
 invalidateAvailability,
 clearCatalogAccess,
 clearData,
 explain,
}: Options) {
 const [profile, setProfile] = useState<DraftProfile | null>(null);
 const [captains, setCaptains] = useState<StoreCaptain[] | null>(null);

 const reloadActiveServiceAreas = useCallback(async () => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
  setBusy(true);
  try {
   const areas = await client.listActiveServiceAreas();
   if (isCurrentScope()) setActiveServiceAreas(areas);
  } catch {
   if (isCurrentScope()) setActiveServiceAreas(null);
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setActiveServiceAreas]);

 const setStoreCaptain = useCallback(async (personId: number, active: boolean): Promise<boolean> => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return false;
  setBusy(true);
  setError('');
  setNotice('');
  try {
   const saved = await client.setStoreCaptain(session, selected.id, personId, {active});
   if (!isCurrentScope()) return false;
   setCaptains(rows => (rows ? [...rows.filter(r => r.personId !== saved.personId), saved].sort((a, b) => a.personId - b.personId) : [saved]));
   setNotice(saved.active ? 'تم تفعيل الكابتن على المتجر.' : 'تم إيقاف الكابتن على المتجر.');
   return true;
  } catch (e) {
   if (!isCurrentScope()) return false;
   if (e instanceof ServiceError && e.status === 404) setError('الكابتن غير مسجل أو غير موجود.');
   else if (e instanceof ServiceError && e.status === 409) setError('لا يمكن تفعيل هذا الكابتن على المتجر حاليًا.');
   else if (e instanceof ServiceError && e.status === 400) setError('تحقق من رقم الكابتن.');
   else setError(explain(e));
   return false;
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, setNotice, explain]);

 const readBranches = useCallback(async () => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return null;
  setBusy(true);
  setError('');
  try {
   const branches = await client.storeBranches(session, selected.id);
   return isCurrentScope() ? branches : null;
  } catch (e) {
   if (!isCurrentScope()) return null;
   if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) setError(explain(e));
   return null;
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, explain]);

 const saveBranch = useCallback(async (branchId: string, input: StoreBranchInput): Promise<BranchSave> => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return 'unknown';
  setBusy(true);
  setError('');
  try {
   const result = await client.saveStoreBranch(session, selected.id, branchId, input);
   return isCurrentScope() ? result : 'unknown';
  } catch (e) {
   if (!isCurrentScope()) return 'unknown';
   if (e instanceof ServiceError) {
    if ([401, 403, 404].includes(e.status)) {
     setError(explain(e));
     return 'rejected';
    }
    if (e.status === 409) return 'conflict';
    if (e.status === 400) return 'rejected';
   }
   return 'unknown';
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, explain]);

 const refreshIntake = useCallback(async (nextSection: StoreSettingsSection) => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return false;
  setBusy(true);
  setError('');
  try {
   const [profileResult, availabilityResult] = await Promise.allSettled([
    client.profile(session, selected.id),
    client.storeAvailability(session, selected.id),
   ]);
   if (!isCurrentScope()) return false;
   const denied = [profileResult, availabilityResult].find(
    r => r.status === 'rejected' && r.reason instanceof ServiceError && [401, 403, 404].includes(r.reason.status),
   );
   if (denied?.status === 'rejected') {
    setProfile(null);
    invalidateAvailability();
    clearCatalogAccess();
    setError(explain(denied.reason));
    return false;
   }
   if (profileResult.status === 'fulfilled') {
    const savedProfile = profileResult.value;
    if (edit?.id === selected.id && edit.scope === client.context(session) && savedProfile.stage === 'draft' && edit.profile.revision === savedProfile.revision) {
     setProfile(edit.profile);
    } else {
     if (edit?.id === selected.id && edit.scope === client.context(session)) {
      rememberEdit(null);
      setNotice('تغيّرت المسودة. نعرض النسخة الحالية.');
     }
     setProfile(savedProfile);
    }
   } else {
    setProfile(null);
   }
   if (availabilityResult.status === 'fulfilled') setVerifiedAvailability(availabilityResult.value);
   else invalidateAvailability();
   if ((nextSection === 'details' || nextSection === 'pages' || nextSection === 'appearance'
     ? profileResult : availabilityResult).status === 'rejected') {
    setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
    return false;
   }
   return true;
  } catch (err) {
   if (!isCurrentScope()) return false;
   if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) {
    setProfile(null);
    invalidateAvailability();
    clearCatalogAccess();
    setError(explain(err));
    return false;
   }
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
   return false;
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, edit, rememberEdit, setBusy, setError, setNotice, setVerifiedAvailability, invalidateAvailability, clearCatalogAccess, explain]);

 const saveProfile = useCallback(async (input: DraftProfile) => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return false;
  setBusy(true);
  setError('');
  setNotice('');
  try {
   const saved = await client.saveProfile(
    session,
    selected.id,
    profile?.stage === 'submitted'
     ? input
     : {...input, name: input.name.trim(), activity: input.activity.trim(), city: input.city.trim(), address: input.address.trim()},
   );
   if (!isCurrentScope()) return false;
   rememberEdit(null);
   setProfile(saved);
   setSelected({...selected, name: saved.name});
   setStores(rows => rows.map(row => (row.id === selected.id ? {...row, name: saved.name} : row)));
   setQuery('');
   setNotice(saved.stage === 'submitted' ? 'تم إرسال المسودة للمراجعة.' : 'تم حفظ المسودة.');
   return true;
  } catch (e) {
   if (!isCurrentScope()) return false;
   if (e instanceof ServiceError && e.status === 409) {
    setBusy(false);
    clearData();
    setError('تغيّرت المسودة. حدّث قائمة المتاجر وافتح النسخة الحالية.');
   } else if (e instanceof ServiceError && e.status === 400) {
    setError('تحقق من بيانات المسودة.');
   } else {
    setError(explain(e));
   }
   return false;
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, profile, rememberEdit, setBusy, setError, setNotice, setSelected, setStores, setQuery, clearData, explain]);

 return {
  profile,
  setProfile,
  captains,
  setCaptains,
  reloadActiveServiceAreas,
  setStoreCaptain,
  readBranches,
  saveBranch,
  refreshIntake,
  saveProfile,
 };
}
