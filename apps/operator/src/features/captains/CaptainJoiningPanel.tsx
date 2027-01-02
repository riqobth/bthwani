import { formatProductDateTime } from '@bthwani/ui/shared/product-date-time';
import { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Empty,
  Input,
  Modal,
  Select,
  Space,
  Table,
  Tag,
  Typography,
} from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  isDefiniteWriteRejection,
  ServiceError,
  type CaptainJoinContactChannel,
  type CaptainJoinContactOutcome,
  type CaptainJoinDecision,
  type CaptainJoinRequest,
  type CaptainJoinStatus,
  type CaptainJoinVehicleType,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

const statusMeta: Record<CaptainJoinStatus, { label: string; color: string }> = {
  new: { label: 'جديد', color: 'processing' },
  contacted: { label: 'تم التواصل', color: 'warning' },
  eligible_for_onboarding: { label: 'مؤهل للتفعيل', color: 'success' },
  rejected: { label: 'مرفوض', color: 'error' },
  archived: { label: 'مؤرشف', color: 'default' },
};

const vehicleLabels: Record<CaptainJoinVehicleType, string> = {
  motorcycle: 'دراجة نارية',
  car: 'سيارة',
  van: 'فان / نقل خفيف',
  bicycle: 'دراجة هوائية',
  other: 'أخرى',
};

const channelLabels: Record<CaptainJoinContactChannel, string> = {
  phone: 'اتصال هاتفي',
  whatsapp: 'واتساب',
  sms: 'رسالة نصية',
};

const outcomeLabels: Record<CaptainJoinContactOutcome, string> = {
  answered: 'تم الرد',
  no_answer: 'لا يوجد رد',
  invalid_number: 'رقم غير صالح',
  callback_requested: 'طلب معاودة الاتصال',
};

const statusFilterOptions: { label: string; value: 'all' | CaptainJoinStatus }[] = [
  { label: 'الكل', value: 'all' },
  { label: 'جديد', value: 'new' },
  { label: 'تم التواصل', value: 'contacted' },
  { label: 'مؤهل للتفعيل', value: 'eligible_for_onboarding' },
  { label: 'مرفوض', value: 'rejected' },
  { label: 'مؤرشف', value: 'archived' },
];

interface CaptainJoiningPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function CaptainJoiningPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: CaptainJoiningPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );
  const [filter, setFilter] = useState<'all' | CaptainJoinStatus>('all');
  const [rows, setRows] = useState<CaptainJoinRequest[]>([]);
  const [loading, setLoading] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [notice, setNotice] = useState<{
    type: 'success' | 'error' | 'warning';
    text: string;
  } | null>(null);

  const [contactTarget, setContactTarget] = useState<CaptainJoinRequest | null>(null);
  const [contactChannel, setContactChannel] = useState<CaptainJoinContactChannel>('phone');
  const [contactOutcome, setContactOutcome] = useState<CaptainJoinContactOutcome>('answered');
  const [contactNote, setContactNote] = useState('');

  const [decisionTarget, setDecisionTarget] = useState<CaptainJoinRequest | null>(null);
  const [decisionValue, setDecisionValue] = useState<CaptainJoinDecision>('eligible_for_onboarding');
  const [decisionNote, setDecisionNote] = useState('');

  const handleError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) {
            setNotice({
              type: 'warning',
              text: 'لا تتوفر صلاحية مراجعة طلبات انضمام الكباتن لهذا الحساب.',
            });
          }
          return;
        }
        if (err.status === 409) {
          setNotice({
            type: 'warning',
            text: 'تغيرت حالة الطلب قبل حفظ التعديل. جرى تحديث القائمة، أعد المراجعة قبل المحاولة.',
          });
          return;
        }
        if (err.status === 404) {
          setNotice({ type: 'error', text: 'طلب الانضمام غير موجود.' });
          return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'المدخلات غير صالحة أو سبب الرفض مطلوب.' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const loadRequests = useCallback(async () => {
    setLoading(true);
    setNotice(null);
    try {
      const list = await client.operatorCaptainJoinRequests(
        session,
        filter === 'all' ? undefined : filter,
        50,
      );
      setRows(list);
      setLoaded(true);
      return true;
    } catch (err) {
      setLoaded(false);
      handleError(err, 'تعذّر تحميل طلبات انضمام الكباتن.');
      return false;
    } finally {
      setLoading(false);
    }
  }, [client, filter, handleError, session]);

  useEffect(() => {
    void loadRequests();
  }, [loadRequests]);

  async function submitContact() {
    if (!contactTarget || busyId !== null) return;
    setBusyId(contactTarget.id);
    setNotice(null);
    try {
      await client.recordCaptainJoinContactAttempt(session, contactTarget.id, {
        expectedRevision: contactTarget.revision,
        channel: contactChannel,
        outcome: contactOutcome,
        ...(contactNote.trim() ? { note: contactNote.trim() } : {}),
      });
      setContactTarget(null);
      setContactNote('');
      const ok = await loadRequests();
      setNotice({
        type: ok ? 'success' : 'warning',
        text: ok
          ? `تم تسجيل محاولة التواصل للطلب #${contactTarget.id}.`
          : `تم تسجيل محاولة التواصل للطلب #${contactTarget.id}، وتعذّر تحديث القائمة.`,
      });
    } catch (err) {
      if (!isDefiniteWriteRejection(err)) {
        const ok = await loadRequests();
        setNotice({
          type: 'warning',
          text: ok
            ? 'لم تتأكد نتيجة تسجيل التواصل. راجع سجل الطلب قبل إعادة المحاولة.'
            : 'لم تتأكد نتيجة تسجيل التواصل وتعذّر تحديث القائمة.',
        });
      } else {
        await loadRequests();
        handleError(err, 'تعذّر تسجيل محاولة التواصل.');
      }
    } finally {
      setBusyId(null);
    }
  }

  async function submitDecision() {
    if (!decisionTarget || busyId !== null) return;
    if (decisionValue === 'rejected' && !decisionNote.trim()) {
      setNotice({ type: 'error', text: 'يجب إدخال سبب الرفض قبل حفظ القرار.' });
      return;
    }
    setBusyId(decisionTarget.id);
    setNotice(null);
    try {
      await client.decideCaptainJoinRequest(session, decisionTarget.id, {
        expectedRevision: decisionTarget.revision,
        decision: decisionValue,
        ...(decisionNote.trim() ? { note: decisionNote.trim() } : {}),
      });
      setDecisionTarget(null);
      setDecisionNote('');
      const ok = await loadRequests();
      setNotice({
        type: ok ? 'success' : 'warning',
        text: ok
          ? `تم حفظ قرار المراجعة للطلب #${decisionTarget.id}. يظل تفعيل دور الكابتن خطوة مستقلة بعد التحقق من الهوية.`
          : `تم حفظ القرار للطلب #${decisionTarget.id}، وتعذّر تحديث القائمة.`,
      });
    } catch (err) {
      if (!isDefiniteWriteRejection(err)) {
        const ok = await loadRequests();
        setNotice({
          type: 'warning',
          text: ok
            ? 'لم تتأكد نتيجة حفظ القرار. راجع حالة الطلب الحالية قبل إعادة المحاولة.'
            : 'لم تتأكد نتيجة حفظ القرار وتعذّر تحديث القائمة.',
        });
      } else {
        await loadRequests();
        handleError(err, 'تعذّر حفظ قرار المراجعة.');
      }
    } finally {
      setBusyId(null);
    }
  }

  const columns: ColumnsType<CaptainJoinRequest> = [
    {
      title: 'الطلب',
      key: 'id',
      render: (_, record) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>#{record.id} · {record.fullName}</Typography.Text>
          <Typography.Text type="secondary" dir="ltr">{record.phone}</Typography.Text>
        </Space>
      ),
    },
    {
      title: 'المدينة والمركبة',
      key: 'city',
      render: (_, record) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text>{record.city}</Typography.Text>
          <Typography.Text type="secondary">{vehicleLabels[record.vehicleType]}</Typography.Text>
          <Typography.Text type="secondary">النشاط المطلوب · {record.requestedService==='delivery'?'التوصيل والتسوق':record.requestedService==='passenger'?'نقل الركاب':'غير محدد'}</Typography.Text>
        </Space>
      ),
    },
    {
      title: 'الحالة',
      dataIndex: 'status',
      key: 'status',
      render: (status: CaptainJoinStatus) => (
        <Tag color={statusMeta[status].color}>{statusMeta[status].label}</Tag>
      ),
    },
    {
      title: 'التواصل والقرار',
      key: 'details',
      render: (_, record) => (
        <Space orientation="vertical" size={2}>
          <Typography.Text type="secondary">
            محاولات التواصل: {record.contactAttempts.length}
          </Typography.Text>
          {record.contactAttempts[0] ? (
            <Typography.Text type="secondary">
              آخر تواصل: {channelLabels[record.contactAttempts[0].channel]} ·{' '}
              {outcomeLabels[record.contactAttempts[0].outcome]}
            </Typography.Text>
          ) : null}
          {record.decisionNote ? (
            <Typography.Text type="secondary">ملاحظة القرار: {record.decisionNote}</Typography.Text>
          ) : null}
          {record.experienceNote ? (
            <Typography.Text type="secondary">الخبرة: {record.experienceNote}</Typography.Text>
          ) : null}
          <Typography.Text type="secondary">
            {formatProductDateTime(record.createdAt)}
          </Typography.Text>
        </Space>
      ),
    },
    {
      title: 'الإجراءات',
      key: 'actions',
      render: (_, record) => (
        <Space wrap>
          <Button
            size="small"
            disabled={busyId !== null}
            onClick={() => {
              setContactTarget(record);
              setContactChannel('phone');
              setContactOutcome('answered');
              setContactNote('');
            }}
          >
            تسجيل تواصل
          </Button>
          <Button
            size="small"
            type="primary"
            disabled={busyId !== null}
            onClick={() => {
              setDecisionTarget(record);
              setDecisionValue('eligible_for_onboarding');
              setDecisionNote('');
            }}
          >
            قرار الأهلية
          </Button>
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      <Alert
        type="info"
        showIcon
        title="طلبات الانضمام لا تمنح دور الكابتن تلقائيًا"
        description="يتيح هذا القسم مراجعة بيانات الاهتمام الأولي وتسجيل محاولات التواصل وقرار الأهلية فقط. يظل التحقق من الهوية وتفعيل حساب الكابتن ضمن تبويب الحسابات والمناوبات."
      />
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      <Card
        size="small"
        title="طلبات انضمام الكباتن"
        extra={
          <Space wrap>
            {statusFilterOptions.map(option => (
              <Button
                key={option.value}
                size="small"
                type={filter === option.value ? 'primary' : 'default'}
                onClick={() => setFilter(option.value)}
              >
                {option.label}
              </Button>
            ))}
            <Button size="small" loading={loading} onClick={() => void loadRequests()}>
              تحديث
            </Button>
          </Space>
        }
      >
        <Table<CaptainJoinRequest>
          rowKey="id"
          columns={columns}
          dataSource={loaded ? rows : []}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: (
              <Empty
                description={loaded ? 'لا توجد طلبات انضمام مطابقة.' : 'قائمة طلبات الانضمام غير متاحة.'}
              />
            ),
          }}
        />
      </Card>

      <Modal
        open={contactTarget !== null}
        title={contactTarget ? `تسجيل تواصل للطلب #${contactTarget.id}` : ''}
        okText="حفظ محاولة التواصل"
        cancelText="إلغاء"
        confirmLoading={busyId !== null}
        onOk={() => void submitContact()}
        onCancel={() => setContactTarget(null)}
      >
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <div>
            <Typography.Text strong>قناة التواصل</Typography.Text>
            <Select<CaptainJoinContactChannel>
              style={{ width: '100%', marginTop: 4 }}
              value={contactChannel}
              onChange={setContactChannel}
              options={[
                { value: 'phone', label: 'اتصال هاتفي' },
                { value: 'whatsapp', label: 'واتساب' },
                { value: 'sms', label: 'رسالة نصية' },
              ]}
            />
          </div>
          <div>
            <Typography.Text strong>نتيجة التواصل</Typography.Text>
            <Select<CaptainJoinContactOutcome>
              style={{ width: '100%', marginTop: 4 }}
              value={contactOutcome}
              onChange={setContactOutcome}
              options={[
                { value: 'answered', label: 'تم الرد' },
                { value: 'no_answer', label: 'لا يوجد رد' },
                { value: 'invalid_number', label: 'رقم غير صالح' },
                { value: 'callback_requested', label: 'طلب معاودة الاتصال' },
              ]}
            />
          </div>
          <div>
            <Typography.Text strong>ملاحظة (اختياري)</Typography.Text>
            <Input.TextArea
              rows={3}
              maxLength={300}
              value={contactNote}
              onChange={event => setContactNote(event.target.value)}
              placeholder="ملخص مختصر لمحاولة التواصل"
            />
          </div>
        </Space>
      </Modal>

      <Modal
        open={decisionTarget !== null}
        title={decisionTarget ? `قرار الأهلية للطلب #${decisionTarget.id}` : ''}
        okText="حفظ القرار"
        cancelText="إلغاء"
        confirmLoading={busyId !== null}
        onOk={() => void submitDecision()}
        onCancel={() => setDecisionTarget(null)}
      >
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <div>
            <Typography.Text strong>القرار</Typography.Text>
            <Select<CaptainJoinDecision>
              style={{ width: '100%', marginTop: 4 }}
              value={decisionValue}
              onChange={setDecisionValue}
              options={[
                { value: 'eligible_for_onboarding', label: 'مؤهل للتفعيل (يتطلب تحقق هوية لاحق)' },
                { value: 'rejected', label: 'مرفوض (يتطلب سببًا)' },
                { value: 'archived', label: 'مؤرشف' },
              ]}
            />
          </div>
          <div>
            <Typography.Text strong>
              {decisionValue === 'rejected' ? 'سبب الرفض (مطلوب)' : 'ملاحظة القرار (اختياري)'}
            </Typography.Text>
            <Input.TextArea
              rows={3}
              maxLength={500}
              value={decisionNote}
              onChange={event => setDecisionNote(event.target.value)}
              placeholder={
                decisionValue === 'rejected' ? 'أدخل سبب الرفض بوضوح' : 'ملاحظة للمراجعة والتدقيق'
              }
            />
          </div>
        </Space>
      </Modal>
    </Space>
  );
}
