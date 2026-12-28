import {useEffect,useState} from 'react';
import {Alert,Button,Card,Flex,Typography} from 'antd';
import {formatMoney,ServiceError,type productClient,type Session,type ShoppingFinanceEvidencePage,
 type OperatorOrderMonitorFilters} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {spacing} from '@bthwani/design-system';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import type {OperatorSectionView} from '../../ui/operator-destination';
import {shoppingAttention} from './shopping-attention';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;refresh:number;
 onUnauthorized:()=>void;onForbidden:()=>void;
 onNavigate:(key:string,id?:number,storeId?:number,status?:OperatorOrderMonitorFilters['status'],view?:OperatorSectionView)=>void};

export function ShoppingAttention({client,session,active,refresh,onNavigate,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [attempt,setAttempt]=useState(0);
 const [snapshot,setSnapshot]=useState<{client:typeof client;session:Session;page?:ShoppingFinanceEvidencePage;
  at?:string;error?:'denied'|'failed'}>();
 useEffect(()=>{
  void refresh;void attempt;
  if(!active){setSnapshot(undefined);return}
  let live=true,generation=0,timer:ReturnType<typeof setTimeout>|undefined;
  const stop=()=>{generation++;if(timer)clearTimeout(timer)};
  async function load(){
   if(document.visibilityState==='hidden')return;
   const current=++generation;
   try{
    const page=await client.operatorShoppingFinanceEvidence(session,undefined,'policy_required');
    if(live&&current===generation)setSnapshot({client,session,page,at:new Date().toISOString()});
   }catch(error){
    if(!live||current!==generation)return;
    const denied=error instanceof ServiceError&&[401,403].includes(error.status);
    setSnapshot({client,session,error:denied?'denied':'failed'});
    if(denied)handle(error);
   }finally{
    if(live&&current===generation)timer=setTimeout(()=>void load(),30000);
   }
  }
  function visibilityChanged(){
   stop();
   if(document.visibilityState==='hidden')setSnapshot(undefined);
   else void load();
  }
  document.addEventListener('visibilitychange',visibilityChanged);
  setSnapshot(undefined);
  void load();
  return()=>{live=false;stop();document.removeEventListener('visibilitychange',visibilityChanged)};
 },[client,session,active,refresh,attempt,handle]);
 const current=active&&snapshot?.client===client&&snapshot.session===session?snapshot:undefined;
 const attention=current?.page?shoppingAttention(current.page):undefined;
 if(!active)return null;
 return <Card role="region" aria-label="متابعة عهدة التسوق" title="متابعة عهدة التسوق"
  extra={<Button onClick={()=>setAttempt(n=>n+1)}>تحديث العهدة</Button>}>
  {current?.error?<Alert type="warning" showIcon title={current.error==='denied'?'لا تتوفر صلاحية قراءة أدلة التسوق.':'تعذّر تحميل أدلة التسوق.'}
    action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   !attention?<Typography.Text role="status">جارٍ قراءة أدلة التسوق…</Typography.Text>:
   <div style={{display:'grid',gap:spacing.md}}>
    <Typography.Text type="secondary">{'مصدر القراءة: أدلة العهدة المالية · وقت الاستلام '+formatProductDateTime(current?.at??'')}</Typography.Text>
    {attention.items.length===0?<Typography.Text>لا توجد تسليمات تحتاج سياسة مالية.</Typography.Text>:null}
    {attention.items.map(item=><Flex key={item.evidenceId} align="center" justify="space-between" wrap="wrap" gap="small">
     <div><Typography.Text strong>{'طلب تسوق #'+item.requestId+' · السياسة المالية مطلوبة'}</Typography.Text>
      <div><Typography.Text type="secondary">{'إجمالي العرض المقبول '+formatMoney(item.productMinor+item.internationalShipMinor+item.dutiesFeesMinor+item.localDeliveryMinor,item.currency)+' · '+formatProductDateTime(item.occurredAt)}</Typography.Text></div></div>
     <Button onClick={()=>onNavigate('ledger',item.evidenceId,undefined,undefined,'shopping-evidence')}>مراجعة دليل التسليم #{item.evidenceId}</Button>
    </Flex>)}
    {attention.more?<Button onClick={()=>onNavigate('ledger',undefined,undefined,undefined,'shopping-evidence')}>عرض جميع أدلة التسوق</Button>:null}
   </div>}
 </Card>;
}
