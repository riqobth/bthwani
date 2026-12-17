import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Space,Table,Tag,Typography} from 'antd';
import {ServiceError,type ReturnPaymentEvidence,type ReturnPaymentEvidencePage,type Session,type productClient} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
type Cursor={orderId:number;itemId:number};
const paymentLabels:Record<ReturnPaymentEvidence['paymentState'],string>={
 not_required:'لم يتطلب دفعًا',
 no_evidence:'لا يوجد قيد دفع داخلي',
 held:'حجز داخلي قائم',
 released:'فُك الحجز الداخلي',
 settled:'تسوية داخلية مثبتة',
 evidence_conflict:'تعارض في أدلة الدفع',
};
const inspectedLabels:Record<ReturnPaymentEvidence['condition'],string>={
 damaged:'تالف',different_item:'صنف مختلف',apparently_intact:'سليم ظاهريًا',inconclusive:'تعذّر تحديد الحالة',
};

export function ReturnPaymentEvidencePanel({client,session,onUnauthorized,onForbidden}:{
 client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const [page,setPage]=useState<ReturnPaymentEvidencePage>();
 const [lastCursor,setLastCursor]=useState<Cursor>();
 const [loading,setLoading]=useState(false);
 const [error,setError]=useState('');
 const sequence=useRef(0);
 const load=useCallback(async(cursor?:Cursor)=>{
  const request=++sequence.current;
  setLastCursor(cursor);setLoading(true);setError('');setPage(undefined);
  try{
   const result=await client.operatorReturnPaymentEvidence(session,cursor);
   if(sequence.current===request)setPage(result);
  }catch(e){
   if(sequence.current!==request)return;
   if(e instanceof ServiceError&&e.status===401)onUnauthorized();
   else if(e instanceof ServiceError&&e.status===403)onForbidden();
   else setError('تعذّر قراءة أدلة الدفع للمرتجعات. أعد القراءة أو ارجع إلى أحدث الفحوص.');
  }finally{if(sequence.current===request)setLoading(false)}
 },[client,session,onUnauthorized,onForbidden]);

 useEffect(()=>{
  void load();
  return ()=>{sequence.current++}
 },[load]);

 const tail=page?.items.at(-1);
 return <Card title="أدلة الدفع للمرتجعات المفحوصة">
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">
    هذه قراءة لدفتر الأستاذ الداخلي، وليست إثبات دفع من مزوّد خارجي أو قرار استرداد.
   </Typography.Text>
   <Space wrap>
    <Button disabled={loading} onClick={()=>void load()}>أحدث الفحوص</Button>
    {error?<Button disabled={loading} onClick={()=>void load(lastCursor)}>إعادة القراءة</Button>:null}
    {page?.more&&tail?<Button disabled={loading} onClick={()=>void load({orderId:tail.orderId,itemId:tail.itemId})}>عرض نتائج أقدم</Button>:null}
   </Space>
   {error?<Alert type="error" showIcon title={error}/>:null}
   {loading?<Typography.Text role="status">جارٍ قراءة أدلة الدفع…</Typography.Text>:null}
   {page?<Table<ReturnPaymentEvidence> rowKey={row=>row.orderId+':'+row.itemId} dataSource={page.items}
    pagination={false} size="small" scroll={{x:'max-content'}} locale={{emptyText:'لا توجد مرتجعات مفحوصة في هذه الصفحة.'}}
    columns={[
     {title:'الطلب والمتجر',render:(_,row)=>`طلب ${row.orderId} · متجر ${row.storeId}`},
     {title:'الصنف والكمية',render:(_,row)=>`${row.title} · ${row.returnedQuantity} من ${row.soldQuantity} ${row.unit}`},
     {title:'الفحص',render:(_,row)=>`${inspectedLabels[row.condition]} · ${row.reason==='wrong_item'?'بلاغ صنف مختلف':'بلاغ صنف تالف'}`},
     {title:'المبالغ الأصلية',render:(_,row)=>`البند: ${row.lineTotalMinor} ${row.currency} · الطلب: ${row.orderTotalMinor} ${row.currency}`},
     {title:'الدفع الداخلي',render:(_,row)=><Tag color={row.paymentState==='evidence_conflict'?'error':'default'}>{paymentLabels[row.paymentState]}</Tag>},
     {title:'مراجع القيود',render:(_,row)=>{
      const refs=[row.holdEntryId===null?null:`حجز #${row.holdEntryId}`,row.releaseEntryId===null?null:`فك حجز #${row.releaseEntryId}`,row.settlementEntryId===null?null:`تسوية #${row.settlementEntryId}`].filter(Boolean);
      return refs.length?refs.join(' · '):'لا يوجد مرجع';
     }},
    ]}/>:null}
  </Space>
 </Card>;
}
