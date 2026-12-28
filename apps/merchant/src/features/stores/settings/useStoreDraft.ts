import { type productClient, ServiceError, type Session, type Store, type StoreDraft } from '@bthwani/api-client';
import type { AccountState } from '@bthwani/ui/enrollment';
import { useCallback, useState } from 'react';
import { merchantRequestId } from '../../../commands/request-id';
import { readStoreWorkspace } from '../read-store-workspace';

export type DraftIntent = {scope: string; draft: StoreDraft};

type Client = ReturnType<typeof productClient> | null;

type Options = {
 client: Client;
 session: Session | null;
 account: AccountState;
 busy: boolean;
 logoutPending: boolean;
 unresolved: DraftIntent | null;
 retain: (intent: DraftIntent | null) => void;
 setBusy: (busy: boolean) => void;
 setError: (message: string) => void;
 setQuery: (query: string) => void;
 setStores: (stores: Store[]) => void;
 clearData: () => void;
 explain: (error: unknown) => string;
 setPreferredStore: (storeId: number) => void;
 applyWorkspace: (workspace: Awaited<ReturnType<typeof readStoreWorkspace>>) => void;
};

export function useStoreDraft({
 client,
 session,
 account,
 busy,
 logoutPending,
 unresolved,
 retain,
 setBusy,
 setError,
 setQuery,
 setStores,
 clearData,
 explain,
 setPreferredStore,
 applyWorkspace,
}: Options) {
 const [draftName, setDraftName] = useState('');
 const [pending, setLocalPending] = useState<StoreDraft | null>(null);

 const setPending = useCallback((draft: StoreDraft | null) => {
  const scope = session && client?.context(session);
  retain(scope && draft ? {scope, draft} : null);
  setLocalPending(draft);
 }, [client, session, retain]);

 const clearDraft = useCallback(() => {
  setPending(null);
  setDraftName('');
 }, [setPending]);

 const restorePendingDraft = useCallback((activeSession: Session) => {
  if (!unresolved) return;
  if (client?.context(activeSession) !== unresolved.scope) {
   retain(null);
   return;
  }
  setLocalPending(unresolved.draft);
  setDraftName(unresolved.draft.name);
 }, [client, unresolved, retain]);

 const canCreate = !!(session && client?.context(session) && account?.merchantState === 'active') && (!unresolved || !!pending);

 const createDraft = useCallback(async () => {
  if (!client || !session || busy || logoutPending || !canCreate) return;
  setBusy(true);
  setError('');
  clearData();
  setQuery('');
  let created = false;
  try {
   const draft = pending ?? {name: draftName.trim(), requestId: merchantRequestId()};
   setPending(draft);
   const saved = await client.createDraft(session, draft);
   created = true;
   setPreferredStore(saved.id);
   setPending(null);
   setDraftName('');
   const current = await client.list(session);
   setStores(current);
   if (!current.some(row => row.id === saved.id)) throw new ServiceError(404);
   applyWorkspace(await readStoreWorkspace(client, session, saved.id));
  } catch (e) {
   if (created) {
    if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) explain(e);
    setError('تم إنشاء المسودة. حدّث قائمة المتاجر لفتحها.');
    return;
   }
   if (e instanceof ServiceError && [400, 401, 403, 409].includes(e.status)) {
    setPending(null);
    setError(
     e.status === 400
      ? 'تحقق من اسم المتجر.'
      : e.status === 409
       ? 'تعذر تكرار الطلب. حدّث القائمة للتحقق من المتاجر.'
       : explain(e),
    );
   } else {
    setError('تعذر تأكيد النتيجة. حدّث القائمة قبل إنشاء مسودة أخرى.');
   }
  } finally {
   setBusy(false);
  }
 }, [client, session, busy, logoutPending, canCreate, pending, draftName, setBusy, setError, clearData, setQuery, setPending, setPreferredStore, setStores, explain, applyWorkspace]);

 return {
  draftName,
  setDraftName,
  pending,
  setPending,
  canCreate,
  createDraft,
  restorePendingDraft,
  clearDraft,
 };
}
