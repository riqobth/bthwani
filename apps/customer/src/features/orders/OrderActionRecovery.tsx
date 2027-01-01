import { formatMoney } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Row, Stack } from '@bthwani/ui/components';
import { useState } from 'react';
import type { OrderActions } from './useOrderActions';
import type {ProductClient,Session} from '@bthwani/api-client';
import {CancellationReview} from './CancellationReview';

export function OrderActionRecovery({ actions, busy, onReceipt,client,session }: {
  client:ProductClient;session:Session;
  actions: OrderActions; busy: boolean; onReceipt: (id: number) => void;
}) {
  const [retryCancellation,setRetryCancellation]=useState<string>();
  const [confirmDismiss, setConfirmDismiss] = useState<string>();
  const [confirmCancellation, setConfirmCancellation] = useState<string>();
  if (actions.ready && !actions.notice && !actions.commands.length) return null;
  return <Stack gap="sm">
    {actions.notice ? <Banner tone={actions.notice.warning ? 'warning' : 'success'} role="status">
      {actions.notice.text}
    </Banner> : null}
    {actions.notice?.orderId?<Button variant="secondary" disabled={busy}
      onPress={()=>onReceipt(actions.notice!.orderId!)}>عرض الطلب الملغى وخيارات الطلب الجديد</Button>:null}
    {!actions.ready && !actions.notice ? <Body role="status">جارٍ التحقق من إجراءات الطلب…</Body> : null}
    {!actions.ready && actions.notice ? <Button variant="secondary" disabled={busy || actions.reading}
      onPress={() => void actions.refresh()}>إعادة التحقق من الإجراءات</Button> : null}
    {actions.commands.map(command => {
      const readback = actions.readbacks[command.requestId];
      const result = readback?.result;
      const unidentifiedPayment = command.kind === 'pay' && readback?.attempt?.state === 'absent' &&
        readback.order?.paymentStatus !== 'unpaid';
      const reviewedOrder=readback?.order;
      const split=reviewedOrder?.revision===command.revision&&reviewedOrder.totalMinor===command.totalMinor&&
        reviewedOrder.currency===command.currency?reviewedOrder.paymentSplit:undefined;
      return <Card key={command.requestId} gap="sm" testID={`customer-order-recovery-${command.orderId}`}>
        <Body emphasis="strong">{command.kind === 'pay' ? 'متابعة دفع' : 'إلغاء'} الطلب رقم {command.orderId}</Body>
        {command.kind === 'pay' ? <Body>إجمالي الطلب · {formatMoney(command.totalMinor, command.currency)}</Body> : null}
        {command.kind==='pay'&&split?<Body>حصة المحفظة · {formatMoney(split.walletMinor,command.currency)}</Body>:null}
        <Banner tone="warning" role="status">
          {actions.reading ? 'جارٍ قراءة حالة الطلب الأصلية…' :
            result === 'retry' ? 'لم تتأكد النتيجة بعد. يمكنك إعادة إرسال الإجراء الأصلي بعد مراجعة الحالة.' :
            unidentifiedPayment ? 'لا يمكن ربط حالة الدفع بهذا الإجراء. راجع الإيصال أو تواصل مع الدعم. لن يُعاد إرسال الدفع.' :
            result === 'review' ? 'تغيّرت تفاصيل الطلب. راجع الإيصال أو تواصل مع الدعم للتحقق من النتيجة.' :
            'تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.'}
        </Banner>
        {result === 'retry' ? <Body color="muted">
          {command.kind === 'pay' ? 'لا يزال الطلب غير مدفوع في آخر قراءة.' : 'لا يزال الإلغاء متاحًا في آخر قراءة.'}
        </Body> : null}
        {actions.canDismiss(command) ? <Body color="muted">
          راجع إيصال الطلب وسجل الدفع قبل إغلاق المتابعة.
        </Body> : null}
        {readback?.order && ((command.kind==='cancel'&&retryCancellation===command.requestId)||
          (actions.canCancelPayment(command)&&confirmCancellation===command.requestId)) ?
          <CancellationReview client={client} session={session} order={readback.order} busy={busy||actions.reading}
           onBack={()=>{setConfirmCancellation(undefined);setRetryCancellation(undefined)}}
           onConfirm={preview=>{setConfirmCancellation(undefined);setRetryCancellation(undefined);
            if(command.kind==='cancel')actions.retry(command,preview);else void actions.cancelPendingPayment(command,preview)}}/> : null}
        <Row gap="sm" flexWrap="wrap">
          {result === 'retry' && command.kind==='pay' ? <Button variant="primary" disabled={busy || actions.reading}
            onPress={() => actions.retry(command)}>إعادة إرسال الإجراء الأصلي</Button> : null}
          {result==='retry'&&command.kind==='cancel'&&retryCancellation!==command.requestId?<Button variant="primary" disabled={busy||actions.reading} onPress={()=>setRetryCancellation(command.requestId)}>مراجعة الإلغاء قبل إعادة الإرسال</Button>:null}
          <Button variant="secondary" disabled={busy || actions.reading}
            onPress={() => void actions.refresh()}>إعادة التحقق</Button>
          <Button variant="ghost" disabled={busy} onPress={() => onReceipt(command.orderId)}>عرض الإيصال</Button>
          {actions.canCancelPayment(command) && confirmCancellation!==command.requestId ? <Button variant="secondary" disabled={busy || actions.reading}
            onPress={() => setConfirmCancellation(command.requestId)}>إلغاء الطلب وإيقاف الدفع</Button> : null}
          {actions.canDismiss(command) ? confirmDismiss === command.requestId ? <>
            <Button variant="secondary" disabled={busy || actions.reading} onPress={() => {
              setConfirmDismiss(undefined); void actions.dismiss(command);
            }}>أؤكد إغلاق المتابعة بعد المراجعة</Button>
            <Button variant="ghost" disabled={busy} onPress={() => setConfirmDismiss(undefined)}>رجوع</Button>
          </> : <Button variant="secondary" disabled={busy || actions.reading}
            onPress={() => setConfirmDismiss(command.requestId)}>إغلاق متابعة الدفع</Button> : null}
        </Row>
      </Card>;
    })}
  </Stack>;
}
