import { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Empty,
  Input,
  InputNumber,
  Modal,
  Select,
  Space,
  Switch,
  Table,
  Tag,
  Typography,
} from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  isDefiniteWriteRejection,
  ServiceError,
  type DiscoveryReelStatus,
  type DiscoveryReelTargetType,
  type ManagedDiscoveryReel,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

const statusMeta: Record<DiscoveryReelStatus, { label: string; color: string }> = {
  draft: { label: 'مسودة', color: 'default' },
  pending_review: { label: 'بانتظار المراجعة', color: 'processing' },
  published: { label: 'منشور', color: 'success' },
  rejected: { label: 'مرفوض', color: 'error' },
  taken_down: { label: 'مسحوب', color: 'warning' },
};

const targetLabels: Record<DiscoveryReelTargetType, string> = {
  store: 'متجر',
  product: 'منتج',
  offer: 'عرض',
};

const filterOptions: { label: string; value: 'all' | DiscoveryReelStatus }[] = [
  { label: 'الكل', value: 'all' },
  { label: 'بانتظار المراجعة', value: 'pending_review' },
  { label: 'منشور', value: 'published' },
  { label: 'مسودة', value: 'draft' },
  { label: 'مرفوض', value: 'rejected' },
  { label: 'مسحوب', value: 'taken_down' },
];

function fileToBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const result = typeof reader.result === 'string' ? reader.result : '';
      const comma = result.indexOf(',');
      resolve(comma >= 0 ? result.slice(comma + 1) : result);
    };
    reader.onerror = () => reject(new Error('read_failed'));
    reader.readAsDataURL(file);
  });
}

function createUuid(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x40;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const h = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

export function ReelsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}) {
  const { handle: handleScopedError } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );
  const [filter, setFilter] = useState<'all' | DiscoveryReelStatus>('all');
  const [rows, setRows] = useState<ManagedDiscoveryReel[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [creating, setCreating] = useState(false);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

  const [storeId, setStoreId] = useState<number | null>(null);
  const [targetType, setTargetType] = useState<DiscoveryReelTargetType>('store');
  const [targetId, setTargetId] = useState<number | null>(null);
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [videoBase64, setVideoBase64] = useState('');
  const [coverBase64, setCoverBase64] = useState('');
  const [rightsReference, setRightsReference] = useState('');
  const [rightsConfirmed, setRightsConfirmed] = useState(false);
  const [sortOrder, setSortOrder] = useState<number>(100);
  const [publishNow, setPublishNow] = useState(true);

  const [rejectTarget, setRejectTarget] = useState<ManagedDiscoveryReel | null>(null);
  const [rejectNote, setRejectNote] = useState('');
  const [previewReel, setPreviewReel] = useState<ManagedDiscoveryReel | null>(null);

  const handleError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) {
            setNotice({ type: 'warning', text: 'لا تتوفر صلاحية إدارة ريلز الاكتشاف لهذا الحساب.' });
          }
          return;
        }
        if (err.status === 409) {
          setNotice({
            type: 'warning',
            text: 'تعارض في الإصدار أو أن الوجهة المرتبطة غير مؤهلة للنشر حاليًا.',
          });
          return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'تحقق من البيانات، صيغة ملف MP4، وتأكيد الحقوق.' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const loadReels = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.listOperatorReels(
        session,
        filter === 'all' ? undefined : filter,
        50,
      );
      setRows(list);
    } catch (err) {
      handleError(err, 'تعذّر تحميل ريلز الاكتشاف.');
    } finally {
      setLoading(false);
    }
  }, [client, filter, handleError, session]);

  useEffect(() => {
    void loadReels();
  }, [loadReels]);

  async function handleCreate() {
    if (!storeId || !targetId || !videoBase64 || !title.trim() || !rightsReference.trim() || !rightsConfirmed) {
      setNotice({ type: 'error', text: 'أكمل الحقول المطلوبة وأرفق فيديو MP4 وأكّد الحقوق.' });
      return;
    }
    setCreating(true);
    setNotice(null);
    try {
      await client.createOperatorReel(session, {
        requestId: createUuid(),
        storeId,
        targetType,
        targetId,
        title: title.trim(),
        ...(description.trim() ? { description: description.trim() } : {}),
        videoBase64,
        ...(coverBase64 ? { coverBase64 } : {}),
        rightsReference: rightsReference.trim(),
        rightsConfirmed: true,
        sortOrder,
        publish: publishNow,
      });
      setTitle('');
      setDescription('');
      setVideoBase64('');
      setCoverBase64('');
      setRightsReference('');
      setRightsConfirmed(false);
      await loadReels();
      setNotice({ type: 'success', text: 'تم إنشاء الريل بنجاح دون تغيير الأسعار أو المخزون.' });
    } catch (err) {
      if (!isDefiniteWriteRejection(err)) {
        await loadReels();
        setNotice({ type: 'warning', text: 'لم تتأكد نتيجة الحفظ. راجع القائمة قبل إعادة المحاولة.' });
      } else {
        handleError(err, 'تعذّر إنشاء الريل.');
      }
    } finally {
      setCreating(false);
    }
  }

  async function handleReview(
    reel: ManagedDiscoveryReel,
    action: 'publish' | 'reject' | 'take_down' | 'update_placement',
    note?: string,
    nextSortOrder?: number,
  ) {
    setBusyId(reel.id);
    setNotice(null);
    try {
      await client.reviewOperatorReel(session, reel.id, {
        expectedRevision: reel.revision,
        action,
        ...(note?.trim() ? { note: note.trim() } : {}),
        ...(nextSortOrder !== undefined ? { sortOrder: nextSortOrder } : {}),
      });
      setRejectTarget(null);
      setRejectNote('');
      await loadReels();
      setNotice({ type: 'success', text: `تم تحديث الريل #${reel.id}.` });
    } catch (err) {
      await loadReels();
      handleError(err, 'تعذّر تحديث حالة الريل.');
    } finally {
      setBusyId(null);
    }
  }

  const columns: ColumnsType<ManagedDiscoveryReel> = [
    {
      title: 'الريل',
      key: 'title',
      render: (_, r) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>#{r.id} · {r.title}</Typography.Text>
          <Typography.Text type="secondary">
            المصدر: {r.origin === 'operator' ? 'المنصة' : 'التاجر'} · ترتيب: {r.sortOrder}
          </Typography.Text>
        </Space>
      ),
    },
    {
      title: 'الوجهة',
      key: 'target',
      render: (_, r) => (
        <Space orientation="vertical" size={2}>
          <Typography.Text>{r.storeName || `متجر #${r.storeId}`}</Typography.Text>
          <Space size={4}>
            <Tag>{targetLabels[r.targetType]} #{r.targetId}</Tag>
            <Tag color={r.destinationEligible ? 'success' : 'error'}>
              {r.destinationEligible ? 'وجهة مؤهلة' : 'وجهة غير مؤهلة'}
            </Tag>
          </Space>
        </Space>
      ),
    },
    {
      title: 'الحالة',
      dataIndex: 'status',
      key: 'status',
      render: (status: DiscoveryReelStatus) => (
        <Tag color={statusMeta[status].color}>{statusMeta[status].label}</Tag>
      ),
    },
    {
      title: 'الإجراءات',
      key: 'actions',
      render: (_, r) => (
        <Space wrap>
          <Button size="small" onClick={() => setPreviewReel(r)}>
            معاينة
          </Button>
          {r.status !== 'published' ? (
            <Button
              size="small"
              type="primary"
              loading={busyId === r.id}
              disabled={busyId !== null}
              onClick={() => void handleReview(r, 'publish')}
            >
              نشر
            </Button>
          ) : (
            <Button
              size="small"
              danger
              loading={busyId === r.id}
              disabled={busyId !== null}
              onClick={() => void handleReview(r, 'take_down')}
            >
              سحب
            </Button>
          )}
          {r.status === 'pending_review' ? (
            <Button
              size="small"
              disabled={busyId !== null}
              onClick={() => {
                setRejectTarget(r);
                setRejectNote('');
              }}
            >
              رفض
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      <Card size="small" title="إنشاء ريل مركزي للمنصة">
        <Space orientation="vertical" size="small" style={{ width: '100%' }}>
          <Space wrap>
            <InputNumber placeholder="رقم المتجر" min={1} value={storeId} onChange={(v) => { setStoreId(v); if (targetType === 'store') setTargetId(v); }} />
            <Select<DiscoveryReelTargetType>
              style={{ width: 140 }}
              value={targetType}
              onChange={(v) => { setTargetType(v); if (v === 'store' && storeId) setTargetId(storeId); }}
              options={[
                { value: 'store', label: 'متجر' },
                { value: 'product', label: 'منتج' },
                { value: 'offer', label: 'عرض' },
              ]}
            />
            <InputNumber placeholder="رقم الوجهة" min={1} value={targetId} onChange={setTargetId} />
            <InputNumber placeholder="الترتيب" min={0} max={10000} value={sortOrder} onChange={(v) => setSortOrder(v ?? 100)} />
          </Space>
          <Input placeholder="عنوان الريل" maxLength={120} value={title} onChange={(e) => setTitle(e.target.value)} />
          <Input placeholder="وصف مختصر (اختياري)" maxLength={500} value={description} onChange={(e) => setDescription(e.target.value)} />
          <Input placeholder="مرجع حقوق الوسائط" maxLength={200} value={rightsReference} onChange={(e) => setRightsReference(e.target.value)} />
          <Space wrap>
            <label>
              فيديو MP4:{' '}
              <input
                type="file"
                accept="video/mp4"
                onChange={async (e) => {
                  const f = e.target.files?.[0];
                  if (f) setVideoBase64(await fileToBase64(f));
                }}
              />
            </label>
            <label>
              غلاف اختياري:{' '}
              <input
                type="file"
                accept="image/png,image/jpeg,image/webp"
                onChange={async (e) => {
                  const f = e.target.files?.[0];
                  if (f) setCoverBase64(await fileToBase64(f));
                }}
              />
            </label>
          </Space>
          <Space wrap>
            <Switch checked={rightsConfirmed} onChange={setRightsConfirmed} checkedChildren="الحقوق مؤكدة" unCheckedChildren="تأكيد الحقوق" />
            <Switch checked={publishNow} onChange={setPublishNow} checkedChildren="نشر فورًا" unCheckedChildren="حفظ كمسودة" />
            <Button type="primary" loading={creating} onClick={() => void handleCreate()}>
              حفظ الريل
            </Button>
          </Space>
        </Space>
      </Card>

      <Card
        size="small"
        title="قائمة ريلز الاكتشاف"
        extra={
          <Space wrap>
            {filterOptions.map((o) => (
              <Button key={o.value} size="small" type={filter === o.value ? 'primary' : 'default'} onClick={() => setFilter(o.value)}>
                {o.label}
              </Button>
            ))}
            <Button size="small" loading={loading} onClick={() => void loadReels()}>
              تحديث
            </Button>
          </Space>
        }
      >
        <Table<ManagedDiscoveryReel>
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          scroll={{ x: 'max-content' }}
          locale={{ emptyText: <Empty description="لا توجد ريلز مطابقة." /> }}
        />
      </Card>

      <Modal
        open={rejectTarget !== null}
        title={rejectTarget ? `رفض الريل #${rejectTarget.id}` : ''}
        okText="حفظ الرفض"
        cancelText="إلغاء"
        confirmLoading={busyId !== null}
        onOk={() => {
          if (rejectTarget) void handleReview(rejectTarget, 'reject', rejectNote);
        }}
        onCancel={() => setRejectTarget(null)}
      >
        <Input.TextArea
          rows={3}
          maxLength={500}
          placeholder="اذكر سبب الرفض بوضوح للتاجر"
          value={rejectNote}
          onChange={(e) => setRejectNote(e.target.value)}
        />
      </Modal>

      <Modal
        open={previewReel !== null}
        title={previewReel ? `معاينة خاصة: ${previewReel.title}` : ''}
        footer={null}
        onCancel={() => setPreviewReel(null)}
      >
        {previewReel ? (
          <video
            src={client.operatorReelVideoUrl(previewReel.id, previewReel.videoSha256)}
            controls
            playsInline
            style={{ width: '100%', maxHeight: 420, borderRadius: 8 }}
          >
            <track kind="captions" />
          </video>
        ) : null}
      </Modal>
    </Space>
  );
}
