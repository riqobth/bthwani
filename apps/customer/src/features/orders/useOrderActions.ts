import { InsufficientWalletBalanceError,isDefiniteWriteRejection, type Order, type Session, type OrderCancellationPreview } from '@bthwani/api-client';
import type { ProductClient as Client } from '@bthwani/api-client';
import {useDeviceActionVerification} from '@bthwani/ui/device-action';
import * as SecureStore from 'expo-secure-store';
import { uuid } from 'expo';
import { useCallback, useEffect, useRef, useState } from 'react';
import { Platform } from 'react-native';
import {
  canCancelPendingPayment, canDismissPaymentReview, classifyOrderAction, classifyOrderPaymentAttempt,
  makeOrderAction, readOrderActions, removeOrderAction, saveOrderAction, supersedePaymentWithCancellation,
  type OrderAction, type OrderActionKind, type OrderActionResult, type PaymentAttempt,
} from './order-action';

const web = Platform.OS === 'web';
const partition = web ? (typeof window === 'undefined' ? '' : window.location.origin) :
  JSON.stringify([process.env.EXPO_PUBLIC_API_URL, process.env.EXPO_PUBLIC_IDENTITY_URL]);
const keychain = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
const slot = {
  read: (key: string) => (web ? globalThis.sessionStorage.getItem(key) : SecureStore.getItem(key, keychain)) || null,
  write: (key: string, value: string | null) => {
    if (web) {
      if (value === null) globalThis.sessionStorage.removeItem(key);
      else globalThis.sessionStorage.setItem(key, value);
    } else SecureStore.setItem(key, value ?? '', keychain);
  },
};
type Readback = { result: OrderActionResult; order: Order | null; attempt?: PaymentAttempt };
type Notice = { text: string; warning: boolean; orderId?:number };
const confirmed = (a: OrderAction) => a.kind === 'cancel'
  ? `حالة الطلب رقم ${a.orderId} ملغاة.` : `حالة دفع الطلب رقم ${a.orderId} مؤكدة.`;


// Checkpoints survive screen changes and reloads. Only an authorized read can
// establish the outcome of an interrupted write.
export function useOrderActions(client: Client, session: Session, scope: string) {
  const verifyDeviceAction=useDeviceActionVerification();
  const [commands, setCommands] = useState<OrderAction[]>([]);
  const [readbacks, setReadbacks] = useState<Record<string, Readback>>({});
  const [notice, setNotice] = useState<Notice>();
  const [ready, setReady] = useState(false);
  const [reading, setReading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [version, setVersion] = useState(0);
  const live = useRef(false);
  const generation = useRef(0);
  const writing = useRef(false);
  const current = useCallback(() => live.current && client.context(session) === scope, [client, session, scope]);

  const refresh = useCallback(async () => {
    if (!current() || writing.current) return;
    const attempt = ++generation.current;
    const valid = () => current() && attempt === generation.current;
    setReading(true);
    setReadbacks({});
    try {
      const saved = readOrderActions(slot, scope, partition);
      if (!valid()) return;
      setCommands(saved);
      setReady(true);
      const next: Record<string, Readback> = {};
      for (const command of saved) {
        let order: Order | null = null;
        let payment: PaymentAttempt | undefined;
        try { order = await client.customerOrderByID(session, command.orderId, true, true); } catch {}
        if (order && command.kind === 'pay') {
          try { payment = await client.customerOrderPaymentAttempt(session, command.orderId, command.requestId); } catch {}
        }
        if (!valid()) return;
        const result = command.kind === 'pay' ? classifyOrderPaymentAttempt(command, order, payment) :
          classifyOrderAction(command, order);
        if (result === 'confirmed' || result === 'stopped') {
          removeOrderAction(slot, scope, partition, command);
          setNotice(result === 'confirmed' ? { text: confirmed(command), warning: false, orderId:command.kind==='cancel'?command.orderId:undefined } :
            { text: `تغيّرت حالة الطلب رقم ${command.orderId} ولم يعد الإجراء الأصلي متاحًا. راجع الإيصال.`, warning: true });
        } else {
          next[command.requestId] = { result, order, attempt: payment };
        }
      }
      if (!valid()) return;
      setReadbacks(next);
      setCommands(readOrderActions(slot, scope, partition));
    } catch {
      if (valid()) {
        setReady(false);
        setNotice({ text: 'تعذّر قراءة إجراءات الطلب المحفوظة. أعد التحقق قبل الدفع أو الإلغاء.', warning: true });
      }
    } finally {
      if (valid()) setReading(false);
    }
  }, [client, session, scope, current]);

  useEffect(() => {
    live.current = true;
    void refresh();
    return () => { live.current = false; ++generation.current; };
  }, [refresh]);

  async function send(command: OrderAction, order: Order, retrying: boolean, preview?: OrderCancellationPreview) {
    if (!current() || writing.current) return;
    writing.current = true;
    ++generation.current;
    setBusy(true); setReading(false); setNotice(undefined);
    let sent = false;
    try {
      // Check the exact order again before a retry or initial write.
      const latest = await client.customerOrderByID(session, command.orderId, true, true);
      if (!current()) return;
      const payment = command.kind === 'pay' ?
        await client.customerOrderPaymentAttempt(session, command.orderId, command.requestId) : undefined;
      if (!current()) return;
      const result = command.kind === 'pay' ? classifyOrderPaymentAttempt(command, latest, payment) :
        classifyOrderAction(command, latest);
      // A changed projection needs a fresh review. The saved command remains
      // available for explicit recovery when its original terms still apply.
      if (result !== 'retry' || !latest || order.revision !== latest.revision) {
        // A newly saved command has never been sent. Retain checkpoints only
        // for retries, where an earlier write may still have an unknown result.
        if (!retrying) removeOrderAction(slot, scope, partition, command);
        if (current()) setNotice({text:'تغيّرت حالة الطلب أو شروطه. راجع الإيصال قبل المتابعة.',warning:true});
        return;
      }
      if(command.kind==='cancel') {
        const fresh=await client.customerOrderCancellationPreview(session,command.orderId);
        if(!current()||!preview||!fresh.allowed||fresh.orderId!==command.orderId||fresh.revision!==latest.revision||
           fresh.revision!==preview.revision||fresh.policyVersion!==preview.policyVersion||fresh.effect!==preview.effect) {
          if(current())setNotice({text:'تغيّرت شروط الإلغاء. راجع الطلب قبل التأكيد مجددًا.',warning:true});
          if(!retrying)removeOrderAction(slot,scope,partition,command);
          return;
        }
      }
      if(command.kind==='pay'&&!await verifyDeviceAction()){
        if(!retrying)removeOrderAction(slot, scope, partition, command);
        if(current())setNotice({text:'لم يكتمل تحقق الجهاز. لم يُرسل الدفع.',warning:true});
        return;
      }
      if(!current())return;
      sent = true;
      if (command.kind === 'pay') await client.pay(session, latest, command.requestId);
      else await client.cancel(session, latest);
      removeOrderAction(slot, scope, partition, command);
      if (current()) setNotice({ text: confirmed(command), warning: false, orderId:command.kind==='cancel'?command.orderId:undefined });
    } catch (error) {
      // A first, explicit rejection is definitive. An interrupted request or
      // a rejected retry keeps the original checkpoint for readback.
      if (!sent && !retrying) {
        try { removeOrderAction(slot,scope,partition,command); } catch {}
        if(current())setNotice({text:'تعذّر التحقق من الطلب قبل الإرسال. أعد المحاولة بعد المراجعة.',warning:true});
      } else if (sent && !retrying && isDefiniteWriteRejection(error)) {
        try {
          removeOrderAction(slot, scope, partition, command);
          if (current()) setNotice({ text: command.kind === 'pay'
            ? error instanceof InsufficientWalletBalanceError
              ? 'الرصيد غير كافٍ لحجز المبلغ. اشحن المحفظة ثم أعد الدفع.'
              : 'لم يُقبل حجز المبلغ. راجع حالة الطلب وشروطه.'
            : 'لم يُقبل الإلغاء. راجع حالة الطلب.', warning: true });
        } catch {}
      } else if (current()) {
        setNotice({ text: 'لم تتأكد النتيجة. نتحقق من حالة الطلب قبل أي إعادة إرسال.', warning: true });
      }
    } finally {
      writing.current = false;
      if (current()) {
        setBusy(false); setVersion(v => v + 1);
        void refresh();
      }
    }
  }

  function start(order: Order, kind: OrderActionKind, preview?:OrderCancellationPreview) {
    if (!current() || !ready || writing.current || (kind==='cancel' && (!preview?.allowed||preview.orderId!==order.id||preview.revision!==order.revision))) return;
    try {
      const command = makeOrderAction(order, kind, uuid.v4());
      saveOrderAction(slot, scope, partition, command);
      setCommands(readOrderActions(slot, scope, partition));
      void send(command, order, false, preview);
    } catch {
      setNotice({ text: 'تعذّر حفظ الإجراء أو يوجد إجراء معلّق للطلب. أعد التحقق أولًا.', warning: true });
      void refresh();
    }
  }

  function retry(command: OrderAction, preview?:OrderCancellationPreview) {
    const readback = readbacks[command.requestId];
    if (!current() || !ready || writing.current || readback?.result !== 'retry' || !readback.order) return;
    void send(command, readback.order, true, preview);
  }

  function canDismiss(command: OrderAction) {
    const readback = readbacks[command.requestId];
    return !!readback && canDismissPaymentReview(command, readback.order, readback.attempt);
  }

  function canCancelPayment(command: OrderAction) {
    const readback = readbacks[command.requestId];
    return !!readback && canCancelPendingPayment(command, readback.order, readback.attempt);
  }

  async function cancelPendingPayment(command: OrderAction, preview:OrderCancellationPreview) {
    if (!current() || writing.current || !canCancelPayment(command) || !preview.allowed || preview.orderId!==command.orderId) return;
    writing.current = true;
    ++generation.current;
    setBusy(true); setReading(false); setNotice(undefined);
    let replacement: OrderAction | undefined;
    let latest: Order | null = null;
    try {
      latest = await client.customerOrderByID(session, command.orderId, true, true);
      const payment = await client.customerOrderPaymentAttempt(session, command.orderId, command.requestId);
      if (!current() || !canCancelPendingPayment(command, latest, payment) || latest.revision!==preview.revision) return;
      const fresh=await client.customerOrderCancellationPreview(session,command.orderId);
      if(!current()||!fresh.allowed||fresh.revision!==preview.revision||fresh.policyVersion!==preview.policyVersion||fresh.effect!==preview.effect)return;
      const cancellation = makeOrderAction(latest, 'cancel', uuid.v4());
      // Persist the confirmed cancellation before sending it. A delayed payment
      // either wins the order lock and is released, or loses to cancellation.
      supersedePaymentWithCancellation(slot, scope, partition, command, cancellation);
      replacement = cancellation;
      setCommands(saved => saved.map(a => a.orderId === command.orderId && a.requestId === command.requestId ? cancellation : a));
    } catch {
      if (current()) setNotice({ text: 'تعذّر حفظ الإلغاء. احتفظنا بمتابعة الدفع الأصلية وأعدنا التحقق.', warning: true });
      replacement = undefined;
    } finally {
      writing.current = false;
      if (current()) { setBusy(false); if (!replacement) void refresh(); }
    }
    if (current() && replacement && latest) void send(replacement, latest, true, preview);
  }

  async function dismiss(command: OrderAction) {
    if (!current() || writing.current || !canDismiss(command)) return;
    writing.current = true;
    ++generation.current;
    setBusy(true);
    try {
      const order = await client.customerOrderByID(session, command.orderId, true, true);
      const payment = await client.customerOrderPaymentAttempt(session, command.orderId, command.requestId);
      if (current() && canDismissPaymentReview(command, order, payment)) {
        removeOrderAction(slot, scope, partition, command);
        setNotice({ text: 'أُغلقت متابعة الدفع بعد مراجعة حالة الطلب.', warning: false });
      }
    } catch {
      if (current()) setNotice({ text: 'تعذّر التحقق من متابعة الدفع. أعد المحاولة.', warning: true });
    } finally {
      writing.current = false;
      if (current()) { setBusy(false); void refresh(); }
    }
  }

  return { commands, readbacks, notice, ready, reading, busy, version, refresh, start, retry,
    canDismiss, dismiss, canCancelPayment, cancelPendingPayment };
}

export type OrderActions = ReturnType<typeof useOrderActions>;
