import {InspectedWalletRefundPanel} from './InspectedWalletRefundPanel';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Modal,Popconfirm,Space,Table,Tag,Typography} from 'antd';
import {formatMoney,ServiceError,type ReturnPaymentEvidence,type ReturnPaymentEvidencePage,type Session,type productClient} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
type Cursor={orderId:number;itemId:number};
const paymentLabels:Record<ReturnPaymentEvidence['paymentState'],string>={
 not_required:'لم يتطلب دفعًا',
 no_evidence:'لا يوجد قيد دفع مثبت',
 held:'حجز داخلي قائم',
 collected:'تحصيل نقدي مثبت',
 released:'فُك الحجز الداخلي',
 settled:'تسوية مثبتة',
 evidence_conflict:'تعارض في أدلة الدفع',
};
const inspectedLabels:Record<ReturnPaymentEvidence['condition'],string>={
 damaged:'تالف',different_item:'صنف مختلف',apparently_intact:'سليم ظاهريًا',inconclusive:'تعذّر تحديد الحالة',
};

export function ReturnPaymentEvidencePanel({client,session,onUnauthorized,onForbidden}:{
 client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<ReturnPaymentEvidencePage>();
 const [lastCursor,setLastCursor]=useState<Cursor>();
 const [loading,setLoading]=useState(false);
 const [error,setError]=useState('');
 const [feedback,setFeedback]=useState('');
 const [attesting,setAttesting]=useState(false);
 const [refundRow,setRefundRow]=useState<ReturnPaymentEvidence>();
 const writing=useRef(false);
 const sequence=useRef(0);
 const load=useCallback(async(cursor?:Cursor)=>{
  const request=++sequence.current;
  setRefundRow(undefined);setLastCursor(cursor);setLoading(true);setError('');setFeedback('');setPage(undefined);
  try{
   const result=await client.operatorReturnPaymentEvidence(session,cursor,true);
   if(sequence.current===request){setPage(result);return result;}
  }catch(e){
   if(sequence.current!==request)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    setPage(undefined);setRefundRow(undefined);
    handleScopedError(e);
    if(e.status===403)setError('لا تتوفر صلاحية قراءة أدلة الدفع للمرتجعات لهذا الحساب.');
   }
   else setError('تعذّر قراءة أدلة الدفع للمرتجعات. أعد القراءة أو ارجع إلى أحدث الفحوص.');
  }finally{if(sequence.current===request)setLoading(false)}
 },[client,session,handleScopedError]);

 useEffect(()=>{
  void load();
  return ()=>{sequence.current++}
 },[load]);

 async function attest(row:ReturnPaymentEvidence){
  if(!row.attestation||row.attestation.state==='recorded'||writing.current||loading)return;
  const version=row.attestation.version;
  const active=sequence.current;
  writing.current=true;setAttesting(true);setFeedback('');
  try{
   const receipt=await client.attestReturnPaymentEvidence(session,row.orderId,row.itemId,version,!!row.coupon,row.measuredQuantity);
   if(active!==sequence.current)return;
   setPage(current=>current&&({...current,items:current.items.map(item=>
    item.orderId===row.orderId&&item.itemId===row.itemId?{...item,attestation:receipt}:item)}));
   setFeedback('تم توثيق مراجعة هذه النسخة من الأدلة.');
  }catch(e){
   if(active!==sequence.current)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    setPage(undefined);setRefundRow(undefined);
    handleScopedError(e);
    if(e.status===403)setError('لا تتوفر صلاحية توثيق مراجعة أدلة الدفع لهذا الحساب.');
    return;
   }
   const current=await load(lastCursor);
   const recovered=current?.items.find(item=>item.orderId===row.orderId&&item.itemId===row.itemId)?.attestation;
   if(recovered?.version===version&&recovered.state==='recorded')setFeedback('تم التحقق من توثيق المراجعة دون تكرار الإجراء.');
   else if(e instanceof ServiceError&&e.status===409)setFeedback('تغيّرت الأدلة. راجع النسخة المحدّثة قبل التوثيق.');
   else setFeedback('لم يتأكد توثيق المراجعة. تحقّق من الأدلة الحالية قبل إعادة المحاولة.');
  }finally{writing.current=false;setAttesting(false)}
 }
 const tail=page?.items.at(-1);
 return <Card title="أدلة الدفع للمرتجعات المفحوصة">
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">
    هذه قراءة لدفتر الأستاذ الداخلي، وليست إثبات دفع من مزوّد خارجي أو قرار استرداد.
   </Typography.Text>
   <Space wrap>
    <Button disabled={loading||attesting} onClick={()=>void load()}>أحدث الفحوص</Button>
    {error?<Button disabled={loading||attesting} onClick={()=>void load(lastCursor)}>إعادة القراءة</Button>:null}
    {page?.more&&tail?<Button disabled={loading||attesting} onClick={()=>void load({orderId:tail.orderId,itemId:tail.itemId})}>عرض نتائج أقدم</Button>:null}
   </Space>
   {feedback?<Typography.Text role="status">{feedback}</Typography.Text>:null}
   {error?<Alert type="error" showIcon title={error}/>:null}
   {loading?<Typography.Text role="status">جارٍ قراءة أدلة الدفع…</Typography.Text>:null}
   {page?<Table<ReturnPaymentEvidence> rowKey={row=>`${row.orderId}:${row.itemId}`} dataSource={page.items}
    pagination={false} size="small" scroll={{x:'max-content'}} locale={{emptyText:'لا توجد مرتجعات مفحوصة في هذه الصفحة.'}}
    columns={[
     {title:'الطلب والمتجر',render:(_,row)=>`طلب ${row.orderId} · متجر ${row.storeId}`},
     {title:'الصنف والكمية',render:(_,row)=>row.measuredQuantity?
      `${row.title} · ${row.measuredQuantity.requestedBase} ${row.measuredQuantity.baseUnit} مستلمة بالكامل`:
      `${row.title} · ${row.returnedQuantity} من ${row.soldQuantity} ${row.unit}`},
     {title:'الفحص',render:(_,row)=>`${inspectedLabels[row.condition]} · ${row.reason==='wrong_item'?'بلاغ صنف مختلف':'بلاغ صنف تالف'}`},
     {title:'المبالغ الأصلية',render:(_,row)=><Space orientation="vertical" size={0}>
      <span>البند قبل الخصم {formatMoney(row.lineTotalMinor,row.currency)}</span>
      {row.measuredQuantity?<><span>السعر لكل {row.measuredQuantity.basisBase} {row.measuredQuantity.baseUnit} · {formatMoney(row.measuredQuantity.rateMinor,row.currency)}</span>
       <span>إصدار العرض {row.measuredQuantity.offerRevision}</span></>:null}
      {row.coupon?<><span>إجمالي الطلب قبل الخصم {formatMoney(row.coupon.subtotalMinor,row.currency)}</span>
       <span>قسيمة التاجر {row.coupon.code} · {row.coupon.title}</span>
       <span>{row.coupon.discountType==='fixed_minor'?formatMoney(row.coupon.discountValue,row.currency):
        `${row.coupon.discountValue/100}%`} · خصم محسوب {formatMoney(row.coupon.discountMinor,row.currency)}</span>
       <details><summary>بنود الطلب المسجّلة</summary>
        {row.coupon.lines.map(line=><div key={line.itemId}>{line.title} · {line.quantity} {line.unit} × {formatMoney(line.unitPriceMinor,row.currency)} · {formatMoney(line.lineTotalMinor,row.currency)}</div>)}
       </details></>:null}
      <span>{row.coupon?'إجمالي الطلب بعد الخصم':'إجمالي الطلب'} {formatMoney(row.orderTotalMinor,row.currency)}</span>
      {row.paymentAllocation?<Space orientation="vertical" size="small">
       <span>حصة الرصيد الداخلي {formatMoney(row.paymentAllocation.walletMinor,row.currency)}</span>
       <span>حصة النقد {formatMoney(row.paymentAllocation.cashMinor,row.currency)}</span>
       {row.refundAllocationPreview?<Space orientation="vertical" size={0}>
        <Typography.Text strong>تقدير توزيع المرتجع للمراجعة</Typography.Text>
        <span>الإجمالي {formatMoney(row.refundAllocationPreview.amountMinor,row.currency)}</span>
        <span>من الرصيد {formatMoney(row.refundAllocationPreview.walletMinor,row.currency)}</span>
        <span>من النقد {formatMoney(row.refundAllocationPreview.cashMinor,row.currency)}</span>
       </Space>:null}
       {row.paymentAllocation.collectionEntryId!==null?<span>مرجع تحصيل النقد #{row.paymentAllocation.collectionEntryId}</span>:null}
      </Space>:null}
     </Space>},
     {title:'الدفع',render:(_,row)=><Tag color={row.paymentState==='evidence_conflict'?'error':'default'}>{paymentLabels[row.paymentState]}</Tag>},
     {title:'مراجعة الأدلة',render:(_,row)=>{
      const state=row.attestation?.state;
      if(state==='recorded')return <Tag color="success">موثّقة لهذه النسخة</Tag>;
      if(!state)return <Typography.Text type="secondary">المراجعة غير متاحة</Typography.Text>;
      return <Space wrap>
       {state==='changed'?<Tag color="warning">تغيّرت الأدلة منذ المراجعة</Tag>:null}
       <Popconfirm title="توثيق مراجعة هذه الأدلة؟" description={row.measuredQuantity?`أؤكد مراجعة استلام ${row.measuredQuantity.requestedBase} ${row.measuredQuantity.baseUnit} بالكامل وسعر ${formatMoney(row.measuredQuantity.rateMinor,row.currency)} لكل ${row.measuredQuantity.basisBase} ${row.measuredQuantity.baseUnit} وإجمالي ${formatMoney(row.measuredQuantity.amountMinor,row.currency)}. لا يوافق التوثيق على الاسترداد.`:
        row.paymentAllocation?"أؤكد مراجعة حصتي النقد والرصيد ومراجع الدفع. لا يوافق هذا الإجراء على الاسترداد.":
        row.coupon?"أؤكد مراجعة القسيمة وبنود الطلب ومبالغ الدفع. لا يوافق هذا الإجراء على الاسترداد.":"لا يوافق هذا الإجراء على الاسترداد ولا يغيّر أي مبلغ."}
        okText="تأكيد التوثيق" cancelText="رجوع" onConfirm={()=>attest(row)}>
        <Button disabled={loading||attesting}>توثيق المراجعة</Button>
       </Popconfirm>
      </Space>;
     }},
     {title:'الاسترداد',render:(_,row)=>row.paymentState==='settled'&&row.attestation?.state==='recorded'?
      row.paymentAllocation?
       <Typography.Text type="secondary">{row.refundAllocationPreview?'التوزيع للمراجعة فقط. يتطلب الاسترداد توثيق معالجة حصة النقد.':'تعذّر تحديد توزيع دقيق قابل للمراجعة آليًا. أحل الحالة إلى Finance.'}</Typography.Text>:
       <Button disabled={loading||attesting} onClick={()=>setRefundRow(row)}>مراجعة الاسترداد</Button>:null},
     {title:'مراجع القيود',render:(_,row)=>{
      const refs=[row.holdEntryId===null?null:`حجز #${row.holdEntryId}`,row.releaseEntryId===null?null:`فك حجز #${row.releaseEntryId}`,row.settlementEntryId===null?null:`تسوية #${row.settlementEntryId}`].filter(Boolean);
      return refs.length?refs.join(' · '):'لا يوجد مرجع';
     }},
    ]}/>:null}
   {refundRow?<Modal open footer={null} title="مراجعة الاسترداد" closable={false} keyboard={false} mask={{closable:false}}>
    <InspectedWalletRefundPanel key={`${refundRow.orderId}:${refundRow.itemId}`} client={client} session={session}
    orderId={refundRow.orderId} itemId={refundRow.itemId} title={refundRow.title} onUnauthorized={onUnauthorized}
    partial={refundRow.returnedQuantity<refundRow.soldQuantity||(refundRow.coupon?refundRow.coupon.lineCount>1:refundRow.lineTotalMinor<refundRow.orderTotalMinor)} soldQuantity={refundRow.soldQuantity}
    returnedQuantity={refundRow.returnedQuantity}
    onForbidden={onForbidden} onClose={()=>setRefundRow(undefined)}/>
   </Modal>:null}
  </Space>
 </Card>;
}
