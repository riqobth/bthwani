import { useCallback, useEffect, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { uuid } from 'expo';
import * as SecureStore from 'expo-secure-store';
import { ServiceError, type CaptainVehicleType, type Session, type productClient } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, SkeletonCard, Stack } from '@bthwani/ui-expo/components';

type Client = ReturnType<typeof productClient>;
type Vehicle = Awaited<ReturnType<Client['captainVehicleRegistry']>>['items'][number];
type Selection = NonNullable<Awaited<ReturnType<Client['captainVehicleRegistry']>>['selection']>;
type Details = { vehicleType: CaptainVehicleType; plateNumber: string; makeModel: string; color: string };
type Command =
  | { kind: 'register'; requestId: string; details: Details }
  | { kind: 'update'; requestId: string; id: number; revision: number; details: Details }
  | { kind: 'select'; requestId: string; vehicleId: number; selectionRevision: number };

const labels: Record<CaptainVehicleType, string> = {
  bicycle: 'دراجة هوائية', motorcycle: 'دراجة نارية', car: 'سيارة', van: 'فان توصيل',
};
const types: CaptainVehicleType[] = ['motorcycle', 'car', 'van', 'bicycle'];
const states = {
  pending: { label: 'بانتظار المراجعة', tone: 'warning' as const },
  verified: { label: 'تم التحقق', tone: 'success' as const },
  rejected: { label: 'مرفوضة', tone: 'danger' as const },
  duplicate: { label: 'تحتاج مراجعة التكرار', tone: 'warning' as const },
};
const empty: Details = { vehicleType: 'motorcycle', plateNumber: '', makeModel: '', color: '' };
const secureOptions = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
async function readPending(key: string): Promise<Command | null> {
  const raw = Platform.OS === 'web' ? window.sessionStorage.getItem(key) : await SecureStore.getItemAsync(key, secureOptions);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (!value || typeof value !== 'object' || !('requestId' in value) || typeof value.requestId !== 'string' ||
      !/^[0-9a-f-]{36}$/i.test(value.requestId) || !('kind' in value)) throw new Error('Invalid saved command');
  const c = value as Command;
  if (c.kind === 'select') {
    if (!Number.isSafeInteger(c.vehicleId) || c.vehicleId < 1 || !Number.isSafeInteger(c.selectionRevision) || c.selectionRevision < 0) throw new Error('Invalid selection');
  } else if (c.kind === 'register' || c.kind === 'update') {
    if (!c.details || !types.includes(c.details.vehicleType) || typeof c.details.plateNumber !== 'string' ||
        typeof c.details.makeModel !== 'string' || typeof c.details.color !== 'string' ||
        (c.kind === 'update' && (!Number.isSafeInteger(c.id) || c.id < 1 || !Number.isSafeInteger(c.revision) || c.revision < 1))) throw new Error('Invalid details');
  } else throw new Error('Invalid command');
  return c;
}
async function savePending(key: string, value: Command | null) {
  if (Platform.OS === 'web') {
    if (value) window.sessionStorage.setItem(key, JSON.stringify(value)); else window.sessionStorage.removeItem(key);
  } else if (value) await SecureStore.setItemAsync(key, JSON.stringify(value), secureOptions);
  else await SecureStore.deleteItemAsync(key, secureOptions);
}

export function VehicleRegistryPanel({ client, session }: { client: Client; session: Session }) {
  const [items, setItems] = useState<Vehicle[]>([]);
  const [selection, setSelection] = useState<Selection | null>(null);
  const [more, setMore] = useState(false);
  const [key, setKey] = useState('');
  const [pending, setPending] = useState<Command | null>(null);
  const [editing, setEditing] = useState<Vehicle | 'new' | null>(null);
  const [details, setDetails] = useState<Details>(empty);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const lock = useRef(false);
  const reads = useRef(0);
  const scopeRef = useRef({ client, session, active: true, epoch: 0 });
  if (scopeRef.current.client !== client || scopeRef.current.session !== session) {
    scopeRef.current = { client, session, active: true, epoch: 0 };
  }
  const scope = scopeRef.current;
  const [loadedScope, setLoadedScope] = useState<typeof scope | null>(null);
  const epoch = scope.epoch;
  const current = () => scopeRef.current === scope && scope.active && scope.epoch === epoch;

  const load = useCallback(async () => {
    if (scopeRef.current !== scope || !scope.active) return;
    const request = ++reads.current;
    setLoading(true);
    setError('');
    try {
      const [profile, page] = await Promise.all([client.me(session), client.captainVehicleRegistry(session)]);
      if (page.items.some(vehicle => vehicle.captainPersonId !== profile.personId)) throw new ServiceError(403);
      const storageKey = `bthwani.captain-registry.${profile.personId}.v1`;
      const saved = await readPending(storageKey);
      if (scopeRef.current !== scope || !scope.active || request !== reads.current) return;
      setKey(storageKey); setPending(saved);
      setItems(page.items); setSelection(page.selection ?? null); setMore(page.more);
    } catch {
      if (scopeRef.current !== scope || !scope.active || request !== reads.current) return;
      setItems([]); setSelection(null); setPending(null); setEditing(null); setMore(false);
      setKey(''); setError('تعذّر تحميل سجل المركبات أو استعادة الطلب المعلق. أعد المحاولة.');
    } finally {
      if (scopeRef.current === scope && scope.active && request === reads.current) {
        setLoadedScope(scope); setLoading(false);
      }
    }
  }, [client, session, scope]);
  useEffect(() => {
    scope.active = true;
    setItems([]); setSelection(null); setPending(null); setKey(''); setEditing(null);
    setMore(false); setBusy(false); setNotice(''); lock.current = false;
    void load();
    return () => { scope.active = false; scope.epoch++; reads.current++; };
  }, [load, scope]);

  async function older() {
    const last = items.at(-1);
    if (!current() || loadedScope !== scope || lock.current || !last) return;
    const request = ++reads.current;
    lock.current = true; setBusy(true); setError('');
    try {
      const page = await client.captainVehicleRegistry(session, last.id);
      if (!current() || request !== reads.current) return;
      setItems(prev => [...prev, ...page.items.filter(item => !prev.some(old => old.id === item.id))]);
      setSelection(page.selection ?? null); setMore(page.more);
    } catch (err) {
      if (!current() || request !== reads.current) return;
      if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) {
        setItems([]); setSelection(null); setPending(null); setKey(''); setEditing(null); setMore(false);
      }
      setError('تعذّر تحميل المركبات الأقدم. أعد المحاولة.');
    } finally { if (current() && request === reads.current) { lock.current = false; setBusy(false); } }
  }
  async function execute(command: Command) {
    if (!current() || loadedScope !== scope || !key || lock.current) return;
    lock.current = true; setBusy(true); setError(''); setNotice('');
    let submitted = false;
    try {
      if (!pending) {
        await savePending(key, command);
        if (!current()) return;
        setPending(command);
      }
      if (!current()) return;
      submitted = true;
      if (command.kind === 'register') await client.registerCaptainVehicle(session, { requestId: command.requestId, ...command.details });
      else if (command.kind === 'update') await client.updateCaptainRegisteredVehicle(session, command.id, { requestId: command.requestId, revision: command.revision, ...command.details });
      else await client.selectCaptainRegisteredVehicle(session, { requestId: command.requestId, vehicleId: command.vehicleId, selectionRevision: command.selectionRevision });
      if (!current()) return;
      await savePending(key, null);
      if (!current()) return;
      setPending(null); setEditing(null); setDetails(empty);
      setNotice('تم تأكيد العملية.'); await load();
    } catch (err) {
      if (!current()) return;
      if (err instanceof ServiceError && [401, 403, 404].includes(err.status)) {
        setItems([]); setSelection(null); setPending(null); setKey(''); setEditing(null); setMore(false);
        setError('انتهت صلاحية الوصول إلى السجل. تحقّق من حسابك ثم حدّث السجل.');
        return;
      }
      if (submitted && err instanceof ServiceError && [400, 409].includes(err.status)) {
        try {
          await savePending(key, null);
          if (!current()) return;
          setPending(null); setEditing(null); await load();
          if (current()) setError('لم يُقبل الطلب. راجع أحدث بيانات المركبات.');
        } catch { if (current()) setError('تعذّر استعادة الطلب المعلق. أعد المحاولة.'); }
      } else setError(submitted ? 'لم تتأكد النتيجة. أعد إرسال الطلب نفسه للتحقق.' : 'تعذّر حفظ محاولة الطلب. لم تُرسل العملية.');
    } finally { if (current()) { lock.current = false; setBusy(false); } }
  }
  function edit(vehicle: Vehicle | 'new') {
    if (!current() || loadedScope !== scope || lock.current || !key) return;
    setEditing(vehicle); setNotice(''); setError('');
    setDetails(vehicle === 'new' ? empty : { vehicleType: vehicle.vehicleType, plateNumber: vehicle.plateNumber, makeModel: vehicle.makeModel, color: vehicle.color });
  }
  function submit() {
    if (!current() || loadedScope !== scope || lock.current || !key) return;
    const clean = { ...details, plateNumber: details.plateNumber.trim(), makeModel: details.makeModel.trim(), color: details.color.trim() };
    if (!clean.plateNumber || !clean.makeModel || !clean.color) { setError('أدخل رقم اللوحة والموديل واللون.'); return; }
    if (editing === 'new') void execute({ kind: 'register', requestId: uuid.v4(), details: clean });
    else if (editing) void execute({ kind: 'update', requestId: uuid.v4(), id: editing.id, revision: editing.revision, details: clean });
  }

  if (loadedScope !== scope) return <SkeletonCard lines={3} />;
  return <Card padding="lg" gap="md" testID="captain-vehicle-registry">
    <SectionTitle>سجل المركبات</SectionTitle>
    <Body color="muted">سجّل مركباتك وتابع مراجعة الهوية. عند تفعيل ضوابط الإسناد، تُستخدم المركبة المختارة للمهام الجديدة بعد التحقق من أهليتها.</Body>
    {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
    {notice ? <Banner tone="success" role="status">{notice}</Banner> : null}
    {loading ? <SkeletonCard lines={3} /> : <>
      {pending ? <Stack gap="sm">
        <Banner tone="warning">توجد محاولة لم تتأكد نتيجتها.</Banner>
        <Button disabled={busy || !key} onPress={() => void execute(pending)}>إعادة إرسال الطلب نفسه</Button>
      </Stack> : <>
        {items.length === 0 ? <Body color="muted">لم تسجّل أي مركبة بعد.</Body> : null}
        {items.map(v => <Card key={v.id} padding="md" gap="sm">
          <Row gap="sm" flexWrap="wrap" alignItems="center">
            <Body emphasis="strong">{labels[v.vehicleType]} · {v.makeModel}</Body>
            <Badge tone={states[v.verificationState].tone}>{states[v.verificationState].label}</Badge>
            {selection?.vehicleId === v.id ? <Badge tone="accent">المفضلة</Badge> : null}
          </Row>
          <Body>{v.plateNumber} · {v.color}</Body>
          <Body size="caption" color="muted">{`نسخة الهوية #${v.identityRevision}`}</Body>
          {v.reviewNote ? <Body color="muted">{`ملاحظة المشغل: ${v.reviewNote}`}</Body> : null}
          <Row gap="sm" flexWrap="wrap">
            <Button variant="secondary" disabled={busy || !key} onPress={() => edit(v)}>تعديل البيانات</Button>
            <Button variant="tonal" disabled={busy || !key || v.verificationState !== 'verified' || selection?.vehicleId === v.id}
              onPress={() => void execute({ kind: 'select', requestId: uuid.v4(), vehicleId: v.id, selectionRevision: selection?.revision ?? 0 })}>اختيار كمفضلة</Button>
          </Row>
        </Card>)}
        {more ? <Button variant="secondary" disabled={busy} onPress={() => void older()}>تحميل مركبات أقدم</Button> : null}
        {editing ? <Stack gap="sm">
          <Body emphasis="strong">{editing === 'new' ? 'تسجيل مركبة' : 'تعديل المركبة'}</Body>
          <Body color="muted">تغيير النوع أو اللوحة أو الموديل يعيد مراجعة الهوية. تغيير اللون يحافظ على المراجعة.</Body>
          <Row gap="xs" flexWrap="wrap">{types.map(t => <Button key={t} compact selected={details.vehicleType === t}
            variant={details.vehicleType === t ? 'tonal' : 'secondary'} disabled={busy}
            onPress={() => setDetails(d => ({ ...d, vehicleType: t }))}>{labels[t]}</Button>)}</Row>
          <Field label="رقم اللوحة" value={details.plateNumber} maxLength={32} disabled={busy} onChangeText={plateNumber => setDetails(d => ({ ...d, plateNumber }))} />
          <Field label="الشركة والموديل" value={details.makeModel} maxLength={80} disabled={busy} onChangeText={makeModel => setDetails(d => ({ ...d, makeModel }))} />
          <Field label="اللون" value={details.color} maxLength={40} disabled={busy} onChangeText={color => setDetails(d => ({ ...d, color }))} />
          <Row gap="sm" flexWrap="wrap">
            <Button disabled={busy || !key} onPress={submit}>حفظ البيانات</Button>
            <Button variant="ghost" disabled={busy} onPress={() => setEditing(null)}>إلغاء</Button>
          </Row>
        </Stack> : <Button variant="primary" disabled={busy || !key} onPress={() => edit('new')}>تسجيل مركبة أخرى</Button>}
      </>}
      <Button variant="ghost" disabled={busy} onPress={() => void load()}>تحديث السجل</Button>
    </>}
  </Card>;
}
