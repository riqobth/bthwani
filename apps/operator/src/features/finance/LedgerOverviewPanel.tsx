import { useCallback, useEffect, useState } from 'react';
import { Alert, Button, Card, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type LedgerAccount,
  type LedgerEntrySummary,
  ServiceError,
  type Session,
  type productClient,
} from '../../../../../packages/api-client/src';

type OperatorClient = ReturnType<typeof productClient>;

interface LedgerOverviewPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

const OWNER_LABELS: Record<LedgerAccount['ownerType'], string> = {
  platform: 'منصة',
  customer: 'عميل',
  merchant: 'تاجر',
  captain: 'كابتن',
};

const KIND_LABELS: Record<LedgerAccount['accountKind'], string> = {
  available: 'متاح',
  escrow: 'ضمان',
  clearing: 'مقاصة',
  revenue: 'إيرادات',
};

const REF_LABELS: Record<LedgerEntrySummary['referenceType'], { text: string; color: string }> = {
  topup: { text: 'شحن محفظة', color: 'green' },
  order_hold: { text: 'حجز طلب', color: 'blue' },
  order_release: { text: 'فك حجز', color: 'orange' },
  order_settle: { text: 'تسوية طلب', color: 'purple' },
};

export function LedgerOverviewPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: LedgerOverviewPanelProps) {
  const [accounts, setAccounts] = useState<LedgerAccount[]>([]);
  const [entries, setEntries] = useState<LedgerEntrySummary[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const loadLedger = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [accRows, entryRows] = await Promise.all([
        client.operatorLedgerAccounts(session),
        client.operatorLedgerEntries(session),
      ]);
      setAccounts(accRows);
      setEntries(entryRows);
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          onUnauthorized();
          return;
        }
        if (err.status === 403) {
          onForbidden();
          return;
        }
      }
      setError('تعذر تحميل بيانات دفتر الأستاذ.');
    } finally {
      setLoading(false);
    }
  }, [client, onForbidden, onUnauthorized, session]);

  useEffect(() => {
    void loadLedger();
  }, [loadLedger]);

  const accountColumns: ColumnsType<LedgerAccount> = [
    { title: 'رقم الحساب', dataIndex: 'id', key: 'id', width: 110 },
    {
      title: 'نوع المالك',
      dataIndex: 'ownerType',
      key: 'ownerType',
      render: (t: LedgerAccount['ownerType']) => <Tag>{OWNER_LABELS[t]}</Tag>,
    },
    { title: 'رقم المالك', dataIndex: 'ownerId', key: 'ownerId', width: 110 },
    {
      title: 'الغرض',
      dataIndex: 'accountKind',
      key: 'accountKind',
      render: (k: LedgerAccount['accountKind']) => <Tag color="blue">{KIND_LABELS[k]}</Tag>,
    },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
    {
      title: 'الرصيد',
      dataIndex: 'balanceMinor',
      key: 'balanceMinor',
      render: (b: number) => (
        <Typography.Text type={b < 0 ? 'danger' : undefined} strong>
          {b}
        </Typography.Text>
      ),
    },
  ];

  const entryColumns: ColumnsType<LedgerEntrySummary> = [
    { title: 'رقم القيد', dataIndex: 'entryId', key: 'entryId', width: 110 },
    {
      title: 'نوع العملية',
      dataIndex: 'referenceType',
      key: 'referenceType',
      render: (t: LedgerEntrySummary['referenceType']) => (
        <Tag color={REF_LABELS[t].color}>{REF_LABELS[t].text}</Tag>
      ),
    },
    { title: 'المرجع', dataIndex: 'referenceId', key: 'referenceId', width: 110 },
    { title: 'المبلغ', dataIndex: 'amountMinor', key: 'amountMinor' },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
  ];

  return (
    <Space direction="vertical" size="middle" style={{ width: '100%' }}>
      {error ? <Alert type="error" showIcon title={error} /> : null}
      <div>
        <Button onClick={() => void loadLedger()} loading={loading}>
          تحديث الدفتر
        </Button>
      </div>
      <Card size="small" title="حسابات دفتر الأستاذ">
        <Table<LedgerAccount>
          rowKey="id"
          columns={accountColumns}
          dataSource={accounts}
          loading={loading}
          pagination={false}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">لا توجد حسابات مالية مسجلة بعد.</Typography.Text>,
          }}
        />
      </Card>
      <Card size="small" title="آخر القيود المحاسبية">
        <Table<LedgerEntrySummary>
          rowKey="entryId"
          columns={entryColumns}
          dataSource={entries}
          loading={loading}
          pagination={false}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">لا توجد قيود محاسبية مسجلة بعد.</Typography.Text>,
          }}
        />
      </Card>
    </Space>
  );
}
