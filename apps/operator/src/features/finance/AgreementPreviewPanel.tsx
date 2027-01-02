import { Alert, Button, Card, Empty, Form, Input, Select, Space, Typography } from 'antd';
import { useEffect, useRef, useState } from 'react';
import { parseIntegerInput, ServiceError, type Session, type StoreCommission, type SyntheticAgreementPreview, type productClient } from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type Props = {
 client: ReturnType<typeof productClient>;
 session: Session;
 stores: StoreCommission[];
 onUnauthorized: () => void;
 onForbidden: () => void;
};

function dateLabel(value: string) {
 return new Intl.DateTimeFormat('ar', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Aden' }).format(new Date(value));
}

export function AgreementPreviewPanel({ client, session, stores, onUnauthorized, onForbidden }: Props) {
 const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
 const [store, setStore] = useState<number | undefined>();
 const [amount, setAmount] = useState('10000');
 const [rows, setRows] = useState<SyntheticAgreementPreview[] | null>(null);
 const [busy, setBusy] = useState(false);
 const [error, setError] = useState('');
 const generation = useRef(0);
 const scope = useRef({client, session});
 useEffect(() => {
  if (scope.current.client !== client || scope.current.session !== session) {
   scope.current = {client, session};
   setStore(undefined);
   setRows(null);
   setError('');
   setBusy(false);
  }
  return () => { generation.current++; };
 }, [client, session]);
 const total = parseIntegerInput(amount, 0, Number.MAX_SAFE_INTEGER);
 function clear() {
  generation.current++;
  setRows(null);
  setError('');
  setBusy(false);
 }
 async function preview() {
  if (store === undefined || total === null || busy) return;
  const current = ++generation.current;
  setBusy(true);
  setError('');
  try {
   const result = await client.operatorAgreementPreview(session, store, total);
   if (current === generation.current) setRows(result);
  } catch (err) {
   if (current !== generation.current) return;
   setRows(null);
   if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
    handleScopedError(err);
    if (err.status === 403) setError('لا تتوفر صلاحية معاينة الاتفاقيات التجريبية لهذا الحساب.');
   }
   else setError('تعذّر تحميل المعاينة. تحقق من المتجر والمبلغ ثم أعد المحاولة.');
  } finally {
   if (current === generation.current) setBusy(false);
  }
 }
 return <Card role="region" aria-label="معاينة الاتفاقيات التجريبية" size="small" title="معاينة الاتفاقيات التجريبية">
  <Space orientation="vertical" size="middle" style={{ width: '100%', minWidth: 0 }}>
   <Typography.Text type="secondary">قارن توزيع مبلغ افتراضي على النسخ الموجودة. يُستخدم العدد نفسه بوحدات كل عملة دون تحويل. لا تنشئ المعاينة طلبًا أو قيدًا أو موافقة.</Typography.Text>
   <Form className="operator-form-grid" layout="vertical" onFinish={() => void preview()}>
    <Form.Item label="المتجر" htmlFor="agreement-preview-store" required>
     <Select id="agreement-preview-store" showSearch optionFilterProp="label" placeholder="اختر متجرًا" value={store}
      options={stores.map(s => ({ value: s.storeId, label: `${s.storeName} · ${s.storeId}` }))}
      onChange={v => { clear(); setStore(v); }}/></Form.Item>
    <Form.Item label="المبلغ بوحدات العملة الصغرى" htmlFor="agreement-preview-amount" required>
     <Input id="agreement-preview-amount" dir="ltr" inputMode="numeric" value={amount}
      status={total === null ? 'error' : undefined} onChange={e => { clear(); setAmount(e.target.value); }}/>
     {total === null ? <Typography.Text type="danger">أدخل عددًا صحيحًا غير سالب.</Typography.Text> : null}</Form.Item>
    <Form.Item><Button type="primary" htmlType="submit" loading={busy} disabled={store === undefined || total === null}>عرض المعاينة</Button></Form.Item>
   </Form>
   {error ? <Alert type="error" showIcon title={error}/> : null}
   {rows?.length === 0 ? <Empty description="لا توجد نسخ اتفاقيات تجريبية لهذا المتجر."/> : null}
   {rows?.map(({version: v, totalMinor, commissionMinor, merchantMinor}) => <Card key={v.versionId} size="small" title={`${v.currency} · ${(v.commissionBps / 100).toFixed(2)}%`}>
    <dl className="operator-form-grid" style={{ margin: 0, alignItems: 'start', overflowWrap: 'anywhere' }}>{[
     {key:'period',label:'فترة السريان بتوقيت عدن',children:`${dateLabel(v.effectiveFrom)} – ${dateLabel(v.effectiveUntil)}`},
     {key:'state',label:'الأدلة',children:`${v.consented ? 'موافقة مسجلة' : 'بانتظار الموافقة'} · ${v.reviewed ? 'مراجعة مسجلة' : 'لم تراجع'} · ${v.scheduled ? 'مجدولة' : 'غير مجدولة'}`},
     {key:'payment',label:'طرق الدفع',children:v.paymentMode==='choice'?'اختيار العميل بين المحفظة والنقد والدفع المختلط':
      v.paymentMode==='mixed'?'المحفظة والنقد':v.paymentMode==='cash'?'النقد عند الاستلام':'المحفظة'},
     {key:'total',label:'الإجمالي بالوحدات الصغرى',children:totalMinor.toLocaleString('ar')},
     {key:'fee',label:'العمولة بالوحدات الصغرى',children:commissionMinor.toLocaleString('ar')},
     {key:'net',label:'صافي التاجر بالوحدات الصغرى',children:merchantMinor.toLocaleString('ar')},
     {key:'id',label:'النسخة',children:<span dir="ltr" style={{overflowWrap:'anywhere'}}>{v.versionId}</span>},
    ].map(({key,label,children}) => <div key={key} style={{ minWidth: 0 }}>
     <dt><Typography.Text type="secondary">{label}</Typography.Text></dt>
     <dd style={{ margin: 0 }}>{children}</dd>
    </div>)}</dl>
   </Card>)}
  </Space>
 </Card>;
}
