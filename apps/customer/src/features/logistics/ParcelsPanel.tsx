import { useCallback, useEffect, useState } from 'react';
import { router } from 'expo-router';
import {
  ServiceError,
  formatMoney,
  type ActiveServiceArea,
  type ParcelRequest,
  type ParcelStatus,
  type Session,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
} from '@bthwani/ui-expo/components';
import { DeliveryBoard, type Client } from '@bthwani/ui-expo/delivery-board';

const statusMeta: Record<ParcelStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'طلب جديد', tone: 'warning' },
  quoted: { label: 'تم التسعير', tone: 'accent' },
  accepted: { label: 'مقبول', tone: 'accent' },
  in_transit: { label: 'في الطريق', tone: 'accent' },
  delivered: { label: 'تم التسليم', tone: 'success' },
  cancelled: { label: 'ملغي', tone: 'neutral' },
};

function ParcelsContent({ client, session }: { client: Client; session: Session }) {
  const [rows, setRows] = useState<ParcelRequest[] | null>(null);
  const [areas, setAreas] = useState<ActiveServiceArea[]>([]);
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

  const load = useCallback(async (message = '') => {
    setLoading(true);
    setError('');
    try {
      const [parcels, serviceAreas] = await Promise.all([
        client.customerParcels(session),
        client.listActiveServiceAreas(),
      ]);
      setRows(parcels);
      setAreas(serviceAreas);
      if (serviceAreas.length > 0) {
        setPickupAreaId(prev => prev ?? serviceAreas[0]!.serviceAreaId);
        setDropoffAreaId(prev => prev ?? serviceAreas[0]!.serviceAreaId);
      }
      setError(message);
    } catch {
      setError('تعذّر تحميل طلبات الطرود.');
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  async function submit() {
    if (busy || !pickupAreaId || !dropoffAreaId) return;
    if (!pickupAddress.trim() || !dropoffAddress.trim() || !recipientName.trim() || !description.trim()) {
      setError('يرجى تعبئة جميع بيانات الاستلام والتسليم ووصف الطرد.');
      return;
    }
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const created = await client.createParcelRequest(session, {
        pickupAreaId,
        pickupAddress: pickupAddress.trim(),
        dropoffAreaId,
        dropoffAddress: dropoffAddress.trim(),
        recipientName: recipientName.trim(),
        parcelDescription: description.trim(),
      });
      setRows(prev => [created, ...(prev ?? [])]);
      setPickupAddress('');
      setDropoffAddress('');
      setRecipientName('');
      setDescription('');
      setNotice(`تم إرسال طلب الطرد #${created.id}. سيظهر عرض السعر بعد مراجعة المشغل.`);
    } catch {
      setError('تعذّر إرسال طلب الطرد. راجع البيانات وأعد المحاولة.');
    } finally {
      setBusy(false);
    }
  }

  async function cancelParcel(row: ParcelRequest) {
    if (busy) return;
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
      } else {
        setError('تعذّر إلغاء طلب الطرد.');
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <Stack gap="lg" testID="customer-parcels-panel">
      <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="md">
        <SectionTitle>طلب توصيل طرد جديد</SectionTitle>
        <Body color="muted">أرسل طردًا من نقطة إلى نقطة بشكل مستقل عن المتاجر. لا يتم احتساب رسوم تلقائية قبل مراجعة المشغل.</Body>
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة الاستلام</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`p-${a.serviceAreaId}`} compact selected={pickupAreaId === a.serviceAreaId} variant={pickupAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} onPress={() => setPickupAreaId(a.serviceAreaId)}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان الاستلام" value={pickupAddress} onChangeText={setPickupAddress} maxLength={240} disabled={busy} />
        {areas.length > 0 ? (
          <Stack gap="xs">
            <Body emphasis="strong">منطقة التسليم</Body>
            <Row gap="xs" flexWrap="wrap">
              {areas.map(a => (
                <Button key={`d-${a.serviceAreaId}`} compact selected={dropoffAreaId === a.serviceAreaId} variant={dropoffAreaId === a.serviceAreaId ? 'tonal' : 'secondary'} onPress={() => setDropoffAreaId(a.serviceAreaId)}>
                  {`${a.cityName} — ${a.serviceAreaName}`}
                </Button>
              ))}
            </Row>
          </Stack>
        ) : null}
        <Field label="عنوان التسليم" value={dropoffAddress} onChangeText={setDropoffAddress} maxLength={240} disabled={busy} />
        <Field label="اسم المستلم" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={busy} />
        <Field label="وصف الطرد" value={description} onChangeText={setDescription} maxLength={200} disabled={busy} />
        <Button variant="primary" disabled={busy || !pickupAreaId || !dropoffAreaId} onPress={() => void submit()}>
          إرسال طلب الطرد
        </Button>
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      </Stack>

      <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="md">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>طلبات الطرود السابقة</SectionTitle>
          <Button compact variant="ghost" disabled={loading || busy} onPress={() => void load()}>تحديث</Button>
        </Row>
        {loading && !rows ? (
          <SkeletonCard lines={2} />
        ) : !rows || rows.length === 0 ? (
          <EmptyState role="status" title="لا توجد طلبات طرود بعد." description="أنشئ أول طلب توصيل مستقل من النموذج أعلاه." />
        ) : (
          rows.map(row => (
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
              {row.operatorNote ? <Body size="caption" color="muted">{`ملاحظة: ${row.operatorNote}`}</Body> : null}
              {row.status === 'requested' || row.status === 'quoted' ? (
                <Button compact variant="ghost" disabled={busy} onPress={() => void cancelParcel(row)}>إلغاء الطلب</Button>
              ) : null}
            </Stack>
          ))
        )}
      </Stack>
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
        ready ? <ParcelsContent client={reader.client} session={reader.session} /> : <EmptyState role="status" title="خدمة الطرود غير متاحة." />
      }
    />
  );
}
