import { useCallback, useEffect, useState } from 'react';
import { Alert, Button, Card, Form, Input, InputNumber, Modal, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type CaptainShift,
  type CaptainShiftAction,
  ServiceError,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { formatProductDateTime } from '@bthwani/ui/shared/product-date-time';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface CaptainShiftsPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

const shiftStateColor: Record<CaptainShift['state'], string> = {
  scheduled: 'processing',
  active: 'success',
  completed: 'default',
  cancelled: 'error',
};

const shiftStateLabel: Record<CaptainShift['state'], string> = {
  scheduled: 'مجدولة',
  active: 'نشطة',
  completed: 'مكتملة',
  cancelled: 'ملغاة',
};

export function CaptainShiftsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: CaptainShiftsPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<CaptainShift[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);
  const [form] = Form.useForm();

  const handleError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          return;
        }
        if (err.status === 409) {
          setNotice({ type: 'warning', text: 'تعارض: الوردية تتداخل مع وردية أخرى أو أن الكابتن غير نشط.' });
          return;
        }
        if (err.status === 404) {
          setNotice({ type: 'error', text: 'الكابتن أو الوردية غير موجودة.' });
          return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'تحقق من صحة التوقيت (الحد الأقصى 16 ساعة).' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.listCaptainShifts(session, undefined, 30);
      setRows(list);
    } catch (err) {
      handleError(err, 'تعذر تحميل ورديات الكباتن.');
    } finally {
      setLoading(false);
    }
  }, [client, session, handleError]);

  useEffect(() => {
    void load();
  }, [load]);

  const handleSchedule = async () => {
    const values = await form.validateFields();
    setBusyKey('schedule');
    setNotice(null);
    try {
      const startDate = new Date(String(values.startsAt));
      const endDate = new Date(startDate.getTime() + Number(values.durationHours) * 3600 * 1000);
      await client.scheduleCaptainShift(session, {
        captainId: Number(values.captainId),
        startsAt: startDate.toISOString(),
        endsAt: endDate.toISOString(),
        note: values.note ? String(values.note).trim() : undefined,
      });
      setOpen(false);
      form.resetFields();
      setNotice({ type: 'success', text: 'تمت جدولة الوردية بنجاح.' });
      await load();
    } catch (err) {
      handleError(err, 'تعذر جدولة الوردية.');
    } finally {
      setBusyKey(null);
    }
  };

  const handleTransition = async (shift: CaptainShift, action: CaptainShiftAction) => {
    setBusyKey(`${shift.id}-${action}`);
    setNotice(null);
    try {
      await client.transitionCaptainShift(session, shift.id, shift.revision, action);
      setNotice({ type: 'success', text: 'تم تحديث حالة الوردية.' });
      await load();
    } catch (err) {
      handleError(err, 'تعذر تحديث حالة الوردية.');
    } finally {
      setBusyKey(null);
    }
  };

  const columns: ColumnsType<CaptainShift> = [
    { title: 'الكابتن', dataIndex: 'captainId', key: 'captainId', render: (id: number) => `#${id}` },
    {
      title: 'وقت الوردية',
      key: 'window',
      render: (_, r) => `${formatProductDateTime(r.startsAt)} ← ${formatProductDateTime(r.endsAt)}`,
    },
    {
      title: 'الحالة',
      key: 'state',
      render: (_, r) => <Tag color={shiftStateColor[r.state]}>{shiftStateLabel[r.state]}</Tag>,
    },
    { title: 'ملاحظة', dataIndex: 'note', key: 'note', render: (n: string | null) => n ?? '—' },
    {
      title: 'إجراءات',
      key: 'actions',
      render: (_, r) => (
        <Space wrap size={4}>
          {r.state === 'scheduled' ? (
            <Button size="small" type="primary" loading={busyKey === `${r.id}-start`} onClick={() => void handleTransition(r, 'start')}>
              بدء
            </Button>
          ) : null}
          {r.state === 'active' ? (
            <Button size="small" loading={busyKey === `${r.id}-complete`} onClick={() => void handleTransition(r, 'complete')}>
              إنهاء
            </Button>
          ) : null}
          {r.state === 'scheduled' || r.state === 'active' ? (
            <Button size="small" danger loading={busyKey === `${r.id}-cancel`} onClick={() => void handleTransition(r, 'cancel')}>
              إلغاء
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Card
      title="دوريات وورديات عمل الكباتن"
      extra={
        <Space>
          <Button onClick={() => void load()} loading={loading}>تحديث</Button>
          <Button type="primary" onClick={() => setOpen(true)}>جدولة وردية</Button>
        </Space>
      }
    >
      <Space orientation="vertical" size={12} style={{ width: '100%' }}>
        <Alert
          type="info"
          showIcon
          title="ربط الورديات بالأهلية والتوفر"
          description="يُمنع تداخل الورديات النشطة أو المجدولة لنفس الكابتن وتُحدد المدة القصوى للوردية بـ 16 ساعة."
        />
        {notice ? <Alert type={notice.type} showIcon title={notice.text} closable onClose={() => setNotice(null)} /> : null}
        <Table<CaptainShift>
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: 'max-content' }}
          locale={{ emptyText: <Typography.Text type="secondary">لا توجد ورديات مسجلة.</Typography.Text> }}
        />
      </Space>

      <Modal
        title="جدولة وردية كابتن"
        open={open}
        onCancel={() => setOpen(false)}
        onOk={() => void handleSchedule()}
        confirmLoading={busyKey === 'schedule'}
        okText="جدولة"
        cancelText="إلغاء"
      >
        <Form form={form} layout="vertical" initialValues={{ durationHours: 8 }}>
          <Form.Item name="captainId" label="رقم الكابتن" rules={[{ required: true }]}>
            <InputNumber min={1} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="startsAt" label="وقت البدء (ISO / YYYY-MM-DDTHH:mm)" rules={[{ required: true }]}>
            <Input type="datetime-local" />
          </Form.Item>
          <Form.Item name="durationHours" label="المدة بالساعات (1–16)" rules={[{ required: true }]}>
            <InputNumber min={1} max={16} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="note" label="ملاحظة (اختياري)">
            <Input maxLength={240} />
          </Form.Item>
        </Form>
      </Modal>
    </Card>
  );
}
