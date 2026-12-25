import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  ServiceError,
  type BannerStatus,
  type BannerTone,
  type MerchandisingBanner,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { Alert, Button, Card, Form, Input, InputNumber, Modal, Segmented, Select, Space, Table, Tag, Typography } from 'antd';
import {BannerImageEditor} from './BannerImageEditor';
import type { ColumnsType } from 'antd/es/table';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type Client = ReturnType<typeof productClient>;

const statusMeta: Record<BannerStatus, { label: string; color: string }> = {
  draft: { label: 'مسودة', color: 'default' },
  published: { label: 'منشورة', color: 'success' },
  archived: { label: 'مؤرشفة', color: 'warning' },
};

const toneMeta: Record<BannerTone, string> = {
  accent: 'أساسي (أخضر)',
  highlight: 'مميز (ذهبي)',
  success: 'إيجابي',
  info: 'معلوماتي',
};

const routeOptions = [
  { value: 'none', label: 'بدون رابط' },
  { value: 'browse', label: 'تصفح المتاجر' },
  { value: 'parcels', label: 'توصيل الطرود' },
  { value: 'rides', label: 'نقل الركاب' },
  { value: 'store', label: 'متجر محدد' },
];

type BannerFormValues = {
  title: string;
  subtitle?: string;
  ctaLabel?: string;
  routeKind: string;
  storeId?: number;
  tone: BannerTone;
  status: BannerStatus;
  sortOrder: number;
};

function parseRoute(targetRoute: string): { routeKind: string; storeId?: number } {
  if (targetRoute.startsWith('store:')) {
    const id = Number(targetRoute.slice(6));
    if (Number.isSafeInteger(id) && id > 0) {
      return { routeKind: 'store', storeId: id };
    }
  }
  return { routeKind: routeOptions.some(o => o.value === targetRoute) ? targetRoute : 'none' };
}

function buildRoute(routeKind: string, storeId?: number): string {
  if (routeKind === 'store' && storeId && Number.isSafeInteger(storeId) && storeId > 0) {
    return `store:${storeId}`;
  }
  return routeKind;
}

function formatRouteLabel(route: string): string {
  if (route.startsWith('store:')) {
    return `متجر #${route.slice(6)}`;
  }
  return routeOptions.find(o => o.value === route)?.label ?? route;
}

function sortBanners(items: MerchandisingBanner[]): MerchandisingBanner[] {
  return [...items].sort((a, b) => a.sortOrder - b.sortOrder || b.id - a.id);
}

type Props = {
  client: Client;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function BannersPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [createForm] = Form.useForm<BannerFormValues>();
  const [editForm] = Form.useForm<BannerFormValues>();
  const createRouteKind = Form.useWatch('routeKind', createForm);
  const editRouteKind = Form.useWatch('routeKind', editForm);
  const [rows, setRows] = useState<MerchandisingBanner[]>([]);
  const [filterStatus, setFilterStatus] = useState<'all' | BannerStatus>('all');
  const [imageBanner,setImageBanner]=useState<MerchandisingBanner|null>(null);
  const [scheduling,setScheduling]=useState<MerchandisingBanner|null>(null);
  const [windowStart,setWindowStart]=useState('');
  const [windowEnd,setWindowEnd]=useState('');
  const [editing, setEditing] = useState<MerchandisingBanner | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      setRows(sortBanners(await client.operatorBanners(session)));
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        setRows([]);
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية عرض لافتات الواجهة لهذا الحساب.');
        return;
      }
      setError('تعذّر تحميل لافتات الواجهة.');
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  const counts = useMemo(() => {
    const result = { all: rows.length, published: 0, draft: 0, archived: 0 };
    for (const row of rows) result[row.status] += 1;
    return result;
  }, [rows]);

  const visibleRows = useMemo(
    () => (filterStatus === 'all' ? rows : rows.filter(r => r.status === filterStatus)),
    [rows, filterStatus],
  );

  function openEdit(banner: MerchandisingBanner) {
    const { routeKind, storeId } = parseRoute(banner.targetRoute);
    editForm.setFieldsValue({
      title: banner.title,
      subtitle: banner.subtitle,
      ctaLabel: banner.ctaLabel,
      routeKind,
      storeId,
      tone: banner.tone,
      status: banner.status,
      sortOrder: banner.sortOrder,
    });
    setEditing(banner);
    setError('');
    setNotice('');
  }

  async function onCreate(values: BannerFormValues) {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const created = await client.createOperatorBanner(session, {
        title: values.title.trim(),
        subtitle: (values.subtitle ?? '').trim(),
        ctaLabel: (values.ctaLabel ?? '').trim(),
        targetRoute: buildRoute(values.routeKind, values.storeId),
        tone: values.tone,
        status: values.status,
        sortOrder: values.sortOrder,
      });
      setRows(prev => sortBanners([created, ...prev]));
      createForm.resetFields();
      setNotice(`تم إنشاء اللافتة #${created.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية إنشاء اللافتات لهذا الحساب.');
        return;
      }
      setError('تحقق من بيانات اللافتة ثم أعد المحاولة.');
    } finally {
      setSaving(false);
    }
  }

  function openSchedule(banner:MerchandisingBanner){
    const input=(value:string|null|undefined)=>value?new Date(value).toISOString().slice(0,19):'';
    setWindowStart(input(banner.startsAt));
    setWindowEnd(input(banner.endsAt));
    setScheduling(banner);
    setError('');setNotice('');
  }

  async function saveSchedule(){
    if(!scheduling||saving)return;
    const instant=(value:string,original:string|null|undefined)=>{
      if(!value)return null;
      if(original&&new Date(original).toISOString().slice(0,19)===value)return original;
      return new Date(`${value}Z`).toISOString();
    };
    let startsAt:string|null,endsAt:string|null;
    try{
      startsAt=instant(windowStart,scheduling.startsAt);
      endsAt=instant(windowEnd,scheduling.endsAt);
      if(startsAt&&endsAt&&Date.parse(startsAt)>=Date.parse(endsAt))throw new Error('window');
    }catch{setError('يجب أن تكون نهاية الفترة بعد بدايتها.');return;}
    setSaving(true);setError('');setNotice('');
    try{
      const updated=await client.scheduleOperatorBanner(session,scheduling.id,{revision:scheduling.revision,startsAt,endsAt});
      setRows(prev=>sortBanners(prev.map(row=>row.id===updated.id?updated:row)));
      setScheduling(null);setNotice('تم حفظ فترة نشر اللافتة.');
    }catch(e){
      setScheduling(null);
      if(e instanceof ServiceError&&(e.status===401||e.status===403)){
        handleScopedError(e);
        if(e.status===403)setError('لا تتوفر صلاحية جدولة اللافتات لهذا الحساب.');
        return;
      }
      setRows([]);await load();
      setError(e instanceof ServiceError&&e.status===409?'تغيّرت اللافتة. راجع القائمة قبل المحاولة.':'تعذّر تأكيد الحفظ. راجع القائمة بعد تحديثها.');
    }finally{setSaving(false);}
  }

  async function moveBanner(banner:MerchandisingBanner,direction:'up'|'down'){
    if(saving)return;
    const index=rows.findIndex(row=>row.id===banner.id);
    const neighbor=rows[index+(direction==='up'?-1:1)];
    if(index<0||!neighbor)return;
    setSaving(true);setError('');setNotice('');
    try{
      const updated=await client.moveOperatorBanner(session,banner.id,{
        revision:banner.revision,neighborId:neighbor.id,neighborRevision:neighbor.revision,direction,
      });
      setRows(sortBanners(updated));
      setNotice(`تم تغيير ترتيب اللافتة #${banner.id}.`);
    }catch(error){
      if(error instanceof ServiceError&&(error.status===401||error.status===403)){
        handleScopedError(error);
        if(error.status===403)setError('لا تتوفر صلاحية ترتيب اللافتات لهذا الحساب.');
        return;
      }
      setRows([]);
      await load();
      setError(error instanceof ServiceError&&error.status===409
        ?'تغيّر ترتيب اللافتات. أُعيد تحميل القائمة، راجعها قبل المحاولة.'
        :'تعذر تأكيد الترتيب. راجع القائمة بعد إعادة تحميلها.');
    }finally{setSaving(false);}
  }

  async function applyUpdate(
    banner: MerchandisingBanner,
    patch: Partial<{
      title: string;
      subtitle: string;
      ctaLabel: string;
      targetRoute: string;
      tone: BannerTone;
      status: BannerStatus;
      sortOrder: number;
    }>,
    successMessage: string,
  ): Promise<boolean> {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.updateOperatorBanner(session, banner.id, {
        revision: banner.revision,
        title: patch.title ?? banner.title,
        subtitle: patch.subtitle ?? banner.subtitle,
        ctaLabel: patch.ctaLabel ?? banner.ctaLabel,
        targetRoute: patch.targetRoute ?? banner.targetRoute,
        tone: patch.tone ?? banner.tone,
        status: patch.status ?? banner.status,
        sortOrder: patch.sortOrder ?? banner.sortOrder,
      });
      setRows(prev => sortBanners(prev.map(item => (item.id === updated.id ? updated : item))));
      setNotice(successMessage.replace('{id}', String(updated.id)).replace('{status}', statusMeta[updated.status].label));
      return true;
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية تعديل اللافتات لهذا الحساب.');
        return false;
      }
      if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت اللافتة من جلسة أخرى. أعيد تحميل القائمة.');
        void load();
        return false;
      }
      setError('تعذّر تحديث اللافتة.');
      return false;
    } finally {
      setSaving(false);
    }
  }

  async function onEditSubmit(values: BannerFormValues) {
    if (!editing) return;
    const ok = await applyUpdate(
      editing,
      {
        title: values.title.trim(),
        subtitle: (values.subtitle ?? '').trim(),
        ctaLabel: (values.ctaLabel ?? '').trim(),
        targetRoute: buildRoute(values.routeKind, values.storeId),
        tone: values.tone,
        status: values.status,
        sortOrder: values.sortOrder,
      },
      'تم حفظ تعديلات اللافتة #{id}.',
    );
    if (ok) {
      setEditing(null);
    }
  }

  const columns: ColumnsType<MerchandisingBanner> = [
    {
      title: 'اللافتة',
      dataIndex: 'title',
      render: (title: string, record) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{title}</Typography.Text>
          {record.subtitle ? <Typography.Text type="secondary">{record.subtitle}</Typography.Text> : null}
          {record.ctaLabel ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>
              الزر: {record.ctaLabel}
            </Typography.Text>
          ) : null}
        </Space>
      ),
    },
    {
      title: 'الوجهة',
      dataIndex: 'targetRoute',
      render: (route: string) => <Tag>{formatRouteLabel(route)}</Tag>,
    },
    {
      title: 'النمط',
      dataIndex: 'tone',
      render: (tone: BannerTone) => toneMeta[tone],
    },
    {
      title: 'الترتيب',
      dataIndex: 'sortOrder',
      width: 140,
      render: (sortOrder: number, record) => (
        <Space size={4}>
          <Typography.Text>{sortOrder}</Typography.Text>
          <Button
            size="small"
            disabled={saving || filterStatus!=='all' || rows[0]?.id===record.id}
            aria-label={`تقديم اللافتة ${record.title}`}
            onClick={() => void moveBanner(record,'up')}
          >
            أعلى
          </Button>
          <Button
            size="small"
            disabled={saving || filterStatus!=='all' || rows.at(-1)?.id===record.id}
            aria-label={`تأخير اللافتة ${record.title}`}
            onClick={() => void moveBanner(record,'down')}
          >
            أسفل
          </Button>
        </Space>
      ),
    },
    {
      title: 'الحالة',
      dataIndex: 'status',
      render: (status: BannerStatus) => <Tag color={statusMeta[status].color}>{statusMeta[status].label}</Tag>,
    },
    {
      title: 'إجراءات',
      render: (_, record) => (
        <Space wrap>
          <Button size="small" disabled={saving} onClick={() => openEdit(record)}>
            تعديل
          </Button>
          {record.status==='draft'?<Button size="small" disabled={saving} onClick={()=>setImageBanner(record)}>صورة اللافتة</Button>:null}
          <Button size="small" disabled={saving} onClick={()=>openSchedule(record)}>جدولة النشر</Button>
          {record.status !== 'published' ? (
            <Button
              size="small"
              type="primary"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'published' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              نشر
            </Button>
          ) : null}
          {record.status === 'published' ? (
            <Button
              size="small"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'archived' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              أرشفة
            </Button>
          ) : null}
          {record.status === 'archived' ? (
            <Button
              size="small"
              disabled={saving}
              onClick={() =>
                void applyUpdate(record, { status: 'draft' }, 'تم تحديث حالة اللافتة #{id} إلى «{status}».')
              }
            >
              إعادة لمسودة
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="large" style={{ width: '100%' }}>
      {notice ? <Alert type="success" showIcon title={notice} /> : null}
      {error ? <Alert type="warning" showIcon title={error} /> : null}
      <Card title="إضافة لافتة واجهة جديدة">
        <Form
          form={createForm}
          name="createBanner"
          layout="vertical"
          initialValues={{ routeKind: 'browse', tone: 'highlight', status: 'draft', sortOrder: 100 }}
          onFinish={values => void onCreate(values)}
        >
          <Form.Item name="title" label="عنوان اللافتة" rules={[{ required: true, message: 'أدخل عنوان اللافتة' }]}>
            <Input maxLength={120} placeholder="مثال: عروض نهاية الأسبوع" />
          </Form.Item>
          <Form.Item name="subtitle" label="وصف مختصر">
            <Input maxLength={240} placeholder="نص توضيحي قصير يظهر أسفل العنوان" />
          </Form.Item>
          <div className="operator-form-grid">
            <Form.Item name="ctaLabel" label="نص الزر">
              <Input maxLength={48} placeholder="مثال: تصفح الآن" />
            </Form.Item>
            <Form.Item name="routeKind" label="الوجهة" rules={[{ required: true }]}>
              <Select options={routeOptions} />
            </Form.Item>
            {createRouteKind === 'store' ? (
              <Form.Item
                name="storeId"
                label="رقم المتجر"
                rules={[{ required: true, message: 'أدخل رقم المتجر' }]}
              >
                <InputNumber min={1} precision={0} style={{ width: "100%" }} placeholder="مثال: 1" />
              </Form.Item>
            ) : null}
            <Form.Item name="tone" label="النمط البصري" rules={[{ required: true }]}>
              <Select
                options={Object.entries(toneMeta).map(([value, label]) => ({ value, label }))}
              />
            </Form.Item>
            <Form.Item name="status" label="الحالة الأولية" rules={[{ required: true }]}>
              <Select
                options={[
                  { value: 'draft', label: 'مسودة' },
                  { value: 'published', label: 'منشورة' },
                ]}
              />
            </Form.Item>
            <Form.Item name="sortOrder" label="الترتيب" rules={[{ required: true }]}>
              <InputNumber min={0} max={10000} />
            </Form.Item>
          </div>
          <Button type="primary" htmlType="submit" loading={saving}>
            إنشاء اللافتة
          </Button>
        </Form>
      </Card>

      <Card
        title="لافتات الواجهة المسجّلة"
        extra={
          <Space wrap>
            <Segmented
              value={filterStatus}
              onChange={value => setFilterStatus(value as 'all' | BannerStatus)}
              options={[
                { value: 'all', label: `الكل (${counts.all})` },
                { value: 'published', label: `منشورة (${counts.published})` },
                { value: 'draft', label: `مسودة (${counts.draft})` },
                { value: 'archived', label: `مؤرشفة (${counts.archived})` },
              ]}
            />
            <Button onClick={() => void load()} loading={loading}>
              تحديث
            </Button>
          </Space>
        }
      >
        {filterStatus!=='all'?<Typography.Text type="secondary">اختر الكل لتغيير ترتيب اللافتات.</Typography.Text>:null}
        <Table
          rowKey="id"
          columns={columns}
          dataSource={visibleRows}
          loading={loading}
          scroll={{ x: 720 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
        />
      </Card>

      {imageBanner?<BannerImageEditor key={imageBanner.id} client={client} session={session} banner={imageBanner}
        onClose={()=>setImageBanner(null)}
        onSaved={updated=>{setRows(prev=>sortBanners(prev.map(row=>row.id===updated.id?updated:row)));setImageBanner(null);setNotice('تم حفظ صورة اللافتة.');}}
        onUncertain={()=>{setImageBanner(null);setRows([]);void load().then(()=>setError('تعذّر تأكيد حفظ الصورة. راجع القائمة قبل المحاولة.'));}}/>:null}

      <Modal open={scheduling!==null} title="فترة نشر اللافتة" okText="حفظ الفترة" cancelText="إلغاء"
        confirmLoading={saving} onCancel={()=>setScheduling(null)} onOk={()=>void saveSchedule()}>
        <Typography.Paragraph>الأوقات بالتوقيت العالمي UTC. اترك الحقل فارغاً لعدم تقييد الطرف المقابل.</Typography.Paragraph>
        <Form.Item label="بداية النشر" htmlFor="banner-window-start">
          <Input id="banner-window-start" type="datetime-local" step={1} value={windowStart} onChange={e=>setWindowStart(e.target.value)}/>
        </Form.Item>
        <Form.Item label="نهاية النشر" htmlFor="banner-window-end">
          <Input id="banner-window-end" type="datetime-local" step={1} value={windowEnd} onChange={e=>setWindowEnd(e.target.value)}/>
        </Form.Item>
        {error?<Alert type="warning" showIcon title={error}/>:null}
      </Modal>

      <Modal
        open={editing !== null}
        title={editing ? `تعديل اللافتة #${editing.id}` : 'تعديل اللافتة'}
        okText="حفظ التعديلات"
        cancelText="إلغاء"
        confirmLoading={saving}
        onCancel={() => setEditing(null)}
        onOk={() => editForm.submit()}
        destroyOnHidden
      >
        <Form form={editForm} name="editBanner" layout="vertical" onFinish={values => void onEditSubmit(values)}>
          <Form.Item name="title" label="عنوان اللافتة" rules={[{ required: true, message: 'أدخل عنوان اللافتة' }]}>
            <Input maxLength={120} />
          </Form.Item>
          <Form.Item name="subtitle" label="وصف مختصر">
            <Input maxLength={240} />
          </Form.Item>
          <Form.Item name="ctaLabel" label="نص الزر">
            <Input maxLength={48} />
          </Form.Item>
          <div className="operator-form-grid">
            <Form.Item name="routeKind" label="الوجهة" rules={[{ required: true }]}>
              <Select options={routeOptions} />
            </Form.Item>
            {editRouteKind === 'store' ? (
              <Form.Item
                name="storeId"
                label="رقم المتجر"
                rules={[{ required: true, message: 'أدخل رقم المتجر' }]}
              >
                <InputNumber min={1} precision={0} style={{ width: "100%" }} />
              </Form.Item>
            ) : null}
            <Form.Item name="tone" label="النمط البصري" rules={[{ required: true }]}>
              <Select
                options={Object.entries(toneMeta).map(([value, label]) => ({ value, label }))}
              />
            </Form.Item>
            <Form.Item name="status" label="الحالة" rules={[{ required: true }]}>
              <Select
                options={[
                  { value: 'draft', label: 'مسودة' },
                  { value: 'published', label: 'منشورة' },
                  { value: 'archived', label: 'مؤرشفة' },
                ]}
              />
            </Form.Item>
            <Form.Item name="sortOrder" label="الترتيب" rules={[{ required: true }]}>
              <InputNumber min={0} max={10000} />
            </Form.Item>
          </div>
        </Form>
      </Modal>
    </Space>
  );
}
