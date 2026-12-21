import { useCallback, useEffect, useRef, useState } from 'react';
import { AppState } from 'react-native';
import { uuid } from 'expo';
import { router } from 'expo-router';
import {
  ServiceError,
  type ActiveServiceArea,
  type Ride,
  type RequestRideInput,
  type RideStatus,
  type RideVehicleClass,
  type Session,
} from '@bthwani/api-client';
import {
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
import { DeliveryBoard, type Client } from '@bthwani/ui-expo/delivery-board';
import { ServiceAddressChoices, useServiceAddresses } from '../addresses/ServiceAddressChoices';
import { clearServiceCheckpoint, readServiceCheckpoint, saveServiceCheckpoint } from '../service-requests/request-checkpoint';
import { SERVICE_HISTORY_PAGE_SIZE, serviceHistoryPage } from '../service-requests/service-history-search';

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

function RidesContent({ client, session, scope }: { client: Client; session: Session; scope: string }) {
  const [rows, setRows] = useState<Ride[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
  const savedAddresses = useServiceAddresses(client, session);
  const [pickupAreaId, setPickupAreaId] = useState<number>();
  const [dropoffAreaId, setDropoffAreaId] = useState<number>();
  const [pickupAddress, setPickupAddress] = useState('');
  const [dropoffAddress, setDropoffAddress] = useState('');
  const [vehicleClass, setVehicleClass] = useState<RideVehicleClass>('economy');
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [pending, setPending] = useState<PendingRide>();
  const [checkpointId, setCheckpointId] = useState<string>();
  const [restoring, setRestoring] = useState(true);
  const [storageBlocked, setStorageBlocked] = useState(false);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  const sending = useRef(false);
  const [trackingStale, setTrackingStale] = useState(false);
  const [historyQuery, setHistoryQuery] = useState('');
  const [historyLimit, setHistoryLimit] = useState(SERVICE_HISTORY_PAGE_SIZE);
  const [visible, setVisible] = useState(AppState.currentState === 'active');
  const readGeneration = useRef(0);
  const areaDefaultsInitialized = useRef(false);
  const hasActiveRide = !!rows?.some(ride => ['requested','assigned','arrived','in_progress'].includes(ride.status));

  useEffect(() => {
    const subscription = AppState.addEventListener('change', state => {
      if (state !== 'active') readGeneration.current++;
      setVisible(state === 'active');
    });
    return () => subscription.remove();
  }, []);

  useEffect(() => {
    if (!visible || busy || loading || !hasActiveRide) return;
    const generation = ++readGeneration.current;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function poll() {
      try {
        const rides = await client.customerRides(session);
        if (generation !== readGeneration.current) return;
        setRows(rides);
        setTrackingStale(false);
      } catch (e) {
        if (generation !== readGeneration.current) return;
        setTrackingStale(true);
        if (e instanceof ServiceError && [401, 403].includes(e.status)) {
          setRows(null);
          setTrackingStale(false);
          setError('انتهت صلاحية الوصول إلى سجل الرحلات. تحقّق من حسابك وأعد تحميل السجل.');
          return;
        }
      }
      if (generation === readGeneration.current) timer = setTimeout(() => void poll(), 12000);
    }
    timer = setTimeout(() => void poll(), 12000);
    return () => {
      readGeneration.current++;
      clearTimeout(timer);
    };
  }, [client, session, visible, busy, loading, hasActiveRide]);

  const load = useCallback(async (message = '') => {
    readGeneration.current++;
    setTrackingStale(false);
    setLoading(true);
    setError('');
    try {
      const [rides, serviceAreas] = await Promise.all([
        client.customerRides(session),
        client.listActiveServiceAreas(),
      ]);
      setRows(rides);
      setAreas(serviceAreas);
      const firstArea = serviceAreas[0];
      const initialize = !areaDefaultsInitialized.current;
      if (firstArea) areaDefaultsInitialized.current = true;
      setPickupAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
        serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
      setDropoffAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
        serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
      setError(message);
    } catch {
      setRows(null);
      setAreas([]);
      setPickupAreaId(undefined);
      setDropoffAreaId(undefined);
      setError('تعذّر تحميل سجل الرحلات أو مناطق الخدمة. أعد المحاولة.');
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  const acceptReceipt = useCallback((ride: Ride, requestId: string) => {
    setRows(prev => [ride, ...(prev ?? []).filter(item => item.id !== ride.id)]);
    setPending(undefined);
    setPickupAddress('');
    setDropoffAddress('');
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
    const intent = pending ?? {
      requestId: checkpointId ?? uuid.v4(), pickupAreaId, pickupAddress: pickupAddress.trim(),
      dropoffAreaId, dropoffAddress: dropoffAddress.trim(), vehicleClass,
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
    readGeneration.current++;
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
        try {setRows(await client.customerRides(session));} catch {setRows(null);}
      }
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  async function cancelRide(ride: Ride) {
    if (busy) return;
    readGeneration.current++;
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
          const current = await client.customerRides(session);
          setRows(current);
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
      setBusy(false);
    }
  }

  const historyPage = serviceHistoryPage(rows ?? [], historyQuery, historyLimit);
  function searchHistory(value:string) {
    setHistoryQuery(value);
    setHistoryLimit(SERVICE_HISTORY_PAGE_SIZE);
  }

  return (
    <Stack gap="lg" testID="customer-rides-panel">
      <Card elevated>
        <SectionTitle>طلب رحلة ركاب</SectionTitle>
        <Body color="muted">اختر الفئة ونقطتي الانطلاق والوصول. لا يتم فرض أجرة تلقائية في هذه المرحلة الأولية.</Body>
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
          disabled={busy || !!pending} onSelect={item => { setPickupAreaId(item.serviceAreaId); setPickupAddress(item.address); }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الانطلاق</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rp-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (pickupAreaId !== a.serviceAreaId) setPickupAddress(''); setPickupAreaId(a.serviceAreaId); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الانطلاق" value={pickupAddress} onChangeText={setPickupAddress} maxLength={240} disabled={busy || !!pending} />
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للوصول" areaId={dropoffAreaId} address={dropoffAddress}
          disabled={busy || !!pending} onSelect={item => { setDropoffAreaId(item.serviceAreaId); setDropoffAddress(item.address); }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الوصول</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rd-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (dropoffAreaId !== a.serviceAreaId) setDropoffAddress(''); setDropoffAreaId(a.serviceAreaId); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الوصول" value={dropoffAddress} onChangeText={setDropoffAddress} maxLength={240} disabled={busy || !!pending} />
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
        {rows?.length ? <Stack gap="xs">
          <Field label="البحث برقم الرحلة في السجل" value={historyQuery} onChangeText={searchHistory} keyboardType="numeric" />
          <Body size="caption" color="muted">تبقى الرحلات الجارية ظاهرة دائمًا.</Body>
          {historyQuery ? <Button compact variant="ghost" onPress={() => searchHistory('')}>مسح البحث</Button> : null}
          {historyQuery && !historyPage.visible.some(r => ['completed','cancelled'].includes(r.status))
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
              <Body size="caption" color="muted">{`من: ${ride.pickupAddress} · إلى: ${ride.dropoffAddress}`}</Body>
              {ride.status === 'requested' || ride.status === 'assigned' ? (
                <Button compact variant="ghost" disabled={busy} onPress={() => void cancelRide(ride)}>إلغاء الرحلة</Button>
              ) : null}
            </Stack>
          ))
        )}
        {historyPage.hasMore ? <Button variant="secondary" onPress={() => setHistoryLimit(n => n + SERVICE_HISTORY_PAGE_SIZE)}>عرض رحلات سابقة إضافية</Button> : null}
      </Card>
    </Stack>
  );
}

export function CustomerRidesPage({ onLogout }: { onLogout: () => void }) {
  const load = useCallback(async () => [true], []);
  return (
    <DeliveryBoard<boolean>
      enrollmentRole="customer"
      title="نقل الركاب"
      subtitle="اطلب رحلتك وتابع حالتها بشكل مستقل عن طلبات المتاجر."
      empty="خدمة نقل الركاب غير متاحة."
      load={load}
      onLogout={onLogout}
      market={() => <Button variant="ghost" onPress={() => router.replace('/')}>العودة إلى المتاجر</Button>}
      render={([ready], _send, _busy, _commit, reader) =>
        ready && reader.scope ? <RidesContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} /> : <EmptyState role="status" title="خدمة نقل الركاب غير متاحة." />
      }
    />
  );
}
