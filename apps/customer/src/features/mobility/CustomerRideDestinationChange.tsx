import { useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import {
  formatMoney, parseCoordinatePairInput, type ActiveServiceArea, type CustomerAddress,
  type ProductClient, type Ride, type RideDestinationChange, type RideDestinationCommand, type Session,
} from '@bthwani/api-client';
import { Banner, Body, Button, Field, Row, Stack } from '@bthwani/ui/components';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
import { ServiceAddressChoices } from '../addresses/ServiceAddressChoices';
import { savedAddressPin } from '../addresses/saved-address-pin';
import { changeTransportArea, changeTransportLocation, emptyTransportLocation } from '../transport/transport-locations';

export function CustomerRideDestinationChange({ ride, client, session, areas, addresses, onUpdated }: {
  ride: Ride; client: ProductClient; session: Session; areas: ActiveServiceArea[];
  addresses: CustomerAddress[]; onUpdated: (ride: Ride) => void;
}) {
  const [change, setChange] = useState<RideDestinationChange | undefined>(ride.destinationChange);
  const [editing, setEditing] = useState(false);
  const [location, setLocation] = useState(() => emptyTransportLocation(ride.dropoffAreaId));
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [uncertain, setUncertain] = useState<string>();
  const requestId = useRef<string | undefined>(undefined);
  const sending = useRef(false);
  useEffect(() => { setChange(ride.destinationChange); }, [ride.destinationChange]);

  async function refreshRide() {
    try {
      const page = await client.customerRideHistory(session, { id: ride.id });
      const updated = [...page.active, ...page.items].find(item => item.id === ride.id);
      if (updated) onUpdated(updated);
    } catch { /* The active ride refresh will retry. */ }
  }

  async function send(command: RideDestinationCommand) {
    if (sending.current) return;
    sending.current = true; setBusy(true); setMessage(''); setUncertain(undefined);
    try {
      const result = await client.changeRideDestination(session, ride.id, command);
      setChange(result); setEditing(false); requestId.current = undefined;
      setMessage('تم حفظ الإجراء.'); await refreshRide();
    } catch {
      try {
        const result = await client.rideDestinationChange(session, ride.id, command.id);
        const expected = { request: 'requested', propose: 'proposed', accept: 'accepted', decline: 'declined', support: 'support' }[command.action];
        if (result && (result.state === expected || ['accepted','declined','support','expired'].includes(result.state))) {
          setChange(result); setEditing(false); requestId.current = undefined;
          setMessage('تمت استعادة حالة الطلب.'); await refreshRide();
        } else {
          setUncertain(command.id); setMessage('لم يتأكد الإجراء. تحقّق من حالته قبل إعادة المحاولة.');
        }
      } catch {
        setUncertain(command.id); setMessage('تعذّر التحقق من الإجراء. أعد قراءة حالته.');
      }
    } finally { sending.current = false; setBusy(false); }
  }

  async function recover() {
    if (!uncertain || sending.current) return;
    setBusy(true);
    try {
      const result = await client.rideDestinationChange(session, ride.id, uncertain);
      if (result) { setChange(result); setEditing(false); requestId.current = undefined; await refreshRide(); }
      setUncertain(undefined);
      setMessage(result ? 'تمت استعادة حالة الطلب.' : 'لم يظهر الطلب بعد. يمكنك إعادة المحاولة بالبيانات نفسها.');
    } catch { setMessage('تعذّر التحقق من الإجراء. أعد قراءة حالته.'); }
    finally { setBusy(false); }
  }

  const coords = parseCoordinatePairInput(location.latitude, location.longitude);
  const active = change?.state === 'requested' || change?.state === 'proposed';
  const canRequest = !!location.areaId && areas.some(a => a.serviceAreaId === location.areaId) &&
    !!location.address.trim() && coords !== 'invalid' && coords.lat !== null && coords.lng !== null;
  const decide = (action: 'accept' | 'decline' | 'support') => {
    if (change) void send({ id: change.id, revision: change.baseRevision, action });
  };
  return <Stack gap="xs">
    {change ? <>
      <Body emphasis="strong">تغيير الوجهة</Body>
      <Body>الوجهة الأصلية · {change.original.address}</Body>
      <Body>الوجهة المقترحة · {change.destination.address}</Body>
      <Body>الأجرة الأصلية · {formatMoney(change.original.fareMinor, change.original.currency)}</Body>
      <Body color="muted">تقدير المسار المخطط · {formatMoney(change.basis.estimatedTotalMinor ?? change.basis.minimumFareMinor, change.original.currency)}</Body>
      <Body size="caption" color="muted">{change.basis.basisSummary}</Body>
      {change.proposalMinor != null ? <>
        <Body emphasis="strong">الأجرة الجديدة · {formatMoney(change.proposalMinor, change.original.currency)}</Body>
        <Body color="muted">حسابك هو الطرف الموافق على الأجرة. لا ينفّذ هذا الإجراء تحصيلًا ماليًا، ولم تُحدّد حصة التمويل أو أجر الكابتن للتسوية بعد.</Body>
        <Body color="muted">الفرق · {formatMoney(Math.abs(change.proposalMinor-change.original.fareMinor), change.original.currency)}
          {change.proposalMinor < change.original.fareMinor ? ' أقل' : change.proposalMinor > change.original.fareMinor ? ' أكثر' : ''}</Body>
      </> : null}
      <Body color="muted">{{
        requested: 'بانتظار عرض الكابتن', proposed: 'راجع الوجهة والأجرة قبل الموافقة',
        accepted: 'تم اعتماد الوجهة والأجرة الجديدتين', declined: 'رُفض التغيير وتبقى الوجهة الأصلية',
        support: `أُحيلت الحالة إلى الدعم #${change.supportCaseId}`, expired: 'انتهت صلاحية الطلب',
      }[change.state]}</Body>
      {active && !uncertain ? <>
        {change.state === 'proposed' ? <Button disabled={busy} onPress={() => decide('accept')}>الموافقة على الوجهة والأجرة الجديدة</Button> : null}
        <Button variant="secondary" disabled={busy} onPress={() => decide('decline')}>رفض التغيير ومتابعة الوجهة الأصلية بأمان</Button>
        <Button variant="ghost" disabled={busy} onPress={() => decide('support')}>متابعة الوجهة الأصلية غير آمنة، طلب الدعم</Button>
      </> : null}
    </> : null}
    {!active && !editing && !uncertain ? <Button variant="secondary" disabled={busy} onPress={() => {
      requestId.current = uuid.v4(); setLocation(emptyTransportLocation(ride.dropoffAreaId)); setEditing(true); setMessage('');
    }}>طلب تغيير الوجهة</Button> : null}
    {editing ? <Stack gap="xs">
      <Body emphasis="strong">الوجهة الجديدة</Body>
      <ServiceAddressChoices addresses={addresses} areas={areas} label="استخدام عنوان محفوظ للوجهة الجديدة"
        areaId={location.areaId} address={location.address} latitude={location.latitude} longitude={location.longitude}
        disabled={busy || !!uncertain} onSelect={item => {
          const [latitude, longitude] = savedAddressPin(item);
          setLocation({ areaId: item.serviceAreaId, address: item.address, latitude, longitude, accessNote: '' });
        }} />
      <Row gap="xs" flexWrap="wrap">{areas.map(area => <Button key={area.serviceAreaId} compact
        selected={location.areaId === area.serviceAreaId} disabled={busy || !!uncertain}
        variant={location.areaId === area.serviceAreaId ? 'tonal' : 'secondary'}
        onPress={() => setLocation(current => changeTransportArea(current, area.serviceAreaId))}>
        {area.cityName} — {area.serviceAreaName}
      </Button>)}</Row>
      <Field label="عنوان الوجهة الجديدة" value={location.address} disabled={busy || !!uncertain}
        onChangeText={address => setLocation(current => changeTransportLocation(current, current.areaId, address))} maxLength={240} />
      <Field label="تفاصيل الوصول (اختياري)" value={location.accessNote} disabled={busy || !!uncertain}
        onChangeText={accessNote => setLocation(current => ({ ...current, accessNote }))} maxLength={160} />
      <LocationPinPicker locationKey={JSON.stringify([location.areaId,location.address])}
        label="اختيار نقطة الوجهة الجديدة" latitudeLabel="خط عرض الوجهة الجديدة" longitudeLabel="خط طول الوجهة الجديدة"
        latitude={location.latitude} longitude={location.longitude} disabled={busy || !!uncertain}
        onSelect={(latitude, longitude) => setLocation(current => ({ ...current, latitude, longitude }))} />
      <Body color="muted">سيعرض الكابتن الأجرة المعدلة لتوافق عليها قبل تغيير الرحلة.</Body>
      <Button disabled={busy || !!uncertain || !canRequest} onPress={() => {
        if (!requestId.current || !location.areaId || coords === 'invalid' || coords.lat === null || coords.lng === null) return;
        void send({ id: requestId.current, revision: ride.revision, action: 'request', destination: {
          areaId: location.areaId, address: location.address.trim(), latitude: coords.lat, longitude: coords.lng,
          ...(location.accessNote.trim() ? { accessNote: location.accessNote.trim() } : {}),
        } });
      }}>إرسال طلب تغيير الوجهة</Button>
      <Button variant="ghost" disabled={busy || !!uncertain} onPress={() => setEditing(false)}>إغلاق</Button>
    </Stack> : null}
    {message ? <Banner tone={uncertain ? 'warning' : 'success'} role="status">{message}</Banner> : null}
    {uncertain ? <Button variant="secondary" disabled={busy} onPress={() => void recover()}>التحقق من حالة التغيير</Button> : null}
  </Stack>;
}
