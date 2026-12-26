import { useCallback, useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import {
  ServiceError,
  type AssignmentDocument,
  type AssignmentDocumentType,
  type RegisteredVehicleHold,
  type Session,
  type VehicleAssignmentContext,
  type VehicleServicePolicy,
  type VehicleServicePolicyService,
  type productClient,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui-expo/components';

const docTypeLabels: Record<AssignmentDocumentType, string> = {
  driver_license: 'رخصة القيادة',
  vehicle_registration: 'استمارة المركبة',
  insurance: 'التأمين',
};
const docStateLabels = {
  pending: { label: 'بانتظار المراجعة', tone: 'warning' as const },
  verified: { label: 'موثّق', tone: 'success' as const },
  rejected: { label: 'مرفوض', tone: 'danger' as const },
};
const serviceLabels: Record<VehicleServicePolicyService, string> = {
  store: 'توصيل المتاجر',
  ride: 'الرحلات',
  parcel: 'وصل لي',
  shopping: 'التسوق العالمي',
};
const docTypes: AssignmentDocumentType[] = ['driver_license', 'vehicle_registration', 'insurance'];
const services: VehicleServicePolicyService[] = ['store', 'ride', 'parcel', 'shopping'];

function newRequestId(): string {
  return uuid.v4();
}

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
};

export function VehicleAssignmentPanel({ client, session }: Props) {
  const [context, setContext] = useState<VehicleAssignmentContext | null>(null);
  const [docs, setDocs] = useState<AssignmentDocument[]>([]);
  const [holds, setHolds] = useState<RegisteredVehicleHold[]>([]);
  const [policies, setPolicies] = useState<Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>>>({});
  const [docType, setDocType] = useState<AssignmentDocumentType>('driver_license');
  const [docNumber, setDocNumber] = useState('');
  const [expiresOn, setExpiresOn] = useState('');
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const reads = useRef(0);
  const active = useRef(true);

  const load = useCallback(async () => {
    const request = ++reads.current;
    setLoading(true);
    setError('');
    try {
      const ctx = await client.captainVehicleAssignmentContext(session);
      if (!active.current || request !== reads.current) return;
      setContext(ctx);
      const selectedVehicleId = ctx.selection.vehicleId ?? undefined;
      const [docRes, storeRes, rideRes, parcelRes, shoppingRes, holdRes] = await Promise.allSettled([
        client.captainAssignmentDocuments(session, selectedVehicleId ? { vehicleId: selectedVehicleId } : {}),
        client.captainVehicleServicePolicy(session, 'store'),
        client.captainVehicleServicePolicy(session, 'ride'),
        client.captainVehicleServicePolicy(session, 'parcel'),
        client.captainVehicleServicePolicy(session, 'shopping'),
        ctx.selection.vehicleId !== null
          ? client.captainRegisteredVehicleHolds(session, ctx.selection.vehicleId)
          : Promise.resolve({ items: [] as RegisteredVehicleHold[] }),
      ]);
      if (!active.current || request !== reads.current) return;
      const failedLabels: string[] = [];
      if (docRes.status === 'fulfilled') setDocs(docRes.value.items);
      else { setDocs([]); failedLabels.push('المستندات'); }
      const nextPolicies: Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>> = {};
      if (storeRes.status === 'fulfilled') nextPolicies.store = storeRes.value;
      if (rideRes.status === 'fulfilled') nextPolicies.ride = rideRes.value;
      if (parcelRes.status === 'fulfilled') nextPolicies.parcel = parcelRes.value;
      if (shoppingRes.status === 'fulfilled') nextPolicies.shopping = shoppingRes.value;
      setPolicies(nextPolicies);
      if ([storeRes, rideRes, parcelRes, shoppingRes].some((r) => r.status === 'rejected')) {
        failedLabels.push('سياسات الخدمة');
      }
      if (holdRes.status === 'fulfilled') setHolds(holdRes.value.items);
      else { setHolds([]); failedLabels.push('تعليقات المركبة'); }
      if (failedLabels.length > 0) {
        setError(`تعذّر تحميل: ${failedLabels.join('، ')}. بقية بيانات التعيين معروضة.`);
      }
    } catch {
      if (!active.current || request !== reads.current) return;
      setContext(null);
      setDocs([]);
      setHolds([]);
      setPolicies({});
      setError('تعذّر تحميل سياق تعيين المركبة ومستنداته.');
    } finally {
      if (active.current && request === reads.current) setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    active.current = true;
    setContext(null);
    setDocs([]);
    setHolds([]);
    setPolicies({});
    setNotice('');
    setError('');
    void load();
    return () => {
      active.current = false;
      reads.current++;
    };
  }, [load]);

  async function submitDoc() {
    if (saving) return;
    const isVehicleDoc = docType !== 'driver_license';
    const vehicleId = isVehicleDoc ? (context?.selection.vehicleId ?? null) : null;
    const identityRevision = isVehicleDoc ? (context?.identityRevision ?? null) : null;
    if (isVehicleDoc && (vehicleId === null || identityRevision === null)) {
      setError('اختر مركبة مسجلة أولاً قبل إرسال مستند مرتبط بالمركبة.');
      return;
    }
    const existing = docs.find((d) => d.type === docType && d.vehicleId === vehicleId);
    setSaving(true);
    setError('');
    setNotice('');
    try {
      await client.submitCaptainAssignmentDocument(session, {
        requestId: newRequestId(),
        vehicleId,
        identityRevision,
        type: docType,
        number: docNumber.trim(),
        expiresOn: expiresOn.trim() ? expiresOn.trim() : null,
        revision: existing?.revision ?? 0,
      });
      setDocNumber('');
      setExpiresOn('');
      setNotice('تم إرسال المستند للمراجعة.');
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setError('تغيّر إصدار المستند أو هوية المركبة. حدّث البيانات ثم أعد المحاولة.');
      } else {
        setError('تعذّر إرسال المستند. تأكد من الحقول المطلوبة.');
      }
    } finally {
      setSaving(false);
    }
  }

  return (
    <Card testID="captain-vehicle-assignment">
      <Stack gap="sm">
        <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
          <SectionTitle>ربط المركبة بالتعيين والسلامة</SectionTitle>
          <Badge tone={context?.active ? 'success' : 'warning'}>
            {context?.active ? 'بوابة التعيين مفعّلة' : 'بوابة التعيين غير مفعّلة'}
          </Badge>
        </Row>
        <Body size="caption" color="muted">
          {context
            ? `إصدار البوابة: ${context.revision} — المركبة المختارة: ${
                context.selection.vehicleId ? `#${context.selection.vehicleId} (إصدار الاختيار ${context.selection.revision} / الهوية ${context.identityRevision ?? '-'})` : 'لا يوجد اختيار حالي'
              }`
            : 'جارٍ تحميل حالة التعيين…'}
        </Body>
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}

        <Stack gap="xs">
          <Body size="body" emphasis="strong">مستندات التعيين</Body>
          <Row gap="xs" flexWrap="wrap">
            {docTypes.map((t) => (
              <Button key={t} variant={docType === t ? 'primary' : 'ghost'} onPress={() => setDocType(t)}>
                {docTypeLabels[t]}
              </Button>
            ))}
          </Row>
          <Field label="رقم المستند" value={docNumber} onChangeText={setDocNumber} maxLength={64} />
          <Field label="تاريخ الانتهاء (YYYY-MM-DD، اختياري)" value={expiresOn} onChangeText={setExpiresOn} maxLength={10} />
          <Row gap="sm" flexWrap="wrap">
            <Button variant="primary" disabled={saving || loading || !docNumber.trim()} onPress={() => void submitDoc()}>
              إرسال المستند للمراجعة
            </Button>
            <Button variant="ghost" disabled={loading || saving} onPress={() => void load()}>
              تحديث
            </Button>
          </Row>
          {docs.map((doc) => (
            <Row key={doc.id} justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
              <Body size="caption">
                {docTypeLabels[doc.type]} — {doc.number} (إصدار {doc.revision})
                {doc.reviewNote ? ` — ${doc.reviewNote}` : ''}
              </Body>
              <Badge tone={docStateLabels[doc.state].tone}>{docStateLabels[doc.state].label}</Badge>
            </Row>
          ))}
        </Stack>

        {holds.length > 0 ? (
          <Stack gap="xs">
            <Body size="body" emphasis="strong">إيقافات السلامة للمركبة المختارة</Body>
            {holds.map((hold) => (
              <Banner key={hold.id} tone={hold.active ? 'danger' : 'success'}>
                {hold.active ? 'إيقاف نشط: ' : 'مفرج عنه: '}
                {hold.reason} — شروط الإرجاع: {hold.returnConditions}
                {hold.releaseNote ? ` — ملاحظة الإفراج: ${hold.releaseNote}` : ''}
              </Banner>
            ))}
          </Stack>
        ) : null}

        <Stack gap="xs">
          <Body size="body" emphasis="strong">سياسات الخدمات</Body>
          {services.map((svc) => {
            const p = policies[svc];
            return (
              <Body key={svc} size="caption" color="muted">
                {serviceLabels[svc]}: {p && p.version > 0 ? `إصدار ${p.version}` : 'غير منشورة بعد'}
              </Body>
            );
          })}
        </Stack>
      </Stack>
    </Card>
  );
}
