import { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Space,
  Switch,
  Table,
  Tag,
  Typography,
} from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type CaptainAccount,
  ServiceError,
  parseIntegerInput,
  type Session,
  type productClient,
} from '@bthwani/api-client';

type OperatorClient = ReturnType<typeof productClient>;

interface CaptainAdmissionPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function CaptainAdmissionPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: CaptainAdmissionPanelProps) {
  const [rows, setRows] = useState<CaptainAccount[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [personInput, setPersonInput] = useState('');
  const [activeInput, setActiveInput] = useState(true);
  const [notice, setNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const handleServiceError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          onUnauthorized();
          return;
        }
        if (err.status === 403) {
          onForbidden();
          return;
        }
        if (err.status === 404) {
          setNotice({ type: 'error', text: 'الشخص غير موجود.' });
          return;
        }
        if (err.status === 400) {
          setNotice({ type: 'error', text: 'المدخلات غير صالحة.' });
          return;
        }
      }
      setNotice({ type: 'error', text: fallback });
    },
    [onForbidden, onUnauthorized],
  );

  const loadCaptains = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.operatorCaptains(session);
      setRows(list);
    } catch (err) {
      handleServiceError(err, 'تعذر تحميل قائمة الكباتن.');
    } finally {
      setLoading(false);
    }
  }, [client, handleServiceError, session]);

  useEffect(() => {
    void loadCaptains();
  }, [loadCaptains]);

  async function updateCaptain(targetPersonId: number, active: boolean, key: string) {
    if (busyKey !== null) return;
    setBusyKey(key);
    setNotice(null);
    try {
      const saved = await client.setCaptainState(session, targetPersonId, { active });
      await loadCaptains();
      setNotice({
        type: 'success',
        text: `تم تحديث حالة الكابتن للشخص رقم ${saved.personId} إلى ${saved.active ? 'نشط' : 'موقوف'}.`,
      });
    } catch (err) {
      handleServiceError(err, 'تعذر حفظ حالة الكابتن.');
    } finally {
      setBusyKey(null);
    }
  }

  async function handleFormSubmit() {
    const personId = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
    if (personId === null) {
      setNotice({ type: 'error', text: 'أدخل رقم شخص صحيحًا.' });
      return;
    }
    await updateCaptain(personId, activeInput, 'form');
  }

  const columns: ColumnsType<CaptainAccount> = [
    { title: 'رقم الشخص', dataIndex: 'personId', key: 'personId', width: 130 },
    {
      title: 'الحالة',
      dataIndex: 'active',
      key: 'active',
      width: 120,
      render: (active: boolean) => (
        <Tag color={active ? 'success' : 'error'}>{active ? 'نشط' : 'موقوف'}</Tag>
      ),
    },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => (
        <Button
          type={record.active ? 'default' : 'primary'}
          danger={record.active}
          size="small"
          loading={busyKey === `row-${record.personId}`}
          disabled={busyKey !== null}
          onClick={() => void updateCaptain(record.personId, !record.active, `row-${record.personId}`)}
        >
          {record.active ? 'إيقاف' : 'تفعيل'}
        </Button>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      <Card size="small" title="قبول أو تحديث كابتن">
        <Form className="operator-form-grid" layout="vertical" onFinish={() => void handleFormSubmit()} style={{ rowGap: 12 }}>
          <Form.Item label="رقم الشخص" htmlFor="captain-person-id" required>
            <Input
              id="captain-person-id"
              inputMode="numeric"
              dir="ltr"
              value={personInput}
              onChange={event => setPersonInput(event.target.value)}
              disabled={busyKey !== null}
            />
          </Form.Item>
          <Form.Item label="حالة الكابتن" htmlFor="captain-active-switch">
            <Switch
              id="captain-active-switch"
              checked={activeInput}
              onChange={setActiveInput}
              checkedChildren="نشط"
              unCheckedChildren="موقوف"
              disabled={busyKey !== null}
            />
          </Form.Item>
          <Form.Item>
            <Button type="primary" htmlType="submit" loading={busyKey === 'form'} disabled={busyKey !== null && busyKey !== 'form'}>
              حفظ حالة الكابتن
            </Button>
          </Form.Item>
          <Form.Item>
            <Button onClick={() => void loadCaptains()} loading={loading} disabled={busyKey !== null}>
              تحديث الكباتن
            </Button>
          </Form.Item>
        </Form>
      </Card>
      <Table<CaptainAccount>
        rowKey="personId"
        columns={columns}
        dataSource={rows}
        loading={loading}
        pagination={false}
        scroll={{ x: 'max-content' }}
        locale={{
          emptyText: <Typography.Text type="secondary">لا يوجد كباتن مسجلون حاليًا.</Typography.Text>,
        }}
      />
    </Space>
  );
}
