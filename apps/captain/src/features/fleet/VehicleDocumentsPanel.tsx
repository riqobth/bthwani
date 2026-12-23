import { useCallback, useEffect, useRef, useState } from 'react';
import {
  ServiceError,
  type CaptainVehicleDocument,
  type CaptainVehicleDocumentType,
  type Session,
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
  SkeletonCard,
  Stack,
} from '@bthwani/ui-expo/components';

const docTypeLabels: Record<CaptainVehicleDocumentType, string> = {
  driver_license: 'رخصة القيادة',
  vehicle_registration: 'استمارة المركبة',
  insurance: 'التأمين',
};
const docTypes: CaptainVehicleDocumentType[] = ['driver_license', 'vehicle_registration', 'insurance'];
const stateMeta = {
  pending: { label: 'قيد المراجعة', tone: 'warning' as const },
  verified: { label: 'موثقة', tone: 'success' as const },
  rejected: { label: 'مرفوضة', tone: 'danger' as const },
};
const datePattern = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;

function isExpired(expiresOn?: string | null): boolean {
  if (!expiresOn || !datePattern.test(expiresOn)) return false;
  const today = new Date().toISOString().slice(0, 10);
  return expiresOn < today;
}

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
};

export function VehicleDocumentsPanel({ client, session }: Props) {
  const requestVersion = useRef(0);
  const [docs, setDocs] = useState<CaptainVehicleDocument[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [loading, setLoading] = useState(true);
  const [savingType, setSavingType] = useState<CaptainVehicleDocumentType | null>(null);
  const [selectedType, setSelectedType] = useState<CaptainVehicleDocumentType>('driver_license');
  const [docNumber, setDocNumber] = useState('');
  const [expiresOn, setExpiresOn] = useState('');
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');

  const byType = new Map(docs.map(d => [d.docType, d]));
  const current = byType.get(selectedType);
  const expiredCount = docs.filter(d => isExpired(d.expiresOn)).length;
  const verifiedCount = docs.filter(d => d.verificationState === 'verified' && !isExpired(d.expiresOn)).length;
  const pendingCount = docs.filter(d => d.verificationState === 'pending' && !isExpired(d.expiresOn)).length;
  const rejectedCount = docs.filter(d => d.verificationState === 'rejected' && !isExpired(d.expiresOn)).length;

  const load = useCallback(async () => {
    const request = ++requestVersion.current;
    setLoading(true);
    setError('');
    try {
      const list = await client.captainVehicleDocuments(session);
      if (request === requestVersion.current) { setDocs(list); setLoaded(true); }
    } catch {
      if (request === requestVersion.current) { setLoaded(false); setError('تعذّر تحميل وثائق تأهيل المركبة.'); }
    } finally {
      if (request === requestVersion.current) setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
    return () => { requestVersion.current++; };
  }, [load]);

  useEffect(() => {
    const existing = docs.find(d => d.docType === selectedType);
    setDocNumber(existing?.documentNumber ?? '');
    setExpiresOn(existing?.expiresOn ?? '');
  }, [selectedType, docs]);

  async function save() {
    if (savingType || loading) return;
    setError('');
    setNotice('');
    const num = docNumber.trim();
    const exp = expiresOn.trim();
    if (!num) {
      setError('أدخل رقم الوثيقة.');
      return;
    }
    if (exp && !datePattern.test(exp)) {
      setError('أدخل تاريخ الانتهاء بصيغة YYYY-MM-DD أو اتركه فارغًا.');
      return;
    }
    setSavingType(selectedType);
    try {
      const saved = await client.upsertCaptainVehicleDocument(session, {
        docType: selectedType,
        documentNumber: num,
        expiresOn: exp ? exp : null,
        revision: current?.revision ?? 0,
      });
      setDocs(prev => [...prev.filter(d => d.docType !== saved.docType), saved].sort((a, b) => a.docType.localeCompare(b.docType)));
      setNotice(`تم حفظ «${docTypeLabels[saved.docType]}» وإرسالها للمراجعة.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت بيانات الوثيقة. تم تحديث القائمة.');
        void load();
      } else {
        setError('تعذّر حفظ الوثيقة. تأكد من تسجيل المركبة وصحة البيانات.');
      }
    } finally {
      setSavingType(null);
    }
  }

  return (
    <Card padding="lg" gap="md" testID="captain-vehicle-documents-panel">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <SectionTitle>وثائق تأهيل المركبة</SectionTitle>
        {loaded ? <Badge tone={verifiedCount ? 'accent' : 'neutral'}>{`${verifiedCount} / ${docTypes.length} موثقة`}</Badge> : null}
      </Row>
      <Body color="muted">
        أضف بيانات الرخصة والاستمارة والتأمين لمراجعة المشغل. تغيير نوع المركبة أو لوحتها أو موديلها يعيد مراجعة الاستمارة والتأمين.
      </Body>
      {loading ? (
        <SkeletonCard lines={2} />
      ) : (
        <Stack gap="sm">
          {loaded ? <Body color="muted">{`غير مضافة ${docTypes.length - docs.length} · قيد المراجعة ${pendingCount} · مرفوضة ${rejectedCount} · منتهية الصلاحية ${expiredCount}`}</Body> : null}
          <Body size="caption" color="muted">اختر الوثيقة لعرض بياناتها أو إضافة بياناتها ومراجعة ملاحظات المشغل.</Body>
          <Row gap="xs" flexWrap="wrap">
            {docTypes.map(type => {
              const item = byType.get(type);
              return (
                <Button
                  key={type}
                  compact
                  selected={selectedType === type}
                  variant={selectedType === type ? 'tonal' : 'secondary'}
                  disabled={savingType !== null}
                  onPress={() => {
                    setSelectedType(type);
                    setNotice('');
                    setError('');
                  }}
                >
                  {item ? `${docTypeLabels[type]} (${stateMeta[item.verificationState].label})` : docTypeLabels[type]}
                </Button>
              );
            })}
          </Row>
          {current ? (
            <Row gap="xs" alignItems="center" flexWrap="wrap">
              <Badge tone={stateMeta[current.verificationState].tone}>{stateMeta[current.verificationState].label}</Badge>
              {isExpired(current.expiresOn) ? <Badge tone="danger">منتهية الصلاحية</Badge> : null}
              <Body color="muted">{`النسخة #${current.revision}`}</Body>
            </Row>
          ) : null}
          {current?.reviewNote ? (
            <Banner tone={current.verificationState === 'rejected' ? 'warning' : 'info'}>
              {`ملاحظة المشغل: ${current.reviewNote}`}
            </Banner>
          ) : null}
          <Field
            label="رقم الوثيقة"
            placeholder="مثال: DL-2026-001"
            value={docNumber}
            maxLength={64}
            disabled={savingType !== null}
            onChangeText={setDocNumber}
          />
          <Field
            label="تاريخ الانتهاء (اختياري — YYYY-MM-DD)"
            placeholder="2028-12-31"
            value={expiresOn}
            maxLength={10}
            disabled={savingType !== null}
            onChangeText={setExpiresOn}
          />
          <Row gap="sm" flexWrap="wrap">
            <Button variant="primary" disabled={savingType !== null} onPress={() => void save()}>
              {current ? 'تحديث الوثيقة' : 'حفظ الوثيقة'}
            </Button>
            <Button variant="ghost" disabled={savingType !== null} onPress={() => void load()}>
              تحديث الوثائق
            </Button>
          </Row>
        </Stack>
      )}
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
    </Card>
  );
}
