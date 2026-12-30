import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Form, Input, Modal, Popconfirm, Select, Space, Tag, Typography } from 'antd';
import { useSearchParams } from 'react-router';
import { parseIntegerInput, ServiceError, type productClient, type Session } from '@bthwani/api-client';
import { OperatorWriteScope } from '../session/OperatorWriteScope';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
type FundingState = Awaited<ReturnType<Props['client']['operatorDeliveryFunding']>>;
type Sponsor = 'platform' | 'store';
type Command = {
  kind: 'propose';
  requestId: string;
  storeId: number;
  currency: string;
  previousVersionId: string | null;
  sponsor: Sponsor;
} | {
  kind: 'activate';
  requestId: string;
  storeId: number;
  currency: string;
  versionId: string;
};

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const currencyPattern = /^[A-Z]{3}$/;
const sponsorLabel = (sponsor: Sponsor) => sponsor === 'platform' ? 'المنصة' : 'المتجر';

function readCommands(scope: string): Command[] {
  const prefix = `bthwani.operator.delivery-funding.v1.${scope}.`;
  const commands: Command[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key?.startsWith(prefix)) continue;
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? 'null');
    if (!value || typeof value !== 'object') throw new Error('Invalid checkpoint');
    const c = value as Command;
    if (typeof c.requestId !== 'string' || !uuid.test(c.requestId) || key !== prefix + c.requestId ||
      !Number.isSafeInteger(c.storeId) || c.storeId < 1 ||
      typeof c.currency !== 'string' || !currencyPattern.test(c.currency) ||
      (c.kind === 'propose'
        ? ((c.previousVersionId !== null && (typeof c.previousVersionId !== 'string' || !uuid.test(c.previousVersionId))) ||
          (c.sponsor !== 'platform' && c.sponsor !== 'store'))
        : c.kind !== 'activate' || typeof c.versionId !== 'string' || !uuid.test(c.versionId))) {
      throw new Error('Invalid checkpoint');
    }
    commands.push(c);
  }
  return commands;
}

export function DeliveryFundingPanel(props: Props) {
  return <OperatorWriteScope {...props}>{scope => <Workspace {...props} scope={scope}/>}</OperatorWriteScope>;
}

function Workspace({ client, session, scope, onUnauthorized, onForbidden }: Props & { scope: string }) {
  const { handle } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [params, setParams] = useSearchParams();
  const target = parseIntegerInput(params.get('storeId') ?? '', 1, Number.MAX_SAFE_INTEGER) ?? undefined;
  const [stores, setStores] = useState<{ id: number; name: string }[]>();
  const [currency, setCurrency] = useState(() => {
    const requested = params.get('currency') ?? '';
    return /^[A-Z]{3}$/.test(requested) ? requested : 'YER';
  });
  const [state, setState] = useState<FundingState>();
  const [pending, setPending] = useState<Command[] | null>(null);
  const [review, setReview] = useState<Command | null>(null);
  const [reviewVersion, setReviewVersion] = useState<{
    requestId: string; version: FundingState['versions'][number];
  }>();
  const [sponsor, setSponsor] = useState<Sponsor>('platform');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const generation = useRef(0);
  const writing = useRef(false);
  const prefix = `bthwani.operator.delivery-funding.v1.${scope}.`;
  const selected = stores?.find(store => store.id === target)?.id;
  const validCurrency = currencyPattern.test(currency);

  const load = useCallback(async () => {
    const attempt = ++generation.current;
    setState(undefined);
    setPending(null);
    setError('');
    try {
      setPending(readCommands(scope));
      const rows = await client.operatorPublishedStores(session);
      if (generation.current !== attempt) return;
      setStores(rows.map(row => ({ id: row.id, name: row.name })));
      if (target === undefined || !rows.some(row => row.id === target) || !validCurrency) return;
      const result = await client.operatorDeliveryFunding(session, target, currency);
      if (generation.current === attempt) setState(result);
    } catch (e) {
      if (generation.current !== attempt) return;
      setState(undefined);
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handle(e);
        if (e.status === 403) setError('لا تتوفر صلاحية عرض اتفاقيات التمويل لهذا الحساب.');
      } else setError('تعذّر تحميل الاتفاقيات أو محاولات الاستعادة. أعد التحقق.');
    }
  }, [client, session, scope, target, currency, validCurrency, handle]);

  useEffect(() => {
    void load();
    const storage = (e: StorageEvent) => {
      if (e.key === null || e.key.startsWith(prefix)) void load();
    };
    const focus = () => { if (!writing.current) void load(); };
    window.addEventListener('storage', storage);
    window.addEventListener('focus', focus);
    return () => {
      generation.current++;
      window.removeEventListener('storage', storage);
      window.removeEventListener('focus', focus);
    };
  }, [load, prefix]);

  useEffect(() => {
    let live = true;
    setReviewVersion(undefined);
    if (review?.kind !== 'activate') return;
    const command = review;
    void client.operatorDeliveryFunding(session, command.storeId, command.currency).then(result => {
      const version = result.versions.find(v => v.versionId === command.versionId);
      if (live && version) setReviewVersion({ requestId: command.requestId, version });
    }).catch(() => {
      // The original request can still be replayed safely if its readback is unavailable.
    });
    return () => { live = false; };
  }, [client, session, review]);

  function selectStore(id: number | undefined) {
    const next = new URLSearchParams(params);
    if (id === undefined) next.delete('storeId');
    else next.set('storeId', String(id));
    setMessage('');
    setParams(next);
  }

  function prepare(kind: 'propose' | 'activate', versionId?: string) {
    if (!state || state.storeId !== selected || state.currency !== currency || pending === null || pending.length || busy) return;
    try {
      const common = { requestId: crypto.randomUUID(), storeId: state.storeId, currency: state.currency };
      if (kind === 'propose') {
        setReview({ ...common, kind, previousVersionId: state.currentVersion, sponsor });
      } else {
        const version = state.versions.find(v => v.versionId === versionId);
        if (version?.consented && !version.activated && version.previousVersion === state.currentVersion) {
          setReview({ ...common, kind, versionId: version.versionId });
        }
      }
      setError('');
    } catch { setError('تعذّر إنشاء معرّف آمن للطلب.'); }
  }

  async function send(command: Command) {
    if (writing.current) return;
    writing.current = true;
    generation.current++;
    setBusy(true);
    setError('');
    setMessage('');
    let saved = false;
    let replay = false;
    try {
      if (readCommands(scope).some(item => item.requestId !== command.requestId)) {
        throw new Error('Another checkpoint requires recovery');
      }
      const key = prefix + command.requestId;
      const raw = JSON.stringify(command);
      const existing = localStorage.getItem(key);
      replay = existing !== null;
      if (existing !== null && existing !== raw) throw new Error('Checkpoint mismatch');
      localStorage.setItem(key, raw);
      if (localStorage.getItem(key) !== raw) throw new Error('Checkpoint unavailable');
      saved = true;
      setPending(readCommands(scope));
      if (command.kind === 'propose') {
        const { requestId, currency, previousVersionId, sponsor, storeId } = command;
        const result = await client.proposeDeliveryFunding(session, storeId, { requestId, currency, previousVersionId, sponsor });
        setMessage(`سُجّل المقترح · ${result.versionId}. بانتظار موافقة المتجر ثم التفعيل المستقل.`);
      } else {
        const result = await client.activateDeliveryFunding(session, command.versionId, { requestId: command.requestId });
        setMessage(`تم تأكيد التفعيل التجريبي · ${result.evidenceRef}`);
      }
      if (localStorage.getItem(key) === raw) localStorage.removeItem(key);
      setReview(null);
      await load();
    } catch (e) {
      setReview(null);
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) handle(e);
      // A 404 on replay can also mean the Operator grant was revoked after a
      // successful write. Preserve that checkpoint until access is restored.
      if (saved && e instanceof ServiceError &&
        (e.status === 400 || e.status === 409 || (e.status === 404 && !replay))) {
        try {
          localStorage.removeItem(prefix + command.requestId);
          setMessage('رُفض الطلب. راجع الحالة الحالية قبل إنشاء طلب جديد.');
          await load();
          return;
        } catch {
          setError('تعذّر تنظيف محاولة الاستعادة. أعد التحقق.');
          return;
        }
      }
      setError(saved
        ? 'لم تتأكد نتيجة الطلب. راجع الحالة وأعد إرسال الطلب نفسه للتحقق من نتيجته.'
        : 'تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');
      if (saved) await load().then(() => setError('لم تتأكد نتيجة الطلب. راجع الحالة وأعد إرسال الطلب نفسه للتحقق من نتيجته.'));
    } finally {
      writing.current = false;
      setBusy(false);
    }
  }

  function discard(command: Command) {
    try {
      localStorage.removeItem(prefix + command.requestId);
      setMessage('أُزيلت محاولة الاستعادة المحلية. تحقق من الحالة الحالية قبل إنشاء طلب جديد.');
      void load();
    } catch { setError('تعذّر إزالة محاولة الاستعادة.'); }
  }

  function summary(command: Command) {
    const version = command.kind === 'activate' && state?.storeId === command.storeId &&
      state.currency === command.currency ? state.versions.find(v => v.versionId === command.versionId)
      : reviewVersion?.requestId === command.requestId ? reviewVersion.version : undefined;
    return <Space orientation="vertical" size="small">
      <Typography.Text>المتجر #{command.storeId} · <span dir="ltr">{command.currency}</span></Typography.Text>
      <Typography.Text>النطاق · إعفاء حدود التوصيل التجريبي</Typography.Text>
      {command.kind === 'propose'
        ? <Typography.Text>الممول المقترح · {sponsorLabel(command.sponsor)}</Typography.Text>
        : <>
          <Typography.Text>الإصدار المراد تفعيله · <span dir="ltr">{command.versionId}</span></Typography.Text>
          {version && <Typography.Text>الممول · {sponsorLabel(version.sponsor)} · {version.consented ? 'موافقة المتجر مسجلة' : 'بانتظار موافقة المتجر'}</Typography.Text>}
        </>}
    </Space>;
  }

  return <Card title="اتفاقيات تمويل التوصيل التجريبية" data-testid="delivery-funding">
    <Space orientation="vertical" size="middle" style={{ width: '100%', minWidth: 0 }}>
      <Alert type="info" showIcon title="نطاق تجريبي فقط"
        description="تخص الاتفاقية إعفاء حدود التوصيل التجريبي فقط. لا تفوّض تحصيل رسوم فعلية أو تشغيل عرض تجاري."/>
      {error && <Alert type="warning" showIcon title={error}/>}
      {message && <Alert type="info" showIcon title={message}/>}
      <Form layout="vertical" className="operator-form-grid">
        <Form.Item label="المتجر" htmlFor="funding-store">
          <Select id="funding-store" showSearch optionFilterProp="label" allowClear placeholder="اختر متجرًا"
            value={selected} disabled={busy || !stores} onChange={selectStore}
            options={stores?.map(row => ({ value: row.id, label: `${row.name} · #${row.id}` }))}/>
        </Form.Item>
        <Form.Item label="العملة" htmlFor="funding-currency" validateStatus={validCurrency ? undefined : 'error'}
          help={validCurrency ? undefined : 'أدخل رمز عملة من ثلاثة أحرف لاتينية كبيرة.'}>
          <Input id="funding-currency" dir="ltr" maxLength={3} value={currency} disabled={busy}
            onChange={e => { setCurrency(e.target.value.toUpperCase()); setMessage(''); }}/>
        </Form.Item>
      </Form>
      {target !== undefined && stores && selected === undefined && <Alert type="warning" title="المتجر المطلوب غير متاح. اختر متجرًا آخر."/>}
      <Button disabled={busy} onClick={() => void load()}>تحديث الاتفاقيات</Button>
      {selected !== undefined && validCurrency && !state && !error && <Typography.Text role="status">جارٍ تحميل الاتفاقيات…</Typography.Text>}
      {state && state.storeId === selected && state.currency === currency && <>
        <Typography.Text strong>{state.currentVersion
          ? <>الإصدار الحالي · <span dir="ltr">{state.currentVersion}</span></>
          : 'لا توجد اتفاقية مفعّلة لهذه العملة.'}</Typography.Text>
        <Form layout="vertical">
          <Form.Item label="الجهة الممولة" htmlFor="funding-sponsor">
            <Select id="funding-sponsor" value={sponsor} disabled={busy || pending === null || !!pending.length}
              onChange={setSponsor} options={[
                { value: 'platform', label: 'المنصة' }, { value: 'store', label: 'المتجر' },
              ]}/>
          </Form.Item>
          <Button type="primary" disabled={busy || pending === null || !!pending.length}
            onClick={() => prepare('propose')}>مراجعة مقترح الاتفاقية</Button>
        </Form>
        <Typography.Title level={5}>الإصدارات والموافقات</Typography.Title>
        {!state.versions.length && <Typography.Text type="secondary">لا توجد إصدارات مسجلة بعد.</Typography.Text>}
        {state.versions.map(version => <Card key={version.versionId} size="small" title={`تمويل ${sponsorLabel(version.sponsor)}`}>
          <Space orientation="vertical" size="small" style={{ width: '100%', overflowWrap: 'anywhere' }}>
            <Typography.Text dir="ltr">{version.versionId}</Typography.Text>
            {version.previousVersion && <Typography.Text>الإصدار السابق · <span dir="ltr">{version.previousVersion}</span></Typography.Text>}
            <Typography.Text>النطاق · إعفاء حدود التوصيل التجريبي</Typography.Text>
            <Space wrap>
              <Tag color={version.consented ? 'success' : 'warning'}>{version.consented ? 'موافقة المتجر مسجلة' : 'بانتظار موافقة المتجر'}</Tag>
              <Tag color={version.activated ? 'success' : 'default'}>{version.activated ? 'مفعّل' : 'غير مفعّل'}</Tag>
            </Space>
            {!version.activated && version.previousVersion !== state.currentVersion &&
              <Typography.Text type="warning">تغيّر الإصدار الحالي. يلزم مقترح جديد قبل التفعيل.</Typography.Text>}
            {version.consented && !version.activated && version.previousVersion === state.currentVersion && <>
              <Typography.Text type="secondary">يتطلب التفعيل مشغّلًا نشطًا مختلفًا عن مالك المتجر الموافق.</Typography.Text>
              <Button disabled={busy || pending === null || !!pending.length}
                onClick={() => prepare('activate', version.versionId)}>مراجعة التفعيل المستقل</Button>
            </>}
          </Space>
        </Card>)}
      </>}
      {pending?.map(command => <Alert key={command.requestId} type="warning" showIcon
        title="محاولة لم تتأكد نتيجتها"
        description={<Space orientation="vertical" size="small">
          {summary(command)}
          <span>أعد إرسال الطلب نفسه للتحقق من النتيجة. قد تكون المحاولة السابقة قد نُفذت.</span>
          <Space wrap>
            <Button disabled={busy} onClick={() => setReview(command)}>مراجعة إعادة المحاولة</Button>
            <Popconfirm title="إزالة محاولة الاستعادة المحلية؟" description="قد يكون الطلب قد نُفذ. تحقق من الحالة قبل إنشاء طلب جديد."
              okText="إزالة المحاولة" cancelText="رجوع" onConfirm={() => discard(command)}>
              <Button disabled={busy}>إزالة المحاولة المحلية</Button>
            </Popconfirm>
          </Space>
        </Space>}/>)}
    </Space>
    <Modal open={!!review} title={review?.kind === 'activate' ? 'تأكيد التفعيل المستقل' : 'تأكيد مقترح الاتفاقية'}
      onCancel={() => { if (!busy) setReview(null); }}
      footer={<Space><Button disabled={busy} onClick={() => setReview(null)}>رجوع</Button>
        <Button type="primary" loading={busy} onClick={() => { if (review) void send(review); }}>تأكيد الطلب</Button></Space>}>
      {review && <Space orientation="vertical" size="middle">
        {summary(review)}
        <Typography.Text>{review.kind === 'propose'
          ? 'سيُرسل المقترح لموافقة مالك المتجر. لا يُفعّل بمجرد تقديمه.'
          : 'فعّل هذا الإصدار بعد التحقق من موافقة مالك المتجر وصلاحية المشغّل.'}</Typography.Text>
        <Typography.Text type="secondary">النطاق تجريبي ولا يجيز تحصيل رسوم فعلية.</Typography.Text>
      </Space>}
    </Modal>
  </Card>;
}
