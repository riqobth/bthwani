import { matchesStoreAvailabilityInput, ServiceError, validStoreAvailabilityInput, type ActiveServiceArea, type productClient, type Session, type SetStoreAvailabilityInput, type Store, type StoreAvailability } from '@bthwani/api-client';
import { useCallback, useMemo, useRef, useState } from 'react';
import { availabilityCommandSlot, retainCurrentAvailability } from './availability-command';

type Options = {
 client: ReturnType<typeof productClient> | null;
 session: Session | null;
 selected: Store | null;
 activeServiceAreas: ActiveServiceArea[] | null;
 busy: boolean;
 logoutPending: boolean;
 isCurrentScope: () => boolean;
 setBusy: (value: boolean) => void;
 setError: (value: string) => void;
 setNotice: (value: string) => void;
 onSessionExpired: () => void;
 onStoreDenied: () => void;
};

export function useStoreAvailability({
 client, session, selected, activeServiceAreas, busy, logoutPending, isCurrentScope,
 setBusy, setError, setNotice, onSessionExpired, onStoreDenied,
}: Options) {
 const [availability, setAvailability] = useState<StoreAvailability | null>(null);
 const [availabilityVerified, setAvailabilityVerified] = useState(true);
 const availabilityScope = client && session ? client.context(session) : undefined;
 const selectedId = selected?.id;
 const availabilitySlot = useMemo(() => availabilityCommandSlot(availabilityScope, selectedId), [availabilityScope, selectedId]);
 const storedAvailability = useMemo(() => availabilitySlot?.read() ?? null, [availabilitySlot]);
 const [availabilityCommand, setAvailabilityCommand] = useState<{
  slot: NonNullable<typeof availabilitySlot>;
  value: SetStoreAvailabilityInput | 'unavailable' | null;
 }>();
 const pendingAvailability = availabilityCommand?.slot === availabilitySlot ? availabilityCommand.value : storedAvailability;
 const availabilityLock = useRef(false);

 const setVerifiedAvailability = useCallback((value: StoreAvailability | null) => {
  setAvailability(value);
  setAvailabilityVerified(value !== null);
 }, []);

 const clearAvailability = useCallback(() => {
  setAvailability(null);
  setAvailabilityVerified(true);
 }, []);

 const invalidateAvailability = useCallback(() => {
  setAvailability(null);
  setAvailabilityVerified(false);
 }, []);

 function forgetAvailability(input: SetStoreAvailabilityInput) {
  if (!availabilitySlot) return;
  availabilitySlot.remove(input.revision);
  setAvailabilityCommand({ slot: availabilitySlot, value: availabilitySlot.read() });
 }

 function resolveAvailability(current: StoreAvailability, input: SetStoreAvailabilityInput, normal = false) {
  setAvailability(current);
  setAvailabilityVerified(true);
  if (BigInt(current.revision) <= BigInt(input.revision)) return false;
  forgetAvailability(input);
  if (!matchesStoreAvailabilityInput(input, current)) {
   setError('تغيّرت إعدادات الاستقبال. نعرض النسخة الحالية لمراجعتها.');
   return true;
  }
  setError('');
  setNotice(
   !normal ? 'تم التحقق من الإعدادات الحالية المطابقة للتغيير.' :
   input.platformCityId !== undefined || input.outsidePlatformHoursPolicy !== undefined ? 'تم حفظ مدينة المتجر وسياسة الإغلاق.' :
   input.serviceAreaIds !== undefined ? 'تم حفظ مناطق التوصيل المخدومة.' :
   input.closedDates !== undefined ? 'تم حفظ تواريخ الإغلاق الاستثنائية.' :
   input.scheduleEnabled !== undefined ? 'تم حفظ ساعات العمل الأسبوعية.' :
   current.acceptingOrders !== availability?.acceptingOrders
    ? (current.acceptingOrders ? 'تم فتح استقبال الطلبات.' : 'تم إيقاف استقبال الطلبات مؤقتًا.')
    : 'تم تحديث طرق الخدمة المتاحة.',
  );
  return true;
 }

 function denyAvailabilityAccess(error: unknown) {
  if (!isCurrentScope() || !(error instanceof ServiceError) || ![401, 403, 404].includes(error.status)) return false;
  setBusy(false);
  // A denied Store read invalidates the cached workspace as well as settings.
  // The scoped command stays in its device slot for a later authorized read.
  if (error.status === 401) {
   onSessionExpired();
   setError('انتهت الجلسة. سجّل الدخول مجددًا.');
  } else {
   onStoreDenied();
   setError('لم يعد الوصول إلى المتجر متاحًا. حدّث قائمة المتاجر للتحقق من صلاحيتك.');
  }
  return true;
 }

 async function readAvailability() {
  if (!client || !session || !selected || !isCurrentScope()) return null;
  try {
   const current = await client.storeAvailability(session, selected.id);
   return isCurrentScope() ? current : null;
  } catch (error) {
   if (!isCurrentScope()) return null;
   setAvailabilityVerified(false);
   if (denyAvailabilityAccess(error)) return null;
   setError('تعذّر التحقق من إعدادات الاستقبال. احتفظنا بالمحاولة للمراجعة.');
   return null;
  }
 }

 async function sendAvailability(input: SetStoreAvailabilityInput, initial: boolean, original = input, retaining = false) {
  if (!client || !session || !selected || !isCurrentScope()) return;
  try {
   const saved = await client.setStoreAvailability(session, selected.id, input);
   if (!isCurrentScope()) return;
   if (retaining && BigInt(saved.revision) > BigInt(original.revision)) {
    setAvailability(saved);
    setAvailabilityVerified(true);
    forgetAvailability(original);
    setNotice('انتهت المحاولة. نعرض الإعدادات الحالية.');
   } else if (!resolveAvailability(saved, original, initial)) {
    setError('لم تتأكد نتيجة التغيير. تحقق من المحاولة.');
   }
  } catch (error) {
   if (!isCurrentScope()) return;
   // A response can fail after the write, and a previous send may still be
   // running. Only an advanced revision resolves the retained command.
   const current = await readAvailability();
   if (!isCurrentScope()) return;
   if (current && !resolveAvailability(current, original)) {
    setError(
     error instanceof ServiceError && [400, 409].includes(error.status)
      ? 'رفض الخادم هذا الإرسال. راجع المحاولة واحتفظ بالإعدادات الحالية لإنهائها.'
      : 'لم تتأكد نتيجة التغيير. تحقق من المحاولة أو أعد إرسالها.',
    );
   }
  }
 }

 async function saveAvailability(input: SetStoreAvailabilityInput) {
  if (
   !client || !session || !selected || !availabilityVerified || busy || logoutPending || !isCurrentScope() ||
   availabilityLock.current || (input.serviceAreaIds !== undefined && activeServiceAreas === null)
  ) return;
  if (!validStoreAvailabilityInput(input)) {
   setError('تحقق من إعدادات الاستقبال.');
   return;
  }
  if (!availabilitySlot || pendingAvailability || !availabilitySlot.write(input)) {
   setError('تعذّر حفظ مرجع آمن للتغيير. لم يُرسل الطلب.');
   return;
  }
  setAvailabilityCommand({ slot: availabilitySlot, value: input });
  availabilityLock.current = true;
  setBusy(true);
  setError('');
  setNotice('');
  try {
   await sendAvailability(input, true);
  } finally {
   availabilityLock.current = false;
   if (isCurrentScope()) setBusy(false);
  }
 }

 async function recoverAvailability(action: 'check' | 'retry' | 'retain') {
  if (
   !client || !session || !selected || !availabilitySlot || !pendingAvailability ||
   pendingAvailability === 'unavailable' || busy || logoutPending || availabilityLock.current || !isCurrentScope()
  ) return;
  const input = pendingAvailability;
  availabilityLock.current = true;
  setBusy(true);
  setError('');
  setNotice('');
  try {
   const current = await readAvailability();
   if (!isCurrentScope()) return;
   if (!current || resolveAvailability(current, input)) return;
   if (current.revision !== input.revision) {
    setError('تعذّر التحقق من تسلسل الإعدادات. أعد المحاولة.');
    return;
   }
   if (action === 'check') {
    setNotice('ما زالت نتيجة التغيير غير محسومة. أعد إرسال التغيير نفسه أو احتفظ بالإعدادات الحالية.');
    return;
   }
   // Advancing the same revision with the current settings fences a delayed
   // original command. The revision check allows only one write to commit.
   await sendAvailability(action === 'retry' ? input : retainCurrentAvailability(current), false, input, action === 'retain');
  } finally {
   availabilityLock.current = false;
   if (isCurrentScope()) setBusy(false);
  }
 }

 async function reloadAvailability() {
  if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
  setBusy(true);
  setError('');
  try {
   const current = await client.storeAvailability(session, selected.id);
   if (!isCurrentScope()) return;
   setAvailability(current);
   setAvailabilityVerified(true);
  } catch (error) {
   if (!isCurrentScope()) return;
   setAvailabilityVerified(false);
   if (denyAvailabilityAccess(error)) return;
   setError('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.');
  } finally {
   if (isCurrentScope()) setBusy(false);
  }
 }

 return {
  availability,
  availabilityVerified,
  pendingAvailability,
  setVerifiedAvailability,
  clearAvailability,
  invalidateAvailability,
  saveAvailability,
  recoverAvailability,
  reloadAvailability,
 };
}
