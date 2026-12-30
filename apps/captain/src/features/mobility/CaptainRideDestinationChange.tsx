import { useState } from 'react';
import { formatMoney, moneyInputText, parseMoneyInput, type CaptainRide } from '@bthwani/api-client';
import { Body, Button, Field, Stack } from '@bthwani/ui/components';
import { DirectionsButton } from '../delivery/navigation/DirectionsButton';
import type { Commit } from '@bthwani/ui/delivery-board';

export function CaptainRideDestinationChange({ ride, busy, commit }: { ride: CaptainRide; busy: boolean; commit: Commit }) {
  const change = 'destinationChange' in ride ? ride.destinationChange : undefined;
  const [amount, setAmount] = useState(() => change ? moneyInputText(change.basis.estimatedTotalMinor ?? change.basis.minimumFareMinor, change.original.currency) ?? '' : '');
  if (!change) return null;
  const minor = parseMoneyInput(amount, change.original.currency);
  return <Stack gap="xs">
    <Body emphasis="strong">طلب تغيير الوجهة</Body>
    <Body>الوجهة الأصلية · {change.original.address}</Body>
    <Body>الوجهة المطلوبة · {change.destination.address}</Body>
    {change.state === 'requested' && change.destination.latitude != null && change.destination.longitude != null ?
      <DirectionsButton context={`ride-destination:${change.id}`} destination={`${change.destination.latitude},${change.destination.longitude}`}
        busy={busy} label="عرض اتجاهات الوجهة المطلوبة عند التوقف بأمان" /> : null}
    {change.destination.accessNote ? <Body color="muted">تفاصيل الوصول · {change.destination.accessNote}</Body> : null}
    <Body>الأجرة الأصلية · {formatMoney(change.original.fareMinor, change.original.currency)}</Body>
    <Body color="muted">{{
      requested: 'بانتظار عرضك', proposed: 'بانتظار موافقة الراكب', accepted: 'تم اعتماد التغيير',
      declined: 'رُفض التغيير', support: 'أُحيلت الحالة إلى الدعم', expired: 'انتهت صلاحية الطلب',
    }[change.state]}</Body>
    {change.state === 'requested' ? <>
      <Body color="muted">تقدير المسار المخطط · {formatMoney(change.basis.estimatedTotalMinor ?? change.basis.minimumFareMinor, change.original.currency)}</Body>
      <Body color="muted">تُحدّد مستحقات الكابتن عند مراجعة التسوية المالية.</Body>
      <Body color="muted">{change.basis.basisSummary} · سقف العرض {formatMoney(change.ceilingMinor, change.original.currency)}</Body>
      <Field label="الأجرة المعدلة المقترحة" value={amount} onChangeText={setAmount} keyboardType="decimal-pad" disabled={busy} />
      <Button disabled={busy || minor === null || minor < 1 || minor > change.ceilingMinor} onPress={() => {
        if (minor === null || minor < 1 || minor > change.ceilingMinor) return;
        commit(async (client, session) => {
          const result = await client.changeRideDestination(session, ride.id, {
            id: change.id, revision: change.baseRevision, action: 'propose', amountMinor: minor,
          });
          return `تم إرسال الأجرة المعدلة للرحلة #${result.rideId}.`;
        }, 'تغيّرت حالة الطلب أو انتهت صلاحيته. راجع الرحلة المحدّثة.');
      }}>إرسال عرض الأجرة المعدلة</Button>
    </> : null}
    {change.proposalMinor != null ? <Body>الأجرة المقترحة · {formatMoney(change.proposalMinor, change.original.currency)}</Body> : null}
  </Stack>;
}
