import { useCallback, useEffect, useState } from 'react';
import {
  ServiceError,
  type CaptainVehicle,
  type CaptainVehicleType,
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
import { MaintenanceReminder } from './MaintenanceReminder';
import { VehicleDocumentsPanel } from './VehicleDocumentsPanel';
import { VehicleInspectionsPanel } from './VehicleInspectionsPanel';
import { VehicleSafetyHoldsPanel } from './VehicleSafetyHoldsPanel';
import { VehicleAssignmentPanel } from './VehicleAssignmentPanel';

const typeLabels: Record<CaptainVehicleType, string> = {
  bicycle: 'دراجة هوائية',
  motorcycle: 'دراجة نارية',
  car: 'سيارة',
  van: 'فان توصيل',
};
const typeOptions: CaptainVehicleType[] = ['motorcycle', 'car', 'van', 'bicycle'];

const stateLabels = {
  pending: { label: 'بانتظار مراجعة المشغل', tone: 'warning' as const },
  verified: { label: 'موثقة', tone: 'success' as const },
  rejected: { label: 'مرفوضة — تحتاج تعديل', tone: 'danger' as const },
};

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  initialVehicle: CaptainVehicle | null;
  initialOpenReminder?: boolean;
};

export function VehiclePanel({ client, session, initialVehicle, initialOpenReminder = false }: Props) {
  const [vehicle, setVehicle] = useState<CaptainVehicle | null>(initialVehicle);
  const [vehicleType, setVehicleType] = useState<CaptainVehicleType>(initialVehicle?.vehicleType ?? 'motorcycle');
  const [plateNumber, setPlateNumber] = useState(initialVehicle?.plateNumber ?? '');
  const [makeModel, setMakeModel] = useState(initialVehicle?.makeModel ?? '');
  const [color, setColor] = useState(initialVehicle?.color ?? '');
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');

  const sync = useCallback((next: CaptainVehicle | null) => {
    setVehicle(next);
    if (next) {
      setVehicleType(next.vehicleType);
      setPlateNumber(next.plateNumber);
      setMakeModel(next.makeModel);
      setColor(next.color);
    }
  }, []);

  useEffect(() => {
    sync(initialVehicle);
  }, [initialVehicle, sync]);

  async function refresh() {
    if (loading || saving) return;
    setLoading(true);
    setError('');
    try {
      sync(await client.captainVehicle(session));
    } catch {
      setError('تعذّر تحديث بيانات المركبة.');
    } finally {
      setLoading(false);
    }
  }

  async function save() {
    if (saving || loading) return;
    setError('');
    setNotice('');
    const p = plateNumber.trim();
    const m = makeModel.trim();
    const c = color.trim();
    if (!p || !m || !c) {
      setError('أدخل رقم اللوحة والموديل واللون.');
      return;
    }
    setSaving(true);
    try {
      const saved = await client.upsertCaptainVehicle(session, {
        vehicleType,
        plateNumber: p,
        makeModel: m,
        color: c,
        revision: vehicle?.revision ?? 0,
      });
      sync(saved);
      setNotice('تم حفظ بيانات المركبة وإرسالها للمراجعة.');
    } catch (e) {
      if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت بيانات المركبة. تم إعادة تحميل أحدث نسخة.');
        void refresh();
      } else {
        setError('تعذّر حفظ بيانات المركبة. تأكد من تفعيل حساب الكابتن وصحة البيانات.');
      }
    } finally {
      setSaving(false);
    }
  }

  return (
    <Stack gap="lg" testID="captain-vehicle-panel">
      <Card padding="lg" gap="md">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>الملف التشغيلي الحالي للمركبة</SectionTitle>
          {vehicle ? (
            <Badge tone={stateLabels[vehicle.verificationState].tone}>
              {stateLabels[vehicle.verificationState].label}
            </Badge>
          ) : (
            <Badge tone="neutral">غير مسجلة</Badge>
          )}
        </Row>
        <Body color="muted">يستمر استخدام هذا الملف في الإجراءات التشغيلية الحالية إلى حين تفعيل سجل المركبات.</Body>
        {vehicle?.reviewNote ? (
          <Banner tone={vehicle.verificationState === 'rejected' ? 'warning' : 'info'}>
            {`ملاحظة المشغل: ${vehicle.reviewNote}`}
          </Banner>
        ) : null}
        {loading ? (
          <SkeletonCard lines={2} />
        ) : (
          <Stack gap="sm">
            <Body emphasis="strong">نوع المركبة</Body>
            <Row gap="xs" flexWrap="wrap">
              {typeOptions.map(option => (
                <Button
                  key={option}
                  compact
                  selected={vehicleType === option}
                  variant={vehicleType === option ? 'tonal' : 'secondary'}
                  disabled={saving}
                  onPress={() => setVehicleType(option)}
                >
                  {typeLabels[option]}
                </Button>
              ))}
            </Row>
            <Field label="رقم اللوحة" placeholder="مثال: 12345 أ" value={plateNumber} maxLength={32} disabled={saving} onChangeText={setPlateNumber} />
            <Field label="الشركة والموديل" placeholder="مثال: هوندا 2024" value={makeModel} maxLength={80} disabled={saving} onChangeText={setMakeModel} />
            <Field label="اللون" placeholder="مثال: أحمر" value={color} maxLength={40} disabled={saving} onChangeText={setColor} />
            <Body size="caption" color="muted">
              تعديل أي معلومة يعيد حالة المركبة إلى «بانتظار مراجعة المشغل».
            </Body>
            <Row gap="sm" flexWrap="wrap">
              <Button variant="primary" disabled={saving || loading} onPress={() => void save()}>
                {vehicle ? 'تحديث بيانات المركبة' : 'حفظ بيانات المركبة'}
              </Button>
              <Button variant="ghost" disabled={saving || loading} onPress={() => void refresh()}>
                تحديث الحالة
              </Button>
            </Row>
          </Stack>
        )}
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      </Card>
      {vehicle ? <VehicleSafetyHoldsPanel key={`safety-holds-${vehicle.captainPersonId}`} client={client} session={session} /> : null}
      <VehicleAssignmentPanel client={client} session={session} />
      {vehicle ? <MaintenanceReminder key={`reminder-${vehicle.captainPersonId}`} client={client} session={session} vehicle={vehicle}
        initialOpen={initialOpenReminder} /> : null}
      {vehicle ? <VehicleDocumentsPanel key={`documents-${vehicle.revision}`} client={client} session={session} /> : null}
      {vehicle ? (
        <VehicleInspectionsPanel key={`inspections-${vehicle.captainPersonId}`} client={client} session={session}
          vehicle={vehicle} onRefreshVehicle={refresh} />
      ) : null}
    </Stack>
  );
}
