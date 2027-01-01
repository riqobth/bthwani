import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { ScrollView, View } from 'react-native';
import { uuid } from 'expo';
import {
  ServiceError,
  parseCoordinatePairInput,
  type ActiveServiceArea,
  type Ride,
  type RideFareEstimate,
  type RequestRideInput,
  type RideVehicleClass,
  type Session,
} from '@bthwani/api-client';
import {
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
} from '@bthwani/ui/components';
import type { ProductClient as Client } from '@bthwani/api-client';
import { useServiceAddresses } from '../addresses/ServiceAddressChoices';
import { useTransportLocations } from '../transport/useTransportLocations';
import { changeTransportArea, changeTransportLocation, emptyTransportLocation, type TransportLocation } from '../transport/transport-locations';
import { savedAddressPin } from '../addresses/saved-address-pin';
import { canSubmitTransportRequest, type TransportAreaRead } from '../transport/transport-locations';
import { clearServiceCheckpoint, readServiceCheckpoint, saveServiceCheckpoint } from '../transport/request-checkpoint';
import { useServiceHistory } from '../transport/useServiceHistory';
import { readServiceRefresh } from '../transport/service-history-search';
import { useServiceRequestPolling } from '../transport/useServiceRequestPolling';
import { RideHistoryRow } from './RideHistoryRow';
import { RideRequestForm } from './RideRequestForm';

type PendingRide = RequestRideInput & { requestId: string };

export function RidesContent({ client, session, scope }: { client: Client; session: Session; scope: string }) {
  const [showHistory, setShowHistory] = useState(false);
  const [rows, setRows] = useState<Ride[] | null>(null);
  const [areaRead, setAreaRead] = useState<TransportAreaRead<ActiveServiceArea>>({ status: 'loading', areas: [] });
  const areas = areaRead.areas;
  const savedAddresses = useServiceAddresses(client, session);
  const { pickup, dropoff, changeLocation, changeArea, setAccessNote, setPin, selectAddress,
    reconcileAreas, resetDetails } = useTransportLocations();
  const { areaId: pickupAreaId, address: pickupAddress, accessNote: pickupAccessNote,
    latitude: pickupLat, longitude: pickupLng } = pickup;
  const { areaId: dropoffAreaId, address: dropoffAddress, accessNote: dropoffAccessNote,
    latitude: dropoffLat, longitude: dropoffLng } = dropoff;

  const [intermediateEnabled, setIntermediateEnabled] = useState(false);
  const [intermediate, setIntermediate] = useState<TransportLocation>(() => emptyTransportLocation());
  const [vehicleClass, setVehicleClass] = useState<RideVehicleClass>('economy');
  const [fareEstimate, setFareEstimate] = useState<RideFareEstimate | null>(null);
  const [fareEstimateBusy, setFareEstimateBusy] = useState(false);
  const [fareEstimateError, setFareEstimateError] = useState('');
  const [busy, setBusy] = useState(false);
  const [cancelReview, setCancelReview] = useState<{ id: number; revision: number }>();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [pending, setPending] = useState<PendingRide>();
  const [checkpointId, setCheckpointId] = useState<string>();
  const canSubmitLocations = canSubmitTransportRequest(!!pending, { pickup, dropoff }, areas) &&
    (!!pending || !intermediateEnabled || (intermediate.areaId !== undefined && areas.some(area => area.serviceAreaId === intermediate.areaId)));
  useEffect(() => {
    if (!intermediateEnabled || areaRead.status !== 'ready') return;
    setIntermediate(current => current.areaId === undefined
      ? { ...current, areaId: areas[0]?.serviceAreaId }
      : areas.some(area => area.serviceAreaId === current.areaId) ? current : { ...current, areaId: undefined });
  }, [intermediateEnabled, areaRead.status, areas]);
  const [restoring, setRestoring] = useState(true);
  const [storageBlocked, setStorageBlocked] = useState(false);
  const [recoveryMessage, setRecoveryMessage] = useState('');
  const sending = useRef(false);
  const loadGeneration = useRef(0);
  const fareGeneration = useRef(0);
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
    const generation = ++loadGeneration.current;
    setAreaRead({ status: 'loading', areas: [] });
    resetPolling();
    setLoading(true);
    setError('');
    try {
      const [ridesRes, areasRes] = await Promise.allSettled([
        fetchPage(),
        client.listActiveServiceAreas(),
      ]);
      if (generation !== loadGeneration.current) return;
      const errors: string[] = [];
      if (ridesRes.status === 'fulfilled') {
        history.firstPage(ridesRes.value);
      } else {
        setRows(null);
        errors.push('تعذّر تحميل سجل الرحلات.');
      }
      if (areasRes.status === 'fulfilled') {
        const serviceAreas = areasRes.value;
        setAreaRead({ status: 'ready', areas: serviceAreas });
        reconcileAreas(serviceAreas);
      } else {
        setAreaRead({ status: 'failed', areas: [] });
      }
      setError(errors.length ? `${errors.join(' ')} أعد المحاولة.` : message);
    } finally {
      if (generation === loadGeneration.current) setLoading(false);
    }
  }, [client, resetPolling, fetchPage, history.firstPage, reconcileAreas]);

  useEffect(() => {
    void load();
    return () => { loadGeneration.current++; };
  }, [load]);

  const acceptReceipt = useCallback((ride: Ride, requestId: string) => {
    setRows(prev => [ride, ...(prev ?? []).filter(item => item.id !== ride.id)]);
    setPending(undefined);
    resetDetails();
    setIntermediateEnabled(false);
    setIntermediate(emptyTransportLocation());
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
  }, [scope, resetDetails]);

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
    const requestPickupArea = pending?.pickupAreaId ?? pickupAreaId;
    const requestDropoffArea = pending?.dropoffAreaId ?? dropoffAreaId;
    const requestStopArea = pending?.intermediateStop?.areaId ?? intermediate.areaId;
    if (busy || restoring || storageBlocked || sending.current || !requestPickupArea || !requestDropoffArea || !canSubmitLocations) return;
    if (!pending && (!pickupAddress.trim() || !dropoffAddress.trim() || (intermediateEnabled && (!intermediate.address.trim() || !requestStopArea)))) {
      setError('أدخل عنوان الانطلاق والوجهة وعنوان الوقفة عند إضافتها.');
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
    const parsedIntermediatePin = intermediateEnabled ? parseCoordinatePairInput(intermediate.latitude, intermediate.longitude) : null;
    if (!pending && parsedIntermediatePin === 'invalid') {
      setError('أدخل خط عرض وخط طول صالحين معًا للوقفة، أو اتركهما فارغين.');
      return;
    }
    if (!pending && intermediateEnabled && (!fareEstimate || parsedPickupPin === 'invalid' || parsedDropoffPin === 'invalid' ||
      parsedIntermediatePin === 'invalid' || !parsedIntermediatePin || parsedPickupPin.lat === null || parsedDropoffPin.lat === null || parsedIntermediatePin.lat === null)) {
      setError('حدّد إحداثيات النقاط الثلاث واعرض تقدير أجرة المسار قبل الطلب.');
      return;
    }
    const intent = pending ?? {
      requestId: checkpointId ?? uuid.v4(), pickupAreaId: requestPickupArea, pickupAddress: pickupAddress.trim(),
      dropoffAreaId: requestDropoffArea, dropoffAddress: dropoffAddress.trim(), vehicleClass,
      ...(intermediateEnabled && requestStopArea && parsedIntermediatePin && parsedIntermediatePin !== 'invalid' &&
        parsedIntermediatePin.lat !== null && parsedIntermediatePin.lng !== null ? { intermediateStop: {
        areaId: requestStopArea,
        address: intermediate.address.trim(),
        latitude: parsedIntermediatePin.lat,
        longitude: parsedIntermediatePin.lng,
        ...(intermediate.accessNote.trim() ? { accessNote: intermediate.accessNote.trim() } : {}),
      } } : {}),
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

  const pickupCoords = parseCoordinatePairInput(pickupLat, pickupLng);
  const dropoffCoords = parseCoordinatePairInput(dropoffLat, dropoffLng);
  const intermediateCoords = intermediateEnabled ? parseCoordinatePairInput(intermediate.latitude, intermediate.longitude) : null;
  const canEstimate =
    pickupCoords !== 'invalid' &&
    pickupCoords.lat !== null &&
    pickupCoords.lng !== null &&
    dropoffCoords !== 'invalid' &&
    dropoffCoords.lat !== null &&
    dropoffCoords.lng !== null &&
    (!intermediateEnabled || (intermediateCoords !== 'invalid' && intermediateCoords !== null && intermediateCoords.lat !== null && intermediateCoords.lng !== null));

  useLayoutEffect(() => {
    void scope;
    void vehicleClass;
    void pickupLat;
    void pickupLng;
    void pickup.areaId; void pickup.address; void pickup.accessNote;
    void dropoffLat;
    void dropoffLng;
    void dropoff.areaId; void dropoff.address; void dropoff.accessNote;
    void intermediateEnabled; void intermediate.areaId; void intermediate.address; void intermediate.accessNote; void intermediate.latitude; void intermediate.longitude;
    fareGeneration.current++;
    setFareEstimate(null);
    setFareEstimateError('');
    setFareEstimateBusy(false);
    return () => { fareGeneration.current++; };
  }, [scope, vehicleClass, pickupLat, pickupLng, pickup.areaId, pickup.address, pickup.accessNote, dropoffLat, dropoffLng, dropoff.areaId, dropoff.address, dropoff.accessNote, intermediateEnabled, intermediate.areaId, intermediate.address, intermediate.accessNote, intermediate.latitude, intermediate.longitude]);

  async function requestFareEstimate() {
    if (
      pickupCoords === 'invalid' ||
      pickupCoords.lat === null ||
      pickupCoords.lng === null ||
      dropoffCoords === 'invalid' ||
      dropoffCoords.lat === null ||
      dropoffCoords.lng === null || (intermediateEnabled && (intermediateCoords === 'invalid' || intermediateCoords === null || intermediateCoords.lat === null || intermediateCoords.lng === null))
    ) {
      setFareEstimateError('أدخل إحداثيات الانطلاق والوصول لحساب التقدير.');
      return;
    }
    const generation = ++fareGeneration.current;
    setFareEstimateBusy(true);
    setFareEstimateError('');
    try {
      const estimate = await client.estimateRideFare(session, {
        pickupLatitude: pickupCoords.lat,
        pickupLongitude: pickupCoords.lng,
        dropoffLatitude: dropoffCoords.lat,
        dropoffLongitude: dropoffCoords.lng,
        ...(intermediateEnabled && intermediateCoords && intermediateCoords !== 'invalid' && intermediateCoords.lat !== null && intermediateCoords.lng !== null ? { intermediateLatitude: intermediateCoords.lat, intermediateLongitude: intermediateCoords.lng } : {}),
        vehicleClass,
      });
      if (generation === fareGeneration.current) setFareEstimate(estimate);
    } catch {
      if (generation !== fareGeneration.current) return;
      setFareEstimate(null);
      setFareEstimateError('تعذّر حساب تقدير الأجرة حاليًا. يمكنك متابعة طلب الرحلة.');
    } finally {
      if (generation === fareGeneration.current) setFareEstimateBusy(false);
    }
  }

  return (
    <View testID="customer-rides-panel" style={{ flex: 1, position: 'relative' }}>
      <RideRequestForm
        vehicleClass={vehicleClass}
        setVehicleClass={setVehicleClass}
        areaRead={areaRead}
        areas={areas}
        savedAddresses={savedAddresses}
        pickup={pickup}
        dropoff={dropoff}
        intermediate={intermediate}
        intermediateEnabled={intermediateEnabled}
        onToggleIntermediate={() => { setIntermediateEnabled(value => !value); if (!intermediateEnabled) setIntermediate(emptyTransportLocation(areas[0]?.serviceAreaId)); else setIntermediate(emptyTransportLocation()); }}
        onChangeIntermediateArea={areaId => setIntermediate(current => changeTransportArea(current, areaId))}
        onChangeIntermediateLocation={address => setIntermediate(current => changeTransportLocation(current, current.areaId, address))}
        onSetIntermediateAccessNote={note => setIntermediate(current => ({ ...current, accessNote: note }))}
        onSetIntermediatePin={(latitude, longitude) => setIntermediate(current => ({ ...current, latitude, longitude }))}
        onSelectIntermediateAddress={item => { const [latitude, longitude] = savedAddressPin(item); setIntermediate({ areaId: item.serviceAreaId, address: item.address, latitude, longitude, accessNote: '' }); }}
        canSubmitLocations={canSubmitLocations && (!!pending || !intermediateEnabled || !!fareEstimate)}
        onReload={() => void load()}
        onSelectAddress={selectAddress}
        onChangeArea={changeArea}
        onChangeLocation={changeLocation}
        onSetAccessNote={setAccessNote}
        onSetPin={setPin}
        busy={busy}
        loading={loading}
        restoring={restoring}
        storageBlocked={storageBlocked}
        hasPending={!!pending}
        hasRows={rows !== null}
        checkpointId={checkpointId}
        recoveryMessage={recoveryMessage}
        notice={notice}
        error={error}
        onSubmit={() => void submit()}
        onRestore={() => void restore()}
        canEstimate={canEstimate}
        fareEstimate={fareEstimate}
        fareEstimateBusy={fareEstimateBusy}
        fareEstimateError={fareEstimateError}
        onEstimateFare={() => void requestFareEstimate()}
        onOpenHistory={() => setShowHistory(true)}
      />

      {showHistory ? <View style={{ position: 'absolute', top: 8, start: 8, end: 8, bottom: 108, zIndex: 4 }}>
      <ScrollView keyboardShouldPersistTaps="handled" style={{ flex: 1 }} contentContainerStyle={{ paddingBottom: 12 }}>
      <Card elevated>
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>سجل الرحلات</SectionTitle>
          <Row gap="xs" alignItems="center">
            <Button compact variant="ghost" disabled={loading || busy} onPress={() => void load()}>تحديث</Button>
            <Button compact variant="secondary" onPress={() => setShowHistory(false)}>إغلاق</Button>
          </Row>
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
            <RideHistoryRow
              key={ride.id}
              ride={ride}
              client={client}
              scope={scope}
              areas={areas}
              addresses={savedAddresses.addresses}
              session={session}
              busy={busy}
              cancelReview={cancelReview}
              onUpdated={updated => setRows(previous => (previous ?? []).map(item => item.id === updated.id ? updated : item))}
              onDenied={onRideDenied}
              onReviewCancel={setCancelReview}
              onCancelRide={target => void cancelRide(target)}
            />
          ))
        )}
        {history.pageError ? <Body role="alert" color="warning">تعذّر تحميل سجل إضافي. أعد المحاولة.</Body> : null}
        {!historyQuery && history.more ? <Button variant="secondary" disabled={history.loadingMore} onPress={() => void history.loadMore()}>عرض رحلات سابقة إضافية</Button> : null}
      </Card>
      </ScrollView>
      </View> : null}
    </View>
  );
}
