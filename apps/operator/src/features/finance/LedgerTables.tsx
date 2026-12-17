import {Card,Table,Tag,Typography} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import type {LedgerAccount,LedgerEntrySummary} from '@bthwani/api-client';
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
  topup: { text: 'شحن محفظة', color: 'success' },
  order_hold: { text: 'حجز طلب', color: 'processing' },
  order_release: { text: 'فك حجز', color: 'warning' },
  order_settle: { text: 'تسوية طلب', color: 'default' },
};

export function LedgerTables({accounts,entries,loading}:{accounts:LedgerAccount[];entries:LedgerEntrySummary[];loading:boolean}){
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
      render: (k: LedgerAccount['accountKind']) => <Tag color="processing">{KIND_LABELS[k]}</Tag>,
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

 return (<>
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
 </>);
}
