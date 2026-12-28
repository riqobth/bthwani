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
  if (!client || !session || !selected || busy || logoutPending) return;
  setBusy(true);
  try {
   setActiveServiceAreas(await client.listActiveServiceAreas());
  } catch {
   setActiveServiceAreas(null);
  } finally {
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, setBusy, setActiveServiceAreas]);

 const setStoreCaptain = useCallback(async (personId: number, active: boolean): Promise<boolean> => {
  if (!client || !session || !selected || busy || logoutPending) return false;
  setBusy(true);
  setError('');
  setNotice('');
  try {
   const saved = await client.setStoreCaptain(session, selected.id, personId, {active});
   setCaptains(rows => (rows ? [...rows.filter(r => r.personId !== saved.personId), saved].sort((a, b) => a.personId - b.personId) : [saved]));
   setNotice(saved.active ? 'تم تفعيل الكابتن على المتجر.' : 'تم إيقاف الكابتن على المتجر.');
   return true;
  } catch (e) {
   if (e instanceof ServiceError && e.status === 404) setError('الكابتن غير مسجل أو غير موجود.');
   else if (e instanceof ServiceError && e.status === 409) setError('لا يمكن تفعيل هذا الكابتن على المتجر حاليًا.');
   else if (e instanceof ServiceError && e.status === 400) setError('تحقق من رقم الكابتن.');
   else setError(explain(e));
   return false;
  } finally {
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, setBusy, setError, setNotice, explain]);

 const readBranches = useCallback(async () => {
  if (!client || !session || !selected || busy || logoutPending) return null;
  setBusy(true);
  setError('');
  try {
   return await client.storeBranches(session, selected.id);
  } catch (e) {
   if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) setError(explain(e));
   return null;
  } finally {
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, setBusy, setError, explain]);

 const saveBranch = useCallback(async (branchId: string, input: StoreBranchInput): Promise<BranchSave> => {
  if (!client || !session || !selected || busy || logoutPending) return 'unknown';
  setBusy(true);
  setError('');
  try {
   return await client.saveStoreBranch(session, selected.id, branchId, input);
  } catch (e) {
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
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, setBusy, setError, explain]);

 const refreshIntake = useCallback(async (nextSection: StoreSettingsSection) => {
  if (!client || !session || !selected || busy || logoutPending) return false;
  setBusy(true);
  setError('');
  try {
   const [profileResult, availabilityResult] = await Promise.allSettled([
    client.profile(session, selected.id),
    client.storeAvailability(session, selected.id),
   ]);
   const denied = [profileResult, availabilityResult].some(
    r => r.status === 'rejected' && r.reason instanceof ServiceError && [401, 403, 404].includes(r.reason.status),
   );
   if (denied) {
    setProfile(null);
    invalidateAvailability();
    clearCatalogAccess();
    setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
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
   if ((nextSection === 'details' ? profileResult : availabilityResult).status === 'rejected') {
    setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
    return false;
   }
   return true;
  } catch (err) {
   if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) {
    setProfile(null);
    invalidateAvailability();
    clearCatalogAccess();
   }
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
   return false;
  } finally {
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, edit, rememberEdit, setBusy, setError, setNotice, setVerifiedAvailability, invalidateAvailability, clearCatalogAccess]);

 const saveProfile = useCallback(async (input: DraftProfile) => {
  if (!client || !session || !selected || busy || logoutPending) return;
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
   rememberEdit(null);
   setProfile(saved);
   setSelected({...selected, name: saved.name});
   setStores(rows => rows.map(row => (row.id === selected.id ? {...row, name: saved.name} : row)));
   setQuery('');
   setNotice(saved.stage === 'submitted' ? 'تم إرسال المسودة للمراجعة.' : 'تم حفظ المسودة.');
  } catch (e) {
   if (e instanceof ServiceError && e.status === 409) {
    clearData();
    setError('تغيّرت المسودة. حدّث قائمة المتاجر وافتح النسخة الحالية.');
   } else if (e instanceof ServiceError && e.status === 400) {
    setError('تحقق من بيانات المسودة.');
   } else {
    setError(explain(e));
   }
  } finally {
   setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, profile, rememberEdit, setBusy, setError, setNotice, setSelected, setStores, setQuery, clearData, explain]);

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
