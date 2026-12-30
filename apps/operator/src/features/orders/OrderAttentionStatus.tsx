import {useEffect,useState} from 'react';
import {Alert,Button,Descriptions,Space,Typography} from 'antd';
import {Link} from 'react-router';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {operatorDestination} from '../../ui/operator-destination';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {OrderAttentionPolicySummary} from './OrderAttentionPolicyPanel';

type Props={client:ReturnType<typeof productClient>;session:Session;orderId:number;
 onUnauthorized:()=>void;onForbidden:()=>void};

export function OrderAttentionStatus({client,session,orderId,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [attempt,setAttempt]=useState(0);
 const [result,setResult]=useState<Awaited<ReturnType<typeof client.operatorOrderAttentionStatus>>|null>(null);
 const [error,setError]=useState('');
 useEffect(()=>{
  void attempt;
  let current=true;
  setResult(null);setError('');
  void client.operatorOrderAttentionStatus(session,orderId).then(value=>{
   if(current)setResult(value);
  },e=>{
   if(!current)return;
   if(handle(e)){
    if(e instanceof ServiceError&&e.status===403)setError('لا تتوفر صلاحية عرض متابعة هذا الطلب.');
    return;
   }
   setError('تعذّر تحميل سياسة متابعة الطلب ومواعيده.');
  });
  return ()=>{current=false};
 },[client,session,orderId,attempt,handle]);
 return <Space orientation="vertical" size="small" style={{width:'100%'}}>
  <Typography.Text strong>متابعة الطلب</Typography.Text>
  {error?<Alert type="warning" showIcon title={error} action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   !result?<Typography.Text role="status">جارٍ تحميل متابعة الطلب…</Typography.Text>:
   <>
    {result.policyVersion===null?<Alert type="info" showIcon title="لا توجد سياسة متابعة محفوظة لهذا الطلب."
     description="لن تُحسب له مواعيد التذكير والتصعيد من سياسة أحدث."/>:null}
    <Descriptions column={1} items={[
    ...(result.policyVersion===null?[]:[{key:'version',label:'إصدار السياسة المحفوظ',children:result.policyVersion}]),
    ...([
     ['eligibleAt','أهلية الدفع والمخزون'],['pickupReadyAt','جاهزية الاستلام'],
     ['reminderDueAt','موعد تذكير المتجر'],['acceptEscalationDueAt','موعد تصعيد عدم الرد'],
     ['pickupEscalationDueAt','موعد إحالة الاستلام للدعم'],
    ] as const).flatMap(([key,label])=>result[key]?[{key,label,children:formatProductDateTime(result[key])}]:[]),
    ]}/>
    {result.policyVersion!==null&&!result.reminderDueAt&&!result.acceptEscalationDueAt&&!result.pickupEscalationDueAt?
     <Typography.Text type="secondary">لا توجد مواعيد متابعة مسجلة للحالة الحالية.</Typography.Text>:null}
   </>}
  <CurrentAttentionPolicy client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
 </Space>;
}

function CurrentAttentionPolicy({client,session,onUnauthorized,onForbidden}:Omit<Props,'orderId'>){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [attempt,setAttempt]=useState(0);
 const [entry,setEntry]=useState<{client:Props['client'];session:Session;attempt:number;
  value:Awaited<ReturnType<typeof client.operatorOrderAttentionPolicy>>}|undefined>();
 const [failure,setFailure]=useState<{client:Props['client'];session:Session;attempt:number;forbidden:boolean}>();
 useEffect(()=>{
  let current=true;
  const refresh=()=>setAttempt(n=>n+1);
  const visible=()=>{if(document.visibilityState==='visible')refresh()};
  window.addEventListener('focus',refresh);
  document.addEventListener('visibilitychange',visible);
  void client.operatorOrderAttentionPolicy(session).then(value=>{
   if(current)setEntry({client,session,attempt,value});
  },error=>{
   if(!current)return;
   handle(error);
   setFailure({client,session,attempt,forbidden:error instanceof ServiceError&&error.status===403});
  });
  return ()=>{
   current=false;
   window.removeEventListener('focus',refresh);
   document.removeEventListener('visibilitychange',visible);
  };
 },[client,session,attempt,handle]);
 const matches=(x:{client:Props['client'];session:Session;attempt:number}|undefined)=>
  x?.client===client&&x.session===session&&x.attempt===attempt;
 const value=matches(entry)?entry?.value:undefined;
 if(matches(failure))return <Alert type="warning" showIcon title={failure?.forbidden?
  'لا تتوفر صلاحية عرض سياسة المتابعة الحالية.':'تعذّر تحميل سياسة المتابعة الحالية.'}
  action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة تحميل السياسة</Button>}/>;
 if(!matches(entry))return <Typography.Text role="status">جارٍ تحميل السياسة الحالية…</Typography.Text>;
 return <Space orientation="vertical" size="small">
  <Typography.Text strong>سياسة المتابعة الحالية للطلبات الجديدة</Typography.Text>
  {value?<OrderAttentionPolicySummary policy={value}/>:<Typography.Text type="secondary">لم تُضبط مدد المتابعة بعد.</Typography.Text>}
  <Link to={operatorDestination('order-monitor',undefined,undefined,undefined,'order-conditions')}>إدارة مدد متابعة طلبات المتاجر</Link>
 </Space>;
}
