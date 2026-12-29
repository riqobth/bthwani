import { useState } from 'react';
import { Alert, Button, Input, Modal, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  ServiceError,
  type Session,
  type StoreSubmission,
  type productClient,
  validDraftText,
} from '@bthwani/api-client';
import { OperatorIcon } from '../../ui/OperatorIcon';
import {parseIntegerInput} from '@bthwani/api-client';
import { matchesSearch } from '@bthwani/ui/shared/search-text';
import {StoreAppearanceEditor} from './StoreAppearanceEditor';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface StoreReviewQueueProps {
  client: OperatorClient;
  session: Session;
  submissions: StoreSubmission[];
  loading: boolean;
  failed: boolean;
  initialStoreId?: number;
  onClearStoreFilter?: () => void;
  onReload: () => Promise<void>;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function StoreReviewQueue({
  client,
  session,
  submissions,
  loading,
  failed,
  initialStoreId,
  onClearStoreFilter,
  onReload,
  onUnauthorized,
  onForbidden,
}: StoreReviewQueueProps) {
  const { handle: handleScopedError, capture } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [query, setQuery] = useState('');
  const [notice, setNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [appearanceTarget,setAppearanceTarget]=useState<number|null>(null);
  const [returnTarget, setReturnTarget] = useState<StoreSubmission | null>(null);
  const [note, setNote] = useState('');
  const [noteError, setNoteError] = useState<string | null>(null);

  async function submitDecision(
    store: StoreSubmission,
    decision: 'publish' | 'return_to_draft',
    reviewNote: string,
  ): Promise<boolean> {
    const current = capture();
    setBusyId(store.id);
    setNotice(null);
    try {
      await client.decideStoreSubmission(session, store.id, {
        decision,
        revision: store.revision,
        note: reviewNote,
      });
      if (!current()) return false;
      await onReload();
      if (!current()) return false;
      setNotice({
        type: 'success',
        text:
          decision === 'publish'
            ? `تم اعتماد ونشر المتجر رقم ${store.id}.`
            : `تمت إعادة المتجر رقم ${store.id} إلى المسودة.`,
      });
      return true;
    } catch (err) {
      if (!current()) return false;
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
        if (err.status === 403) setNotice({ type: 'error', text: 'لا تتوفر صلاحية مراجعة طلبات المتاجر لهذا الحساب.' });
        return false;
      }
      if (err instanceof ServiceError) {
        if (err.status === 409) {
          await onReload();
          setNotice({ type: 'error', text: 'تغيّرت حالة المتجر. تم تحديث القائمة.' });
          return false;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'تعذر إرسال القرار. تحقق من الحقول المدخلة.' });
          return false;
        }
      }
      if (decision === 'publish') {
        try {
          const rows = await client.operatorPublishedStores(session);
          if (!current()) return false;
          const published = rows.find(row => row.id === store.id && BigInt(row.revision) === BigInt(store.revision) + 1n &&
            row.latitude === store.latitude && row.longitude === store.longitude && row.publishLocation === store.publishLocation);
          if (published) {
            await onReload();
            if (current()) setNotice({ type: 'success', text: `تم التحقق من نشر المتجر رقم ${store.id}.` });
            return current();
          }
        } catch { /* The outcome remains unconfirmed until a successful read. */ }
      }
      if (!current()) return false;
      await onReload();
      if (current()) setNotice({ type: 'error', text: 'لم تتأكد نتيجة القرار. راجع القائمة المحدثة قبل المحاولة.' });
      return false;
    } finally {
      if (current()) setBusyId(null);
    }
  }

  function openReturnModal(store: StoreSubmission) {
    setReturnTarget(store);
    setNote('');
    setNoteError(null);
  }

  async function handleConfirmReturn() {
    if (!returnTarget) return;
    const trimmed = note.trim();
    if (!trimmed) {
      setNoteError('ملاحظة المراجعة مطلوبة عند الإعادة للمسودة.');
      return;
    }
    if (Array.from(trimmed).length > 240 || !validDraftText(trimmed)) {
      setNoteError('ملاحظة المراجعة يجب ألا تتجاوز 240 حرفًا بدون رموز غير صالحة.');
      return;
    }
    setNoteError(null);
    const ok = await submitDecision(returnTarget, 'return_to_draft', trimmed);
    if (ok) {
      setReturnTarget(null);
      setNote('');
    }
  }

  const columns: ColumnsType<StoreSubmission> = [
    {
      title: 'رقم المتجر',
      dataIndex: 'id',
      key: 'id',
      width: 110,
    },
    {
      title: 'الاسم',
      dataIndex: 'name',
      key: 'name',
    },
    {
      title: 'المدينة',
      dataIndex: 'city',
      key: 'city',
    },
    {
      title: 'النشاط',
      dataIndex: 'activity',
      key: 'activity',
    },
    {
      title: 'العنوان',
      dataIndex: 'address',
      key: 'address',
    },
    {
      title: 'نقطة الموقع',
      key: 'location',
      render: (_, row) => row.latitude === null || row.longitude === null ? 'لم تُحدد' : (
        <Space orientation="vertical" size="small">
          <Typography.Text>{row.latitude}, {row.longitude}</Typography.Text>
          <Typography.Text type="secondary">{row.publishLocation ? 'مسموح بنشرها عند الاعتماد' : 'خاصة'}</Typography.Text>
        </Space>
      ),
    },
    {
      title: 'المراجعة',
      dataIndex: 'revision',
      key: 'revision',
      width: 110,
      render: (rev: string) => <Tag color="processing">#{rev}</Tag>,
    },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => (
        <Space wrap>
          <Button
            type="primary"
            size="small"
            loading={busyId === record.id}
            disabled={busyId !== null && busyId !== record.id}
            onClick={() => void submitDecision(record, 'publish', '')}
          >
            اعتماد ونشر
          </Button>
          <Button size="small" disabled={busyId!==null} onClick={()=>setAppearanceTarget(record.id)}>
            مراجعة المظهر
          </Button>
          <Button
            size="small"
            danger
            disabled={busyId !== null}
            onClick={() => openReturnModal(record)}
          >
            إعادة للمسودة
          </Button>
        </Space>
      ),
    },
  ];

  const trimmedQuery = query.trim();
  const appearanceId=trimmedQuery?parseIntegerInput(trimmedQuery,1,Number.MAX_SAFE_INTEGER):initialStoreId??null;
  const visibleSubmissions = trimmedQuery
    ? submissions.filter((s) => matchesSearch(trimmedQuery, [s.id, s.name, s.city, s.activity, s.address]))
    : initialStoreId !== undefined
      ? submissions.filter((s) => s.id === initialStoreId)
      : submissions;

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      {initialStoreId !== undefined && !trimmedQuery ? (
        <Alert
          type="info"
          showIcon
          title={`تصفية على طلب المتجر رقم #${initialStoreId}`}
          action={
            onClearStoreFilter ? (
              <Button size="small" onClick={onClearStoreFilter}>
                عرض جميع الطلبات
              </Button>
            ) : undefined
          }
        />
      ) : null}
      <div className="operator-overview-toolbar" style={{ marginBottom: 0 }}>
        <Input
          prefix={<OperatorIcon name="search" size={17} />}
          allowClear
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="ابحث باسم المتجر أو المدينة أو الرقم"
          aria-label="البحث في قائمة مراجعة المتاجر"
          style={{ width: 'min(360px, 100%)' }}
        />
        <Button
          icon={<OperatorIcon name="refresh" size={17} />}
          loading={loading}
          disabled={busyId !== null}
          onClick={() => void onReload()}
        >
          تحديث القائمة
        </Button>
      </div>
      {appearanceId!==null?<Button onClick={()=>setAppearanceTarget(appearanceId)}>
        مراجعة مظهر المتجر #{appearanceId}
      </Button>:null}
      {failed?<Alert type="warning" showIcon title="تعذر تحميل طلبات مراجعة المتاجر."
        action={<Button onClick={()=>void onReload()}>إعادة المحاولة</Button>}/>:<Table<StoreSubmission>
        rowKey="id"
        columns={columns}
        dataSource={visibleSubmissions}
        loading={loading}
        pagination={false}
        scroll={{ x: 'max-content' }}
        locale={{
          emptyText: (
            <Typography.Text type="secondary">
              {trimmedQuery ? 'لا توجد متاجر مطابقة للبحث.' : 'لا توجد طلبات مراجعة متاجر حاليًا.'}
            </Typography.Text>
          ),
        }}
      />}
      <Modal open={appearanceTarget!==null} title="مراجعة مظهر المتجر" footer={null}
        onCancel={()=>setAppearanceTarget(null)} destroyOnHidden width={720}>
        {appearanceTarget?<StoreAppearanceEditor key={appearanceTarget} id={appearanceTarget} name={submissions.find(s=>s.id===appearanceTarget)?.name??`متجر رقم ${appearanceTarget}`}
          client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
      </Modal>
      <Modal
        open={returnTarget !== null}
        title={returnTarget ? `إعادة المتجر رقم ${returnTarget.id} للمسودة` : 'إعادة للمسودة'}
        onCancel={() => {
          if (busyId === null) {
            setReturnTarget(null);
            setNote('');
            setNoteError(null);
          }
        }}
        footer={[
          <Button
            key="cancel"
            disabled={busyId !== null}
            onClick={() => {
              setReturnTarget(null);
              setNote('');
              setNoteError(null);
            }}
          >
            إلغاء
          </Button>,
          <Button
            key="confirm"
            type="primary"
            danger
            loading={returnTarget !== null && busyId === returnTarget.id}
            onClick={() => void handleConfirmReturn()}
          >
            تأكيد الإعادة
          </Button>,
        ]}
      >
        <Space orientation="vertical" size="small" style={{ width: '100%' }}>
          <label htmlFor="review-note-input">ملاحظة المراجعة</label>
          <Input.TextArea
            id="review-note-input"
            rows={3}
            maxLength={240}
            value={note}
            onChange={(e) => {
              setNote(e.target.value);
              if (noteError) setNoteError(null);
            }}
            placeholder="اذكر سبب إعادة المتجر للتعديل..."
          />
          {noteError ? <Alert type="error" showIcon title={noteError} /> : null}
        </Space>
      </Modal>
    </Space>
  );
}
