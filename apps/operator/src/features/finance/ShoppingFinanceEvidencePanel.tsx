import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Divider,Space,Typography} from 'antd';
import {formatMoney,type productClient,type Session,type ShoppingFinanceEvidencePage} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/experience';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;
 onUnauthorized:()=>void;onForbidden:()=>void};
export function ShoppingFinanceEvidencePanel({client,session,active,onUnauthorized,onForbidden}:Props){
 const {capture,handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [before,setBefore]=useState<number>(),[history,setHistory]=useState<(number|undefined)[]>([]);
 const [read,setRead]=useState<{client:typeof client;session:Session;before?:number;page:ShoppingFinanceEvidencePage;at:string}>();
 const [error,setError]=useState(false),[loading,setLoading]=useState(false);
 const generation=useRef(0);
 const load=useCallback(async()=>{
  const current=capture(),n=++generation.current;
  setLoading(true);setError(false);
  try{
   const page=await client.operatorShoppingFinanceEvidence(session,before);
   if(current()&&n===generation.current)setRead({client,session,before,page,at:new Date().toISOString()});
  }catch(e){
   if(current()&&n===generation.current){
    setRead(undefined);setError(true);handle(e);
   }
  }finally{if(current()&&n===generation.current)setLoading(false)}
 },[client,session,before,capture,handle]);
 useEffect(()=>{
  if(active)void load();
  return()=>{generation.current++};
 },[active,load]);
 const page=read?.client===client&&read.session===session&&read.before===before?read:undefined;
 return <Card role="region" aria-label="أدلة التسوق العالمي" title="أدلة التسوق العالمي" size="small">
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text>توضح القائمة العروض المقبولة وحالة العهدة. يتطلب التسليم سياسة مالية معتمدة قبل أي قيد.</Typography.Text>
   {error?<Alert type="warning" showIcon title="تعذر قراءة الأدلة المالية."/>:null}
   {page?<Typography.Text type="secondary">{'وقت استلام القراءة · '+formatProductDateTime(page.at)}</Typography.Text>:null}
   {page?.page.items.length===0?<Typography.Text type="secondary">لا توجد أدلة تسليم أو إرجاع في هذه الصفحة.</Typography.Text>:null}
   {page?.page.items.map(i=><div key={i.evidenceId}>
    <Divider/>
    <Space orientation="vertical">
     <Typography.Text strong>{'طلب '+i.requestId+' · '+(i.outcome==='delivered'?'تسليم مؤكد':'عاد إلى المركز')}</Typography.Text>
     <Typography.Text>{i.settlementState==='policy_required'?'التسوية تنتظر سياسة مالية معتمدة':'لم يُسلّم في هذه المحاولة؛ لا تُستنتج تسوية من الإرجاع'}</Typography.Text>
     <Typography.Text type="secondary">{'عرض '+i.quoteRevision+' · مجموعة '+i.groupId+' · محاولة شراء '+i.purchaseAttemptId+' · استلام '+i.hubReceiptId}</Typography.Text>
     <Typography.Text>{'المنتج '+formatMoney(i.productMinor,i.currency)+' · الشحن الدولي '+formatMoney(i.internationalShipMinor,i.currency)}</Typography.Text>
     <Typography.Text>{'الرسوم '+formatMoney(i.dutiesFeesMinor,i.currency)+' · التوصيل المحلي '+formatMoney(i.localDeliveryMinor,i.currency)}</Typography.Text>
     <Typography.Text type="secondary">{formatProductDateTime(i.occurredAt)}</Typography.Text>
    </Space>
   </div>)}
   <Space wrap>
    <Button loading={loading} onClick={()=>void load()}>تحديث الأدلة</Button>
    <Button disabled={loading||!history.length} onClick={()=>{const p=history.at(-1);setHistory(h=>h.slice(0,-1));setBefore(p)}}>الصفحة السابقة</Button>
    <Button disabled={loading||!page?.page.next} onClick={()=>{if(page?.page.next){setHistory(h=>[...h,before]);setBefore(page.page.next)}}}>أدلة أقدم</Button>
   </Space>
  </Space>
 </Card>;
}
