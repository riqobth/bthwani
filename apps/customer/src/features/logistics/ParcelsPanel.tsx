import { useCallback, useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import { AppState } from 'react-native';
import { router } from 'expo-router';
import {
  ServiceError,
  formatMoney,
  parcelQuoteExpired,
  parcelQuoteTimeLabel,
  type ActiveServiceArea,
  type CreateParcelRequestInput,
  type ParcelRequest,
  type ParcelStatus,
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

const statusMeta: Record<ParcelStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'طلب جديد', tone: 'warning' },
  quoted: { label: 'تم التسعير', tone: 'accent' },
  accepted: { label: 'مقبول', tone: 'accent' },
  in_transit: { label: 'في الطريق', tone: 'accent' },
  delivered: { label: 'تم التسليم', tone: 'success' },
  cancelled: { label: 'ملغي', tone: 'neutral' },
};

type PendingParcel = CreateParcelRequestInput & { requestId: string };
function ParcelsContent({ client, session, scope }: { client: Client; session: Session; scope: string }) {
  const [pending, setPending] = useState<PendingParcel>();
  const [checkpointId, setCheckpointId] = useState<string>();
  const [restoring, setRestoring] = useState(true);
  const [storageBlocked, setStorageBlocked] = useState(false);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  const sending = useRef(false);
  const areaDefaultsInitialized = useRef(false);

  const [rows, setRows] = useState<ParcelRequest[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
  const savedAddresses = useServiceAddresses(client, session);
  const [pickupAreaId, setPickupAreaId] = useState<number>();
  const [dropoffAreaId, setDropoffAreaId] = useState<number>();
  const [pickupAddress, setPickupAddress] = useState('');
  const [dropoffAddress, setDropoffAddress] = useState('');
  const [recipientName, setRecipientName] = useState('');
  const [description, setDescription] = useState('');
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [trackingStale, setTrackingStale] = useState(false);
  const [quoteReview, setQuoteReview] = useState<{id:number;revision:number}|null>(null);
  const [quoteNow,setQuoteNow]=useState(Date.now);
  useEffect(()=>{
    const next=Math.min(...(rows??[]).filter(row=>row.status==='quoted'&&row.quoteExpiresAt)
      .map(row=>Date.parse(row.quoteExpiresAt??'')).filter(time=>time>quoteNow));
    if(!Number.isFinite(next))return;
    const timer=setTimeout(()=>setQuoteNow(Date.now()),Math.min(2147483647,Math.max(1,next-Date.now())));
    return ()=>clearTimeout(timer);
  },[rows,quoteNow]);
  const [historyQuery, setHistoryQuery] = useState('');
  const [historyLimit, setHistoryLimit] = useState(SERVICE_HISTORY_PAGE_SIZE);
  const [visible, setVisible] = useState(AppState.currentState === 'active');
  const readGeneration = useRef(0);
  const hasActiveParcel = !!rows?.some(row => ['requested', 'quoted', 'accepted', 'in_transit'].includes(row.status));

  useEffect(() => {
    const subscription = AppState.addEventListener('change', state => {
      if (state !== 'active') readGeneration.current++;
      setVisible(state === 'active');
    });
    return () => subscription.remove();
  }, []);

  useEffect(() => {
    if (!visible || busy || loading || restoring || !hasActiveParcel) return;
    const generation = ++readGeneration.current;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function poll() {
      try {
        const parcels = await client.customerParcels(session);
        if (generation !== readGeneration.current) return;
        setRows(parcels);
        setTrackingStale(false);
      } catch (e) {
        if (generation !== readGeneration.current) return;
        setTrackingStale(true);
        if (e instanceof ServiceError && [401, 403].includes(e.status)) {
          setRows(null);
          setTrackingStale(false);
          setError('انتهت صلاحية الوصول إلى سجل الطرود. تحقّق من حسابك وأعد تحميل السجل.');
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
  }, [client, session, visible, busy, loading, restoring, hasActiveParcel]);


  const load = useCallback(async (message = '') => {
    readGeneration.current++;
    setTrackingStale(false);
    setLoading(true);
    setError('');
    try {
      const [parcels, serviceAreas] = await Promise.all([
        client.customerParcels(session),
        client.listActiveServiceAreas(),
      ]);
      setRows(parcels);
      setAreas(serviceAreas);
      const firstArea = serviceAreas[0];
      const initialize = !areaDefaultsInitialized.current;
      if (firstArea) areaDefaultsInitialized.current = true;
      setPickupAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
        serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
      setDropoffAreaId(prev => prev === undefined ? (initialize ? firstArea?.serviceAreaId : undefined) :
        serviceAreas.some(area => area.serviceAreaId === prev) ? prev : undefined);
      setError(message);
    } catch (e) {
      if (e instanceof ServiceError && [401, 403].includes(e.status)) setRows(null);
      setError('تعذّر تحميل طلبات الطرود.');
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  const acceptReceipt = useCallback((receipt: ParcelRequest, requestId: string) => {
    setRows(prev => [receipt, ...(prev ?? []).filter(row => row.id !== receipt.id)]);
    setPending(undefined);
    setPickupAddress('');
    setDropoffAddress('');
    setRecipientName('');
    setDescription('');
    setNotice(`تم تأكيد طلب الطرد #${receipt.id}.`);
    try {
      clearServiceCheckpoint('parcel', scope, requestId);
      setCheckpointId(undefined);
      setStorageBlocked(false);
    } catch {
      setStorageBlocked(true);
      setRecoveryMessage('تم تأكيد الطلب، لكن تعذّر تنظيف المحاولة المحفوظة على الجهاز.');
    }
  }, [scope]);

  const restore = useCallback(async (preferred?: string) => {
    readGeneration.current++;
    setRestoring(true);
    setRecoveryMessage('');
    try {
      let id: string | undefined;
      try {
        id = preferred ?? readServiceCheckpoint('parcel', scope);
        setStorageBlocked(false);
      } catch {
        setStorageBlocked(true);
        setRecoveryMessage('تعذّر قراءة المحاولة المحفوظة. لا يمكن بدء طلب جديد قبل استعادتها.');
        return;
      }
      setCheckpointId(id);
      if (!id) return;
      const receipt = await client.getParcelSubmission(session, id);
      if (receipt) acceptReceipt(receipt, id);
      else setRecoveryMessage('لم يظهر الطلب المحفوظ لدى الخادم بعد. يمكنك إعادة إدخال بياناته وإرسال المحاولة نفسها.');
    } catch {
      setRecoveryMessage('تعذّر التحقق من الطلب المحفوظ. أعد قراءة حالته دون إعادة إرساله.');
    } finally {
      setRestoring(false);
    }
  }, [acceptReceipt, client, scope, session]);

  useEffect(() => {
    void restore();
  }, [restore]);

  async function submit() {
    if (busy || restoring || storageBlocked || sending.current || !pickupAreaId || !dropoffAreaId) return;
    if (!pickupAddress.trim() || !dropoffAddress.trim() || !recipientName.trim() || !description.trim()) {
      setError('يرجى تعبئة جميع بيانات الاستلام والتسليم ووصف الطرد.');
      return;
    }
    const intent = pending ?? {
      requestId: checkpointId ?? uuid.v4(),
      pickupAreaId,
      pickupAddress: pickupAddress.trim(),
      dropoffAreaId,
      dropoffAddress: dropoffAddress.trim(),
      recipientName: recipientName.trim(),
      parcelDescription: description.trim(),
    };
    try {
      const saved = readServiceCheckpoint('parcel', scope);
      if (saved && !checkpointId) {
        await restore();
        return;
      }
      saveServiceCheckpoint('parcel', scope, intent.requestId);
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
      const created = await client.createParcelRequest(session, intent);
      acceptReceipt(created, intent.requestId);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 400) {
        setPending(undefined);
        await load('لم يقبل الخادم بيانات الطرد. راجع البيانات ومناطق الخدمة المحدّثة ثم أعد إرسال المحاولة نفسها.');
      } else if (err instanceof ServiceError && err.status === 409) {
        setError('تعذّر مطابقة إعادة المحاولة مع الطلب الأصلي. تحقّق من حالته المحفوظة.');
      } else {
        setError('لم يتأكد إرسال طلب الطرد. يمكنك إعادة محاولة الطلب نفسه دون تكراره.');
      }
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  async function approveQuote(row: ParcelRequest) {
    if (busy || quoteReview?.id !== row.id || quoteReview.revision !== row.revision ||
        row.status !== 'quoted' || row.quoteApproved || row.quoteMinor == null || !row.quoteCurrency ||
        parcelQuoteExpired(row.quoteExpiresAt)) return;
    readGeneration.current++;
    setBusy(true);
    setError('');
    setNotice('');
    setQuoteReview(null);
    try {
      const updated = await client.approveCustomerParcelQuote(session, row.id, row.revision);
      if (updated.quoteMinor !== row.quoteMinor || updated.quoteCurrency !== row.quoteCurrency ||
          (updated.quoteExpiresAt??null)!==(row.quoteExpiresAt??null)) throw new ServiceError(503);
      setRows(prev => (prev ?? []).map(item => item.id === updated.id ? updated : item));
      setNotice('تمت الموافقة على عرض السعر.');
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّر عرض السعر. راجع العرض المحدّث قبل الموافقة.');
      } else {
        try {
          const current = await client.customerParcels(session);
          setRows(current);
          const found = current.find(item => item.id === row.id);
          if (found?.quoteApproved && found.quoteMinor === row.quoteMinor && found.quoteCurrency === row.quoteCurrency &&
              (found.quoteExpiresAt??null)===(row.quoteExpiresAt??null)) {
            setNotice('تمت الموافقة على عرض السعر.');
          } else setError('لم تتأكد الموافقة. راجع حالة العرض قبل المحاولة.');
        } catch {
          setRows(null);
          setError('لم تتأكد الموافقة وتعذّر تحديث السجل. أعد تحميله للتحقق.');
        }
      }
    } finally { setBusy(false); }
  }

  async function cancelParcel(row: ParcelRequest) {
    if (busy) return;
    readGeneration.current++;
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.cancelCustomerParcel(session, row.id, { revision: row.revision });
      setRows(prev => (prev ?? []).map(item => (item.id === updated.id ? updated : item)));
      setNotice(`تم إلغاء طلب الطرد #${updated.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت حالة الطلب. تم تحديث القائمة.');
      } else if (e instanceof ServiceError && [400, 401, 403, 404, 422].includes(e.status)) {
        if ([401, 403].includes(e.status)) setRows(null);
        setError('لم يُقبل إلغاء طلب الطرد. تحقّق من صلاحية الحساب وحالة الطلب.');
      } else {
        try {
          const current = await client.customerParcels(session);
          setRows(current);
          if (current.some(item => item.id === row.id && item.status === 'cancelled')) {
            setNotice(`تم إلغاء طلب الطرد #${row.id}.`);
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
    <Stack gap="lg" testID="customer-parcels-panel">
      <Card elevated>
        <SectionTitle>طلب توصيل طرد جديد</SectionTitle>
        <Body color="muted">أرسل طردًا من نقطة إلى نقطة بشكل مستقل عن المتاجر. لا يتم احتساب رسوم تلقائية قبل مراجعة المشغل.</Body>
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للاستلام" areaId={pickupAreaId} address={pickupAddress}
          disabled={busy || !!pending} onSelect={item => { setPickupAreaId(item.serviceAreaId); setPickupAddress(item.address); }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الاستلام</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`p-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (pickupAreaId !== a.serviceAreaId) setPickupAddress(''); setPickupAreaId(a.serviceAreaId); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الاستلام" value={pickupAddress} onChangeText={setPickupAddress} maxLength={240} disabled={busy || !!pending} />
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للتسليم" areaId={dropoffAreaId} address={dropoffAddress} recipient={recipientName}
          disabled={busy || !!pending} onSelect={item => {
            setDropoffAreaId(item.serviceAreaId); setDropoffAddress(item.address); setRecipientName(item.recipientName);
          }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة التسليم</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`d-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (dropoffAreaId !== a.serviceAreaId) setDropoffAddress(''); setDropoffAreaId(a.serviceAreaId); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان التسليم" value={dropoffAddress} onChangeText={setDropoffAddress} maxLength={240} disabled={busy || !!pending} />
        <Field label="اسم المستلم" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={busy || !!pending} />
        <Field label="وصف الطرد" value={description} onChangeText={setDescription} maxLength={200} disabled={busy || !!pending} />
        {savedAddresses.failed ? <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button> : null}
        <Button variant="primary" disabled={busy || restoring || storageBlocked || !pickupAreaId || !dropoffAreaId} onPress={() => void submit()}>
          {checkpointId ? 'إعادة محاولة الطلب نفسه' : 'إرسال طلب الطرد'}
        </Button>
        {checkpointId || storageBlocked ? (
          <Button variant="ghost" disabled={busy || restoring} onPress={() => void restore(checkpointId)}>
            تحقّق من حالة الطلب المحفوظ
          </Button>
        ) : null}
        {recoveryMessage ? <Banner tone="warning" role="alert">{recoveryMessage}</Banner> : null}
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      </Card>

      <Card>
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>طلبات الطرود السابقة</SectionTitle>
          <Button compact variant="ghost" disabled={loading || busy} onPress={() => void load()}>تحديث</Button>
        </Row>
        {trackingStale ? <Banner tone="warning" role="status">تعذّر تحديث حالة الطرود. أعد المحاولة أو انتظر التحديث التلقائي.</Banner> : null}
        {rows?.length ? <Stack gap="xs">
          <Field label="البحث برقم الطرد في السجل" value={historyQuery} onChangeText={searchHistory} keyboardType="numeric" />
          <Body size="caption" color="muted">تبقى الطرود الجارية ظاهرة دائمًا.</Body>
          {historyQuery ? <Button compact variant="ghost" onPress={() => searchHistory('')}>مسح البحث</Button> : null}
          {historyQuery && !historyPage.visible.some(r => ['delivered','cancelled'].includes(r.status))
            ? <Body role="status" color="muted">لا توجد طرود سابقة مطابقة للبحث.</Body> : null}
        </Stack> : null}
        {loading && !rows ? (
          <SkeletonCard lines={2} />
        ) : rows === null ? (
          <Button variant="secondary" disabled={busy} onPress={() => void load()}>إعادة تحميل سجل الطرود</Button>
        ) : rows.length === 0 ? (
          <EmptyState role="status" title="لا توجد طلبات طرود بعد." description="أنشئ أول طلب توصيل مستقل من النموذج أعلاه." />
        ) : (
          historyPage.visible.map(row => (
            <Stack key={row.id} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
              <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
                <ItemTitle>{`طرد #${row.id}`}</ItemTitle>
                <Badge tone={statusMeta[row.status].tone}>{statusMeta[row.status].label}</Badge>
              </Row>
              <Body>{row.parcelDescription}</Body>
              <Body size="caption" color="muted">{`من: ${row.pickupAddress} · إلى: ${row.dropoffAddress} (${row.recipientName})`}</Body>
              {row.quoteMinor !== null && row.quoteMinor !== undefined && row.quoteCurrency ? (
                <Body emphasis="strong" color="accent">{`عرض السعر: ${formatMoney(row.quoteMinor, row.quoteCurrency)}`}</Body>
              ) : null}
              {row.status==='quoted'&&row.quoteExpiresAt?<Body color="muted">
                ينتهي العرض {parcelQuoteTimeLabel(row.quoteExpiresAt)}
              </Body>:null}
              {row.operatorNote ? <Body size="caption" color="muted">{`ملاحظة: ${row.operatorNote}`}</Body> : null}
              {row.status==='quoted'&&parcelQuoteExpired(row.quoteExpiresAt,quoteNow)?<Body role="status">انتهى عرض السعر. انتظر تحديثه من المشغل.</Body>:
               row.status === 'quoted' && row.quoteApproved ? <Body role="status">تمت الموافقة على السعر، بانتظار الكابتن.</Body> : null}
              {row.status === 'quoted' && !parcelQuoteExpired(row.quoteExpiresAt,quoteNow) && !row.quoteApproved && row.quoteMinor != null && row.quoteCurrency ? (
                quoteReview?.id === row.id && quoteReview.revision === row.revision ? (
                  <Stack gap="xs">
                    <Body>{`تأكيد الموافقة على ${formatMoney(row.quoteMinor, row.quoteCurrency)}؟`}</Body>
                    <Button disabled={busy} onPress={() => void approveQuote(row)}>تأكيد الموافقة على السعر</Button>
                    <Button variant="ghost" disabled={busy} onPress={() => setQuoteReview(null)}>رجوع</Button>
                  </Stack>
                ) : <Button disabled={busy} onPress={() => setQuoteReview({id:row.id,revision:row.revision})}>مراجعة عرض السعر</Button>
              ) : null}
              {row.status === 'requested' || row.status === 'quoted' ? (
                <Button compact variant="ghost" disabled={busy} onPress={() => void cancelParcel(row)}>إلغاء الطلب</Button>
              ) : null}
            </Stack>
          ))
        )}
        {historyPage.hasMore ? <Button variant="secondary" onPress={() => setHistoryLimit(n => n + SERVICE_HISTORY_PAGE_SIZE)}>عرض طرود سابقة إضافية</Button> : null}
      </Card>
    </Stack>
  );
}

export function CustomerParcelsPage({ onLogout }: { onLogout: () => void }) {
  const load = useCallback(async () => [true], []);
  return (
    <DeliveryBoard<boolean>
      enrollmentRole="customer"
      title="خدمة الطرود"
      subtitle="إرسال واستلام الطرود المستقلة من نقطة إلى نقطة."
      empty="خدمة الطرود غير متاحة."
      load={load}
      onLogout={onLogout}
      market={() => <Button variant="ghost" onPress={() => router.replace('/')}>العودة إلى المتاجر</Button>}
      render={([ready], _send, _busy, _commit, reader) =>
        ready && reader.scope ? <ParcelsContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} /> : <EmptyState role="status" title="خدمة الطرود غير متاحة." />
      }
    />
  );
}
