import { type MerchantAgreementVersion, type productClient, ServiceError, type Session, type Store, type WalletBalance } from '@bthwani/api-client';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';

type Client = ReturnType<typeof productClient> | null;

type Options = {
 client: Client;
 session: Session | null;
 selected: Store | null;
 active: boolean;
 busy: boolean;
 logoutPending: boolean;
 isCurrentScope: () => boolean;
 setBusy: (busy: boolean) => void;
 setError: (message: string) => void;
 setNotice: (message: string) => void;
 explain: (error: unknown) => string;
};

export type AgreementFailure = 'denied' | 'unavailable';

export function useMerchantFinance({client, session, selected, active, busy, logoutPending, isCurrentScope, setBusy, setError, setNotice, explain}: Options) {
 const storeId = selected?.id;
 const scope = useMemo(() => ({client, session, storeId, active, logoutPending}), [client, session, storeId, active, logoutPending]);
 const [wallets, setWallets] = useState<WalletBalance[]>([]);
 const [walletState, setWalletState] = useState<'ready' | 'unavailable'>('unavailable');
 const [agreements, setAgreements] = useState<{scope: typeof scope; storeId: number; versions: MerchantAgreementVersion[]} | null>(null);
 const [agreementFailure, setAgreementFailure] = useState<{scope: typeof scope; storeId: number; reason: AgreementFailure} | null>(null);
 const agreementReads = useRef(0);
 const walletReads = useRef(0);

 const clearAgreementAccess = useCallback(() => {
  agreementReads.current++;
  setAgreements(null);
  setAgreementFailure(null);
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

 const readAgreements = useCallback(async () => {
  if (!client || !session || storeId === undefined || logoutPending || !isCurrentScope()) return;
  const read = ++agreementReads.current;
  setAgreements(null);
  setAgreementFailure(null);
  try {
   const versions = await client.merchantAgreementVersions(session, storeId);
   if (read === agreementReads.current && isCurrentScope()) setAgreements({scope, storeId, versions});
  } catch (e) {
   if (read !== agreementReads.current || !isCurrentScope()) return;
   if (e instanceof ServiceError && e.status === 401) setError(explain(e));
   else setAgreementFailure({scope, storeId, reason: e instanceof ServiceError && [403, 404].includes(e.status) ? 'denied' : 'unavailable'});
  }
 }, [client, session, storeId, logoutPending, isCurrentScope, setError, explain, scope]);

 // Workspace remounts on foreground return; revalidate on each Finance entry.
 const readRef = useRef(readAgreements);
 readRef.current = readAgreements;
 useEffect(() => {
  if (!active || !client || !session || logoutPending || storeId === undefined) return;
  void readRef.current();
  return () => {agreementReads.current++;};
 }, [active, logoutPending, storeId, client, session]);

 const loadAgreements = useCallback(() => {
  if (!busy && active) {setError(''); void readAgreements();}
 }, [busy, active, readAgreements, setError]);

 const consentAgreement = useCallback(async (versionId: string) => {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
  const read = ++agreementReads.current;
  setBusy(true);
  setError('');
  setNotice('');
  setAgreements(null);
  setAgreementFailure(null);
  try {
   await client.consentMerchantAgreementVersion(session, selected.id, versionId);
   if (read !== agreementReads.current || !isCurrentScope()) return;
   const rows = await client.merchantAgreementVersions(session, selected.id);
   if (read !== agreementReads.current || !isCurrentScope()) return;
   if (!rows.some(v => v.versionId === versionId && v.consented)) throw new ServiceError(503);
   setAgreements({scope, storeId: selected.id, versions: rows});
   setNotice('تم تسجيل الموافقة التجريبية؛ تحقق من حالة المراجعة والتفعيل المعروضة.');
  } catch (e) {
   if (read !== agreementReads.current || !isCurrentScope()) return;
   if (e instanceof ServiceError && e.status === 401) {setError(explain(e)); return;}
   try {
    const rows = await client.merchantAgreementVersions(session, selected.id);
    if (read !== agreementReads.current || !isCurrentScope()) return;
    setAgreements({scope, storeId: selected.id, versions: rows});
    if (rows.some(v => v.versionId === versionId && v.consented)) setNotice('تم التحقق من تسجيل الموافقة التجريبية.');
    else if (e instanceof ServiceError && e.status === 409) setError('النسخة منتهية أو تتعارض الموافقة مع دور المراجع. اطلب نسخة جديدة من المالية.');
    else setError('لم تسجل الموافقة بعد. راجع الحالة قبل إعادة المحاولة.');
   } catch (readError) {
    if (read !== agreementReads.current || !isCurrentScope()) return;
    if (readError instanceof ServiceError && readError.status === 401) setError(explain(readError));
    else setAgreementFailure({scope, storeId: selected.id, reason: readError instanceof ServiceError && [403, 404].includes(readError.status) ? 'denied' : 'unavailable'});
    setError('لم يتم تأكيد نتيجة الموافقة. حدّث الاتفاقيات للتحقق قبل إعادة المحاولة.');
   }
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }, [client, session, selected, busy, logoutPending, isCurrentScope, setBusy, setError, setNotice, explain, scope]);

 return {
  wallets,
  setWallets,
  walletState,
  agreements: agreements?.scope === scope && active ? agreements : null,
  agreementFailure: agreementFailure?.scope === scope && active ? agreementFailure : null,
  clearAgreementAccess,
  clearWallets,
  loadWallets,
  refreshWallets,
  loadAgreements,
  consentAgreement,
 };
}
