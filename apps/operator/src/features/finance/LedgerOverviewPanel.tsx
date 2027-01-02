import {ShoppingPaymentPolicyPanel} from './ShoppingPaymentPolicyPanel';
import {AccountReconciliationPanel} from './AccountReconciliationPanel';
import {AccountingPeriodsPanel} from './AccountingPeriodsPanel';
import {ProviderReconciliationPanel} from './ProviderReconciliationPanel';
import {SubscriptionEntitlementsPanel} from './SubscriptionEntitlementsPanel';
import {EntryReconciliationPanel} from './EntryReconciliationPanel';
import {LedgerTables} from './LedgerTables';
import {CodCustodyPanel} from './CodCustodyPanel';
import {CodDiscrepanciesPanel} from './CodDiscrepanciesPanel';
import {settlementAttention} from './settlement-attention';
import {matchesSearch} from '@bthwani/ui/shared/search-text';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {AgreementPreviewPanel} from './AgreementPreviewPanel';
import {ShoppingFinanceEvidencePanel} from './ShoppingFinanceEvidencePanel';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Input, Popconfirm, Space, Table, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import { Link } from 'react-router';
import { operatorDestination } from '../../ui/operator-destination';
import {
  type LedgerAccount,
  type LedgerEntrySummary,
  formatMoney,isDefiniteWriteRejection, ServiceError,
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
  focusShopping?: string;
  shoppingEvidenceId?: number;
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
  focusShopping,
  shoppingEvidenceId,
  orderId,
  storeId,
  onUnauthorized,
  onForbidden,
}: LedgerOverviewPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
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
  const visibleUnsettled=visible.filter(row=>!queueQuery.trim()||matchesSearch(queueQuery,[row.orderId,row.storeId,row.currency]));
  const [loading, setLoading] = useState(false);
  const [ledgerReady, setLedgerReady] = useState(false);
  const ledgerRead=useRef(0);
  const [unknownSettlements, setUnknownSettlements] = useState<number[]>([]);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

  const handleServiceError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) {
            setLedgerReady(false);
            setAccounts([]);setEntries([]);setCommissions([]);setUnsettled([]);
            setNotice({ type: 'warning', text: 'لا تتوفر صلاحية عرض دفتر الأستاذ أو تنفيذ التسوية لهذا الحساب.' });
          }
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
    [handleScopedError],
  );

  const loadLedger = useCallback(async () => {
    const read=++ledgerRead.current;
    setLoading(true);
    setLedgerReady(false);
    setQueueReadAt(null);
    try {
      const [accRes, entryRes, commRes, unsettledRes] = await Promise.allSettled([
        client.operatorLedgerAccounts(session),
        client.operatorLedgerEntries(session),
        client.operatorStoreCommissions(session),
        client.operatorUnsettledOrders(session),
      ]);
      if(read!==ledgerRead.current)return;
      const results = [accRes, entryRes, commRes, unsettledRes];
      const authError = results.find(
        (res): res is PromiseRejectedResult =>
          res.status === 'rejected' &&
          res.reason instanceof ServiceError &&
          (res.reason.status === 401 || res.reason.status === 403),
      );
      if (authError) {
        setLedgerReady(false);
        setAccounts([]);setEntries([]);setCommissions([]);setUnsettled([]);
        handleServiceError(authError.reason, 'تعذر تحميل بيانات دفتر الأستاذ.');
        return;
      }
      const failedLabels: string[] = [];
      let anySuccess = false;
      if (accRes.status === 'fulfilled') { setAccounts(accRes.value); anySuccess = true; }
      else { setAccounts([]); failedLabels.push('الحسابات'); }
      if (entryRes.status === 'fulfilled') { setEntries(entryRes.value); anySuccess = true; }
      else { setEntries([]); failedLabels.push('القيود'); }
      if (commRes.status === 'fulfilled') { setCommissions(commRes.value); anySuccess = true; }
      else { setCommissions([]); failedLabels.push('العمولات'); }
      let unsettledRows: UnsettledOrder[] | undefined;
      if (unsettledRes.status === 'fulfilled') {
        unsettledRows = unsettledRes.value;
        setUnsettled(unsettledRes.value);
        setQueueReadAt(new Date());
        anySuccess = true;
      } else {
        setUnsettled([]);
        failedLabels.push('الطلبات غير المسوّاة');
      }
      setLedgerReady(unsettledRes.status === 'fulfilled');
      if (failedLabels.length > 0) {
        setNotice({
          type: anySuccess ? 'warning' : 'error',
          text: `تعذر تحميل: ${failedLabels.join('، ')}.`,
        });
      }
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
      if (isDefiniteWriteRejection(err)) {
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
      <Link to={operatorDestination('ledger', undefined, storeId, undefined, 'commissions')}>
        إدارة عمولات المتاجر
      </Link>
      <Link to={operatorDestination('ledger', undefined, storeId, undefined, 'synthetic-delivery-funding')}>ميزانية اشتراكات التوصيل التجريبية</Link>
      <Link to={operatorDestination('ledger', undefined, storeId, undefined, 'delivery-funding')}>
        اتفاقيات تمويل التوصيل التجريبية
      </Link>
      <ShoppingPaymentPolicyPanel {...{client,session,active,onUnauthorized,onForbidden}}/>
      <ShoppingFinanceEvidencePanel key={shoppingEvidenceId??'all'} client={client} session={session} active={active}
       evidenceId={shoppingEvidenceId} focusKey={focusShopping}
       onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
      {!ledgerReady && !loading ? <Alert type="warning" title="الدفتر غير محدّث. حدّث البيانات قبل تنفيذ التسوية." /> : null}
      {unknownSettlements.map(id => (
        <Alert key={id} type="warning" title={`قيد تسوية الطلب ${id} بانتظار التحقق`}
         action={<Button disabled={busyKey !== null || loading} onClick={() => void retryReadback(id)}>تحقق من القيد للطلب {id}</Button>} />
      ))}

      <div>
        <Button aria-label="تحديث الدفتر" aria-busy={loading} onClick={() => void loadLedger()} disabled={busyKey !== null || loading}>
          {loading ? 'جارٍ تحديث الدفتر…' : 'تحديث الدفتر'}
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
      <CodCustodyPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      <CodDiscrepanciesPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      <AccountingPeriodsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      <ProviderReconciliationPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
      <SubscriptionEntitlementsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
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
