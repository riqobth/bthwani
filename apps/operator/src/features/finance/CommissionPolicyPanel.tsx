import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Form, Input, Popconfirm, Select, Space, Tag, Typography } from 'antd';
import { Link, useSearchParams } from 'react-router';
import {
  parseIntegerInput, ServiceError, type Session, type StoreCommissionPolicy, type productClient,
} from '@bthwani/api-client';
import { OperatorWriteScope } from '../session/OperatorWriteScope';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import {
  archiveCommissionCheckpoint, readArchivedCommissionCheckpoints, readCommissionCheckpoints,
  removeCommissionCheckpoint, restoreCommissionCheckpoint, saveCommissionCheckpoint, type CommissionCheckpoint,
} from './commission-checkpoint';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  refresh: number;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function CommissionPolicyPanel(props: Props) {
  const [params, setParams] = useSearchParams();
  const target = parseIntegerInput(params.get('storeId') ?? '', 1, Number.MAX_SAFE_INTEGER) ?? undefined;
  if (params.has('storeId') && target === undefined) {
    return <Alert type="warning" showIcon title="رابط المتجر غير صالح. افتح العمولة من دفتر الأستاذ أو اختر متجرًا من صفحة العمولة العامة."
      action={<Link to="/ledger?view=commissions">فتح قائمة المتاجر</Link>}/>;
  }
  function selectStore(storeId: number | undefined) {
    const next = new URLSearchParams(params);
    if (storeId === undefined) next.delete('storeId');
    else next.set('storeId', String(storeId));
    if (next.toString() !== params.toString()) setParams(next);
  }
  return <OperatorWriteScope {...props}>{scope => <Workspace key={`${scope}:${target ?? ''}`}
    {...props} scope={scope} target={target} onSelectStore={selectStore}/>}</OperatorWriteScope>;
}

function Workspace({client, session, refresh, scope, target, onSelectStore, onUnauthorized, onForbidden}:
  Props & {scope: string; target?: number; onSelectStore: (id: number | undefined) => void}) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<StoreCommissionPolicy[] | null>(null);
  const [loadedRefresh, setLoadedRefresh] = useState<number>();
  const [pending, setPending] = useState<CommissionCheckpoint[]>([]);
  const [archived, setArchived] = useState<CommissionCheckpoint[]>([]);
  const [selectedId, setSelectedId] = useState<number | undefined>(target);
  const [baseRevision, setBaseRevision] = useState<number>();
  const [rate, setRate] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const generation = useRef(0);
  const live = useRef(true);
  const writing = useRef(false);

  const load = useCallback(async () => {
    const attempt = ++generation.current;
    setRows(null);
    setError('');
    try {
      const saved = readCommissionCheckpoints(scope);
      const history = readArchivedCommissionCheckpoints(scope);
      const current = await client.operatorCommissionPolicies(session);
      if (!live.current || attempt !== generation.current) return;
      setPending(saved);
      setArchived(history);
      setRows(current);
      setLoadedRefresh(refresh);
    } catch (e: unknown) {
      if (!live.current || attempt !== generation.current) return;
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        setRows(null);
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية عرض سياسة العمولة لهذا الحساب.');
      } else {
        setError('تعذّر تحميل سياسة العمولة أو الطلبات المحفوظة. أعد التحقق قبل المتابعة.');
      }
    }
  }, [client, session, scope, refresh, handleScopedError]);

  useEffect(() => {
    live.current = true;
    void load();
    const visible = () => { if (document.visibilityState === 'visible') void load(); };
    const storage = (e: StorageEvent) => {
      if (e.key === null || e.key.startsWith(`bthwani.commission-policy.v1.${scope}.`)) void load();
    };
    window.addEventListener('focus', load);
    document.addEventListener('visibilitychange', visible);
    window.addEventListener('storage', storage);
    return () => {
      live.current = false;
      ++generation.current;
      window.removeEventListener('focus', load);
      document.removeEventListener('visibilitychange', visible);
      window.removeEventListener('storage', storage);
    };
  }, [load, scope]);

  const currentRows = loadedRefresh === refresh ? rows : null;
  const selected = currentRows?.find(row => row.storeId === selectedId);
  const needsRecovery = pending.some(command => command.storeId === selectedId);
  const amount = parseIntegerInput(rate, 0, 5000);
  const stale = !!selected && baseRevision !== undefined && baseRevision !== selected.revision;
  useEffect(() => {
    if (selected && baseRevision === undefined) setBaseRevision(selected.revision);
  }, [selected, baseRevision]);

  function select(id: number | undefined) {
    setSelectedId(id);
    setBaseRevision(rows?.find(row => row.storeId === id)?.revision);
    setRate('');
    setMessage('');
    onSelectStore(id);
  }

  async function publish(command: CommissionCheckpoint) {
    if (writing.current) return;
    writing.current = true;
    ++generation.current;
    setBusy(true);
    setError('');
    setMessage('');
    try {
      // Store the original command before sending. A timeout can follow a commit.
      saveCommissionCheckpoint(scope, command);
      setPending(readCommissionCheckpoints(scope));
      const {storeId, ...input} = command;
      await client.setStoreCommissionPolicy(session, storeId, input);
      removeCommissionCheckpoint(scope, command);
      if (!live.current) return;
      setRate('');
      setBaseRevision(undefined);
      setMessage('تم تأكيد طلب العمولة. يجري تحميل السياسة الحالية.');
      await load();
    } catch (e: unknown) {
      if (!live.current) return;
      if (e instanceof ServiceError && e.status === 401) { onUnauthorized(); return; }
      if (e instanceof ServiceError && (e.status === 400 || e.status === 409)) {
        try { removeCommissionCheckpoint(scope, command); }
        catch { setError('تعذّر تنظيف الطلب المحفوظ. أعد التحقق.'); return; }
        setRate('');
        setBaseRevision(undefined);
        setMessage('لم يُقبل الطلب. راجع الإصدار الحالي قبل إدخال تعديل جديد.');
        await load();
      } else {
        // A denied replay may follow a committed request and later revocation.
        await load();
        if (!live.current) return;
        setError(e instanceof ServiceError && e.status === 403
          ? 'لم تعد صلاحية النشر متاحة. احتفظنا بالطلب للتحقق عند استعادة الصلاحية.'
          : 'تعذّر تأكيد النتيجة. أعد التحقق باستخدام الطلب نفسه قبل أي تعديل جديد.');
        try { setPending(readCommissionCheckpoints(scope)); } catch { setRows(null); }
      }
    } finally {
      writing.current = false;
      if (live.current) setBusy(false);
    }
  }

  function submit() {
    if (!selected?.canManage || stale || amount === null || baseRevision === undefined || needsRecovery) return;
    try {
      void publish({storeId: selected.storeId, commissionBps: amount, revision: baseRevision,
        requestId: crypto.randomUUID()});
    } catch { setError('تعذّر إنشاء معرّف آمن للطلب.'); }
  }

  function moveCheckpoint(command: CommissionCheckpoint, restore: boolean) {
    try {
      if (restore) restoreCommissionCheckpoint(scope, command);
      else archiveCommissionCheckpoint(scope, command);
      setMessage(restore ? 'أُعيد الطلب للتحقق من نتيجته.' : 'حُفظ الطلب في الأرشيف. تظل نتيجة النشر غير محسومة.');
      void load();
    } catch {
      setError('تعذّر نقل الطلب المحفوظ. أعد التحقق قبل المتابعة.');
    }
  }

  return <Card title="عمولات المتاجر" extra={<Tag>المالية</Tag>}>
    <Space orientation="vertical" size="middle" style={{width:'100%'}}>
      <Typography.Text>تعديل المعاينة التجريبية للطلبات الجديدة يتطلب صلاحية مستقلة لكل متجر. تبقى شروط الطلبات السابقة محفوظة.</Typography.Text>
      <Tag color="processing">إعدادات المالية التجريبية</Tag>
      {error ? <Alert type="warning" showIcon title={error}
        action={<Button disabled={busy} onClick={() => void load()}>إعادة التحقق</Button>}/> : null}
      {message ? <Alert type="info" showIcon title={message}/> : null}
      {!currentRows && !error ? <Typography.Text type="secondary">جارٍ تحميل العمولات…</Typography.Text> : null}
      {currentRows ? <>
        {target !== undefined && !selected ? <Alert type="warning" showIcon
          title="المتجر المطلوب غير متاح لهذا الحساب. اختر متجرًا متاحًا للمتابعة."/> : null}
        <Select aria-label="متجر العمولة" showSearch optionFilterProp="label" allowClear
          placeholder="اختر متجرًا لعرض العمولة" value={selected?.storeId} disabled={busy}
          onChange={select} options={currentRows.map(row => ({value:row.storeId,label:`${row.storeName} · #${row.storeId}`}))}/>
        {!currentRows.length ? <Typography.Text type="secondary">لا توجد متاجر متاحة.</Typography.Text> : null}
        {selected ? <>
          <Typography.Text strong>{`العمولة الحالية · ${(selected.commissionBps / 100).toFixed(2)}%`}</Typography.Text>
          <Typography.Text type="secondary">{selected.revision ? `الإصدار ${selected.revision}` : 'القيمة التجريبية الافتراضية'}</Typography.Text>
          {selected.canManage ? <Form layout="vertical" className="operator-form-grid">
            {stale ? <Alert type="warning" title="تغيّر الإصدار. أعد تحميل القيم قبل التعديل."
              action={<Button onClick={() => select(selected.storeId)}>مراجعة الإصدار الحالي</Button>}/> : null}
            <Form.Item label="نسبة العمولة (bps)" htmlFor="commission-bps" required>
              <Input id="commission-bps" dir="ltr" inputMode="numeric" value={rate}
                disabled={busy || needsRecovery || stale} onChange={e => setRate(e.target.value)}/>
              {rate && amount === null ? <Typography.Text type="danger">أدخل عددًا صحيحًا بين 0 و5000.</Typography.Text> : null}
            </Form.Item>
            <Form.Item>
              <Popconfirm title="تأكيد تعديل المعاينة التجريبية؟"
                description={amount === null ? undefined : `المتجر #${selected.storeId} · ${(amount / 100).toFixed(2)}%`}
                okText="تأكيد النشر" cancelText="رجوع" onConfirm={submit}>
                <Button type="primary" loading={busy} disabled={busy || stale || needsRecovery || amount === null || baseRevision === undefined}>
                  حفظ العمولة
                </Button>
              </Popconfirm>
            </Form.Item>
          </Form> : <Typography.Text type="secondary">صلاحية نشر سياسة العمولة غير متاحة لهذا المتجر.</Typography.Text>}
        </> : null}
      </> : null}
      {pending.map(command => <Space key={command.requestId} orientation="vertical" style={{width:'100%'}}>
        <Alert type="warning" showIcon title={`نتيجة طلب العمولة للمتجر #${command.storeId} غير محسومة`}
          description="أعد إرسال الطلب الأصلي للتحقق من نتيجته. إذا تعذّر التحقق، يمكنك أرشفته مع حفظ تفاصيله."/>
        <Space wrap>
          <Button disabled={busy || !currentRows?.find(row => row.storeId === command.storeId)?.canManage}
            onClick={() => void publish(command)}>التحقق من الطلب نفسه</Button>
          <Popconfirm title="أرشفة طلب غير محسوم؟" description="ربما نُفذ الطلب. ستبقى تفاصيله محفوظة للمراجعة."
            okText="أرشفة الطلب" cancelText="رجوع" onConfirm={() => moveCheckpoint(command, false)}>
            <Button disabled={busy}>أرشفة الطلب غير المحسوم</Button>
          </Popconfirm>
        </Space>
      </Space>)}
      {archived.map(command => <Space key={command.requestId} orientation="vertical" style={{width:'100%'}}>
        <Alert type="info" showIcon title={`طلب مؤرشف غير محسوم · المتجر #${command.storeId}`}
          description="تظل نتيجة الطلب غير معروفة حتى التحقق من الطلب الأصلي."/>
        <Button disabled={busy || pending.some(item => item.storeId === command.storeId)}
          onClick={() => moveCheckpoint(command, true)}>استعادة الطلب للتحقق</Button>
      </Space>)}
    </Space>
  </Card>;
}
