import { useCallback, useEffect, useRef, useState } from 'react';
import Feather from '@expo/vector-icons/Feather';
import {
  ServiceError,
  parseIntegerInput,
  type Session,
  type StoreStaffGrant,
  type StoreStaffRole,
  type productClient,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  MetricTile,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
  Title,
} from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';

const roleLabels: Record<StoreStaffRole, string> = {
  manager: 'مدير متجر',
  orders: 'إدارة الطلبات',
  catalog: 'إدارة المنتجات',
};
const roleOptions: StoreStaffRole[] = ['manager', 'orders', 'catalog'];

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  disabled?: boolean;
  active?: boolean;
};

export function StoreStaffPanel({ client, session, storeId, disabled = false, active = true }: Props) {
  const theme = useDesignTheme();
  const [rows, setRows] = useState<StoreStaffGrant[] | null>(null);
  const [loading, setLoading] = useState(true);
  const activeRef = useRef(active);
  activeRef.current = active;
  const readGeneration = useRef(0);
  const [saving, setSaving] = useState(false);
  const [personInput, setPersonInput] = useState('');
  const [role, setRole] = useState<StoreStaffRole>('orders');
  const [confirmRevoke, setConfirmRevoke] = useState<number | null>(null);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const load = useCallback(async (message = '') => {
    if (!activeRef.current) return;
    const generation = ++readGeneration.current;
    setLoading(true);
    setRows(null);
    setConfirmRevoke(null);
    setError('');
    setNotice('');
    try {
      const data = await client.storeStaff(session, storeId);
      if (generation !== readGeneration.current || !activeRef.current) return;
      setRows(data);
      setError(message);
    } catch {
      if (generation !== readGeneration.current || !activeRef.current) return;
      setError('تعذّر تحميل قائمة موظفي المتجر.');
    } finally {
      if (generation === readGeneration.current && activeRef.current) setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    activeRef.current = active;
    if (active) void load();
    else {
      setRows(null);
      setConfirmRevoke(null);
      setNotice('');
      setError('');
    }
    return () => { activeRef.current = false; readGeneration.current++; };
  }, [active, load]);

  async function handleGrant() {
    if (saving || disabled || !activeRef.current || !rows || loading) return;
    setError('');
    setNotice('');
    const personId = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
    if (personId === null) {
      setError('أدخل رقم شخص صحيحًا للموظف.');
      return;
    }
    const previous = rows.find(row => row.personId === personId);
    setSaving(true);
    try {
      const saved = await client.grantStoreStaff(session, storeId, {
        personId, role, expectedRevision: previous?.revision ?? 0,
      });
      if (activeRef.current) {
        setPersonInput('');
        await load();
        if (activeRef.current) setNotice(`تم حفظ صلاحية «${roleLabels[saved.role]}» للموظف #${saved.personId}.`);
      }
    } catch (e) {
      if (!activeRef.current) return;
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت صلاحية الموظف. راجع النسخة الحالية قبل الحفظ.');
      } else if (e instanceof ServiceError && e.status === 400) {
        setError('تعذّر منح الصلاحية. تأكد من صحة رقم الشخص وأنه ليس حساب المالك نفسه.');
      } else {
        await load('تعذّر تأكيد حفظ الصلاحية. راجع القائمة قبل المحاولة.');
      }
    } finally {
      setSaving(false);
    }
  }

  async function handleRevoke(grant: StoreStaffGrant) {
    if (saving || disabled || !activeRef.current || !rows || loading) return;
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.revokeStoreStaff(session, storeId, grant.personId, {
        revision: grant.revision,
      });
      if (activeRef.current) {
        await load();
        if (activeRef.current) setNotice(`تم سحب صلاحية الموظف #${updated.personId}.`);
      }
    } catch (e) {
      if (!activeRef.current) return;
      if (e instanceof ServiceError && e.status === 409) {
        await load('تغيّرت بيانات الموظف. تم تحديث القائمة.');
      } else {
        await load('تعذّر تأكيد سحب الصلاحية. راجع القائمة قبل المحاولة.');
      }
    } finally {
      setSaving(false);
    }
  }

  const totalCount = rows?.length ?? 0;
  const activeCount = rows?.filter(r => r.active).length ?? 0;
  const enteredPerson = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
  const regrant = rows?.find(row => row.personId === enteredPerson && !row.active);

  return (
    <Stack gap="lg" testID="merchant-staff-panel">
      <Stack gap="xs">
        <Title>موظفو المتجر</Title>
        <Body color="muted">تفويض صلاحيات تشغيلية محددة للموظفين، منفصلة تمامًا عن ملكية المتجر.</Body>
      </Stack>

      {rows ? <Row gap="md" flexWrap="wrap">
        <MetricTile label="المسجلون" value={totalCount} tone="neutral" />
        <MetricTile label="نشطون" value={activeCount} tone={activeCount > 0 ? 'success' : 'neutral'} />
        <MetricTile label="موقوفون" value={totalCount - activeCount} tone={totalCount - activeCount > 0 ? 'warning' : 'neutral'} />
      </Row> : null}

      <Card padding="lg" gap="md">
        <SectionTitle>تفويض موظف جديد أو تحديث دوره</SectionTitle>
        <Field
          label="رقم الشخص (الموظف)"
          placeholder="أدخل رقم الشخص"
          keyboardType="number-pad"
          value={personInput}
          disabled={saving || disabled}
          onChangeText={value => {
            setPersonInput(value);
            if (error) setError('');
          }}
        />
        <Row gap="xs" flexWrap="wrap">
          {roleOptions.map(option => (
            <Button
              key={option}
              compact
              selected={role === option}
              variant={role === option ? 'tonal' : 'secondary'}
              disabled={saving || disabled}
              onPress={() => setRole(option)}
            >
              {roleLabels[option]}
            </Button>
          ))}
        </Row>
        <Button variant="primary" disabled={saving || disabled || loading || !rows || !personInput.trim()} onPress={() => void handleGrant()}>
          {regrant ? 'إعادة منح صلاحية الموظف' : 'حفظ صلاحية الموظف'}
        </Button>
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      </Card>

      <Card padding="lg" gap="md">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>الصلاحيات المفوّضة</SectionTitle>
          <Button compact variant="ghost" disabled={loading || saving} onPress={() => void load()}>
            تحديث الموظفين
          </Button>
        </Row>
        {loading && !rows ? (
          <Stack gap="sm">
            <Body role="status" color="muted">جارٍ تحميل الموظفين…</Body>
            <SkeletonCard lines={2} />
          </Stack>
        ) : !rows ? (
          <Body role="status" color="muted">قائمة الموظفين غير متاحة. أعد تحميلها للتحقق من صلاحيتك.</Body>
        ) : rows.length === 0 ? (
          <EmptyState
            icon={<Feather name="user-check" size={24} color={theme.accent} />}
            role="status"
            title="لا يوجد موظفون مفوّضون لهذا المتجر بعد."
            description="أضف رقم شخص مسجل واختر دوره التشغيلي من النموذج أعلاه."
          />
        ) : (
          rows.map(grant => (
            <Card key={grant.personId} gap="sm" padding="md">
              <Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="sm">
                <Row alignItems="center" gap="xs" flexWrap="wrap">
                  <ItemTitle>{`موظف #${grant.personId}`}</ItemTitle>
                  <Badge tone="accent">{roleLabels[grant.role]}</Badge>
                  <Badge tone={grant.active ? 'success' : 'neutral'}>
                    {grant.active ? 'نشط' : 'مسحوبة'}
                  </Badge>
                </Row>
              </Row>
              {grant.active ? (
                confirmRevoke === grant.personId ? (
                  <Stack gap="xs" background="control" padding="sm" radius="control">
                    <Body>تأكيد سحب صلاحية هذا الموظف؟</Body>
                    <Row gap="xs" flexWrap="wrap">
                      <Button compact variant="danger" disabled={saving || disabled} onPress={() => void handleRevoke(grant)}>
                        تأكيد السحب
                      </Button>
                      <Button compact variant="ghost" disabled={saving} onPress={() => setConfirmRevoke(null)}>
                        إلغاء
                      </Button>
                    </Row>
                  </Stack>
                ) : (
                  <Button compact variant="ghost" disabled={saving || disabled} onPress={() => setConfirmRevoke(grant.personId)}>
                    سحب الصلاحية
                  </Button>
                )
              ) : null}
            </Card>
          ))
        )}
      </Card>
    </Stack>
  );
}
