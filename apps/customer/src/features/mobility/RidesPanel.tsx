import { useCallback, useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import {
  ServiceError,
  parseCoordinatePairInput,
  formatMoney,
  type ActiveServiceArea,
  type Ride,
  type RequestRideInput,
  type RideStatus,
  type RideVehicleClass,
  type Session,
} from '@bthwani/api-client';
import {
  AssignedVehicleLabel,
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
} from '@bthwani/ui-expo/components';
import type { Client } from '@bthwani/ui-expo/delivery-board';
import { LocationPinPicker } from '../addresses/LocationPinPicker';
import { ServiceAddressChoices, savedAddressPin, useServiceAddresses } from '../addresses/ServiceAddressChoices';
import { clearServiceCheckpoint, readServiceCheckpoint, saveServiceCheckpoint } from '../service-requests/request-checkpoint';
import { useServiceHistory } from '../service-requests/useServiceHistory';
import { readServiceRefresh } from '../service-requests/service-history-search';
import { useServiceRequestPolling } from '../service-requests/useServiceRequestPolling';

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};
const classOptions: RideVehicleClass[] = ['economy', 'comfort', 'motorcycle'];

const statusMeta: Record<RideStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'بانتظار كابتن', tone: 'warning' },
  assigned: { label: 'تم قبول الرحلة', tone: 'accent' },
  arrived: { label: 'وصل الكابتن', tone: 'accent' },
  in_progress: { label: 'الرحلة جارية', tone: 'accent' },
  completed: { label: 'مكتملة', tone: 'success' },
  cancelled: { label: 'ملغاة', tone: 'neutral' },
};

type PendingRide = RequestRideInput & { requestId: string };
type FareReview = { id: number; revision: number; amount: number; currency: string };

function RideRating({ ride, client, session, onUpdated, onDenied }: {
  ride: Ride; client: Client; session: Session; onUpdated: (ride: Ride) => void; onDenied: () => void;
}) {
  const [selected, setSelected] = useState<number>();
  const [saved, setSaved] = useState<number>();
  const [message, setMessage] = useState('');
  const [blocked, setBlocked] = useState(false);
  const [busy, setBusy] = useState(false);
  const sending = useRef(false);

  async function recover() {
    try {
      const page = await client.customerRideHistory(session, { id: ride.id });
      const current = [...page.active, ...page.items].find(item => item.id === ride.id);
      if (!current || current.status !== 'completed') throw new ServiceError(503);
      onUpdated(current);
      if (current.rating != null) setSaved(current.rating);
      setBlocked(false);
      setSelected(undefined);
      setMessage(current.rating != null ? 'تم التحقق من التقييم المحفوظ.' : 'لم يظهر تقييم محفوظ. اختر تقييمك مجددًا.');
    } catch (error) {
      if (error instanceof ServiceError && [401, 403].includes(error.status)) onDenied();
      setBlocked(true);
      setMessage('تعذّر التحقق من التقييم. أعد التحقق قبل المحاولة.');
    }
  }

  async function submit() {
    if (sending.current || blocked || selected == null) return;
    sending.current = true;
    setBusy(true);
    setMessage('');
    try {
      const receipt = await client.rateCustomerRide(session, ride.id, selected);
      onUpdated(receipt);
      setSaved(selected);
      setSelected(undefined);
    } catch (error) {
      if (error instanceof ServiceError && [401, 403].includes(error.status)) onDenied();
      else await recover();
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  return <Stack gap="xs">
    {saved != null || ride.rating != null ? <Body>{`تقييم الرحلة: ${saved ?? ride.rating} من 5`}</Body> : <>
      <Body>قيّم الرحلة من 1 إلى 5</Body>
      <Row gap="xs" flexWrap="wrap">
        {[1, 2, 3, 4, 5].map(value => <Button key={value} compact disabled={busy || blocked} selected={selected === value}
          variant={selected === value ? 'primary' : 'secondary'} onPress={() => { setSelected(value); setMessage(''); }}>
          {String(value)}
        </Button>)}
      </Row>
      {selected != null && !blocked ? <Button disabled={busy} onPress={() => void submit()}>{`تأكيد تقييم ${selected} من 5`}</Button> : null}
      {blocked ? <Button disabled={busy} variant="secondary" onPress={async () => {
        if (sending.current) return;
        sending.current = true;
        setBusy(true);
        try { await recover(); } finally { sending.current = false; setBusy(false); }
      }}>إعادة التحقق من التقييم</Button> : null}
    </>}
    {message ? <Body role="status" color="muted">{message}</Body> : null}
  </Stack>;
}

export function RidesContent({ client, session, scope }: { client: Client; session: Session; scope: string }) {
  const [rows, setRows] = useState<Ride[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
  const savedAddresses = useServiceAddresses(client, session);
  const [pickupAreaId, setPickupAreaId] = useState<number>();
  const [dropoffAreaId, setDropoffAreaId] = useState<number>();
  const [pickupAddress, setPickupAddress] = useState('');
  const [pickupAccessNote, setPickupAccessNote] = useState('');
  const [pickupLat, setPickupLat] = useState('');
  const [pickupLng, setPickupLng] = useState('');
  const [dropoffAddress, setDropoffAddress] = useState('');
  const [dropoffAccessNote, setDropoffAccessNote] = useState('');
  const [dropoffLat, setDropoffLat] = useState('');
  const [dropoffLng, setDropoffLng] = useState('');
  function changePickupLocation(areaId: number | undefined, address: string) {
    if (areaId !== pickupAreaId || address !== pickupAddress) {
      setPickupLat('');
      setPickupLng('');
      setPickupAccessNote('');
    }
    setPickupAreaId(areaId);
    setPickupAddress(address);
  }

  function changeDropoffLocation(areaId: number | undefined, address: string) {
    if (areaId !== dropoffAreaId || address !== dropoffAddress) {
      setDropoffLat('');
      setDropoffLng('');
      setDropoffAccessNote('');
    }
    setDropoffAreaId(areaId);
    setDropoffAddress(address);
  }

  const [vehicleClass, setVehicleClass] = useState<RideVehicleClass>('economy');
  const [busy, setBusy] = useState(false);
  const [fareReview, setFareReview] = useState<FareReview>();
  const [cancelReview, setCancelReview] = useState<{ id: number; revision: number }>();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [pending, setPending] = useState<PendingRide>();
  const [checkpointId, setCheckpointId] = useState<string>();
  const [restoring, setRestoring] = useState(true);
  const [storageBlocked, setStorageBlocked] = useState(false);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  const sending = useRef(false);
  const areaDefaultsInitialized = useRef(false);
  const hasActiveRide = !!rows?.some(ride => ['requested','assigned','arrived','in_progress'].includes(ride.status));
  const fetchPage = useCallback((query?: {before?:number;id?:number}) => client.customerRideHistory(session,query), [client, session]);
  const history = useServiceHistory<Ride>(fetchPage,rows,setRows);
  const { denyAccess } = history;
  const fetchRides = useCallback(async () => {
    return readServiceRefresh(fetchPage,rows);
  }, [fetchPage,rows]);
  const onRideDenied = useCallback(() => {
    denyAccess();
    setError('انتهت صلاحية الوصول إلى سجل الرحلات. تحقّق من حسابك وأعد تحميل السجل.');
  }, [denyAccess]);
  const { trackingStale, reset: resetPolling } = useServiceRequestPolling({
    enabled: !busy && !loading && !restoring && hasActiveRide,
    fetchRows: fetchRides,
    onRows: history.refreshRows,
    onDenied: onRideDenied,
  });

  const load = useCallback(async (message = '') => {
    resetPolling();
    setLoading(true);
    setError('');
    try {
      const [ridesRes, areasRes] = await Promise.allSettled([
        fetchPage(),
        client.listActiveServiceAreas(),
      ]);
      const errors: string[] = [];
      if (ridesRes.status === 'fulfilled') {
        history.firstPage(ridesRes.value);
      } else {
        setRows(null);
        errors.push('تعذّر تحميل سجل الرحلات.');
      }
      if (areasRes.status === 'fulfilled') {
        const serviceAreas = areasRes.value;
        setAreas(serviceAreas);
        const firstArea = serviceAreas[0];
        const initialize = !areaDefaultsInitialized.current;
        if (firstArea) areaDefaultsInitialized.current = true;
        setPickupAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
          serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
        setDropoffAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
          serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
      } else {
        setAreas([]);
        setPickupAreaId(undefined);
        setDropoffAreaId(undefined);
        errors.push('تعذّر تحميل مناطق الخدمة.');
      }
      setError(errors.length ? `${errors.join(' ')} أعد المحاولة.` : message);
    } finally {
      setLoading(false);
    }
  }, [client, resetPolling, fetchPage, history.firstPage]);

  useEffect(() => {
    void load();
  }, [load]);

  const acceptReceipt = useCallback((ride: Ride, requestId: string) => {
    setRows(prev => [ride, ...(prev ?? []).filter(item => item.id !== ride.id)]);
    setPending(undefined);
    setPickupAddress('');
    setPickupAccessNote('');
    setPickupLat('');
    setPickupLng('');
    setDropoffAddress('');
    setDropoffAccessNote('');
    setDropoffLat('');
    setDropoffLng('');
    setNotice(`تم تأكيد طلب الرحلة #${ride.id}.`);
    setError('');
    try {
      clearServiceCheckpoint('ride', scope, requestId);
      setCheckpointId(undefined);
      setStorageBlocked(false);
      setRecoveryMessage('');
    } catch {
      setStorageBlocked(true);
      setRecoveryMessage('تم تأكيد الرحلة وتعذّر تنظيف المحاولة المحفوظة.');
    }
  }, [scope]);

  const restore = useCallback(async () => {
    setRestoring(true);
    setRecoveryMessage('');
    try {
      let id: string | undefined;
      try {
        id = readServiceCheckpoint('ride', scope);
        setStorageBlocked(false);
      } catch {
        setStorageBlocked(true);
        setRecoveryMessage('تعذّر قراءة المحاولة المحفوظة. لا يمكن بدء رحلة جديدة قبل استعادتها.');
        return;
      }
      setCheckpointId(id);
      if (!id) return;
      const receipt = await client.getRideSubmission(session, id);
      if (receipt) acceptReceipt(receipt, id);
      else setRecoveryMessage('لم يظهر الطلب المحفوظ بعد. يمكنك إعادة إدخال بياناته وإرسال المحاولة نفسها.');
    } catch {
      setStorageBlocked(true);
      setRecoveryMessage('تعذّر التحقق من الطلب المحفوظ. أعد قراءة حالته دون إعادة إرساله.');
    } finally {
      setRestoring(false);
    }
  }, [acceptReceipt, client, scope, session]);

  useEffect(() => { void restore(); }, [restore]);

  async function submit() {
    if (busy || restoring || storageBlocked || sending.current || !pickupAreaId || !dropoffAreaId) return;
    if (!pickupAddress.trim() || !dropoffAddress.trim()) {
      setError('أدخل نقطة الانطلاق والوجهة.');
      return;
    }
    const parsedPickupPin = parseCoordinatePairInput(pickupLat, pickupLng);
    if (!pending && parsedPickupPin === 'invalid') {
      setError('أدخل خط عرض وخط طول صالحين معًا للانطلاق، أو اتركهما فارغين.');
      return;
    }
    const parsedDropoffPin = parseCoordinatePairInput(dropoffLat, dropoffLng);
    if (!pending && parsedDropoffPin === 'invalid') {
      setError('أدخل خط عرض وخط طول صالحين معًا للوصول، أو اتركهما فارغين.');
      return;
    }
    const intent = pending ?? {
      requestId: checkpointId ?? uuid.v4(), pickupAreaId, pickupAddress: pickupAddress.trim(),
      dropoffAreaId, dropoffAddress: dropoffAddress.trim(), vehicleClass,
      ...(pickupAccessNote.trim() ? { pickupAccessNote: pickupAccessNote.trim() } : {}),
      ...(parsedPickupPin !== 'invalid' && parsedPickupPin.lat !== null && parsedPickupPin.lng !== null
        ? { pickupLatitude: parsedPickupPin.lat, pickupLongitude: parsedPickupPin.lng }
        : {}),
      ...(dropoffAccessNote.trim() ? { dropoffAccessNote: dropoffAccessNote.trim() } : {}),
      ...(parsedDropoffPin !== 'invalid' && parsedDropoffPin.lat !== null && parsedDropoffPin.lng !== null
        ? { dropoffLatitude: parsedDropoffPin.lat, dropoffLongitude: parsedDropoffPin.lng }
        : {}),
    };
    try {
      const saved = readServiceCheckpoint('ride', scope);
      if (saved && !checkpointId) {
        await restore();
        return;
      }
      saveServiceCheckpoint('ride', scope, intent.requestId);
    } catch {
      setStorageBlocked(true);
      setRecoveryMessage('تعذّر حفظ معرّف المحاولة على الجهاز؛ لم يُرسل الطلب.');
      return;
    }
    setCheckpointId(intent.requestId);
    setPending(intent);
    setRecoveryMessage('');
    sending.current = true;
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const created = await client.requestRide(session, intent);
      acceptReceipt(created, intent.requestId);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 400) {
        setPending(undefined);
        await load('لم يُقبل طلب الرحلة. راجع البيانات ومناطق الخدمة المحدّثة.');
      } else if (e instanceof ServiceError && e.status === 403) {
        setPending(undefined);
        setError('لم يُقبل طلب الرحلة. تحقّق من البيانات وأهلية الحساب.');
      } else if (e instanceof ServiceError && e.status === 409) {
        setError('تعذّر مطابقة المحاولة مع الطلب الأصلي. تحقّق من حالته المحفوظة.');
      } else {
        setError('لم يتأكد إرسال الطلب. راجع سجل الرحلات قبل إعادة المحاولة.');
        try {history.firstPage(await fetchPage());} catch {setRows(null);}
      }
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  async function approveFare(review: FareReview) {
    if (sending.current || busy) return;
    sending.current = true;
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.approveCustomerRideFare(session, review.id, review.revision);
      if (updated.fareMinor !== review.amount || updated.fareCurrency !== review.currency) {
        throw new ServiceError(503);
      }
      setRows(prev => (prev ?? []).map(item => item.id === updated.id ? updated : item));
      setFareReview(undefined);
      setNotice('تمت الموافقة على أجرة الرحلة.');
    } catch (_e) {
      try {
        const page = await fetchPage({ id: review.id });
        const current = [...page.active, ...page.items];
        history.refreshRows(current);
        const updated = current.find(item => item.id === review.id);
        if (updated?.fareApproved && updated.fareMinor === review.amount && updated.fareCurrency === review.currency) {
          setFareReview(undefined);
          setNotice('تمت الموافقة على أجرة الرحلة.');
        } else if (updated?.status === 'requested' && !updated.fareApproved &&
          (updated.revision !== review.revision || updated.fareMinor !== review.amount || updated.fareCurrency !== review.currency)) {
          setError('تغيّرت تفاصيل الرحلة. راجع الأجرة المحدّثة قبل الموافقة.');
        } else {
          setFareReview(undefined);
          setError('لم تتأكد الموافقة. راجع الأجرة والحالة المحدّثتين قبل المحاولة.');
        }
      } catch {
        setFareReview(undefined);
        setRows(null);
        setError('تعذّر التحقق من الموافقة. أعد تحميل السجل للتحقق قبل المحاولة.');
      }
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  async function cancelRide(ride: Ride) {
    if (sending.current || busy || cancelReview?.id !== ride.id || cancelReview.revision !== ride.revision) return;
    sending.current = true;
    setCancelReview(undefined);
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.cancelCustomerRide(session, ride.id, { revision: ride.revision });
      setRows(prev => (prev ?? []).map(item => (item.id === updated.id ? updated : item)));
      setNotice(`تم إلغاء الرحلة #${updated.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت حالة الرحلة. تم تحديث القائمة.');
      } else if (e instanceof ServiceError && [400, 401, 403, 404, 422].includes(e.status)) {
        if ([401, 403].includes(e.status)) setRows(null);
        setError('لم يُقبل إلغاء الرحلة. تحقّق من صلاحية الحساب وحالة الطلب.');
      } else {
        try {
          const page = await fetchPage({id:ride.id});
          const current=[...page.active,...page.items];
          history.refreshRows(current);
          if (current.some(item => item.id === ride.id && item.status === 'cancelled')) {
            setNotice(`تم إلغاء الرحلة #${ride.id}.`);
          } else {
            setError('لم يتأكد إلغاء الطلب. راجع الحالة المحدّثة قبل إعادة المحاولة.');
          }
        } catch {
          setRows(null);
          setError('لم يتأكد إلغاء الطلب وتعذّر تحديث السجل. أعد تحميل السجل للتحقق.');
        }
      }
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  const historyPage = {visible:history.visible};
  const historyQuery=history.query;
  function searchHistory(value:string) { history.setQuery(value); }

  return (
    <Stack gap="lg" testID="customer-rides-panel">
      <Card elevated>
        <SectionTitle>طلب رحلة ركاب</SectionTitle>
        <Body color="muted">اختر الفئة ونقطتي الانطلاق والوصول. ستراجع الأجرة التي يحددها فريق التشغيل قبل عرض الرحلة على الكباتن.</Body>
        <Row gap="xs" flexWrap="wrap">
          {classOptions.map(option => (
            <Button
              key={option}
              compact
              selected={vehicleClass === option}
              variant={vehicleClass === option ? 'tonal' : 'secondary'}
              disabled={busy || !!pending}
              onPress={() => setVehicleClass(option)}
            >
              {classLabels[option]}
            </Button>
          ))}
        </Row>
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للانطلاق" areaId={pickupAreaId} address={pickupAddress}
          latitude={pickupLat} longitude={pickupLng}
          disabled={busy || !!pending} onSelect={item => {
            const [lat,lng]=savedAddressPin(item);
            if(pickupLat!==lat||pickupLng!==lng)setPickupAccessNote('');
            changePickupLocation(item.serviceAreaId, item.address);
            setPickupLat(lat);setPickupLng(lng);
          }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الانطلاق</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rp-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (pickupAreaId !== a.serviceAreaId) changePickupLocation(a.serviceAreaId, ''); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الانطلاق" value={pickupAddress} onChangeText={address => changePickupLocation(pickupAreaId, address)} maxLength={240} disabled={busy || !!pending} />
        <Field label="تفاصيل الوصول للانطلاق (اختياري)" value={pickupAccessNote} onChangeText={setPickupAccessNote} maxLength={160} disabled={busy || !!pending} />
        <LocationPinPicker locationKey={JSON.stringify([pickupAreaId, pickupAddress])} label="اختيار نقطة الانطلاق من الخريطة"
          latitudeLabel="خط عرض الانطلاق (اختياري)" longitudeLabel="خط طول الانطلاق (اختياري)"
          disabled={busy || !!pending} latitude={pickupLat} longitude={pickupLng}
          onSelect={(lat, lng) => { setPickupLat(lat); setPickupLng(lng); }} />
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للوصول" areaId={dropoffAreaId} address={dropoffAddress}
          latitude={dropoffLat} longitude={dropoffLng}
          disabled={busy || !!pending} onSelect={item => {
            const [lat,lng]=savedAddressPin(item);
            if(dropoffLat!==lat||dropoffLng!==lng)setDropoffAccessNote('');
            changeDropoffLocation(item.serviceAreaId, item.address);
            setDropoffLat(lat);setDropoffLng(lng);
          }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الوصول</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rd-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (dropoffAreaId !== a.serviceAreaId) changeDropoffLocation(a.serviceAreaId, ''); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الوصول" value={dropoffAddress} onChangeText={address => changeDropoffLocation(dropoffAreaId, address)} maxLength={240} disabled={busy || !!pending} />
        <Field label="تفاصيل الوصول للوجهة (اختياري)" value={dropoffAccessNote} onChangeText={setDropoffAccessNote} maxLength={160} disabled={busy || !!pending} />
        <LocationPinPicker locationKey={JSON.stringify([dropoffAreaId, dropoffAddress])} label="اختيار نقطة الوصول من الخريطة"
          latitudeLabel="خط عرض الوصول (اختياري)" longitudeLabel="خط طول الوصول (اختياري)"
          disabled={busy || !!pending} latitude={dropoffLat} longitude={dropoffLng}
          onSelect={(lat, lng) => { setDropoffLat(lat); setDropoffLng(lng); }} />
        <Body size="caption" color="muted">يمكنك إدخال الإحداثيات يدويًا دون الحاجة لصلاحية موقع الجهاز.</Body>
        {savedAddresses.failed ? <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button> : null}
        <Button variant="primary" disabled={busy || restoring || storageBlocked || !pickupAreaId || !dropoffAreaId} onPress={() => void submit()}>
          {pending ? 'إعادة محاولة الطلب نفسه' : 'طلب الرحلة'}
        </Button>
        {recoveryMessage ? <Banner tone="warning" role="status">{recoveryMessage}</Banner> : null}
        {checkpointId || storageBlocked ? <Button variant="secondary" disabled={busy || restoring} onPress={() => void restore()}>تحقّق من حالة طلب الرحلة المحفوظ</Button> : null}
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
        {!loading && rows === null ? <Button variant="secondary" onPress={()=>void load()}>إعادة تحميل بيانات الرحلات</Button> : null}
      </Card>

      <Card>
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>سجل الرحلات</SectionTitle>
          <Button compact variant="ghost" disabled={loading || busy} onPress={() => void load()}>تحديث</Button>
        </Row>
        {trackingStale ? <Banner tone="warning" role="status">تعذّر تحديث حالة الرحلات. أعد المحاولة أو انتظر التحديث التلقائي.</Banner> : null}
        {history.denied ? <Stack gap="xs"><Body role="alert" color="warning">انتهت صلاحية الوصول إلى سجل الرحلات.</Body>
          <Button variant="secondary" onPress={()=>void load()}>إعادة تحميل سجل الرحلات</Button></Stack> : null}
        {rows?.length ? <Stack gap="xs">
          <Field label="البحث برقم الرحلة في السجل" value={historyQuery} onChangeText={searchHistory} keyboardType="numeric" />
          <Body size="caption" color="muted">تبقى الرحلات الجارية ظاهرة دائمًا.</Body>
          {history.lookupPending ? <Body role="status" color="muted">جارٍ البحث في السجل…</Body> : null}
          {history.lookupFailed ? <Stack gap="xs"><Body role="alert" color="warning">تعذّر البحث في السجل.</Body>
            <Button compact variant="ghost" onPress={history.retryLookup}>إعادة البحث</Button></Stack> : null}
          {historyQuery ? <Button compact variant="ghost" onPress={() => searchHistory('')}>مسح البحث</Button> : null}
          {historyQuery && !history.lookupPending && !history.lookupFailed && !historyPage.visible.some(r => ['completed','cancelled'].includes(r.status))
            ? <Body role="status" color="muted">لا توجد رحلات سابقة مطابقة للبحث.</Body> : null}
        </Stack> : null}
        {loading && !rows ? (
          <SkeletonCard lines={2} />
        ) : rows === null ? null : rows.length === 0 ? (
          <EmptyState role="status" title="لا توجد رحلات بعد." description="اطلب أول رحلة ركاب من النموذج أعلاه." />
        ) : (
          historyPage.visible.map(ride => (
            <Stack key={ride.id} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
              <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
                <ItemTitle>{`رحلة #${ride.id}`}</ItemTitle>
                <Row gap="xs" flexWrap="wrap">
                  <Badge tone="neutral">{classLabels[ride.vehicleClass]}</Badge>
                  <Badge tone={statusMeta[ride.status].tone}>{statusMeta[ride.status].label}</Badge>
                </Row>
              </Row>
              <AssignedVehicleLabel vehicle={ride.assignedVehicle}/>
              <Body size="caption" color="muted">{`من: ${ride.pickupAddress} · إلى: ${ride.dropoffAddress}`}</Body>
              {ride.pickupAccessNote ? <Body size="caption" color="muted">{`تفاصيل الانطلاق: ${ride.pickupAccessNote}`}</Body> : null}
              {ride.pickupLatitude != null && ride.pickupLongitude != null ? (
                <Body size="caption" color="muted">{`إحداثيات الانطلاق: ${ride.pickupLatitude.toFixed(5)}, ${ride.pickupLongitude.toFixed(5)}`}</Body>
              ) : null}
              {ride.dropoffAccessNote ? <Body size="caption" color="muted">{`تفاصيل الوصول: ${ride.dropoffAccessNote}`}</Body> : null}
              {ride.dropoffLatitude != null && ride.dropoffLongitude != null ? (
                <Body size="caption" color="muted">{`إحداثيات الوصول: ${ride.dropoffLatitude.toFixed(5)}, ${ride.dropoffLongitude.toFixed(5)}`}</Body>
              ) : null}
              {ride.status === 'completed' ? (
                <Stack gap="xs">
                  <ItemTitle>إيصال الرحلة</ItemTitle>
                  {ride.fareApproved && ride.fareMinor != null && ride.fareCurrency ? (
                    <Body>{`الأجرة النهائية: ${formatMoney(ride.fareMinor, ride.fareCurrency)}`}</Body>
                  ) : <Body color="muted">الأجرة النهائية غير متاحة في السجل.</Body>}
                  <Body size="caption" color="muted">لا يثبت هذا الإيصال تحصيل الدفع.</Body>
                </Stack>
              ) : ride.fareMinor != null && ride.fareCurrency ? (
                <Body>{`الأجرة: ${formatMoney(ride.fareMinor, ride.fareCurrency)}`}</Body>
              ) : ride.status === 'requested' ? <Body color="muted">بانتظار تحديد الأجرة.</Body> : null}
              {ride.status === 'completed' ? <RideRating ride={ride} client={client} session={session}
                onUpdated={updated => setRows(previous => (previous ?? []).map(item => item.id === updated.id ? updated : item))}
                onDenied={onRideDenied} /> : null}
              {ride.status === 'requested' && ride.fareMinor != null && ride.fareCurrency && !ride.fareApproved ? (
                fareReview?.id === ride.id && fareReview.revision === ride.revision &&
                  fareReview.amount === ride.fareMinor && fareReview.currency === ride.fareCurrency ? (
                  <Stack gap="xs">
                    <Body>{`تأكيد الموافقة على ${formatMoney(fareReview.amount, fareReview.currency)}؟`}</Body>
                    <Button disabled={busy} onPress={() => void approveFare(fareReview)}>تأكيد الموافقة على الأجرة</Button>
                    <Button variant="ghost" disabled={busy} onPress={() => setFareReview(undefined)}>رجوع</Button>
                  </Stack>
                ) : <Stack gap="xs">
                  {fareReview?.id === ride.id ? <Body role="status" color="muted">
                    {fareReview.amount !== ride.fareMinor || fareReview.currency !== ride.fareCurrency
                      ? `تغيّرت الأجرة من ${formatMoney(fareReview.amount, fareReview.currency)} إلى ${formatMoney(ride.fareMinor, ride.fareCurrency)}. راجع الأجرة الجديدة.`
                      : 'تغيّرت تفاصيل الرحلة. راجع الأجرة مجددًا قبل الموافقة.'}
                  </Body> : null}
                  <Button variant="primary" disabled={busy} onPress={() => {
                    setError('');
                    setFareReview({
                      id: ride.id, revision: ride.revision, amount: ride.fareMinor!, currency: ride.fareCurrency!,
                    });
                  }}>مراجعة الأجرة</Button>
                </Stack>
              ) : null}
              {ride.status === 'requested' && ride.fareApproved ? <Body color="muted">تمت الموافقة على الأجرة.</Body> : null}
              {ride.status === 'requested' || ride.status === 'assigned' ? (
                cancelReview?.id === ride.id && cancelReview.revision === ride.revision ? (
                  <Stack gap="xs">
                    <Body>هل تريد تأكيد إلغاء هذه الرحلة؟</Body>
                    <Button disabled={busy} onPress={() => void cancelRide(ride)}>تأكيد إلغاء الرحلة</Button>
                    <Button compact variant="ghost" disabled={busy} onPress={() => setCancelReview(undefined)}>الاحتفاظ بالرحلة</Button>
                  </Stack>
                ) : <Stack gap="xs">
                  {cancelReview?.id === ride.id ? <Body role="status" color="muted">تغيّرت حالة الرحلة. راجعها قبل تأكيد الإلغاء.</Body> : null}
                  <Button compact variant="ghost" disabled={busy} onPress={() => setCancelReview({ id: ride.id, revision: ride.revision })}>إلغاء الرحلة</Button>
                </Stack>
              ) : null}
            </Stack>
          ))
        )}
        {history.pageError ? <Body role="alert" color="warning">تعذّر تحميل سجل إضافي. أعد المحاولة.</Body> : null}
        {!historyQuery && history.more ? <Button variant="secondary" disabled={history.loadingMore} onPress={() => void history.loadMore()}>عرض رحلات سابقة إضافية</Button> : null}
      </Card>
    </Stack>
  );
}
