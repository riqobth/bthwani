import {Button,Card,Input,Space,Table,Tag,Typography} from 'antd';
import {useState} from 'react';
import type {ColumnsType} from 'antd/es/table';
import {formatMoney} from '@bthwani/api-client';
import type {LedgerAccount,LedgerEntrySummary} from '@bthwani/api-client';
import {matchesSearch} from '@bthwani/ui/shared/search-text';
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
  expense: 'مصروفات',
  payout_escrow: 'حجز السحب',
  earned: 'أرباح الكابتن',
};

const REF_LABELS: Record<string, { text: string; color: string }> = {
  topup: { text: 'شحن محفظة', color: 'success' },
  order_hold: { text: 'حجز طلب', color: 'processing' },
  order_release: { text: 'فك حجز', color: 'warning' },
  order_settle: { text: 'تسوية طلب', color: 'default' },
  cod_collect: { text: 'تحصيل نقدي COD', color: 'warning' },
  cod_handover: { text: 'تسليم نقدي COD', color: 'success' },
  payout_hold: { text: 'حجز سحب المستحقات', color: 'processing' },
  payout_release: { text: 'فك حجز السحب', color: 'warning' },
  payout_settle: { text: 'تسوية سحب المستحقات', color: 'success' },
  captain_earn: { text: 'استحقاق الكابتن', color: 'success' },
  captain_tip: { text: 'إكرامية الكابتن', color: 'success' },
  order_refund: { text: 'استرداد الطلب', color: 'warning' },
  order_item_release: { text: 'تعديل بند طلب', color: 'warning' },
  period_adjustment: { text: 'تسوية فترة', color: 'processing' },
  gift_credit_issue: { text: 'إصدار رصيد هدية', color: 'success' },
  gift_credit_redeem: { text: 'استخدام رصيد هدية', color: 'processing' },
  gift_credit_refund: { text: 'استرداد رصيد هدية', color: 'warning' },
  platform_offer_settle: { text: 'تسوية عرض المنصة', color: 'default' },
  platform_offer_refund: { text: 'استرداد عرض المنصة', color: 'warning' },
  shopping_payment: { text: 'دفع طلب تسوق', color: 'processing' },
  shopping_refund: { text: 'استرداد طلب تسوق', color: 'warning' },
  shopping_settle: { text: 'تسوية طلب تسوق', color: 'default' },
  parcel_payment: { text: 'دفع طرد', color: 'processing' },
  parcel_refund: { text: 'استرداد طرد', color: 'warning' },
  parcel_settle: { text: 'تسوية طرد', color: 'default' },
  pickup_cash_commission: { text: 'عمولة استلام نقدي', color: 'warning' },
  pickup_commission_remittance: { text: 'تحويل عمولة استلام', color: 'success' },
  pickup_wallet_settle: { text: 'تسوية استلام بالمحفظة', color: 'default' },
};

function ownerLabel(type: string): string {
  return OWNER_LABELS[type as LedgerAccount['ownerType']] ?? type;
}

function kindLabel(kind: string): string {
  return KIND_LABELS[kind as LedgerAccount['accountKind']] ?? kind;
}

function refMeta(type: string): { text: string; color: string } {
  return REF_LABELS[type] ?? { text: type, color: 'default' };
}

export function LedgerTables({accounts,entries,loading,onReconcile,onEntryReconcile}:{accounts:LedgerAccount[];entries:LedgerEntrySummary[];loading:boolean;onReconcile:(id:number)=>void;onEntryReconcile:(id:number)=>void}){
  const [accountQuery,setAccountQuery]=useState('');
  const [entryQuery,setEntryQuery]=useState('');
  const matches=(query:string,values:(string|number)[])=>!query.trim()||matchesSearch(query,values);
  const visibleAccounts=accounts.filter(a=>matches(accountQuery,[a.id,a.ownerId,a.currency,ownerLabel(a.ownerType),kindLabel(a.accountKind)]));
  const visibleEntries=entries.filter(e=>matches(entryQuery,[e.entryId,e.referenceId,e.currency,refMeta(e.referenceType).text]));
  const accountColumns: ColumnsType<LedgerAccount> = [
    { title: 'رقم الحساب', dataIndex: 'id', key: 'id', width: 110 },
    {
      title: 'نوع المالك',
      dataIndex: 'ownerType',
      key: 'ownerType',
      render: (t: LedgerAccount['ownerType']) => <Tag>{ownerLabel(t)}</Tag>,
    },
    { title: 'رقم المالك', dataIndex: 'ownerId', key: 'ownerId', width: 110 },
    {
      title: 'الغرض',
      dataIndex: 'accountKind',
      key: 'accountKind',
      render: (k: LedgerAccount['accountKind']) => <Tag color="processing">{kindLabel(k)}</Tag>,
    },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
    {
      title: 'الرصيد',
      dataIndex: 'balanceMinor',
      key: 'balanceMinor',
      render: (b: number,row:LedgerAccount) => (
        <Typography.Text type={b < 0 ? 'danger' : undefined} strong>
          {formatMoney(b,row.currency)}
        </Typography.Text>
      ),
    },
    {title:'المطابقة',key:'reconcile',render:(_,row)=><Button size="small" data-account-reconciliation={row.id} onClick={()=>onReconcile(row.id)}>مطابقة الحساب</Button>},
  ];

  const entryColumns: ColumnsType<LedgerEntrySummary> = [
    { title: 'رقم القيد', dataIndex: 'entryId', key: 'entryId', width: 110 },
    {
      title: 'نوع العملية',
      dataIndex: 'referenceType',
      key: 'referenceType',
      render: (t: LedgerEntrySummary['referenceType']) => {
        const meta = refMeta(t);
        return <Tag color={meta.color}>{meta.text}</Tag>;
      },
    },
    { title: 'المرجع', dataIndex: 'referenceId', key: 'referenceId', width: 110 },
    { title: 'المبلغ', dataIndex: 'amountMinor', key: 'amountMinor', render:(amount:number,row:LedgerEntrySummary)=>formatMoney(amount,row.currency) },
    { title: 'العملة', dataIndex: 'currency', key: 'currency', width: 90 },
    {title:'المطابقة',key:'reconcile',render:(_,row)=><Button size="small" data-entry-reconciliation={row.entryId} onClick={()=>onEntryReconcile(row.entryId)}>مطابقة القيد</Button>},
  ];

 return (<>
      <Card size="small" title="حسابات دفتر الأستاذ">
        <Space orientation="vertical" style={{width:'100%'}}>
        <Input aria-label="البحث في الحسابات المحمّلة" placeholder="البحث في الحسابات المحمّلة" allowClear value={accountQuery} onChange={e=>setAccountQuery(e.target.value)}/>
        <Table<LedgerAccount>
          rowKey="id"
          columns={accountColumns}
          dataSource={visibleAccounts}
          loading={loading}
          pagination={{pageSize:10,hideOnSinglePage:true,showSizeChanger:false}}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">{accountQuery?'لا توجد حسابات مطابقة للبحث.':'لا توجد حسابات مالية مسجلة بعد.'}</Typography.Text>,
          }}
        />
        </Space>
      </Card>
      <Card size="small" title="آخر القيود المحاسبية">
        <Space orientation="vertical" style={{width:'100%'}}>
        <Input aria-label="البحث في القيود المحمّلة" placeholder="البحث في القيود المحمّلة" allowClear value={entryQuery} onChange={e=>setEntryQuery(e.target.value)}/>
        <Table<LedgerEntrySummary>
          rowKey="entryId"
          columns={entryColumns}
          dataSource={visibleEntries}
          loading={loading}
          pagination={{pageSize:10,hideOnSinglePage:true,showSizeChanger:false}}
          scroll={{ x: 'max-content' }}
          locale={{
            emptyText: <Typography.Text type="secondary">{entryQuery?'لا توجد قيود مطابقة للبحث.':'لا توجد قيود محاسبية مسجلة بعد.'}</Typography.Text>,
          }}
        />
        </Space>
      </Card>
 </>);
}
