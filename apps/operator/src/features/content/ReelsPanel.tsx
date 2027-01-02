import { useCallback, useEffect, useRef, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Empty,
  Input,
  InputNumber,
  Modal,
  Popconfirm,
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
import { ServiceFilterControl } from '../../ui/service-filter';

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
  reservation_offer: 'عرض حجز',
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

type CreationCheckpoint = { requestId: string; fingerprint: string };

function readCreationCheckpoint(key: string): CreationCheckpoint | null {
  const raw = localStorage.getItem(key);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (!value || typeof value !== 'object' || !('requestId' in value) || !('fingerprint' in value) ||
    typeof value.requestId !== 'string' || !/^[0-9a-f-]{36}$/.test(value.requestId) ||
    typeof value.fingerprint !== 'string' || !/^[0-9a-f]{64}$/.test(value.fingerprint)) {
    throw new Error('Invalid creation checkpoint');
  }
  return { requestId: value.requestId, fingerprint: value.fingerprint };
}

async function creationFingerprint(value: unknown): Promise<string> {
  const data = new TextEncoder().encode(JSON.stringify(value));
  const digest = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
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
  const { handle: handleScopedError, capture } = useOperatorScopedAccess(
    client,
    session,
    onUnauthorized,
    onForbidden,
  );
  const [filter, setFilter] = useState<'all' | DiscoveryReelStatus>('all');
  const [service, setService] = useState<'all' | 'shopping' | 'reservations'>('all');
  const [rows, setRows] = useState<ManagedDiscoveryReel[]>([]);
  const [loading, setLoading] = useState(false);
  const [hasMore, setHasMore] = useState(false);
  const reelRead = useRef(0);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [creating, setCreating] = useState(false);
  const [pendingCreation, setPendingCreation] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

  const [storeId, setStoreId] = useState<number | null>(null);
  const [targetType, setTargetType] = useState<DiscoveryReelTargetType>('store');
  const [targetId, setTargetId] = useState<number | null>(null);
  const [reservationTarget, setReservationTarget] = useState<{ storeId: number; offerId: number; title: string; storeName: string } | null>(null);
  const [resolvingReservationTarget, setResolvingReservationTarget] = useState(false);
  const [reservationTargetError, setReservationTargetError] = useState('');
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [videoBase64, setVideoBase64] = useState('');
  const [coverBase64, setCoverBase64] = useState('');
  const [readingVideo, setReadingVideo] = useState(false);
  const [readingCover, setReadingCover] = useState(false);
  const videoRead = useRef(0);
  const coverRead = useRef(0);
  const [fileRevision, setFileRevision] = useState(0);
  const [rightsReference, setRightsReference] = useState('');
  const [rightsConfirmed, setRightsConfirmed] = useState(false);
  const [sortOrder, setSortOrder] = useState<number>(100);
  const [publishNow, setPublishNow] = useState(true);

  const [rejectTarget, setRejectTarget] = useState<ManagedDiscoveryReel | null>(null);
  const [rejectNote, setRejectNote] = useState('');
  const [previewReel, setPreviewReel] = useState<ManagedDiscoveryReel | null>(null);
  const scope = client.context(session);
  const creationKey = typeof scope === 'string' && /^[a-f0-9]{64}$/.test(scope)
    ? `bthwani.discovery.reel.create.${scope}` : null;

  useEffect(() => {
    if (!capture()()) return;
    setCreating(false);
    setPendingCreation(null);
    if (!creationKey) return;
    try {
      setPendingCreation(readCreationCheckpoint(creationKey)?.requestId ?? null);
    } catch {
      setNotice({ type: 'error', text: 'تعذر قراءة بيانات إنشاء الريل المعلق.' });
    }
  }, [creationKey, capture]);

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
    const read = ++reelRead.current;
    setLoading(true);
    setHasMore(false);
    try {
      const list = await client.listOperatorReels(
        session,
        filter === 'all' ? undefined : filter,
        50,
        undefined,
        service === 'all' ? undefined : service,
      );
      if (read !== reelRead.current) return;
      setRows(list);
      setHasMore(list.length === 50);
    } catch (err) {
      if (read === reelRead.current) {
        setRows([]);
        handleError(err, 'تعذّر تحميل ريلز الاكتشاف.');
      }
    } finally {
      if (read === reelRead.current) setLoading(false);
    }
  }, [client, filter, service, handleError, session]);

  useEffect(() => {
    void loadReels();
    return () => { reelRead.current++; };
  }, [loadReels]);

  async function loadMore() {
    const before = rows.at(-1)?.id;
    if (!before || loading) return;
    const read = ++reelRead.current;
    setLoading(true);
    try {
      const list = await client.listOperatorReels(session, filter === 'all' ? undefined : filter, 50, before, service === 'all' ? undefined : service);
      if (read !== reelRead.current) return;
      setRows(previous => [...previous, ...list]);
      setHasMore(list.length === 50);
    } catch (err) {
      if (read === reelRead.current) handleError(err, 'تعذّر تحميل المزيد من الريلز.');
    } finally {
      if (read === reelRead.current) setLoading(false);
    }
  }

  async function readFile(file: File | undefined, kind: 'video' | 'cover') {
    const version = kind === 'video' ? videoRead : coverRead;
    const read = ++version.current;
    const setData = kind === 'video' ? setVideoBase64 : setCoverBase64;
    const setReading = kind === 'video' ? setReadingVideo : setReadingCover;
    setData('');
    if (file && file.size > (kind === 'video' ? 5 * 1024 * 1024 : 1500000)) {
      setReading(false);
      setNotice({ type: 'error', text: kind === 'video' ? 'حجم الفيديو يتجاوز الحد المسموح (5 ميبيبايت).' : 'حجم الغلاف يتجاوز الحد المسموح.' });
      return;
    }
    setReading(Boolean(file));
    if (!file) return;
    try {
      const data = await fileToBase64(file);
      if (read === version.current) setData(data);
    } catch {
      if (read === version.current) setNotice({ type: 'error', text: 'تعذّر قراءة الملف المحدد.' });
    } finally {
      if (read === version.current) setReading(false);
    }
  }

  async function handleCreate() {
    const current = capture();
    const reservationTargetReady = targetType !== 'reservation_offer' ||
      reservationTarget?.storeId === storeId && reservationTarget.offerId === targetId;
    if (readingVideo || readingCover || !storeId || !targetId || !videoBase64 || !title.trim() || !rightsReference.trim() || !rightsConfirmed || !reservationTargetReady) {
      setNotice({ type: 'error', text: 'أكمل الحقول المطلوبة وأرفق فيديو MP4 وأكّد الحقوق.' });
      return;
    }
    setCreating(true);
    setNotice(null);
    let checkpoint: CreationCheckpoint | null = null;
    const content = {
      storeId, targetType, targetId, title: title.trim(),
      ...(description.trim() ? { description: description.trim() } : {}),
      videoBase64, ...(coverBase64 ? { coverBase64 } : {}),
      rightsReference: rightsReference.trim(), rightsConfirmed: true as const, sortOrder, publish: publishNow,
    };
    try {
      if (!creationKey || !navigator.locks) throw new Error('Checkpoint unavailable');
      const fingerprint = await creationFingerprint(content);
      if (!current()) return;
      checkpoint = await navigator.locks.request(creationKey, () => {
        const saved = readCreationCheckpoint(creationKey);
        if (saved) return saved;
        const next = { requestId: createUuid(), fingerprint };
        localStorage.setItem(creationKey, JSON.stringify(next));
        return next;
      });
      if (!current()) return;
      setPendingCreation(checkpoint.requestId);
      if (checkpoint.fingerprint !== fingerprint) {
        setNotice({ type: 'warning', text: 'توجد محاولة إنشاء معلقة ببيانات مختلفة. راجع نتيجتها قبل إنشاء ريل جديد.' });
        return;
      }
      await client.createOperatorReel(session, {
        ...content, requestId: checkpoint.requestId,
      });
      await navigator.locks.request(creationKey, () => {
        if (readCreationCheckpoint(creationKey)?.requestId === checkpoint?.requestId) localStorage.removeItem(creationKey);
      });
      if (!current()) return;
      setPendingCreation(null);
      setTitle('');
      setDescription('');
      videoRead.current++;
      coverRead.current++;
      setReadingVideo(false);
      setReadingCover(false);
      setVideoBase64('');
      setCoverBase64('');
      setFileRevision(value => value + 1);
      setRightsReference('');
      setRightsConfirmed(false);
      await loadReels();
      setNotice({ type: 'success', text: 'تم إنشاء الريل بنجاح دون تغيير الأسعار أو المخزون.' });
    } catch (err) {
      if (!current()) return;
      if (checkpoint && creationKey && navigator.locks && err instanceof ServiceError &&
        [400, 404, 409].includes(err.status)) {
        const rejectedId = checkpoint.requestId;
        try {
          await navigator.locks.request(creationKey, () => {
            if (readCreationCheckpoint(creationKey)?.requestId === rejectedId) localStorage.removeItem(creationKey);
          });
          setPendingCreation(null);
        } catch {
          setNotice({ type: 'warning', text: 'تعذر تحديث بيانات استعادة محاولة الإنشاء.' });
        }
      }
      if (!isDefiniteWriteRejection(err)) {
        await loadReels();
        setNotice({ type: 'warning', text: 'لم تتأكد نتيجة الحفظ. راجع القائمة قبل إعادة المحاولة.' });
      } else {
        handleError(err, 'تعذّر إنشاء الريل.');
      }
    } finally {
      if (current()) setCreating(false);
    }
  }

  async function resolveReservationTarget() {
    if (!storeId || !targetId) {
      setReservationTarget(null);
      setReservationTargetError('أدخل رقم المتجر ورقم عرض الحجز أولًا.');
      return;
    }
    setResolvingReservationTarget(true);
    setReservationTarget(null);
    setReservationTargetError('');
    try {
      const offer = await client.publicReservationOffer(targetId);
      if (offer.storeId !== storeId) {
        setReservationTargetError('العرض تابع لمتجر آخر. تحقق من المتجر والعرض المحددين.');
        return;
      }
      setReservationTarget({ storeId, offerId: offer.id, title: offer.title, storeName: offer.storeName });
    } catch (err) {
      setReservationTargetError(err instanceof ServiceError && err.status === 404
        ? 'عرض الحجز غير متاح حاليًا.'
        : 'تعذر التحقق من عرض الحجز. أعد المحاولة.');
    } finally {
      setResolvingReservationTarget(false);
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
            <Tag>{targetLabels[r.targetType]} {r.targetType === 'reservation_offer'
              ? (r.reservationOfferTitle || `#${r.targetId}`)
              : `#${r.targetId}`}</Tag>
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
          {pendingCreation ? <Alert type="warning" showIcon
            title={`محاولة إنشاء معلقة: ${pendingCreation}`}
            description={<Space wrap>
              <Typography.Text>أعد اختيار الملفات والبيانات نفسها للتحقق من المحاولة، أو راجع القائمة قبل إغلاقها.</Typography.Text>
              <Popconfirm title="هل تحققت من نتيجة المحاولة في القائمة؟" okText="إغلاق المحاولة" cancelText="إلغاء"
                onConfirm={() => {
                  if (!creationKey || !navigator.locks || creating) return;
                  void navigator.locks.request(creationKey, () => {
                    if (readCreationCheckpoint(creationKey)?.requestId === pendingCreation) localStorage.removeItem(creationKey);
                    setPendingCreation(null);
                  }).catch(() => setNotice({ type: 'error', text: 'تعذر إغلاق المحاولة المعلقة.' }));
                }}>
                <Button size="small" disabled={creating}>إغلاق المحاولة بعد المراجعة</Button>
              </Popconfirm>
            </Space>} /> : null}
          <Space wrap>
            <InputNumber aria-label="رقم المتجر" placeholder="رقم المتجر" min={1} value={storeId} onChange={(v) => { setStoreId(v); if (targetType === 'store') setTargetId(v); setReservationTarget(null); setReservationTargetError(''); }} />
            <Select<DiscoveryReelTargetType>
              aria-label="نوع الوجهة"
              style={{ width: 140 }}
              value={targetType}
              onChange={(v) => { setTargetType(v); if (v === 'store' && storeId) setTargetId(storeId); setReservationTarget(null); setReservationTargetError(''); }}
              options={[
                { value: 'store', label: 'متجر' },
                { value: 'product', label: 'منتج' },
                { value: 'offer', label: 'عرض' },
                { value: 'reservation_offer', label: 'عرض حجز' },
              ]}
            />
            <InputNumber aria-label={targetType === 'reservation_offer' ? 'رقم عرض الحجز' : 'رقم الوجهة'} placeholder={targetType === 'reservation_offer' ? 'رقم عرض الحجز' : 'رقم الوجهة'} min={1} value={targetId} onChange={(v) => { setTargetId(v); setReservationTarget(null); setReservationTargetError(''); }} />
            <InputNumber aria-label="الترتيب" placeholder="الترتيب" min={0} max={10000} value={sortOrder} onChange={(v) => setSortOrder(v ?? 100)} />
          </Space>
          {targetType === 'reservation_offer' ? <Space orientation="vertical" size={4}>
            <Button loading={resolvingReservationTarget} onClick={() => void resolveReservationTarget()}>تحقق من عرض الحجز والمتجر</Button>
            {reservationTarget ? <Typography.Text role="status">{reservationTarget.title} · {reservationTarget.storeName} · متجر #{reservationTarget.storeId}</Typography.Text> : null}
            {reservationTargetError ? <Typography.Text role="alert" type="danger">{reservationTargetError}</Typography.Text> : null}
          </Space> : null}
          <Input aria-label="عنوان الريل" placeholder="عنوان الريل" maxLength={120} value={title} onChange={(e) => setTitle(e.target.value)} />
          <Input aria-label="وصف مختصر" placeholder="وصف مختصر (اختياري)" maxLength={500} value={description} onChange={(e) => setDescription(e.target.value)} />
          <Input aria-label="مرجع حقوق الوسائط" placeholder="مرجع حقوق الوسائط" maxLength={200} value={rightsReference} onChange={(e) => setRightsReference(e.target.value)} />
          <Space wrap>
            <label>
              فيديو MP4:{' '}
              <input
                key={fileRevision}
                type="file"
                accept="video/mp4"
                onChange={e => void readFile(e.target.files?.[0], 'video')}
              />
            </label>
            <label>
              غلاف اختياري:{' '}
              <input
                key={fileRevision}
                type="file"
                accept="image/png,image/jpeg,image/webp"
                onChange={e => void readFile(e.target.files?.[0], 'cover')}
              />
            </label>
          </Space>
          <Space wrap>
            <Switch aria-label="تأكيد الحقوق" checked={rightsConfirmed} onChange={setRightsConfirmed} checkedChildren="الحقوق مؤكدة" unCheckedChildren="تأكيد الحقوق" />
            <Switch aria-label="النشر الفوري" checked={publishNow} onChange={setPublishNow} checkedChildren="نشر فورًا" unCheckedChildren="حفظ كمسودة" />
            <Button type="primary" loading={creating || readingVideo || readingCover} disabled={readingVideo || readingCover || resolvingReservationTarget || targetType === 'reservation_offer' && (reservationTarget?.storeId !== storeId || reservationTarget.offerId !== targetId)} onClick={() => void handleCreate()}>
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
        <ServiceFilterControl value={service} services={['shopping','reservations']} onChange={value=>{
          if(value==='all'||value==='shopping'||value==='reservations')setService(value);
        }}/>
        <Table<ManagedDiscoveryReel>
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          scroll={{ x: 'max-content' }}
          locale={{ emptyText: <Empty description="لا توجد ريلز مطابقة." /> }}
        />
        {hasMore ? <Button loading={loading} onClick={() => void loadMore()}>تحميل المزيد</Button> : null}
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
