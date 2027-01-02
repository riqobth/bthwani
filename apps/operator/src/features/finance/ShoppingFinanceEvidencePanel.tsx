import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Divider,Space,Typography} from 'antd';
import {formatMoney,type productClient,type Session,type ShoppingFinanceEvidencePage} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {Link} from 'react-router';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;
 evidenceId?:number;focusKey?:string;onUnauthorized:()=>void;onForbidden:()=>void};
export function ShoppingFinanceEvidencePanel({client,session,active,evidenceId,focusKey,onUnauthorized,onForbidden}:Props){
 const {capture,handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const section=useRef<HTMLDivElement>(null);
 useEffect(()=>{
  if(!active||!focusKey)return;
  const frame=requestAnimationFrame(()=>{
   section.current?.scrollIntoView({block:'start'});
   section.current?.focus({preventScroll:true});
  });
  return()=>cancelAnimationFrame(frame);
 },[active,focusKey]);
 const [before,setBefore]=useState<number>(),[history,setHistory]=useState<(number|undefined)[]>([]);
 const cursor=evidenceId===undefined?before:evidenceId===Number.MAX_SAFE_INTEGER?undefined:evidenceId+1;
 const [read,setRead]=useState<{client:typeof client;session:Session;cursor?:number;page:ShoppingFinanceEvidencePage;at:string}>();
 const [error,setError]=useState(false),[loading,setLoading]=useState(false);
 const generation=useRef(0);
 const [clearing,setClearing]=useState<number>();
 async function clear(id:number){
  const current=capture();setClearing(id);setError(false);
  try{await client.clearShoppingDelivery(session,id);if(current())await load()}
  catch(e){if(current()){handle(e);await load();setError(true)}}
  finally{if(current())setClearing(undefined)}
 }
 const load=useCallback(async()=>{
  const current=capture(),n=++generation.current;
  setLoading(true);setError(false);
  try{
   const page=await client.operatorShoppingFinanceEvidence(session,cursor);
   if(current()&&n===generation.current)setRead({client,session,cursor,page,at:new Date().toISOString()});
  }catch(e){
   if(current()&&n===generation.current){
    setRead(undefined);setError(true);handle(e);
   }
  }finally{if(current()&&n===generation.current)setLoading(false)}
 },[client,session,cursor,capture,handle]);
 useEffect(()=>{
  if(active)void load();
  return()=>{generation.current++};
 },[active,load]);
 const page=read?.client===client&&read.session===session&&read.cursor===cursor?read:undefined;
 const items=evidenceId===undefined?page?.page.items:page?.page.items.filter(i=>i.evidenceId===evidenceId);
 return <div ref={section} tabIndex={-1}><Card role="region" aria-label="أدلة التسوق العالمي" title="أدلة التسوق العالمي" size="small">
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text>توضح القائمة العروض المقبولة وحالة العهدة. يتطلب التسليم سياسة مالية معتمدة قبل أي قيد.</Typography.Text>
   {error?<Alert type="warning" showIcon title="تعذر قراءة الأدلة المالية."/>:null}
   {page?<Typography.Text type="secondary">{'وقت استلام القراءة · '+formatProductDateTime(page.at)}</Typography.Text>:null}
   {items?.length===0?<Typography.Text type="secondary">{evidenceId===undefined?'لا توجد أدلة تسليم أو إرجاع في هذه الصفحة.':'لم يظهر دليل التسليم المطلوب في القراءة الحالية.'}</Typography.Text>:null}
   {items?.map(i=><div key={i.evidenceId}>
    <Divider/>
    <Space orientation="vertical">
     <Typography.Text strong>{'دليل '+i.evidenceId+' · طلب '+i.requestId+' · '+(i.outcome==='delivered'?'تسليم مؤكد':'عاد إلى المركز')}</Typography.Text>
     <Typography.Text>{i.settlementState==='policy_required'?'بانتظار الترحيل إلى المقاصة':i.settlementState==='clearing_recorded'?'رُحّل المبلغ إلى المقاصة':'لم يُسلّم في هذه المحاولة؛ لا تُستنتج تسوية من الإرجاع'}</Typography.Text>
     <Typography.Text type="secondary">{'عرض '+i.quoteRevision+' · مجموعة '+i.groupId+' · محاولة شراء '+i.purchaseAttemptId+' · استلام '+i.hubReceiptId}</Typography.Text>
     <Typography.Text>{'المنتج '+formatMoney(i.productMinor,i.currency)+' · الشحن الدولي '+formatMoney(i.internationalShipMinor,i.currency)}</Typography.Text>
     <Typography.Text>{'الرسوم '+formatMoney(i.dutiesFeesMinor,i.currency)+' · التوصيل المحلي '+formatMoney(i.localDeliveryMinor,i.currency)}</Typography.Text>
     <Typography.Text type="secondary">{formatProductDateTime(i.occurredAt)}</Typography.Text>
     {i.settlementState==='policy_required'?<Button loading={clearing===i.evidenceId} disabled={clearing!==undefined}
      onClick={()=>void clear(i.evidenceId)}>ترحيل دفعات الطلب إلى المقاصة</Button>:null}
    </Space>
   </div>)}
   <Space wrap>
    <Button loading={loading} onClick={()=>void load()}>تحديث الأدلة</Button>
    {evidenceId!==undefined?<Link to="/ledger?view=shopping-evidence">عرض جميع الأدلة</Link>:<>
     <Button disabled={loading||!history.length} onClick={()=>{const p=history.at(-1);setHistory(h=>h.slice(0,-1));setBefore(p)}}>الصفحة السابقة</Button>
     <Button disabled={loading||!page?.page.next} onClick={()=>{if(page?.page.next){setHistory(h=>[...h,before]);setBefore(page.page.next)}}}>أدلة أقدم</Button>
    </>}
   </Space>
  </Space>
 </Card></div>;
}
