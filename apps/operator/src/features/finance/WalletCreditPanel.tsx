import { useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Descriptions, Form, Input, Select, Space, Tag, Typography } from 'antd';
import { formatMoney, ServiceError, type Session, type productClient } from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;
type Provider = 'synthetic-a' | 'synthetic-b';
type Intent = { provider: Provider; reference: string };
type Receipt = Awaited<ReturnType<OperatorClient['reconcileSyntheticTopup']>>;
type Props = {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const providers: { value: Provider; label: string }[] = [
  { value: 'synthetic-a', label: 'المزود التجريبي A' },
  { value: 'synthetic-b', label: 'المزود التجريبي B' },
];
const statusLabels: Record<Receipt['status'], string> = {
  pending: 'قيد الانتظار', failed: 'فشل التحويل', confirmed: 'تحويل مؤكد',
};

function readIntent(key: string): Intent | null {
  const raw = sessionStorage.getItem(key);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (!value || typeof value !== 'object' || !('provider' in value) || !('reference' in value) ||
      (value.provider !== 'synthetic-a' && value.provider !== 'synthetic-b') ||
      typeof value.reference !== 'string' || !validReference(value.reference)) throw new Error('Invalid saved reference');
  return { provider: value.provider, reference: value.reference };
}

function validReference(reference: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(reference) &&
    reference !== '00000000-0000-0000-0000-000000000000';
}

export function WalletCreditPanel(props: Props) {
  const { client, session, onUnauthorized, onForbidden } = props;
  const [verified, setVerified] = useState<{ client: OperatorClient; session: Session; scope: string }>();
  const [error, setError] = useState<string>();
  const [attempt, setAttempt] = useState(0);
  // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly retries account verification.
  useEffect(() => {
    let active = true;
    setError(undefined);
    void client.me(session).then(() => {
      if (!active) return;
      const scope = client.context(session);
      if (!scope) throw new Error('Account scope unavailable');
      setVerified({ client, session, scope });
    }).catch((err: unknown) => {
      if (!active) return;
      setVerified(undefined);
      if (err instanceof ServiceError && err.status === 401) onUnauthorized();
      else if (err instanceof ServiceError && err.status === 403) onForbidden();
      else setError('تعذّر التحقق من الحساب. أعد المحاولة.');
    });
    return () => { active = false; };
  }, [client, session, attempt, onUnauthorized, onForbidden]);

  if (!verified || verified.client !== client || verified.session !== session) {
    return error ? <Alert type="warning" showIcon title={error} action={<Button onClick={() => setAttempt(n => n + 1)}>إعادة التحقق</Button>} />
      : <Alert type="info" showIcon title="جارٍ التحقق من الحساب…" />;
  }
  return <ReconciliationForm key={verified.scope} {...props} scope={verified.scope} />;
}

function ReconciliationForm({ client, session, scope, onUnauthorized, onForbidden }: Props & { scope: string }) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const storageKey = `bthwani:operator-topup-reconciliation:v1:${scope}`;
  const [provider, setProvider] = useState<Provider>('synthetic-a');
  const [reference, setReference] = useState('');
  const [unresolved, setUnresolved] = useState(false);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const [receipt, setReceipt] = useState<Receipt>();
  const active = useRef(false);
  const inFlight = useRef(false);
  const [restoreAttempt, setRestoreAttempt] = useState(0);
  // biome-ignore lint/correctness/useExhaustiveDependencies: restoreAttempt explicitly retries storage access.
  useEffect(() => {
    active.current = true;
    try {
      const previous = readIntent(storageKey);
      if (previous) {
        setProvider(previous.provider);
        setReference(previous.reference);
        setUnresolved(true);
      }
      setReady(true);
      setError(undefined);
    } catch {
      setReady(false);
      setError('تعذّر استعادة المرجع المحفوظ. تحقق من تخزين المتصفح ثم أعد المحاولة.');
    }
    return () => { active.current = false; };
  }, [storageKey, restoreAttempt]);

  async function reconcile() {
    if (!ready || inFlight.current) return;
    if (!validReference(reference)) {
      setError('أدخل مرجع التحويل الأصلي بصيغة صحيحة.');
      return;
    }
    inFlight.current = true;
    setBusy(true);
    setError(undefined);
    setReceipt(undefined);
    const intent = { provider, reference };
    const wasUnresolved = unresolved;
    let submitted = false;
    try {
      // Recheck the account before sending a command after a browser session change.
      await client.me(session);
      if (!active.current) return;
      if (client.context(session) !== scope) throw new ServiceError(401);
      sessionStorage.setItem(storageKey, JSON.stringify(intent));
      setUnresolved(true);
      submitted = true;
      const result = await client.reconcileSyntheticTopup(session, intent);
      if (!active.current) return;
      setReceipt(result);
      try {
        sessionStorage.removeItem(storageKey);
        setUnresolved(false);
      } catch {
        setError('ظهرت نتيجة المطابقة، وتعذّر إزالة المرجع المحفوظ. أعد المطابقة للتحقق بعد تحديث التخزين.');
      }
    } catch (err) {
      if (!active.current) return;
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setReceipt(undefined);
        handleScopedError(err);
        if (err.status === 403) {
          setError('لا تتوفر صلاحية مطابقة شحن المحفظة لهذا الحساب.');
        }
        return;
      }
      if (submitted && !wasUnresolved && err instanceof ServiceError && (err.status === 400 || err.status === 404)) {
        try {
          sessionStorage.removeItem(storageKey);
          setUnresolved(false);
        } catch { /* Retain the reference until storage is available. */ }
        setError(err.status === 404 ? 'لم يُعثر على التحويل بهذا المرجع. تحقق من المزود والمرجع.' : 'بيانات المرجع غير صالحة.');
      } else {
        setError(submitted
          ? 'لم تتضح نتيجة المطابقة. أعد المحاولة بالمرجع نفسه للتحقق من النتيجة.'
          : 'تعذّر التحقق من الحساب أو حفظ المرجع. لم تُرسل محاولة جديدة.');
      }
    } finally {
      inFlight.current = false;
      if (active.current) setBusy(false);
    }
  }

  return <div className="operator-wallet-layout">
    <Card title="مطابقة شحن المحفظة التجريبي">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        {error && <Alert type="warning" showIcon title={error} />}
        {unresolved && <Alert type="info" showIcon title="تحقق من نتيجة المحاولة بالمرجع نفسه قبل متابعة مرجع آخر." />}
        {!ready && error && <Button onClick={() => setRestoreAttempt(n => n + 1)}>إعادة الاستعادة</Button>}
        <Form layout="vertical" onFinish={() => void reconcile()}>
          <Form.Item label="المزود" htmlFor="topup-provider" required>
            <Select id="topup-provider" value={provider} options={providers} disabled={busy || unresolved || !ready}
              onChange={value => { setProvider(value); setReceipt(undefined); setError(undefined); }} />
          </Form.Item>
          <Form.Item label="مرجع التحويل الأصلي" htmlFor="topup-reference" required>
            <Input id="topup-reference" dir="ltr" value={reference} maxLength={36} placeholder="123e4567-e89b-12d3-a456-426614174000" disabled={busy || unresolved || !ready}
              onChange={e => { setReference(e.target.value); setReceipt(undefined); setError(undefined); }} />
          </Form.Item>
          <Button type="primary" htmlType="submit" loading={busy} disabled={!ready}>مطابقة التحويل</Button>
        </Form>
        {receipt && <section aria-label="نتيجة المطابقة" aria-live="polite">
          <Typography.Title level={5}>نتيجة المطابقة</Typography.Title>
          <Tag color={receipt.status === 'confirmed' && receipt.entryId !== null ? 'success' : 'warning'}>{statusLabels[receipt.status]}</Tag>
          <Descriptions column={1} size="small" items={[
            { key: 'provider', label: 'المزود', children: providers.find(p => p.value === receipt.provider)?.label },
            { key: 'reference', label: 'المرجع', children: <span dir="ltr">{receipt.reference}</span> },
            { key: 'person', label: 'رقم الشخص', children: receipt.personId },
            { key: 'gross', label: 'مبلغ الشحن الكامل', children: formatMoney(receipt.grossMinor, receipt.currency) },
            { key: 'fee', label: 'رسوم المزود على المنصة', children: formatMoney(receipt.feeMinor, receipt.currency) },
            { key: 'net', label: 'صافي التحويل', children: formatMoney(receipt.netMinor, receipt.currency) },
            { key: 'entry', label: 'رقم القيد', children: receipt.entryId ?? 'لا يوجد قيد مؤكد' },
          ]} />
        </section>}
      </Space>
    </Card>
    <Card title="عن المطابقة">
      <Typography.Paragraph>استخدم مرجع التحويل لدى المزود للتحقق من نتيجته. يضاف الرصيد عند تأكيد التحويل فقط وتُسجل رسوم المزود على المنصة بشكل مستقل.</Typography.Paragraph>
      <Typography.Paragraph>هذه المطابقة تخص المزودين التجريبيين فقط.</Typography.Paragraph>
    </Card>
  </div>;
}
