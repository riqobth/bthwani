import { useCallback, useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import {
  ServiceError,
  parseCoordinatePairInput,
  formatMoney,
  parcelQuoteExpired,
  formatParcelWeight,
  parseParcelWeightInput,
  parcelQuoteTimeLabel,
  parseHandoffProofInput,
  type ActiveServiceArea,
  type CreateParcelRequestInput,
  type ParcelItemType,
  type ParcelPolicy,
  type ParcelRequest,
  type ParcelSizeClass,
  type ParcelStatus,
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
import { LocationPinPicker } from '@bthwani/ui-expo/location-pin-picker';
import { ServiceAddressChoices, savedAddressPin, useServiceAddresses } from '../addresses/ServiceAddressChoices';
import { clearServiceCheckpoint, readServiceCheckpoint, saveServiceCheckpoint } from '../transport/request-checkpoint';
import { useServiceHistory } from '../transport/useServiceHistory';
import { readServiceRefresh } from '../transport/service-history-search';
import { useServiceRequestPolling } from '../transport/useServiceRequestPolling';

const statusMeta: Record<ParcelStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'طلب جديد', tone: 'warning' },
  quoted: { label: 'تم التسعير', tone: 'accent' },
  accepted: { label: 'مقبول', tone: 'accent' },
  in_transit: { label: 'في الطريق', tone: 'accent' },
  exception: { label: 'تعذّر التسليم', tone: 'warning' },
  delivered: { label: 'تم التسليم', tone: 'success' },
  returned: { label: 'مرتجع', tone: 'neutral' },
  cancelled: { label: 'ملغي', tone: 'neutral' },
};

const exceptionReasonLabels: Record<string, string> = {
  recipient_unavailable: 'المستلم غير متاح',
  invalid_address: 'عنوان غير صحيح',
  recipient_refused: 'رفض الاستلام',
  damaged: 'غرض تالف',
  other: 'سبب آخر',
};

const itemTypeOptions: {value: ParcelItemType; label: string}[] = [
  {value: 'documents', label: 'مستندات'},
  {value: 'food', label: 'أطعمة'},
  {value: 'electronics', label: 'إلكترونيات'},
  {value: 'clothing', label: 'ملابس'},
  {value: 'other', label: 'أخرى'},
];

const sizeClassOptions: {value: ParcelSizeClass; label: string}[] = [
  {value: 'small', label: 'صغير'},
  {value: 'medium', label: 'متوسط'},
  {value: 'large', label: 'كبير'},
  {value: 'oversized', label: 'كبير جدًا'},
];

const itemTypeLabels: Record<ParcelItemType, string> = {
  documents: 'مستندات',
  food: 'أطعمة',
  electronics: 'إلكترونيات',
  clothing: 'ملابس',
  other: 'أخرى',
};

const sizeClassLabels: Record<ParcelSizeClass, string> = {
  small: 'صغير',
  medium: 'متوسط',
  large: 'كبير',
  oversized: 'كبير جدًا',
};

function requiredParcelPin(latitude: string, longitude: string): { lat: number; lng: number } | null {
  const pair = parseCoordinatePairInput(latitude, longitude);
  return pair === 'invalid' || pair.lat === null || pair.lng === null
    ? null
    : { lat: pair.lat, lng: pair.lng };
}

function ParcelDeliveryConfirmation({busy,onConfirm}:{busy:boolean;onConfirm:(code:string)=>Promise<void>}) {
  const [code,setCode]=useState('');
  const proof=parseHandoffProofInput(code);
  return <Stack gap="xs">
    <Body>بعد استلام الغرض، أدخل الرمز الذي يعرضه الكابتن لتأكيد التسليم.</Body>
    <Field aria-label="رمز تسليم الغرض" value={code} onChangeText={setCode} maxLength={8}
      autoCapitalize="none" autoCorrect={false} disabled={busy}/>
    <Button disabled={busy||!proof} onPress={()=>{if(proof){void onConfirm(proof);setCode('')}}}>تأكيد استلام الغرض</Button>
  </Stack>;
}

type PendingParcel = CreateParcelRequestInput & { requestId: string };
export function ParcelsContent({ client, session, scope }: { client: Client; session: Session; scope: string }) {
  const [pending, setPending] = useState<PendingParcel>();
  const [checkpointId, setCheckpointId] = useState<string>();
  const [restoring, setRestoring] = useState(true);
  const [storageBlocked, setStorageBlocked] = useState(false);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  const sending = useRef(false);
  const areaDefaultsInitialized = useRef(false);

  const [rows, setRows] = useState<ParcelRequest[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
  const [parcelPolicy, setParcelPolicy] = useState<ParcelPolicy | null>();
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
  const pickupPin = requiredParcelPin(pickupLat, pickupLng);
  const dropoffPin = requiredParcelPin(dropoffLat, dropoffLng);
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

  function swapLocations() {
    setPickupAreaId(dropoffAreaId);
    setPickupAddress(dropoffAddress);
    setPickupLat(dropoffLat);
    setPickupLng(dropoffLng);
    setPickupAccessNote(dropoffAccessNote);
    setDropoffAreaId(pickupAreaId);
    setDropoffAddress(pickupAddress);
    setDropoffLat(pickupLat);
    setDropoffLng(pickupLng);
    setDropoffAccessNote(pickupAccessNote);
    setRecipientName('');
  }

  const [recipientName, setRecipientName] = useState('');
  const [description, setDescription] = useState('');
  const [itemType, setItemType] = useState<ParcelItemType | null>(null);
  const [sizeClass, setSizeClass] = useState<ParcelSizeClass | null>(null);
  const [weightKg, setWeightKg] = useState('');
  const [fragile, setFragile] = useState(false);
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [quoteReview, setQuoteReview] = useState<{id:number;revision:number}|null>(null);
  const [quoteNow,setQuoteNow]=useState(Date.now);
  useEffect(()=>{
    const next=Math.min(...(rows??[]).filter(row=>row.status==='quoted'&&row.quoteExpiresAt)
      .map(row=>Date.parse(row.quoteExpiresAt??'')).filter(time=>time>quoteNow));
    if(!Number.isFinite(next))return;
    const timer=setTimeout(()=>setQuoteNow(Date.now()),Math.min(2147483647,Math.max(1,next-Date.now())));
    return ()=>clearTimeout(timer);
  },[rows,quoteNow]);
  const hasActiveParcel = !!rows?.some(row => ['requested', 'quoted', 'accepted', 'in_transit', 'exception'].includes(row.status));
  const fetchPage = useCallback((query?: {before?:number;id?:number}) => client.customerParcelHistory(session,query), [client, session]);
  const history = useServiceHistory<ParcelRequest>(fetchPage,rows,setRows);
  const { denyAccess } = history;
  const fetchParcels = useCallback(async () => {
    return readServiceRefresh(fetchPage,rows);
  }, [fetchPage,rows]);
  const onParcelDenied = useCallback(() => {
    denyAccess();
    setError('انتهت صلاحية الوصول إلى سجل طلبات وصل لي. تحقّق من حسابك وأعد تحميل السجل.');
  }, [denyAccess]);
  const { trackingStale, reset: resetPolling } = useServiceRequestPolling({
    enabled: !busy && !loading && !restoring && hasActiveParcel,
    fetchRows: fetchParcels,
    onRows: history.refreshRows,
    onDenied: onParcelDenied,
  });

  const load = useCallback(async (message = '') => {
    resetPolling();
    setLoading(true);
    setParcelPolicy(undefined);
    setError('');
    try {
      const [parcelsRes, areasRes, policyRes] = await Promise.allSettled([
        fetchPage(),
        client.listActiveServiceAreas(),
        client.customerParcelPolicy(session),
      ]);
      const errors: string[] = [];
      if (parcelsRes.status === 'fulfilled') {
        history.firstPage(parcelsRes.value);
      } else {
        const err = parcelsRes.reason;
        if (err instanceof ServiceError && [401, 403].includes(err.status)) setRows(null);
        errors.push('تعذّر تحميل طلبات وصل لي.');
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
      if (policyRes.status === 'fulfilled') {
        const policy = policyRes.value;
        setParcelPolicy(policy);
        if (policy) {
          setItemType(value => value && !policy.allowedItemTypes.includes(value) ? null : value);
          setSizeClass(value => value && !policy.allowedSizeClasses.includes(value) ? null : value);
        }
      } else {
        errors.push('تعذّر تحميل سياسة وصل لي.');
      }
      setError(errors.length ? errors.join(' ') : message);
    } finally {
      setLoading(false);
    }
  }, [client, session, resetPolling, fetchPage, history.firstPage]);

  useEffect(() => {
    void load();
  }, [load]);

  const acceptReceipt = useCallback((receipt: ParcelRequest, requestId: string) => {
    setRows(prev => [receipt, ...(prev ?? []).filter(row => row.id !== receipt.id)]);
    setPending(undefined);
    setPickupAddress('');
    setPickupAccessNote('');
    setPickupLat('');
    setPickupLng('');
    setDropoffAddress('');
    setDropoffAccessNote('');
    setDropoffLat('');
    setDropoffLng('');
    setRecipientName('');
    setDescription('');
    setItemType(null);
    setSizeClass(null);
    setWeightKg('');
    setFragile(false);
    setNotice(`تم تأكيد طلب وصل لي #${receipt.id}.`);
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
    resetPolling();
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
  }, [acceptReceipt, client, scope, session, resetPolling]);

  useEffect(() => {
    void restore();
  }, [restore]);

  async function submit() {
    if (busy || restoring || storageBlocked || sending.current || !pickupAreaId || !dropoffAreaId) return;
    if (!pickupAddress.trim() || !dropoffAddress.trim() || !recipientName.trim() || !description.trim()) {
      setError('يرجى تعبئة جميع بيانات الاستلام والتسليم ووصف الغرض.');
      return;
    }
    const parsedWeight = parseParcelWeightInput(weightKg);
    if (!pending && parcelPolicy === undefined) {
      setError('تعذّر التحقق من سياسة وصل لي. حدّث البيانات قبل الإرسال.');
      return;
    }
    if (!pending && parcelPolicy && (!itemType || !parcelPolicy.allowedItemTypes.includes(itemType) ||
        !sizeClass || !parcelPolicy.allowedSizeClasses.includes(sizeClass) ||
        parsedWeight === null || parsedWeight === 'invalid' || parsedWeight > parcelPolicy.maxWeightGrams)) {
      setError('اختر النوع والحجم المسموحين وأدخل وزنًا ضمن الحد المحدد.');
      return;
    }
    if (!pending && parsedWeight === 'invalid') {
      setError('أدخل وزنًا صالحًا بالكيلوجرام (حتى 500 كجم).');
      return;
    }
    if (!pending && (!pickupPin || !dropoffPin)) {
      setError('اختر نقطة الاستلام ونقطة التسليم من الخريطة أو أدخل إحداثيات كل نقطة يدويًا.');
      return;
    }
    let intent = pending;
    if (!intent) {
      if (!pickupPin || !dropoffPin) return;
      intent = {
        requestId: checkpointId ?? uuid.v4(),
        pickupAreaId,
        pickupAddress: pickupAddress.trim(),
        pickupLatitude: pickupPin.lat,
        pickupLongitude: pickupPin.lng,
        dropoffAreaId,
        dropoffAddress: dropoffAddress.trim(),
        dropoffLatitude: dropoffPin.lat,
        dropoffLongitude: dropoffPin.lng,
        recipientName: recipientName.trim(),
        parcelDescription: description.trim(),
        ...(itemType ? { itemType } : {}),
        ...(sizeClass ? { sizeClass } : {}),
        ...(parsedWeight !== null && parsedWeight !== 'invalid' ? { weightGrams: parsedWeight } : {}),
        ...(fragile ? { fragile: true } : {}),
        ...(pickupAccessNote.trim() ? { pickupAccessNote: pickupAccessNote.trim() } : {}),
        ...(dropoffAccessNote.trim() ? { dropoffAccessNote: dropoffAccessNote.trim() } : {}),
      };
    }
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
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const created = await client.createParcelRequest(session, intent);
      acceptReceipt(created, intent.requestId);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 400) {
        setPending(undefined);
        await load('لم يقبل الخادم بيانات الغرض. راجع البيانات ومناطق الخدمة المحدّثة ثم أعد إرسال المحاولة نفسها.');
      } else if (err instanceof ServiceError && err.status === 409) {
        setError('تعذّر مطابقة إعادة المحاولة مع الطلب الأصلي. تحقّق من حالته المحفوظة.');
      } else {
        setError('لم يتأكد إرسال طلب وصل لي. يمكنك إعادة محاولة الطلب نفسه دون تكراره.');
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
    resetPolling();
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
        await load('تغيّر العرض أو لم تعد الخدمة متاحة. راجع حالة الطلب قبل الموافقة.');
      } else {
        try {
          const page = await fetchPage({id:row.id});
          const current=[...page.active,...page.items];
          history.refreshRows(current);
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

  async function confirmDelivery(row: ParcelRequest, code: string) {
    if (busy || row.status !== 'in_transit') return;
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const updated=await client.confirmCustomerParcelDelivery(session,row.id,row.revision,code);
      history.refreshRows([updated]);
      setNotice('تم تأكيد استلام الغرض.');
    } catch (e) {
      if (e instanceof ServiceError && e.status===400) {
        setError('رمز التسليم غير صحيح أو جرت محاولة حديثة. انتظر قليلًا ثم أعد المحاولة.');
      } else {
        try {
          const page=await fetchPage({id:row.id});
          const current=[...page.active,...page.items];
          history.refreshRows(current);
          const found=current.find(item=>item.id===row.id);
          if (found?.status==='delivered') setNotice('تم تأكيد استلام الغرض.');
          else setError('لم يتأكد التسليم. راجع حالة طلب وصل لي قبل إعادة المحاولة.');
        } catch {
          setRows(null);
          setError('تعذّر التحقق من التسليم. أعد تحميل السجل.');
        }
      }
    } finally {setBusy(false);}
  }

  async function cancelParcel(row: ParcelRequest) {
    if (busy) return;
    resetPolling();
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.cancelCustomerParcel(session, row.id, { revision: row.revision });
      setRows(prev => (prev ?? []).map(item => (item.id === updated.id ? updated : item)));
      setNotice(`تم إلغاء طلب وصل لي #${updated.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت حالة الطلب. تم تحديث القائمة.');
      } else if (e instanceof ServiceError && [400, 401, 403, 404, 422].includes(e.status)) {
        if ([401, 403].includes(e.status)) setRows(null);
        setError('لم يُقبل إلغاء طلب وصل لي. تحقّق من صلاحية الحساب وحالة الطلب.');
      } else {
        try {
          const page = await fetchPage({id:row.id});
          const current=[...page.active,...page.items];
          history.refreshRows(current);
          if (current.some(item => item.id === row.id && item.status === 'cancelled')) {
            setNotice(`تم إلغاء طلب وصل لي #${row.id}.`);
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

  const historyPage = {visible:history.visible};
  const historyQuery=history.query;
  function searchHistory(value:string) { history.setQuery(value); }

  return (
    <Stack gap="lg" testID="customer-parcels-panel">
      <Card elevated>
        <SectionTitle>طلب وصل لي جديد</SectionTitle>
        <Body color="muted">أرسل غرضًا من نقطة إلى أخرى بشكل مستقل عن المتاجر. لا يتم احتساب رسوم تلقائية قبل مراجعة المشغل.</Body>
        <Button variant="secondary" disabled={busy || !!pending || (!pickupAddress && !dropoffAddress)}
          onPress={swapLocations}>تبديل الاستلام والتسليم</Button>
        <Body size="caption" color="muted">عند التبديل، أدخل اسم المستلم في موقع التسليم الجديد.</Body>
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للاستلام" areaId={pickupAreaId} address={pickupAddress}
          latitude={pickupLat} longitude={pickupLng}
          disabled={busy || !!pending} onSelect={item => {
            const [lat,lng]=savedAddressPin(item);
            if(pickupLat!==lat||pickupLng!==lng)setPickupAccessNote('');
            changePickupLocation(item.serviceAreaId, item.address);
            setPickupLat(lat);setPickupLng(lng);
          }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الاستلام</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`p-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (pickupAreaId !== a.serviceAreaId) changePickupLocation(a.serviceAreaId, ''); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الاستلام" value={pickupAddress} onChangeText={address => changePickupLocation(pickupAreaId, address)} maxLength={240} disabled={busy || !!pending} />
        <Field label="تفاصيل الوصول للاستلام (اختياري)" value={pickupAccessNote} onChangeText={setPickupAccessNote} maxLength={160} disabled={busy || !!pending} />
        <LocationPinPicker locationKey={JSON.stringify([pickupAreaId, pickupAddress])} label="اختيار نقطة الاستلام من الخريطة"
          latitudeLabel="خط عرض الاستلام" longitudeLabel="خط طول الاستلام"
          disabled={busy || !!pending} latitude={pickupLat} longitude={pickupLng}
          onSelect={(lat, lng) => { setPickupLat(lat); setPickupLng(lng); }} />
        <ServiceAddressChoices addresses={savedAddresses.addresses} areas={areas}
          label="استخدام عنوان محفوظ للتسليم" areaId={dropoffAreaId} address={dropoffAddress} recipient={recipientName}
          latitude={dropoffLat} longitude={dropoffLng}
          disabled={busy || !!pending} onSelect={item => {
            const [lat,lng]=savedAddressPin(item);
            if(dropoffLat!==lat||dropoffLng!==lng)setDropoffAccessNote('');
            changeDropoffLocation(item.serviceAreaId, item.address); setRecipientName(item.recipientName);
            setDropoffLat(lat);setDropoffLng(lng);
          }} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة التسليم</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`d-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={busy || !!pending} onPress={() => { if (dropoffAreaId !== a.serviceAreaId) changeDropoffLocation(a.serviceAreaId, ''); }}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان التسليم" value={dropoffAddress} onChangeText={address => changeDropoffLocation(dropoffAreaId, address)} maxLength={240} disabled={busy || !!pending} />
        <Field label="تفاصيل الوصول للتسليم (اختياري)" value={dropoffAccessNote} onChangeText={setDropoffAccessNote} maxLength={160} disabled={busy || !!pending} />
        <LocationPinPicker locationKey={JSON.stringify([dropoffAreaId, dropoffAddress])} label="اختيار نقطة التسليم من الخريطة"
          latitudeLabel="خط عرض التسليم" longitudeLabel="خط طول التسليم"
          disabled={busy || !!pending} latitude={dropoffLat} longitude={dropoffLng}
          onSelect={(lat, lng) => { setDropoffLat(lat); setDropoffLng(lng); }} />
        <Body size="caption" color="muted">اختر نقطة لكل عنوان أو أدخل إحداثياتها يدويًا. يلزم تحديد النقطتين للإرسال، ولا تحتاج إلى صلاحية موقع الجهاز.</Body>
        <Field label="اسم المستلم" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={busy || !!pending} />
        <Field label="وصف الغرض" value={description} onChangeText={setDescription} maxLength={200} disabled={busy || !!pending} />
        {parcelPolicy !== undefined ? <Stack gap="xs">
          <Body size="caption" color="muted">{parcelPolicy ? 'نوع الشحنة' : 'نوع الشحنة (اختياري)'}</Body>
          <Row gap="xs" flexWrap="wrap">
            {itemTypeOptions.filter(opt => !parcelPolicy || parcelPolicy.allowedItemTypes.includes(opt.value)).map(opt => (
              <Button key={opt.value} compact selected={itemType === opt.value}
                variant={itemType === opt.value ? 'tonal' : 'secondary'} disabled={busy || !!pending}
                onPress={() => setItemType(prev => prev === opt.value ? null : opt.value)}>
                {opt.label}
              </Button>
            ))}
          </Row>
        </Stack> : null}
        {parcelPolicy !== undefined ? <Stack gap="xs">
          <Body size="caption" color="muted">{parcelPolicy ? 'الحجم التقريبي' : 'الحجم التقريبي (اختياري)'}</Body>
          <Row gap="xs" flexWrap="wrap">
            {sizeClassOptions.filter(opt => !parcelPolicy || parcelPolicy.allowedSizeClasses.includes(opt.value)).map(opt => (
              <Button key={opt.value} compact selected={sizeClass === opt.value}
                variant={sizeClass === opt.value ? 'tonal' : 'secondary'} disabled={busy || !!pending}
                onPress={() => setSizeClass(prev => prev === opt.value ? null : opt.value)}>
                {opt.label}
              </Button>
            ))}
          </Row>
        </Stack> : null}
        <Row gap="sm" alignItems="flex-end" flexWrap="wrap">
          <Field label={parcelPolicy ? 'الوزن بالكيلوجرام' : 'الوزن بالكيلوجرام (اختياري)'} value={weightKg} onChangeText={setWeightKg}
            keyboardType="decimal-pad" maxLength={8} disabled={busy || !!pending} />
          <Button compact selected={fragile} variant={fragile ? 'tonal' : 'secondary'} disabled={busy || !!pending}
            onPress={() => setFragile(prev => !prev)}>
            {fragile ? 'قابل للكسر ✓' : 'قابل للكسر'}
          </Button>
        </Row>
        {parcelPolicy ? <Body size="caption" color="muted">
          {`الحد الأقصى للوزن · ${formatParcelWeight(parcelPolicy.maxWeightGrams)}`}
        </Body> : null}
        {parcelPolicy === undefined && !loading ? <Button variant="secondary" disabled={busy} onPress={() => void load()}>
          إعادة تحميل سياسة وصل لي
        </Button> : null}
        {savedAddresses.failed ? <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button> : null}
        <Button variant="primary" disabled={busy || restoring || storageBlocked || !pickupAreaId || !dropoffAreaId || (!pending && (!pickupPin || !dropoffPin || parcelPolicy === undefined))} onPress={() => void submit()}>
          {checkpointId ? 'إعادة محاولة الطلب نفسه' : 'إرسال طلب وصل لي'}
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
          <SectionTitle>طلبات وصل لي السابقة</SectionTitle>
          <Button compact variant="ghost" disabled={loading || busy} onPress={() => void load()}>تحديث</Button>
        </Row>
        {trackingStale ? <Banner tone="warning" role="status">تعذّر تحديث حالة طلبات وصل لي. أعد المحاولة أو انتظر التحديث التلقائي.</Banner> : null}
        {history.denied ? <Stack gap="xs"><Body role="alert" color="warning">انتهت صلاحية الوصول إلى سجل طلبات وصل لي.</Body>
          <Button variant="secondary" onPress={()=>void load()}>إعادة تحميل سجل طلبات وصل لي</Button></Stack> : null}
        {rows?.length ? <Stack gap="xs">
          <Field label="البحث برقم الطلب في السجل" value={historyQuery} onChangeText={searchHistory} keyboardType="numeric" />
          <Body size="caption" color="muted">تبقى الطلبات الجارية ظاهرة دائمًا.</Body>
          {history.lookupPending ? <Body role="status" color="muted">جارٍ البحث في السجل…</Body> : null}
          {history.lookupFailed ? <Stack gap="xs"><Body role="alert" color="warning">تعذّر البحث في السجل.</Body>
            <Button compact variant="ghost" onPress={history.retryLookup}>إعادة البحث</Button></Stack> : null}
          {historyQuery ? <Button compact variant="ghost" onPress={() => searchHistory('')}>مسح البحث</Button> : null}
          {historyQuery && !history.lookupPending && !history.lookupFailed && !historyPage.visible.some(r => ['delivered','returned','cancelled'].includes(r.status))
            ? <Body role="status" color="muted">لا توجد طلبات وصل لي سابقة مطابقة للبحث.</Body> : null}
        </Stack> : null}
        {loading && !rows ? (
          <SkeletonCard lines={2} />
        ) : rows === null ? (
          history.denied ? null : <Button variant="secondary" disabled={busy} onPress={() => void load()}>إعادة تحميل سجل طلبات وصل لي</Button>
        ) : rows.length === 0 ? (
          <EmptyState role="status" title="لا توجد طلبات وصل لي بعد." description="أنشئ أول طلب توصيل مستقل من النموذج أعلاه." />
        ) : (
          historyPage.visible.map(row => (
            <Stack key={row.id} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
              <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
                <ItemTitle>{`طلب وصل لي #${row.id}`}</ItemTitle>
                <Badge tone={statusMeta[row.status].tone}>{statusMeta[row.status].label}</Badge>
              </Row>
              <AssignedVehicleLabel vehicle={row.assignedVehicle}/>
              <Body>{row.parcelDescription}</Body>
              {row.itemType || row.sizeClass || row.weightGrams || row.fragile ? (
                <Row gap="xs" flexWrap="wrap">
                  {row.itemType ? <Badge tone="neutral">{itemTypeLabels[row.itemType]}</Badge> : null}
                  {row.sizeClass ? <Badge tone="neutral">{sizeClassLabels[row.sizeClass]}</Badge> : null}
                  {row.weightGrams ? <Badge tone="neutral">{formatParcelWeight(row.weightGrams)}</Badge> : null}
                  {row.fragile ? <Badge tone="warning">قابل للكسر</Badge> : null}
                </Row>
              ) : null}
              <Body size="caption" color="muted">{`من: ${row.pickupAddress} · إلى: ${row.dropoffAddress} (${row.recipientName})`}</Body>
              {row.pickupAccessNote ? <Body size="caption" color="muted">{`تفاصيل الاستلام: ${row.pickupAccessNote}`}</Body> : null}
              {row.pickupLatitude != null && row.pickupLongitude != null ? (
                <Body size="caption" color="muted">{`إحداثيات الاستلام: ${row.pickupLatitude.toFixed(5)}, ${row.pickupLongitude.toFixed(5)}`}</Body>
              ) : null}
              {row.dropoffAccessNote ? <Body size="caption" color="muted">{`تفاصيل التسليم: ${row.dropoffAccessNote}`}</Body> : null}
              {row.dropoffLatitude != null && row.dropoffLongitude != null ? (
                <Body size="caption" color="muted">{`إحداثيات التسليم: ${row.dropoffLatitude.toFixed(5)}, ${row.dropoffLongitude.toFixed(5)}`}</Body>
              ) : null}
              {row.quoteMinor !== null && row.quoteMinor !== undefined && row.quoteCurrency ? (
                <Body emphasis="strong" color="accent">{`عرض السعر: ${formatMoney(row.quoteMinor, row.quoteCurrency)}`}</Body>
              ) : null}
              {row.status==='quoted'&&row.quoteExpiresAt?<Body color="muted">
                ينتهي العرض {parcelQuoteTimeLabel(row.quoteExpiresAt)}
              </Body>:null}
              {row.operatorNote ? <Body size="caption" color="muted">{`ملاحظة: ${row.operatorNote}`}</Body> : null}
              {row.exceptionReason ? (
                <Body size="caption" color="warning">
                  {`تعذّر التسليم (${row.exceptionCount ?? 1}): ${exceptionReasonLabels[row.exceptionReason] ?? row.exceptionReason}${row.exceptionNote ? ` — ${row.exceptionNote}` : ''}`}
                </Body>
              ) : null}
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
              {row.status==='in_transit'?<ParcelDeliveryConfirmation busy={busy}
                onConfirm={code=>confirmDelivery(row,code)}/>:null}
              {row.status === 'requested' || row.status === 'quoted' ? (
                <Button compact variant="ghost" disabled={busy} onPress={() => void cancelParcel(row)}>إلغاء الطلب</Button>
              ) : null}
            </Stack>
          ))
        )}
        {history.pageError ? <Body role="alert" color="warning">تعذّر تحميل سجل إضافي. أعد المحاولة.</Body> : null}
        {!historyQuery && history.more ? <Button variant="secondary" disabled={history.loadingMore} onPress={() => void history.loadMore()}>عرض طلبات وصل لي سابقة إضافية</Button> : null}
      </Card>
    </Stack>
  );
}
