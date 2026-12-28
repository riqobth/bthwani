import { type MerchantAgreementVersion, type productClient, ServiceError, type Session, type Store, type WalletBalance } from '@bthwani/api-client';
import { useCallback, useRef, useState } from 'react';

type Client = ReturnType<typeof productClient> | null;

type Options = {
 client: Client;
 session: Session | null;
 selected: Store | null;
 busy: boolean;
 logoutPending: boolean;
 isCurrentScope: () => boolean;
 setBusy: (busy: boolean) => void;
 setError: (message: string) => void;
 setNotice: (message: string) => void;
 explain: (error: unknown) => string;
};

export function useMerchantFinance({client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, setNotice, explain}: Options) {
 const [wallets, setWallets] = useState<WalletBalance[]>([]);
 const [walletState, setWalletState] = useState<'ready' | 'unavailable'>('unavailable');
 const [agreements, setAgreements] = useState<{storeId: number; versions: MerchantAgreementVersion[]} | null>(null);
 const agreementReads = useRef(0);
 const walletReads = useRef(0);

 const clearAgreementAccess = useCallback(() => {
  agreementReads.current++;
  setAgreements(null);
 }, []);

 const clearWallets = useCallback(() => {
  walletReads.current++;
  setWallets([]);
  setWalletState('unavailable');
 }, []);

 const loadWallets = useCallback(async (api: NonNullable<Client>, activeSession: Session) => {
  const read = ++walletReads.current;
  try {
   const rows = await api.merchantWallets(activeSession);
   if (read !== walletReads.current) return;
   setWallets(rows);
   setWalletState('ready');
  } catch {
   if (read !== walletReads.current) return;
   setWallets([]);
   setWalletState('unavailable');
  }
 }, []);

 const refreshWallets = useCallback(async () => {
  if (!client || !session || busy || logoutPending) return;
  setBusy(true);
  try {
   await loadWallets(client, session);
  } finally {
   setBusy(false);
  }
 }, [client, session, busy, logoutPending, setBusy, loadWallets]);

 const loadAgreements = useCallback(async () => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
  const read = ++agreementReads.current;
  setBusy(true);
  setError('');
  setAgreements(null);
  try {
   const versions = await client.merchantAgreementVersions(session, selected.id);
   if (read === agreementReads.current && isCurrentScope()) setAgreements({storeId: selected.id, versions});
  } catch (e) {
   if (read === agreementReads.current && isCurrentScope()) setError(explain(e));
  } finally {
   if (read === agreementReads.current && isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, explain]);

 const consentAgreement = useCallback(async (versionId: string) => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
  const read = ++agreementReads.current;
  setBusy(true);
  setError('');
  setNotice('');
  setAgreements(null);
  try {
   await client.consentMerchantAgreementVersion(session, selected.id, versionId);
   if (read !== agreementReads.current || !isCurrentScope()) return;
   const rows = await client.merchantAgreementVersions(session, selected.id);
   if (read !== agreementReads.current || !isCurrentScope()) return;
   if (!rows.some(v => v.versionId === versionId && v.consented)) throw new ServiceError(503);
   setAgreements({storeId: selected.id, versions: rows});
   setNotice('تم تسجيل الموافقة التجريبية؛ تحقق من حالة المراجعة والتفعيل المعروضة.');
  } catch (e) {
   if (read !== agreementReads.current || !isCurrentScope()) return;
   if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) setError(explain(e));
   else if (e instanceof ServiceError && e.status === 409) setError('النسخة منتهية أو الموافقة متعارضة. حدّث الاتفاقيات.');
   else setError('لم يتم تأكيد نتيجة الموافقة. حدّث الاتفاقيات للتحقق قبل إعادة المحاولة.');
  } finally {
   if (read === agreementReads.current && isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, setNotice, explain]);

 return {
  wallets,
  setWallets,
  walletState,
  agreements,
  clearAgreementAccess,
  clearWallets,
  loadWallets,
  refreshWallets,
  loadAgreements,
  consentAgreement,
 };
}
