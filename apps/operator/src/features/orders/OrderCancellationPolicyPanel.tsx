import {useCallback, useEffect, useRef, useState} from 'react';
import {Alert, Button, Card, Form, Modal, Radio, Space, Tag, Typography} from 'antd';
import {ServiceError, type productClient, type Session} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {
  cancellationCheckpointPrefix, cancellationFields, matchesCancellationReceipt, removeCancellationCommand,
  saveCancellationCommand, savedCancellationCommands,
  type CancellationChoices, type CancellationCommand,
} from './cancellation-policy';

type Client = ReturnType<typeof productClient>;
type Policy = CancellationChoices & {version: number; publishedAt: string};
type Props = {client: Client; session: Session; active: boolean; onUnauthorized: () => void; onForbidden: () => void};
type Draft = Partial<CancellationChoices>;

export const cancellationScopeDescription =
  'تسري السياسة على طلبات المتاجر الجديدة فقط. تنطبق الخيارات قبل بدء الحيازة ومع أهلية المالية للإلغاء أو الاسترداد. لا تُفرض رسوم إلغاء على العميل.';

export function OrderCancellationPolicySummary({policy}: {policy: Policy}) {
  return <Space orientation="vertical" size="small">
    {cancellationFields.map(({key, label}) => <Typography.Text key={key}>
      {label} · {policy[key] ? 'مسموح' : 'غير مسموح'}
    </Typography.Text>)}
    <Typography.Text type="secondary">الإصدار {policy.version} · نُشر في {formatProductDateTime(policy.publishedAt)}</Typography.Text>
  </Space>;
}

export function OrderCancellationPolicyPanel(props: Props) {
  return <OperatorWriteScope {...props}>{scope => <Workspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}

function Workspace({client, session, scope, onUnauthorized, onForbidden}: Props & {scope: string}) {
  const {handle} = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [policy, setPolicy] = useState<Policy | null>(null);
  const [ready, setReady] = useState(false);
  const [pending, setPending] = useState<CancellationCommand[]>([]);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [base, setBase] = useState(0);
  const [review, setReview] = useState<CancellationCommand | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const live = useRef(true), generation = useRef(0), writing = useRef(false);
  const load = useCallback(async () => {
    const n = ++generation.current;
    setReady(false); setError('');
    try {
      const checkpoints = savedCancellationCommands(scope);
      const value = await client.operatorCancellationPolicy(session);
      if (!live.current || n !== generation.current) return;
      setPending(checkpoints); setPolicy(value); setReady(true);
    } catch (e) {
      if (!live.current || n !== generation.current) return;
      setPolicy(null); setPending([]); setDraft(null); setReview(null);
      if (handle(e)) {
        if (e instanceof ServiceError && e.status === 403) setError('لا تتوفر صلاحية إدارة سياسة الإلغاء.');
        return;
      }
      setError('تعذّر تحميل سياسة الإلغاء أو طلبات الاعتماد المحفوظة.');
    }
  }, [client, session, scope, handle]);
  useEffect(() => {
    live.current = true; void load();
    const refresh = () => { if (!writing.current) void load(); };
    const visible = () => { if (document.visibilityState === 'visible') refresh(); };
    const storage = (event: StorageEvent) => {
      if (event.key === null || event.key.startsWith(cancellationCheckpointPrefix(scope))) refresh();
    };
    window.addEventListener('focus', refresh); document.addEventListener('visibilitychange', visible);
    window.addEventListener('storage', storage);
    return () => {
      live.current = false; generation.current++;
      window.removeEventListener('focus', refresh); document.removeEventListener('visibilitychange', visible);
      window.removeEventListener('storage', storage);
    };
  }, [load, scope]);
  function edit() {
    setBase(policy?.version ?? 0);
    setDraft(policy ? Object.fromEntries(cancellationFields.map(({key}) => [key, policy[key]])) : {});
    setMessage(''); setError('');
  }
  function prepare() {
    if (!draft || !ready || pending.length || base !== (policy?.version ?? 0) ||
        cancellationFields.some(({key}) => typeof draft[key] !== 'boolean')) return;
    try {
      const choices = draft as CancellationChoices;
      setReview({requestId: crypto.randomUUID(), expectedVersion: base, ...choices});
      setError('');
    } catch { setError('تعذّر إنشاء معرّف آمن للطلب.'); }
  }
  async function publish(command: CancellationCommand) {
    if (writing.current) return;
    writing.current = true; generation.current++; setBusy(true); setError(''); setMessage('');
    let sent = false;
    try {
      saveCancellationCommand(scope, command);
      setPending(savedCancellationCommands(scope));
      sent = true;
      const result = await client.publishOperatorCancellationPolicy(session, command);
      if (!matchesCancellationReceipt(command, result)) throw new Error('Unexpected receipt');
      removeCancellationCommand(scope, command);
      if (!live.current) return;
      setDraft(null); setReview(null); setMessage(`اعتُمد الإصدار ${result.version}.`); await load();
    } catch (e) {
      if (!live.current) return;
      setReview(null);
      if (sent && e instanceof ServiceError && [400, 409].includes(e.status)) {
        try { removeCancellationCommand(scope, command); }
        catch { setError('تعذّر تنظيف طلب الاعتماد المحفوظ.'); return; }
        setDraft(null); setMessage('لم يُقبل الطلب. راجع الإصدار الحالي.'); await load();
      } else {
        if (handle(e) && e instanceof ServiceError && e.status === 403) {
          setError('تعذّر التحقق من الصلاحية. احتُفظ بطلب الاعتماد للتحقق لاحقًا.');
        } else {
          setError(sent ? 'لم تتأكد نتيجة الاعتماد. أعد إرسال الطلب المحفوظ نفسه.' : 'تعذّر حفظ طلب الاعتماد. لم يُرسل الطلب.');
        }
        try { setPending(savedCancellationCommands(scope)); } catch { setReady(false); }
      }
    } finally { writing.current = false; if (live.current) setBusy(false); }
  }
  const complete = !!draft && cancellationFields.every(({key}) => typeof draft[key] === 'boolean');
  return <Card title="سياسة إلغاء طلبات المتاجر" extra={<Tag>الطلبات</Tag>}>
    <Space orientation="vertical" size="middle" style={{width: '100%'}}>
      <Typography.Paragraph>{cancellationScopeDescription}</Typography.Paragraph>
      {error && <Alert type="warning" showIcon title={error}/>}
      {message && <Alert type="success" showIcon title={message}/>}
      {!ready && !error && <Typography.Text role="status">جارٍ تحميل السياسة…</Typography.Text>}
      {ready && (policy ? <OrderCancellationPolicySummary policy={policy}/> :
        <Alert type="info" title="لم يُنشر إصدار لسياسة الإلغاء بعد."/>)}
      {pending.map(command => <Alert key={command.requestId} type="warning" showIcon title="طلب اعتماد لم تُحسم نتيجته"
        description={cancellationFields.map(({key, label}) => <div key={key}>{label} · {command[key] ? 'مسموح' : 'غير مسموح'}</div>)}
        action={<Button disabled={busy} onClick={() => setReview(command)}>مراجعة الطلب المحفوظ</Button>}/>)}
      {!draft ? <Button type="primary" disabled={!ready || busy || pending.length > 0} onClick={edit}>إنشاء إصدار سياسة</Button> :
        <Form layout="vertical" onFinish={prepare}>
          {base !== (policy?.version ?? 0) && <Alert type="warning" title="تغيّر الإصدار الحالي. ألغِ المسودة وراجع السياسة."/>}
          {cancellationFields.map(({key, label}) => <Form.Item key={key} label={label} required>
            <Radio.Group aria-label={label} value={draft[key]} disabled={busy}
              onChange={e => setDraft({...draft, [key]: e.target.value as boolean})}>
              <Radio value={true}>مسموح</Radio><Radio value={false}>غير مسموح</Radio>
            </Radio.Group>
          </Form.Item>)}
          <Space><Button type="primary" htmlType="submit" disabled={!ready || busy || !!pending.length || !complete || base !== (policy?.version ?? 0)}>مراجعة الاعتماد</Button>
            <Button disabled={busy} onClick={() => setDraft(null)}>إلغاء المسودة</Button></Space>
        </Form>}
      <Button disabled={busy} onClick={() => void load()}>تحديث السياسة</Button>
    </Space>
    <Modal open={!!review} title="مراجعة اعتماد سياسة الإلغاء" onCancel={() => { if (!busy) setReview(null); }}
      footer={<Space><Button disabled={busy} onClick={() => setReview(null)}>رجوع</Button>
        <Button type="primary" loading={busy} onClick={() => { if (review) void publish(review); }}>تأكيد الاعتماد</Button></Space>}>
      <Typography.Paragraph>{cancellationScopeDescription}</Typography.Paragraph>
      {review && cancellationFields.map(({key, label}) => <Typography.Paragraph key={key}>{label} · {review[key] ? 'مسموح' : 'غير مسموح'}</Typography.Paragraph>)}
    </Modal>
  </Card>;
}
