import { useCallback, useEffect, useState } from 'react';
import {
  ServiceError,
  type BannerStatus,
  type BannerTone,
  type MerchandisingBanner,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { Alert, Button, Card, Form, Input, InputNumber, Select, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';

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
];

type Props = {
  client: Client;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function BannersPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const [form] = Form.useForm();
  const [rows, setRows] = useState<MerchandisingBanner[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      setRows(await client.operatorBanners(session));
    } catch (e) {
      if (e instanceof ServiceError && e.status === 401) {
        onUnauthorized();
        return;
      }
      if (e instanceof ServiceError && e.status === 403) {
        onForbidden();
        return;
      }
      setError('تعذّر تحميل لافتات الواجهة.');
    } finally {
      setLoading(false);
    }
  }, [client, session, onUnauthorized, onForbidden]);

  useEffect(() => {
    void load();
  }, [load]);

  async function onCreate(values: {
    title: string;
    subtitle?: string;
    ctaLabel?: string;
    targetRoute: string;
    tone: BannerTone;
    status: BannerStatus;
    sortOrder: number;
  }) {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const created = await client.createOperatorBanner(session, {
        title: values.title.trim(),
        subtitle: (values.subtitle ?? '').trim(),
        ctaLabel: (values.ctaLabel ?? '').trim(),
        targetRoute: values.targetRoute.trim(),
        tone: values.tone,
        status: values.status,
        sortOrder: values.sortOrder,
      });
      setRows(prev => [created, ...prev].sort((a, b) => a.sortOrder - b.sortOrder || b.id - a.id));
      form.resetFields();
      setNotice(`تم إنشاء اللافتة #${created.id}.`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 401) {
        onUnauthorized();
        return;
      }
      if (e instanceof ServiceError && e.status === 403) {
        onForbidden();
        return;
      }
      setError('تحقق من بيانات اللافتة ثم أعد المحاولة.');
    } finally {
      setSaving(false);
    }
  }

  async function changeStatus(banner: MerchandisingBanner, nextStatus: BannerStatus) {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const updated = await client.updateOperatorBanner(session, banner.id, {
        revision: banner.revision,
        title: banner.title,
        subtitle: banner.subtitle,
        ctaLabel: banner.ctaLabel,
        targetRoute: banner.targetRoute,
        tone: banner.tone,
        status: nextStatus,
        sortOrder: banner.sortOrder,
      });
      setRows(prev => prev.map(item => (item.id === updated.id ? updated : item)));
      setNotice(`تم تحديث حالة اللافتة #${updated.id} إلى «${statusMeta[updated.status].label}».`);
    } catch (e) {
      if (e instanceof ServiceError && e.status === 401) {
        onUnauthorized();
        return;
      }
      if (e instanceof ServiceError && e.status === 403) {
        onForbidden();
        return;
      }
      if (e instanceof ServiceError && e.status === 409) {
        setError('تغيّرت اللافتة من جلسة أخرى. أعيد تحميل القائمة.');
        void load();
        return;
      }
      setError('تعذّر تحديث حالة اللافتة.');
    } finally {
      setSaving(false);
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
        </Space>
      ),
    },
    {
      title: 'الوجهة',
      dataIndex: 'targetRoute',
      render: (route: string) => <Tag>{routeOptions.find(o => o.value === route)?.label ?? route}</Tag>,
    },
    {
      title: 'النمط',
      dataIndex: 'tone',
      render: (tone: BannerTone) => toneMeta[tone],
    },
    {
      title: 'الترتيب',
      dataIndex: 'sortOrder',
      width: 90,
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
          {record.status !== 'published' ? (
            <Button size="small" type="primary" disabled={saving} onClick={() => void changeStatus(record, 'published')}>
              نشر
            </Button>
          ) : null}
          {record.status === 'published' ? (
            <Button size="small" disabled={saving} onClick={() => void changeStatus(record, 'archived')}>
              أرشفة
            </Button>
          ) : null}
          {record.status === 'archived' ? (
            <Button size="small" disabled={saving} onClick={() => void changeStatus(record, 'draft')}>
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
          form={form}
          layout="vertical"
          initialValues={{ targetRoute: 'browse', tone: 'highlight', status: 'draft', sortOrder: 100 }}
          onFinish={values => void onCreate(values)}
        >
          <Form.Item name="title" label="عنوان اللافتة" rules={[{ required: true, message: 'أدخل عنوان اللافتة' }]}>
            <Input maxLength={120} placeholder="مثال: عروض نهاية الأسبوع" />
          </Form.Item>
          <Form.Item name="subtitle" label="وصف مختصر">
            <Input maxLength={240} placeholder="نص توضيحي قصير يظهر أسفل العنوان" />
          </Form.Item>
          <Space wrap style={{ width: '100%' }}>
            <Form.Item name="ctaLabel" label="نص الزر">
              <Input maxLength={48} placeholder="مثال: تصفح الآن" />
            </Form.Item>
            <Form.Item name="targetRoute" label="الوجهة" rules={[{ required: true }]}>
              <Select style={{ minWidth: 180 }} options={routeOptions} />
            </Form.Item>
            <Form.Item name="tone" label="النمط البصري" rules={[{ required: true }]}>
              <Select
                style={{ minWidth: 160 }}
                options={Object.entries(toneMeta).map(([value, label]) => ({ value, label }))}
              />
            </Form.Item>
            <Form.Item name="status" label="الحالة الأولية" rules={[{ required: true }]}>
              <Select
                style={{ minWidth: 140 }}
                options={[
                  { value: 'draft', label: 'مسودة' },
                  { value: 'published', label: 'منشورة' },
                ]}
              />
            </Form.Item>
            <Form.Item name="sortOrder" label="الترتيب" rules={[{ required: true }]}>
              <InputNumber min={0} max={10000} />
            </Form.Item>
          </Space>
          <Button type="primary" htmlType="submit" loading={saving}>
            إنشاء اللافتة
          </Button>
        </Form>
      </Card>

      <Card
        title="لافتات الواجهة المسجّلة"
        extra={<Button onClick={() => void load()} loading={loading}>تحديث</Button>}
      >
        <Table rowKey="id" columns={columns} dataSource={rows} loading={loading} scroll={{ x: 640 }} pagination={{ pageSize: 10, hideOnSinglePage: true }} />
      </Card>
    </Space>
  );
}
