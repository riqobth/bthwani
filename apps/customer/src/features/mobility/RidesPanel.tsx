import { useCallback, useEffect, useRef, useState } from 'react';
import { AppState } from 'react-native';
import { router } from 'expo-router';
import {
  ServiceError,
  type ActiveServiceArea,
  type Ride,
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

function RidesContent({ client, session }: { client: Client; session: Session }) {
  const [rows, setRows] = useState<Ride[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
  const [pickupAreaId, setPickupAreaId] = useState<number>();
  const [dropoffAreaId, setDropoffAreaId] = useState<number>();
  const [pickupAddress, setPickupAddress] = useState('');
  const [dropoffAddress, setDropoffAddress] = useState('');
  const [vehicleClass, setVehicleClass] = useState<RideVehicleClass>('economy');
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [trackingStale, setTrackingStale] = useState(false);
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

  async function submit() {
    if (busy || !pickupAreaId || !dropoffAreaId) return;
    if (!pickupAddress.trim() || !dropoffAddress.trim()) {
      setError('أدخل نقطة الانطلاق والوجهة.');
      return;
    }
    readGeneration.current++;
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const created = await client.requestRide(session, {
        pickupAreaId,
        pickupAddress: pickupAddress.trim(),
        dropoffAreaId,
        dropoffAddress: dropoffAddress.trim(),
        vehicleClass,
      });
      setRows(prev => [created, ...(prev ?? [])]);
      setPickupAddress('');
      setDropoffAddress('');
      setNotice(`تم إرسال طلب الرحلة #${created.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 400) {
        await load('لم يُقبل طلب الرحلة. راجع البيانات ومناطق الخدمة المحدّثة.');
      } else if (e instanceof ServiceError && e.status === 403) {
        setError('لم يُقبل طلب الرحلة. تحقّق من البيانات وأهلية الحساب.');
      } else {
        setError('لم يتأكد إرسال الطلب. راجع سجل الرحلات قبل إعادة المحاولة.');
        try {setRows(await client.customerRides(session));} catch {setRows(null);}
      }
    } finally {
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
      } else {
        setError('تعذّر إلغاء الرحلة.');
      }
    } finally {
      setBusy(false);
    }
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
              disabled={busy}
              onPress={() => setVehicleClass(option)}
            >
              {classLabels[option]}
            </Button>
          ))}
        </Row>
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الانطلاق</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rp-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} onPress={() => setPickupAreaId(a.serviceAreaId)}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الانطلاق" value={pickupAddress} onChangeText={setPickupAddress} maxLength={240} disabled={busy} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الوصول</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`rd-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} onPress={() => setDropoffAreaId(a.serviceAreaId)}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الوصول" value={dropoffAddress} onChangeText={setDropoffAddress} maxLength={240} disabled={busy} />
        <Button variant="primary" disabled={busy || !pickupAreaId || !dropoffAreaId} onPress={() => void submit()}>
          طلب الرحلة
        </Button>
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
        {loading && !rows ? (
          <SkeletonCard lines={2} />
        ) : rows === null ? null : rows.length === 0 ? (
          <EmptyState role="status" title="لا توجد رحلات بعد." description="اطلب أول رحلة ركاب من النموذج أعلاه." />
        ) : (
          rows.map(ride => (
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
        ready ? <RidesContent client={reader.client} session={reader.session} /> : <EmptyState role="status" title="خدمة نقل الركاب غير متاحة." />
      }
    />
  );
}
