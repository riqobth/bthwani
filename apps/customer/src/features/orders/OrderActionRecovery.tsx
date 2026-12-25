import { formatMoney } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Row, Stack } from '@bthwani/ui-expo/components';
import { useState } from 'react';
import type { OrderActions } from './useOrderActions';

export function OrderActionRecovery({ actions, busy, onReceipt }: {
  actions: OrderActions; busy: boolean; onReceipt: (id: number) => void;
}) {
  const [confirmDismiss, setConfirmDismiss] = useState<string>();
  const [confirmCancellation, setConfirmCancellation] = useState<string>();
  if (actions.ready && !actions.notice && !actions.commands.length) return null;
  return <Stack gap="sm">
    {actions.notice ? <Banner tone={actions.notice.warning ? 'warning' : 'success'} role="status">
      {actions.notice.text}
    </Banner> : null}
    {!actions.ready && !actions.notice ? <Body role="status">جارٍ التحقق من إجراءات الطلب…</Body> : null}
    {!actions.ready && actions.notice ? <Button variant="secondary" disabled={busy || actions.reading}
      onPress={() => void actions.refresh()}>إعادة التحقق من الإجراءات</Button> : null}
    {actions.commands.map(command => {
      const readback = actions.readbacks[command.requestId];
      const result = readback?.result;
      const unidentifiedPayment = command.kind === 'pay' && readback?.attempt?.state === 'absent' &&
        readback.order?.paymentStatus !== 'unpaid';
      return <Card key={command.requestId} gap="sm" testID={`customer-order-recovery-${command.orderId}`}>
        <Body emphasis="strong">{command.kind === 'pay' ? 'حجز مبلغ' : 'إلغاء'} الطلب رقم {command.orderId}</Body>
        {command.kind === 'pay' ? <Body>{formatMoney(command.totalMinor, command.currency)}</Body> : null}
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
        {actions.canCancelPayment(command) && confirmCancellation === command.requestId ? <Body color="muted">
          {`سيُلغى الطلب رقم ${command.orderId} ويُعاد أي مبلغ حُجز له.`}
        </Body> : null}
        <Row gap="sm" flexWrap="wrap">
          {result === 'retry' ? <Button variant="primary" disabled={busy || actions.reading}
            onPress={() => actions.retry(command)}>إعادة إرسال الإجراء الأصلي</Button> : null}
          <Button variant="secondary" disabled={busy || actions.reading}
            onPress={() => void actions.refresh()}>إعادة التحقق</Button>
          <Button variant="ghost" disabled={busy} onPress={() => onReceipt(command.orderId)}>عرض الإيصال</Button>
          {actions.canCancelPayment(command) ? confirmCancellation === command.requestId ? <>
            <Button variant="secondary" disabled={busy || actions.reading} onPress={() => {
              setConfirmCancellation(undefined); void actions.cancelPendingPayment(command);
            }}>أؤكد إلغاء الطلب وإيقاف الدفع</Button>
            <Button variant="ghost" disabled={busy} onPress={() => setConfirmCancellation(undefined)}>رجوع</Button>
          </> : <Button variant="secondary" disabled={busy || actions.reading}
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
