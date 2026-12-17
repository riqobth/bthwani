import { useCallback, useEffect, useState } from 'react';
import { Alert, Button, Card, Form, Input, Popconfirm, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type LedgerAccount,
  type LedgerEntrySummary,
  ServiceError,
  parseIntegerInput,
  type Session,
  type StoreCommission,
  type UnsettledOrder,
  type productClient,
} from '@bthwani/api-client';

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
  topup: { text: 'شحن محفظة', color: 'success' },
  order_hold: { text: 'حجز طلب', color: 'processing' },
  order_release: { text: 'فك حجز', color: 'warning' },
  order_settle: { text: 'تسوية طلب', color: 'default' },
};

export function LedgerOverviewPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: LedgerOverviewPanelProps) {
  const [accounts, setAccounts] = useState<LedgerAccount[]>([]);
  const [entries, setEntries] = useState<LedgerEntrySummary[]>([]);
  const [commissions, setCommissions] = useState<StoreCommission[]>([]);
  const [unsettled, setUnsettled] = useState<UnsettledOrder[]>([]);
  const [loading, setLoading] = useState(false);
  const [ledgerReady, setLedgerReady] = useState(false);
  const [unknownSettlements, setUnknownSettlements] = useState<number[]>([]);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [storeIdInput, setStoreIdInput] = useState('');
  const [bpsInput, setBpsInput] = useState('');
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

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
          setNotice({ type: 'error', text: 'العنصر المطلوب غير موجود.' });
          return;
        }
        if (err.status === 409) {
          setNotice({ type: 'error', text: 'تعارض في الحالة الحالية للطلب.' });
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

  const loadLedger = useCallback(async () => {
    setLoading(true);
    try {
      const [accRows, entryRows, commRows, unsettledRows] = await Promise.all([
        client.operatorLedgerAccounts(session),
        client.operatorLedgerEntries(session),
        client.operatorStoreCommissions(session),
        client.operatorUnsettledOrders(session),
      ]);
      setAccounts(accRows);
      setEntries(entryRows);
      setCommissions(commRows);
      setUnsettled(unsettledRows);
      setLedgerReady(true);
      return unsettledRows;
    } catch (err) {
      setLedgerReady(false);
      handleServiceError(err, 'تعذر تحميل بيانات دفتر الأستاذ.');
    } finally {
      setLoading(false);
    }
  }, [client, handleServiceError, session]);

  useEffect(() => {
    void loadLedger();
  }, [loadLedger]);

  async function handleSaveCommission() {
    if (busyKey !== null) return;
    const storeId = parseIntegerInput(storeIdInput, 1, Number.MAX_SAFE_INTEGER);
    const commissionBps = parseIntegerInput(bpsInput, 0, 5000);
    if (storeId === null || commissionBps === null) {
      setNotice({ type: 'error', text: 'أدخل رقم متجر صحيحًا ونسبة عمولة بين 0 و5000 نقطة أساس.' });
      return;
    }
    setBusyKey('commission');
    setNotice(null);
    try {
      const saved = await client.setStoreCommission(session, storeId, { commissionBps });
      await loadLedger();
      setNotice({
        type: 'success',
        text: `تم حفظ عمولة المتجر رقم ${saved.storeId} (${saved.commissionBps} نقطة أساس).`,
      });
    } catch (err) {
      handleServiceError(err, 'تعذر حفظ نسبة العمولة.');
    } finally {
      setBusyKey(null);
    }
  }

  function forgetUnknown(orderId: number) {
    setUnknownSettlements(rows => rows.filter(id => id !== orderId));
  }

  async function confirmReceipt(orderId: number, entry: LedgerEntrySummary) {
    forgetUnknown(orderId);
    setUnsettled(rows => rows.filter(row => row.orderId !== orderId));
    const ledger = await loadLedger();
    setNotice({
      type: ledger ? 'success' : 'warning',
      text: `تمت تسوية الطلب رقم ${orderId} (قيد رقم ${entry.entryId}).${ledger ? '' : ' تعذّر تحديث بقية الدفتر.'}`,
    });
  }

  async function readSettlement(orderId: number) {
    try {
      const exact = await client.operatorSettlementReceipt(session, orderId);
      if (exact) {
        await confirmReceipt(orderId, exact);
        return;
      }
      const queue = await loadLedger();
      if (queue?.some(row => row.orderId === orderId)) {
        forgetUnknown(orderId);
        setNotice({ type: 'warning', text: `لا يظهر قيد مؤكد للطلب ${orderId} حتى الآن، وما زال في قائمة الانتظار.` });
        return;
      }
    } catch (err) {
      if(err instanceof ServiceError && [401,403].includes(err.status)){
        handleServiceError(err, 'تعذّر التحقق من قيد التسوية.');
        return;
      }
    }
    setNotice({ type: 'warning', text: `لم تتأكد نتيجة تسوية الطلب ${orderId}. تحقّق من القيد دون إعادة إرسال التسوية.` });
  }

  async function handleSettleOrder(orderId: number) {
    if (busyKey !== null || loading || !ledgerReady || unknownSettlements.includes(orderId)) return;
    setBusyKey(`settle-${orderId}`);
    setNotice(null);
    try {
      await confirmReceipt(orderId, await client.settleOperatorOrder(session, orderId));
    } catch (err) {
      if (err instanceof ServiceError && [400,401,403,404,409].includes(err.status)) {
        handleServiceError(err, 'رُفضت تسوية الطلب.');
      } else {
        setUnknownSettlements(rows => rows.includes(orderId) ? rows : [...rows, orderId]);
        await readSettlement(orderId);
      }
    } finally {
      setBusyKey(null);
    }
  }

  async function retryReadback(orderId: number) {
    if (busyKey !== null || loading) return;
    setBusyKey(`read-${orderId}`);
    try { await readSettlement(orderId); }
    finally { setBusyKey(null); }
  }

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

  const commissionColumns: ColumnsType<StoreCommission> = [
    { title: 'رقم المتجر', dataIndex: 'storeId', key: 'storeId', width: 110 },
    { title: 'اسم المتجر', dataIndex: 'storeName', key: 'storeName' },
    { title: 'العمولة (bps)', dataIndex: 'commissionBps', key: 'commissionBps', width: 140 },
  ];

  const unsettledColumns: ColumnsType<UnsettledOrder> = [
    { title: 'رقم الطلب', dataIndex: 'orderId', key: 'orderId', width: 110 },
    { title: 'رقم المتجر', dataIndex: 'storeId', key: 'storeId', width: 110 },
    { title: 'المبلغ', dataIndex: 'totalMinor', key: 'totalMinor' },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
    { title: 'عمولة الطلب (bps)', dataIndex: 'commissionBps', key: 'commissionBps', width: 180, render: (rate: number | null) => rate === null ? 'تحتاج مطابقة الشروط' : rate },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => {
        const disabled = busyKey !== null || loading || !ledgerReady || record.commissionBps === null || unknownSettlements.includes(record.orderId);
        return (
          <Popconfirm disabled={disabled} title={`تسوية الطلب ${record.orderId}؟`}
           description={`المبلغ: ${record.totalMinor} ${record.currency}. تُستخدم الشروط المثبتة في الطلب.`}
           okText="تأكيد التسوية" cancelText="رجوع" onConfirm={() => handleSettleOrder(record.orderId)}>
            <Button type="primary" size="small" loading={busyKey === `settle-${record.orderId}`} disabled={disabled}>تسوية الطلب</Button>
          </Popconfirm>
        );
      },
    },
  ];

  return (
    <Space direction="vertical" size="middle" style={{ width: '100%' }}>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      {!ledgerReady && !loading ? <Alert type="warning" title="الدفتر غير محدّث. حدّث البيانات قبل تنفيذ التسوية." /> : null}
      {unknownSettlements.map(id => (
        <Alert key={id} type="warning" title={`قيد تسوية الطلب ${id} بانتظار التحقق`}
         action={<Button disabled={busyKey !== null || loading} onClick={() => void retryReadback(id)}>تحقق من القيد للطلب {id}</Button>} />
      ))}

      <div>
        <Button onClick={() => void loadLedger()} loading={loading} disabled={busyKey !== null}>
          تحديث الدفتر
        </Button>
      </div>
      <Card role="region" aria-label="طلبات مكتملة بانتظار التسوية" size="small" title="طلبات مكتملة بانتظار التسوية">
        <Table<UnsettledOrder>
          rowKey="orderId"
          columns={unsettledColumns}
          dataSource={unsettled}
          loading={loading}
          pagination={false}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">لا توجد طلبات بانتظار التسوية حاليًا.</Typography.Text>,
          }}
        />
      </Card>
      <Card size="small" title="إعدادات العمولة التجريبية للمتاجر">
        <Space direction="vertical" size="middle" style={{ width: '100%' }}>
          <Typography.Text type="secondary">إعدادات للبيئة التجريبية فقط؛ ليست اتفاقيات تجارية معتمدة. لا تغيّر شروط الطلبات السابقة.</Typography.Text>
          <Form layout="inline" onFinish={() => void handleSaveCommission()} style={{ rowGap: 12 }}>
            <Form.Item label="رقم المتجر" htmlFor="commission-store-id" required>
              <Input
                id="commission-store-id"
                inputMode="numeric"
                dir="ltr"
                value={storeIdInput}
                onChange={event => setStoreIdInput(event.target.value)}
                disabled={busyKey !== null}
              />
            </Form.Item>
            <Form.Item label="نسبة العمولة (bps)" htmlFor="commission-bps" required>
              <Input
                id="commission-bps"
                inputMode="numeric"
                dir="ltr"
                value={bpsInput}
                onChange={event => setBpsInput(event.target.value)}
                disabled={busyKey !== null}
              />
            </Form.Item>
            <Form.Item>
              <Button
                type="primary"
                htmlType="submit"
                loading={busyKey === 'commission'}
                disabled={busyKey !== null && busyKey !== 'commission'}
              >
                حفظ العمولة
              </Button>
            </Form.Item>
          </Form>
          <Table<StoreCommission>
            rowKey="storeId"
            columns={commissionColumns}
            dataSource={commissions}
            loading={loading}
            pagination={false}
            scroll={{ x: 'max-content' }}
            locale={{
              emptyText: <Typography.Text type="secondary">لا توجد متاجر مسجلة حاليًا.</Typography.Text>,
            }}
          />
        </Space>
      </Card>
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
