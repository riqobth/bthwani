import { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Select,
  Space,
  Table,
  Tag,
  Typography,
} from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type MerchantAccount,
  ServiceError,
  parseIntegerInput,
  type Session,
  type SetMerchantStateInput,
  type productClient,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface MerchantAdmissionPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

const STATE_LABELS: Record<MerchantAccount['state'], { text: string; color: string }> = {
  active: { text: 'نشط', color: 'success' },
  pending: { text: 'قيد المراجعة', color: 'warning' },
  suspended: { text: 'موقوف', color: 'error' },
};

export function MerchantAdmissionPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: MerchantAdmissionPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<MerchantAccount[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [personInput, setPersonInput] = useState('');
  const [stateInput, setStateInput] = useState<SetMerchantStateInput['state']>('active');
  const [notice, setNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const handleServiceError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) setNotice({ type: 'error', text: 'لا تتوفر صلاحية إدارة حسابات التجار لهذا الحساب.' });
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
    [handleScopedError],
  );

  const loadMerchants = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.operatorMerchants(session);
      setRows(list);
    } catch (err) {
      handleServiceError(err, 'تعذر تحميل قائمة التجار.');
    } finally {
      setLoading(false);
    }
  }, [client, handleServiceError, session]);

  useEffect(() => {
    void loadMerchants();
  }, [loadMerchants]);

  async function updateState(targetPersonId: number, state: SetMerchantStateInput['state'], key: string) {
    if (busyKey !== null) return;
    setBusyKey(key);
    setNotice(null);
    try {
      const saved = await client.setMerchantState(session, targetPersonId, { state });
      await loadMerchants();
      setNotice({
        type: 'success',
        text: `تم تحديث التاجر للشخص رقم ${saved.personId} إلى ${STATE_LABELS[saved.state].text}.`,
      });
    } catch (err) {
      handleServiceError(err, 'تعذر حفظ حالة التاجر.');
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
    await updateState(personId, stateInput, 'form');
  }

  const columns: ColumnsType<MerchantAccount> = [
    { title: 'رقم التاجر', dataIndex: 'id', key: 'id', width: 110 },
    { title: 'رقم الشخص', dataIndex: 'personId', key: 'personId', width: 120 },
    {
      title: 'الحالة',
      dataIndex: 'state',
      key: 'state',
      width: 130,
      render: (state: MerchantAccount['state']) => (
        <Tag color={STATE_LABELS[state].color}>{STATE_LABELS[state].text}</Tag>
      ),
    },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => (
        <Space wrap>
          {record.state !== 'active' ? (
            <Button
              type="primary"
              size="small"
              loading={busyKey === `row-${record.personId}-active`}
              disabled={busyKey !== null}
              onClick={() => void updateState(record.personId, 'active', `row-${record.personId}-active`)}
            >
              تفعيل
            </Button>
          ) : null}
          {record.state !== 'suspended' ? (
            <Button
              size="small"
              danger
              loading={busyKey === `row-${record.personId}-suspended`}
              disabled={busyKey !== null}
              onClick={() => void updateState(record.personId, 'suspended', `row-${record.personId}-suspended`)}
            >
              إيقاف
            </Button>
          ) : null}
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      <Card size="small" title="قبول أو تحديث تاجر">
        <Form className="operator-form-grid" layout="vertical" onFinish={() => void handleFormSubmit()} style={{ rowGap: 12 }}>
          <Form.Item label="رقم الشخص" htmlFor="merchant-person-id" required>
            <Input
              id="merchant-person-id"
              inputMode="numeric"
              dir="ltr"
              value={personInput}
              onChange={event => setPersonInput(event.target.value)}
              disabled={busyKey !== null}
            />
          </Form.Item>
          <Form.Item label="الحالة" htmlFor="merchant-state-select" required>
            <Select<SetMerchantStateInput['state']>
              id="merchant-state-select"
              value={stateInput}
              onChange={setStateInput}
              disabled={busyKey !== null}
              style={{ width: 150 }}
              options={[
                { value: 'active', label: 'نشط' },
                { value: 'pending', label: 'قيد المراجعة' },
                { value: 'suspended', label: 'موقوف' },
              ]}
            />
          </Form.Item>
          <Form.Item>
            <Button type="primary" htmlType="submit" loading={busyKey === 'form'} disabled={busyKey !== null && busyKey !== 'form'}>
              حفظ حالة التاجر
            </Button>
          </Form.Item>
          <Form.Item>
            <Button onClick={() => void loadMerchants()} loading={loading} disabled={busyKey !== null}>
              تحديث التجار
            </Button>
          </Form.Item>
        </Form>
      </Card>
      <Table<MerchantAccount>
        rowKey="personId"
        columns={columns}
        dataSource={rows}
        loading={loading}
        pagination={false}
        scroll={{ x: 'max-content' }}
        locale={{
          emptyText: <Typography.Text type="secondary">لا يوجد تجار مسجلون حاليًا.</Typography.Text>,
        }}
      />
    </Space>
  );
}
