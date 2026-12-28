import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Typography} from 'antd';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {ServiceError,type productClient,type OperatorExpiredOfferAttention,type Session} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import type {OperatorSectionView} from '../../ui/operator-destination';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;active:boolean;refresh:number;onUnauthorized:()=>void;onForbidden:()=>void;
 onNavigate:(key:string,id?:number,storeId?:number,status?:undefined,view?:OperatorSectionView)=>void};

export function OrderAttention({client,session,onNavigate,active,refresh,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [attempt,setAttempt]=useState(0);
 const [snapshot,setSnapshot]=useState<{client:Client;session:Session;page?:OperatorExpiredOfferAttention;
  error?:'denied'|'failed'}>();
 useEffect(()=>{
  void refresh;void attempt;
  if(!active){setSnapshot(undefined);return}
  let live=true,generation=0,timer:ReturnType<typeof setTimeout>|undefined;
  const stop=()=>{generation++;if(timer)clearTimeout(timer)};
  async function load(){
   if(document.visibilityState==='hidden')return;
   const current=++generation;
   try{
    const page=await client.operatorExpiredOfferAttention(session);
    if(live&&current===generation)setSnapshot({client,session,page});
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
  return ()=>{live=false;stop();document.removeEventListener('visibilitychange',visibilityChanged)};
 },[client,session,active,refresh,attempt,handle]);
 const current=active&&snapshot?.client===client&&snapshot.session===session?snapshot:undefined;
 if(!active)return null;
 return <Card role="region" aria-label="عروض توصيل منتهية" title="عروض توصيل منتهية" extra={<Button aria-label="تحديث عروض التوصيل" onClick={()=>setAttempt(n=>n+1)}>تحديث</Button>}>
  {current?.error?<Alert type="warning" title={current.error==='denied'?'لا تتوفر صلاحية متابعة عروض التوصيل.':'تعذر تحميل عروض التوصيل'}
    action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   !current?.page?<Typography.Text role="status">جارٍ التحميل…</Typography.Text>:
   !current.page.items.length?<Typography.Text type="secondary">لا توجد عروض منتهية للطلبات الجاهزة.</Typography.Text>:
   <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text type="secondary">الأقدم إنشاءً من طلبات التوصيل الجاهزة ذات العروض المنتهية.</Typography.Text>
    <Typography.Text type="secondary">{'مصدر القراءة: متابعة الطلبات والتوصيل · '+formatProductDateTime(current.page.asOf)}</Typography.Text>
    {current.page.items.map(row=><Button key={row.id} block onClick={()=>onNavigate('dispatch-monitor',row.id)}>
     {'الطلب #'+row.id+' · '+row.storeName+' · '+formatProductDateTime(row.createdAt)}</Button>)}
    {current.page.more?<Button onClick={()=>onNavigate('dispatch-monitor',undefined,undefined,undefined,'expired-offers')}>عرض عروض التوصيل المنتهية</Button>:null}
   </Space>}
 </Card>;
}
