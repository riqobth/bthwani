import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Form, Input, InputNumber, Modal, Select, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  formatMoney,
  type ServiceSubscription,
  type CreateServiceSubscriptionInput,
  ServiceError,
  type Session,
  type SubscriptionFeatureEntitlement,
  type SubscriptionInvoice,
  type productClient,
} from '@bthwani/api-client';
import { formatProductDateTime } from '@bthwani/ui/shared/product-date-time';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface SubscriptionEntitlementsPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

function readPendingSubscription(key: string): CreateServiceSubscriptionInput | null {
  const raw = localStorage.getItem(key);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (!value || typeof value !== 'object') throw new Error('Invalid subscription checkpoint');
  const body = value as CreateServiceSubscriptionInput;
  if (!readValidSubscription(body)) throw new Error('Invalid subscription checkpoint');
  return body;
}

function readValidSubscription(body: CreateServiceSubscriptionInput): boolean {
  if (typeof body.requestId !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(body.requestId) ||
    (body.subscriberKind !== 'store' && body.subscriberKind !== 'customer') ||
    !Number.isSafeInteger(body.subscriberId) || body.subscriberId < 1 ||
    typeof body.planCode !== 'string' || !/^[a-z0-9][a-z0-9_-]{1,63}$/.test(body.planCode) ||
    typeof body.planLabel !== 'string' || body.planLabel.trim() !== body.planLabel || body.planLabel.length < 2 ||
    body.planLabel.length > 120 || Array.from(body.planLabel).some(char => {
      const code = char.charCodeAt(0);
      return code < 32 || code === 127;
    }) ||
    typeof body.currency !== 'string' || !/^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$/.test(body.currency) ||
    !Number.isSafeInteger(body.priceMinor) || body.priceMinor < 0 ||
    (body.gracePeriodDays !== undefined && (!Number.isInteger(body.gracePeriodDays) || body.gracePeriodDays < 1 || body.gracePeriodDays > 60))) {
    return false;
  }
  return true;
}

const entitlementTagColor: Record<ServiceSubscription['entitlementState'], string> = {
  active: 'success',
  grace_period: 'warning',
  suspended: 'error',
  cancelled: 'default',
};

const entitlementLabel: Record<ServiceSubscription['entitlementState'], string> = {
  active: 'استحقاق نشط',
  grace_period: 'مهلة معلنة',
  suspended: 'معلّق بعد انتهاء المهلة',
  cancelled: 'ملغى',
};

const invoiceTagColor: Record<SubscriptionInvoice['invoiceState'], string> = {
  open: 'processing',
  past_due: 'warning',
  paid: 'success',
  void: 'default',
};

const invoiceLabel: Record<SubscriptionInvoice['invoiceState'], string> = {
  open: 'مفتوحة',
  past_due: 'متأخرة',
  paid: 'مدفوعة',
  void: 'ملغاة',
};

export function SubscriptionEntitlementsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: SubscriptionEntitlementsPanelProps) {
  const { handle: handleScopedError, capture } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<ServiceSubscription[]>([]);
  const [loading, setLoading] = useState(false);
  const [hasMore, setHasMore] = useState(false);
  const readGeneration = useRef(0);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);
  const [createOpen, setCreateOpen] = useState(false);
  const [pending, setPending] = useState<CreateServiceSubscriptionInput | null>(null);
  const submitting = useRef(false);
  const scope = client.context(session);
  const checkpointKey = typeof scope === 'string' && /^[a-f0-9]{64}$/.test(scope)
    ? `bthwani.finance.subscription.create.${scope}` : null;
  const [pastDueInvoice, setPastDueInvoice] = useState<SubscriptionInvoice | null>(null);
  const [failureReason, setFailureReason] = useState('');
  const [featureSub, setFeatureSub] = useState<ServiceSubscription | null>(null);
  const [features, setFeatures] = useState<SubscriptionFeatureEntitlement[]>([]);
  const [featuresLoading, setFeaturesLoading] = useState(false);
  const [featureForm] = Form.useForm();
  const [form] = Form.useForm();
  const openFeatures = async (sub: ServiceSubscription) => {
    setFeatureSub(sub);
    setFeatures([]);
    setFeaturesLoading(true);
    try {
      const list = await client.listSubscriptionFeatureEntitlements(session, sub.id);
      setFeatures(list);
    } catch (err) {
      handleError(err, 'تعذّر تحميل مزايا الباقة.');
    } finally {
      setFeaturesLoading(false);
    }
  };
  const saveFeature = async () => {
    if (!featureSub) return;
    try {
      const values = await featureForm.validateFields();
      const kind = values.kind as SubscriptionFeatureEntitlement['kind'];
      const payload: SubscriptionFeatureEntitlement = {
        featureCode: String(values.featureCode).trim(),
        kind,
        available: Boolean(values.available),
        freeQuota: kind === 'toggle' ? null : (values.freeQuota ?? null),
        usedCount: kind === 'toggle' ? 0 : (values.usedCount ?? 0),
        overageRateBps: kind === 'metered' ? (values.overageRateBps ?? null) : null,
        overageUnitMinor: kind === 'metered' && values.overageUnitMinor != null ? values.overageUnitMinor : null,
        overageCurrency: kind === 'metered' && values.overageUnitMinor != null ? (values.overageCurrency ?? featureSub.currency) : null,
      };
      setBusyKey(`feature-${featureSub.id}`);
      await client.upsertSubscriptionFeatureEntitlement(session, featureSub.id, payload);
      const list = await client.listSubscriptionFeatureEntitlements(session, featureSub.id);
      setFeatures(list);
      featureForm.resetFields();
      setNotice({ type: 'success', text: 'تم حفظ استحقاق الميزة.' });
    } catch (err) {
      if (err && typeof err === 'object' && 'errorFields' in err) return;
      handleError(err, 'تعذّر حفظ استحقاق الميزة.');
    } finally {
      setBusyKey(null);
    }
  };

  useEffect(() => {
    submitting.current = false;
    setBusyKey(null);
    setPending(null);
    if (!checkpointKey) return;
    try {
      setPending(readPendingSubscription(checkpointKey));
    } catch {
      setNotice({ type: 'error', text: 'تعذر استعادة بيانات إنشاء الاشتراك المعلق.' });
    }
  }, [checkpointKey]);

  const handleError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          return;
        }
        if (err.status === 409) {
          setNotice({ type: 'warning', text: 'لا يمكن تنفيذ الإجراء: الحالة تغيرت أو المهلة المعلنة لم تنتهِ بعد.' });
          return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'تحقق من صحة المدخلات.' });
          return;
        }
        if (err.status === 404) {
          setNotice({ type: 'error', text: 'الاشتراك أو الفاتورة غير موجودة.' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const load = useCallback(async () => {
    const generation = ++readGeneration.current;
    setLoading(true);
    setHasMore(false);
    try {
      const data = await client.listServiceSubscriptions(session, 30);
      if (generation !== readGeneration.current) return;
      setRows(data);
      setHasMore(data.length === 30);
    } catch (err) {
      if (generation === readGeneration.current) handleError(err, 'تعذّر تحميل الاشتراكات.');
    } finally {
      if (generation === readGeneration.current) setLoading(false);
    }
  }, [client, session, handleError]);

  useEffect(() => {
    void load();
    return () => { readGeneration.current++; };
  }, [load]);

  const loadMore = async () => {
    const before = rows.at(-1)?.id;
    if (!before || loading) return;
    const generation = ++readGeneration.current;
    setLoading(true);
    try {
      const data = await client.listServiceSubscriptions(session, 30, before);
      if (generation !== readGeneration.current) return;
      setRows(previous => [...previous, ...data]);
      setHasMore(data.length === 30);
    } catch (err) {
      if (generation === readGeneration.current) handleError(err, 'تعذّر تحميل المزيد من الاشتراكات.');
    } finally {
      if (generation === readGeneration.current) setLoading(false);
    }
  };

  const submitSubscription = async (body: CreateServiceSubscriptionInput) => {
    if (submitting.current) return;
    if (!readValidSubscription(body)) {
      setNotice({ type: 'warning', text: 'تحقق من بيانات الاشتراك والمبالغ قبل الإرسال.' });
      return;
    }
    const current = capture();
    if (!checkpointKey || !navigator.locks) {
      setNotice({ type: 'error', text: 'تعذر تأمين استعادة إنشاء الاشتراك. لم يتم الإرسال.' });
      return;
    }
    submitting.current = true;
    setBusyKey('create');
    setNotice(null);
    let submission: CreateServiceSubscriptionInput;
    try {
      submission = await navigator.locks.request(checkpointKey, () => {
        const saved = readPendingSubscription(checkpointKey);
        if (saved) return saved;
        localStorage.setItem(checkpointKey, JSON.stringify(body));
        return body;
      });
      if (!current()) return;
      setPending(submission);
      if (submission.requestId !== body.requestId) {
        setNotice({ type: 'warning', text: 'توجد محاولة إنشاء معلقة. تحقق منها قبل إنشاء اشتراك آخر.' });
        return;
      }
      await client.createServiceSubscription(session, submission);
      await navigator.locks.request(checkpointKey, () => {
        if (readPendingSubscription(checkpointKey)?.requestId === submission.requestId) localStorage.removeItem(checkpointKey);
      });
      if (!current()) return;
      setPending(null);
      setCreateOpen(false);
      form.resetFields();
      setNotice({ type: 'success', text: 'تم إنشاء الاشتراك التجريبي مع فاتورة مستقلة.' });
      await load();
    } catch (err) {
      if (!current()) return;
      if (err instanceof ServiceError && [400, 404, 409].includes(err.status)) {
        try {
          await navigator.locks.request(checkpointKey, () => {
            if (readPendingSubscription(checkpointKey)?.requestId === body.requestId) localStorage.removeItem(checkpointKey);
          });
          setPending(null);
        } catch {
          setNotice({ type: 'warning', text: 'تعذر تحديث بيانات الاستعادة.' });
        }
        handleError(err, 'تعذّر إنشاء الاشتراك.');
      } else {
        handleError(err, 'لم تتأكد نتيجة إنشاء الاشتراك. تحقق من المحاولة المعلقة.');
      }
    } finally {
      if (current()) {
        submitting.current = false;
        setBusyKey(null);
      }
    }
  };

  const handleCreate = async () => {
    const values = await form.validateFields();
    if (!globalThis.crypto?.randomUUID) {
      setNotice({ type: 'error', text: 'تعذر إنشاء معرف آمن للمحاولة.' });
      return;
    }
    await submitSubscription({
      requestId: crypto.randomUUID(),
      subscriberKind: values.subscriberKind,
      subscriberId: Number(values.subscriberId),
      planCode: String(values.planCode).trim(),
      planLabel: String(values.planLabel).trim(),
      currency: String(values.currency),
      priceMinor: Number(values.priceMinor),
      gracePeriodDays: Number(values.gracePeriodDays ?? 7),
    });
  };

  const handleMarkPastDue = async () => {
    if (!pastDueInvoice) return;
    setBusyKey(`past-due-${pastDueInvoice.id}`);
    setNotice(null);
    try {
      await client.markSubscriptionInvoicePastDue(session, pastDueInvoice.id, failureReason);
      setPastDueInvoice(null);
      setFailureReason('');
      setNotice({ type: 'success', text: 'سُجّلت الفاتورة كمتأخرة وبقي الاستحقاق نشطًا خلال المهلة المعلنة.' });
      await load();
    } catch (err) {
      handleError(err, 'تعذّر تحديث حالة الفاتورة.');
    } finally {
      setBusyKey(null);
    }
  };

  const handleMarkPaid = async (invoiceId: number) => {
    setBusyKey(`paid-${invoiceId}`);
    setNotice(null);
    try {
      await client.markSubscriptionInvoicePaid(session, invoiceId);
      setNotice({ type: 'success', text: 'سُدّدت الفاتورة وأُعيد الاستحقاق إلى نشط.' });
      await load();
    } catch (err) {
      handleError(err, 'تعذّر تسجيل السداد.');
    } finally {
      setBusyKey(null);
    }
  };

  const handleSuspendExpired = async (sub: ServiceSubscription) => {
    setBusyKey(`suspend-${sub.id}`);
    setNotice(null);
    try {
      await client.suspendExpiredGraceSubscription(session, sub.id, sub.revision);
      setNotice({ type: 'success', text: 'تم تعليق الاستحقاق بعد انتهاء المهلة المعلنة.' });
      await load();
    } catch (err) {
      handleError(err, 'تعذّر تعليق الاشتراك.');
    } finally {
      setBusyKey(null);
    }
  };

  const columns: ColumnsType<ServiceSubscription> = [
    {
      title: 'المشترك',
      key: 'subscriber',
      render: (_, r) => `${r.subscriberKind === 'store' ? 'متجر' : 'عميل'} #${r.subscriberId}`,
    },
    {
      title: 'الباقة',
      key: 'plan',
      render: (_, r) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{r.planLabel}</Typography.Text>
          <Typography.Text type="secondary">{r.planCode} · {formatMoney(r.priceMinor, r.currency)}</Typography.Text>
        </Space>
      ),
    },
    {
      title: 'حالة الاستحقاق',
      key: 'entitlement',
      render: (_, r) => (
        <Space orientation="vertical" size={2}>
          <Tag color={entitlementTagColor[r.entitlementState]}>
            {entitlementLabel[r.entitlementState]}
          </Tag>
          <Typography.Text type="secondary">
            {r.entitlementActive ? 'الخدمة متاحة' : 'الخدمة متوقفة'}
          </Typography.Text>
          {r.graceEndsAt ? (
            <Typography.Text type="warning">
              تنتهي المهلة: {formatProductDateTime(r.graceEndsAt)}
            </Typography.Text>
          ) : (
            <Typography.Text type="secondary">المهلة المعلنة: {r.gracePeriodDays} أيام</Typography.Text>
          )}
        </Space>
      ),
    },
    {
      title: 'الفاتورة الأخيرة',
      key: 'invoice',
      render: (_, r) => {
        const inv = r.invoices[0];
        if (!inv) return <Typography.Text type="secondary">لا توجد فواتير</Typography.Text>;
        return (
          <Space orientation="vertical" size={4}>
            <Tag color={invoiceTagColor[inv.invoiceState]}>
              #{inv.id} · {invoiceLabel[inv.invoiceState]}
            </Tag>
            {inv.failureReason ? (
              <Typography.Text type="secondary">{inv.failureReason}</Typography.Text>
            ) : null}
            <Space wrap size={4}>
              {inv.invoiceState === 'open' ? (
                <Button size="small" onClick={() => { setPastDueInvoice(inv); setFailureReason(''); }}>
                  تأخير الفاتورة
                </Button>
              ) : null}
              {inv.invoiceState === 'open' || inv.invoiceState === 'past_due' ? (
                <Button
                  size="small"
                  type="primary"
                  loading={busyKey === `paid-${inv.id}`}
                  onClick={() => void handleMarkPaid(inv.id)}
                >
                  تسجيل السداد
                </Button>
              ) : null}
            </Space>
          </Space>
        );
      },
    },
    {
      title: 'إجراءات الاستحقاق',
      key: 'actions',
      render: (_, r) => (
        <Space wrap size={4}>
          <Button size="small" onClick={() => void openFeatures(r)}>
            مزايا الباقة
          </Button>
          {r.entitlementState === 'grace_period' ? (
            <Button
              size="small"
              danger
              loading={busyKey === `suspend-${r.id}`}
              onClick={() => void handleSuspendExpired(r)}
            >
              تعليق بعد انتهاء المهلة
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Card
      title="استحقاقات الاشتراكات وفصل حالة الفاتورة (تجريبي)"
      extra={
        <Space>
          <Button onClick={() => void load()} loading={loading}>تحديث</Button>
          <Button type="primary" onClick={() => setCreateOpen(true)}>اشتراك تجريبي جديد</Button>
        </Space>
      }
    >
      <Space orientation="vertical" size={12} style={{ width: '100%' }}>
        <Alert
          type="info"
          showIcon
          title="فصل الاستحقاق عن الفاتورة مع مهلة معلنة"
          description="تأخر الفاتورة لا يقطع الاستحقاق فورًا؛ تنتقل الخدمة إلى مهلة معلنة ويبقى الاستحقاق نشطًا حتى انتهائها. لا تؤثر هذه السجلات على قيود الدفتر التجاري."
        />
        {notice ? <Alert type={notice.type} showIcon title={notice.text} closable onClose={() => setNotice(null)} /> : null}
        {pending ? <Alert type="warning" showIcon title="توجد محاولة إنشاء اشتراك لم تتأكد نتيجتها"
          description={<Space wrap>
            <Typography.Text>{pending.planLabel} · {pending.subscriberKind === 'store' ? 'متجر' : 'عميل'} #{pending.subscriberId}</Typography.Text>
            <Button loading={busyKey === 'create'} onClick={() => void submitSubscription(pending)}>التحقق من محاولة الإنشاء</Button>
          </Space>} /> : null}
        <Table<ServiceSubscription>
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: 'max-content' }}
          locale={{ emptyText: <Typography.Text type="secondary">لا توجد اشتراكات مسجلة.</Typography.Text> }}
        />
        {hasMore ? <Button loading={loading} onClick={() => void loadMore()}>تحميل المزيد من الاشتراكات</Button> : null}
      </Space>

      <Modal
        title="إنشاء اشتراك تجريبي"
        open={createOpen}
        onCancel={() => setCreateOpen(false)}
        onOk={() => void handleCreate()}
        confirmLoading={busyKey === 'create'}
        okText="إنشاء"
        cancelText="إلغاء"
      >
        <Form form={form} layout="vertical" initialValues={{ subscriberKind: 'store', currency: 'YER', priceMinor: 500000, gracePeriodDays: 7 }}>
          <Form.Item name="subscriberKind" label="نوع المشترك" rules={[{ required: true }]}>
            <Select options={[{ value: 'store', label: 'متجر' }, { value: 'customer', label: 'عميل' }]} />
          </Form.Item>
          <Form.Item name="subscriberId" label="رقم المشترك" rules={[{ required: true }]}>
            <InputNumber min={1} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="planCode" label="رمز الباقة" rules={[{ required: true, min: 2, max: 64 }]}>
            <Input placeholder="merchant_pro" />
          </Form.Item>
          <Form.Item name="planLabel" label="اسم الباقة" rules={[{ required: true, min: 2, max: 120 }]}>
            <Input placeholder="باقة التاجر التجريبية" />
          </Form.Item>
          <Form.Item name="currency" label="العملة" rules={[{ required: true }]}>
            <Select options={[
              { value: 'YER-SANAA', label: 'YER-SANAA (صنعاء · قديم)' },
              { value: 'YER-ADEN', label: 'YER-ADEN (عدن · جديد)' },
              { value: 'YER', label: 'YER' },
              { value: 'SAR', label: 'SAR' },
              { value: 'USD', label: 'USD' },
            ]} />
          </Form.Item>
          <Form.Item name="priceMinor" label="السعر بالوحدة الصغرى" rules={[{ required: true }]}>
            <InputNumber min={0} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="gracePeriodDays" label="مدة المهلة المعلنة (أيام)" rules={[{ required: true }]}>
            <InputNumber min={1} max={60} style={{ width: '100%' }} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title="تسجيل تأخر الفاتورة مع تفعيل المهلة المعلنة"
        open={pastDueInvoice !== null}
        onCancel={() => setPastDueInvoice(null)}
        onOk={() => void handleMarkPastDue()}
        confirmLoading={pastDueInvoice !== null && busyKey === `past-due-${pastDueInvoice.id}`}
        okText="تأكيد"
        cancelText="إلغاء"
      >
        <Space orientation="vertical" size={8} style={{ width: '100%' }}>
          <Typography.Text>لن يُقطع الاستحقاق فورًا؛ سيُحوّل إلى مهلة معلنة نشطة.</Typography.Text>
          <Input
            placeholder="سبب تأخر الفاتورة (3–240 حرفًا)"
            value={failureReason}
            onChange={(e) => setFailureReason(e.target.value)}
            maxLength={240}
          />
        </Space>
      </Modal>
      <Modal
        title={featureSub ? `مزايا الباقة: ${featureSub.planLabel} (#${featureSub.id})` : 'مزايا الباقة'}
        open={featureSub !== null}
        onCancel={() => setFeatureSub(null)}
        footer={null}
        width={640}
      >
        <Space orientation="vertical" size={12} style={{ width: '100%' }}>
          <Table<SubscriptionFeatureEntitlement>
            rowKey="featureCode"
            size="small"
            loading={featuresLoading}
            pagination={false}
            dataSource={features}
            locale={{ emptyText: <Typography.Text type="secondary">لا توجد مزايا مخصصة مسجلة.</Typography.Text> }}
            columns={[
              { title: 'الرمز', dataIndex: 'featureCode', key: 'featureCode' },
              { title: 'النوع', dataIndex: 'kind', key: 'kind' },
              { title: 'متاحة', dataIndex: 'available', key: 'available', render: (v: boolean) => v ? 'نعم' : 'لا' },
              { title: 'الاستخدام / الحصة', key: 'usage', render: (_, f) => f.kind === 'toggle' ? '—' : `${f.usedCount} / ${f.freeQuota ?? '∞'}` },
              { title: 'التجاوز', key: 'overage', render: (_, f) => f.overageUnitMinor !== null && f.overageCurrency ? formatMoney(f.overageUnitMinor, f.overageCurrency) : '—' },
            ]}
          />
          <Form form={featureForm} layout="vertical" initialValues={{ kind: 'metered', available: true, usedCount: 0, overageCurrency: featureSub?.currency ?? 'YER-SANAA' }}>
            <Space wrap align="start">
              <Form.Item name="featureCode" label="رمز الميزة" rules={[{ required: true, min: 2, max: 64 }]}>
                <Input placeholder="monthly_orders" style={{ width: 170 }} />
              </Form.Item>
              <Form.Item name="kind" label="النوع" rules={[{ required: true }]}>
                <Select style={{ width: 130 }} options={[
                  { value: 'metered', label: 'بالاستخدام' },
                  { value: 'capacity', label: 'سعة متزامنة' },
                  { value: 'toggle', label: 'تفعيل' },
                ]} />
              </Form.Item>
              <Form.Item name="available" label="الحالة" rules={[{ required: true }]}>
                <Select style={{ width: 110 }} options={[{ value: true, label: 'متاحة' }, { value: false, label: 'موقوفة' }]} />
              </Form.Item>
              <Form.Item name="freeQuota" label="الحصة المجانية">
                <InputNumber min={0} style={{ width: 120 }} />
              </Form.Item>
              <Form.Item name="usedCount" label="المستخدم">
                <InputNumber min={0} style={{ width: 110 }} />
              </Form.Item>
              <Form.Item name="overageUnitMinor" label="سعر الوحدة الإضافية">
                <InputNumber min={0} style={{ width: 140 }} />
              </Form.Item>
              <Form.Item name="overageCurrency" label="عملة التجاوز">
                <Select style={{ width: 140 }} options={[
                  { value: 'YER-SANAA', label: 'YER-SANAA (قديم)' },
                  { value: 'YER-ADEN', label: 'YER-ADEN (جديد)' },
                  { value: 'YER', label: 'YER' },
                  { value: 'SAR', label: 'SAR' },
                  { value: 'USD', label: 'USD' },
                ]} />
              </Form.Item>
            </Space>
            <Button type="primary" loading={featureSub !== null && busyKey === `feature-${featureSub.id}`} onClick={() => void saveFeature()}>
              حفظ الميزة
            </Button>
          </Form>
        </Space>
      </Modal>
    </Card>
  );
}
