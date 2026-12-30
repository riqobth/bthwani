import {useEffect,useState} from 'react';
import {Alert,Button,Space,Typography} from 'antd';
import {Link} from 'react-router';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {operatorDestination} from '../../ui/operator-destination';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {OrderCancellationPolicySummary} from './OrderCancellationPolicyPanel';

type Props={client:ReturnType<typeof productClient>;session:Session;orderId:number;
 onUnauthorized:()=>void;onForbidden:()=>void};
type Scope=Pick<Props,'client'|'session'|'orderId'>;

export function OrderCancellationPolicyContext({client,session,orderId,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [attempt,setAttempt]=useState(0);
 const [entry,setEntry]=useState<(Scope&{attempt:number;result:
  {ok:true;captured:Awaited<ReturnType<typeof client.operatorOrderCancellationPolicy>>;
   current:Awaited<ReturnType<typeof client.operatorCancellationPolicy>>}|{ok:false;forbidden:boolean}})>();
 useEffect(()=>{
  let active=true;
  const refresh=()=>setAttempt(n=>n+1);
  const visible=()=>{if(document.visibilityState==='visible')refresh()};
  window.addEventListener('focus',refresh);
  document.addEventListener('visibilitychange',visible);
  void Promise.all([client.operatorOrderCancellationPolicy(session,orderId),client.operatorCancellationPolicy(session)]).then(
   ([captured,current])=>{if(active)setEntry({client,session,orderId,attempt,result:{ok:true,captured,current}})},
   error=>{if(active){handle(error);setEntry({client,session,orderId,attempt,
    result:{ok:false,forbidden:error instanceof ServiceError&&error.status===403}})}}
  );
  return ()=>{
   active=false;
   window.removeEventListener('focus',refresh);
   document.removeEventListener('visibilitychange',visible);
  };
 },[client,session,orderId,attempt,handle]);
 const result=entry?.client===client&&entry.session===session&&entry.orderId===orderId&&entry.attempt===attempt?entry.result:undefined;
 if(!result)return <Typography.Text role="status">جارٍ تحميل سياسة الإلغاء…</Typography.Text>;
 if(!result.ok)return <Alert type="warning" showIcon title={result.forbidden?
  'لا تتوفر صلاحية عرض سياسة الإلغاء.':'تعذّر تحميل سياسة الإلغاء.'}
  action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة تحميل سياسة الإلغاء</Button>}/>;
 return <Space orientation="vertical" size="small">
  <Typography.Text strong>سياسة الإلغاء المحفوظة للطلب</Typography.Text>
  {result.captured.policy?<OrderCancellationPolicySummary policy={result.captured.policy}/>:
   <Typography.Text type="secondary">لم تكن هناك سياسة إلغاء منشورة عند إنشاء الطلب.</Typography.Text>}
  <Typography.Text strong>سياسة الإلغاء الحالية للطلبات الجديدة</Typography.Text>
  {result.current?<OrderCancellationPolicySummary policy={result.current}/>:
   <Typography.Text type="secondary">لم تُنشر سياسة إلغاء بعد.</Typography.Text>}
  <Link to={operatorDestination('order-monitor',undefined,undefined,undefined,'cancellation-conditions')}>
   إدارة سياسة إلغاء طلبات المتاجر
  </Link>
 </Space>;
}
