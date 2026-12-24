import {AccountReconciliationPanel} from './AccountReconciliationPanel';
import {EntryReconciliationPanel} from './EntryReconciliationPanel';
import {LedgerTables} from './LedgerTables';
import {CodCustodyPanel} from './CodCustodyPanel';
import {settlementAttention} from './settlement-attention';
import {matchesOperatorSearch} from '../../ui/navigation-search';
import {formatProductDateTime} from '@bthwani/experience';
import {CommissionSettings} from './CommissionSettings';
import {AgreementPreviewPanel} from './AgreementPreviewPanel';
import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Input, Popconfirm, Space, Table, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type LedgerAccount,
  type LedgerEntrySummary,
  formatMoney,ServiceError,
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
  active: boolean;
  focusUnsettled?: string;
  orderId?: number;
  storeId?: number;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function LedgerOverviewPanel({
  client,
  session,
  active,
  focusUnsettled,
  orderId,
  storeId,
  onUnauthorized,
  onForbidden,
}: LedgerOverviewPanelProps) {
  const unsettledSection=useRef<HTMLDivElement>(null);
  useEffect(()=>{
    if(!active||!focusUnsettled)return;
    const frame=requestAnimationFrame(()=>{
      unsettledSection.current?.scrollIntoView({block:'start'});
      unsettledSection.current?.focus({preventScroll:true});
    });
    return ()=>cancelAnimationFrame(frame);
  },[active,focusUnsettled]);
  const [reconciliationId,setReconciliationId]=useState<number|null>(null);
  const [entryReconciliationId,setEntryReconciliationId]=useState<number|null>(null);
  const [accounts, setAccounts] = useState<LedgerAccount[]>([]);
  const [entries, setEntries] = useState<LedgerEntrySummary[]>([]);
  const [commissions, setCommissions] = useState<StoreCommission[]>([]);
  const [unsettled, setUnsettled] = useState<UnsettledOrder[]>([]);
  const [queueQuery,setQueueQuery]=useState('');
  const [exactOrderId,setExactOrderId]=useState<number>();
  const [missingOnly,setMissingOnly]=useState(false);
  const [queueReadAt,setQueueReadAt]=useState<Date|null>(null);
  useEffect(()=>{
    if(active){setQueueQuery(orderId===undefined?'':String(orderId));setExactOrderId(orderId);setMissingOnly(false)}
  },[active,orderId]);
  const {missing,visible}=settlementAttention(unsettled,missingOnly,exactOrderId);
  const visibleUnsettled=visible.filter(row=>!queueQuery.trim()||matchesOperatorSearch(queueQuery,[row.orderId,row.storeId,row.currency]));
  const [loading, setLoading] = useState(false);
  const [ledgerReady, setLedgerReady] = useState(false);
  const ledgerRead=useRef(0);
  const [unknownSettlements, setUnknownSettlements] = useState<number[]>([]);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [storeIdInput, setStoreIdInput] = useState('');
  const [bpsInput, setBpsInput] = useState('');
  useEffect(()=>{
    if(!active)return;
    setStoreIdInput(storeId===undefined?'':String(storeId));
    setBpsInput('');
  },[active,storeId]);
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
    const read=++ledgerRead.current;
    setLoading(true);
    setLedgerReady(false);
    setQueueReadAt(null);
    try {
      const [accRows, entryRows, commRows, unsettledRows] = await Promise.all([
        client.operatorLedgerAccounts(session),
        client.operatorLedgerEntries(session),
        client.operatorStoreCommissions(session),
        client.operatorUnsettledOrders(session),
      ]);
      if(read!==ledgerRead.current)return;
      setAccounts(accRows);
      setEntries(entryRows);
      setCommissions(commRows);
      setUnsettled(unsettledRows);
      setQueueReadAt(new Date());
      setLedgerReady(true);
      return unsettledRows;
    } catch (err) {
      if(read!==ledgerRead.current)return;
      setLedgerReady(false);
      setAccounts([]);setEntries([]);setCommissions([]);setUnsettled([]);
      handleServiceError(err, 'تعذر تحميل بيانات دفتر الأستاذ.');
    } finally {
      if(read===ledgerRead.current)setLoading(false);
    }
  }, [client, handleServiceError, session]);

  const ledgerContext=active?orderId??null:undefined;
  useEffect(() => {
    if(ledgerContext===undefined)return;
    void loadLedger();
    return ()=>{ledgerRead.current++};
  }, [ledgerContext,loadLedger]);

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

  const commissionColumns: ColumnsType<StoreCommission> = [
    { title: 'رقم المتجر', dataIndex: 'storeId', key: 'storeId', width: 110 },
    { title: 'اسم المتجر', dataIndex: 'storeName', key: 'storeName' },
    { title: 'العمولة (bps)', dataIndex: 'commissionBps', key: 'commissionBps', width: 140 },
  ];

  const unsettledColumns: ColumnsType<UnsettledOrder> = [
    { title: 'رقم الطلب', dataIndex: 'orderId', key: 'orderId', width: 110 },
    { title: 'رقم المتجر', dataIndex: 'storeId', key: 'storeId', width: 110 },
    { title: 'المبلغ', dataIndex: 'totalMinor', key: 'totalMinor', render: (amount:number,row:{currency:string})=>formatMoney(amount,row.currency) },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
    { title: 'عمولة الطلب (bps)', dataIndex: 'commissionBps', key: 'commissionBps', width: 180, render: (rate: number | null) => rate === null ? 'تحتاج مطابقة الشروط' : rate },
    {
      title: 'الإجراء',
      key: 'actions',
      render: (_, record) => {
        const disabled = busyKey !== null || loading || !ledgerReady || record.commissionBps === null || unknownSettlements.includes(record.orderId);
        return (
          <Popconfirm disabled={disabled} title={`تسوية الطلب ${record.orderId}؟`}
           description={`المبلغ: ${formatMoney(record.totalMinor,record.currency)}. تُستخدم الشروط المثبتة في الطلب.`}
           okText="تأكيد التسوية" cancelText="رجوع" onConfirm={() => handleSettleOrder(record.orderId)}>
            <Button type="primary" size="small" loading={busyKey === `settle-${record.orderId}`} disabled={disabled}>تسوية الطلب</Button>
          </Popconfirm>
        );
      },
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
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
      <div ref={unsettledSection} tabIndex={-1}><Card role="region" aria-label="طلبات مكتملة بانتظار التسوية" size="small" title="طلبات مكتملة بانتظار التسوية">
        {ledgerReady&&queueReadAt?<Typography.Text type="secondary">
          آخر قراءة للقائمة · {formatProductDateTime(queueReadAt.toISOString())}
        </Typography.Text>:null}
        {ledgerReady&&(missing>0||missingOnly)?<Alert type="warning" showIcon
          title={missing>0?`طلبات تحتاج مطابقة شروط العمولة · ${missing}`:"لا توجد طلبات تحتاج مطابقة شروط العمولة"}
          description={missing>0?"التسوية متوقفة لهذه الطلبات حتى تتوفر شروط مثبتة. تظهر أولًا في القائمة.":"حدّث الدفتر للتحقق من القائمة الحالية."}
          action={<Button size="small" onClick={()=>{setMissingOnly(v=>!v);setExactOrderId(undefined);setQueueQuery('')}}>
            {missingOnly?'عرض جميع طلبات التسوية':'عرض الطلبات التي تحتاج مطابقة'}
          </Button>}/> : null}
        <Input aria-label="البحث في طلبات التسوية المحمّلة" placeholder="رقم الطلب أو المتجر أو العملة" allowClear
          value={queueQuery} onChange={e=>{setExactOrderId(undefined);setQueueQuery(e.target.value)}}/>
        <Table<UnsettledOrder>
          rowKey="orderId"
          columns={unsettledColumns}
          dataSource={visibleUnsettled}
          loading={loading}
          pagination={{pageSize:10,hideOnSinglePage:true,showSizeChanger:false}}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">{queueQuery||missingOnly?'لا توجد طلبات مطابقة للبحث.':'لا توجد طلبات بانتظار التسوية حاليًا.'}</Typography.Text>,
          }}
        />
      </Card></div>
      <AgreementPreviewPanel client={client} session={session} stores={commissions}
        onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      <CommissionSettings commissions={commissions} columns={commissionColumns} loading={loading} busyKey={busyKey}
       storeIdInput={storeIdInput} setStoreIdInput={setStoreIdInput} bpsInput={bpsInput} setBpsInput={setBpsInput}
       onSave={handleSaveCommission}/>
      <CodCustodyPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      {reconciliationId!==null?<AccountReconciliationPanel key={reconciliationId} id={reconciliationId}
        client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}
        onClose={()=>{
         const id=reconciliationId;
         setReconciliationId(null);
         requestAnimationFrame(()=>document.querySelector<HTMLButtonElement>(`button[data-account-reconciliation="${id}"]`)?.focus());
        }}/>:null}
      {entryReconciliationId!==null?<EntryReconciliationPanel key={entryReconciliationId} id={entryReconciliationId}
        client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}
        onClose={()=>{
         const id=entryReconciliationId;setEntryReconciliationId(null);
         requestAnimationFrame(()=>document.querySelector<HTMLButtonElement>(`button[data-entry-reconciliation="${id}"]`)?.focus());
        }}/>:null}
      <LedgerTables accounts={accounts} entries={entries} loading={loading} onReconcile={setReconciliationId} onEntryReconcile={setEntryReconciliationId}/>
    </Space>
  );
}
