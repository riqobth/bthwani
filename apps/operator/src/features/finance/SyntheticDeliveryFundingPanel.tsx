import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Statistic,Typography} from 'antd';
import {formatMoney,moneyInputText,parseMoneyInput,ServiceError,type ProductClient,type Session,
 type SyntheticDeliveryFundingState,type SyntheticDeliveryFundingUpdate} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ProductClient;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};

export function SyntheticDeliveryFundingPanel(props:Props){
 return <OperatorWriteScope {...props} active>{scope=><FundingWorkspace {...props} scope={scope}/>}</OperatorWriteScope>;
}

function FundingWorkspace({client,session,scope,onUnauthorized,onForbidden}:Props&{scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [state,setState]=useState<SyntheticDeliveryFundingState>(),[amount,setAmount]=useState('');
 const [pending,setPending]=useState<SyntheticDeliveryFundingUpdate>(),[review,setReview]=useState<SyntheticDeliveryFundingUpdate>();
 const [message,setMessage]=useState(''),[failed,setFailed]=useState(false),[busy,setBusy]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const lock=useRef(false),key='bthwani.operator.synthetic-delivery-funding.v1.'+scope;
 useEffect(()=>{
  try{
   const saved=localStorage.getItem(key);
   if(saved){
    const command=JSON.parse(saved) as SyntheticDeliveryFundingUpdate;
    if(typeof command.requestId!=='string'||!Number.isSafeInteger(command.expectedRevision)||!Number.isSafeInteger(command.capMinor))throw Error();
    setPending(command);
   }
  }catch{setMessage('تعذر قراءة الطلب المحفوظ. تحقق من تخزين المتصفح قبل التعديل.');setFailed(true)}
 },[key]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry reloads the current funding state.
 useEffect(()=>{
  let live=true;setState(undefined);setFailed(false);
  void client.readSyntheticDeliveryFunding(session).then(v=>{
   if(live){setState(v);setAmount(moneyInputText(v.capMinor,v.currency)??'')}
  },e=>{if(live){handle(e);setFailed(true)}});
  return()=>{live=false};
 },[client,session,attempt,handle]);
 async function submit(command:SyntheticDeliveryFundingUpdate){
  if(lock.current)return;
  const current=capture();lock.current=true;setBusy(true);setReview(undefined);setMessage('');
  try{
   localStorage.setItem(key,JSON.stringify(command));setPending(command);
   const next=await client.setSyntheticDeliveryFunding(session,command);
   localStorage.removeItem(key);
   if(current()){setPending(undefined);setState(next);setAmount(moneyInputText(next.capMinor,next.currency)??'');setMessage('تم حفظ الميزانية التجريبية.')}
  }catch(e){
   if(current()){
    handle(e);
    if(e instanceof ServiceError&&[400,404,409].includes(e.status)){
     localStorage.removeItem(key);setPending(undefined);setMessage('رُفض الطلب. راجع الميزانية المحجوزة والإصدار الحالي.');setAttempt(v=>v+1);
    }else setMessage('لم تتأكد النتيجة. أعد إرسال الطلب المحفوظ بعد استعادة الاتصال.');
   }
  }finally{lock.current=false;if(current())setBusy(false)}
 }
 const parsed=state?parseMoneyInput(amount,state.currency):null;
 const valid=!!state&&parsed!==null&&parsed>=Math.max(1,state.reservedMinor)&&parsed!==state.capMinor;
 function prepare(){
  if(!state||!valid||parsed===null||pending)return;
  setReview({requestId:crypto.randomUUID(),expectedRevision:state.revision,capMinor:parsed});
 }
 return <Space orientation="vertical" size="middle" style={{width:'100%'}} data-testid="synthetic-delivery-funding">
  <Typography.Title level={3}>ميزانية اشتراكات التوصيل التجريبية</Typography.Title>
  <Typography.Paragraph>ميزانية محلية افتراضية لرعاية رسوم التوصيل المشمولة. لا تُفعّل دفعًا أو تمويلًا حقيقيًا.</Typography.Paragraph>
  {failed?<Alert type="warning" title="تعذر قراءة الميزانية التجريبية."/>:null}
  {message?<Alert type="info" title={message}/>:null}
  {state?<>
   <Space wrap>
    <Card size="small"><Statistic title="الميزانية" value={formatMoney(state.capMinor,state.currency)}/></Card>
    <Card size="small"><Statistic title="التمويل المحجوز والمستهلك" value={formatMoney(state.reservedMinor,state.currency)}/></Card>
    <Card size="small"><Statistic title="المتاح" value={formatMoney(state.capMinor-state.reservedMinor,state.currency)}/></Card>
   </Space>
   <Typography.Text>لا يمكن خفض الميزانية دون التمويل المحجوز والمستهلك. الإصدار {state.revision}.</Typography.Text>
   <Space wrap>
    <label htmlFor="synthetic-delivery-cap">الميزانية الجديدة بعملة YER</label>
    <Input id="synthetic-delivery-cap" inputMode="decimal" value={amount} disabled={busy||!!pending}
     onChange={e=>{setAmount(e.target.value);setReview(undefined)}}/>
    <Button disabled={!valid||busy||!!pending} onClick={prepare}>مراجعة الميزانية</Button>
   </Space>
   {review?<Card size="small" title="تأكيد تعديل الميزانية">
    <Typography.Paragraph>تغيير الميزانية إلى {formatMoney(review.capMinor,state.currency)}.</Typography.Paragraph>
    <Space><Button type="primary" onClick={()=>void submit(review)}>تأكيد التعديل</Button><Button onClick={()=>setReview(undefined)}>إلغاء</Button></Space>
   </Card>:null}
  </>:null}
  {pending?<Button loading={busy} onClick={()=>void submit(pending)}>إعادة إرسال الطلب المحفوظ</Button>:null}
  <Button disabled={busy} onClick={()=>setAttempt(v=>v+1)}>تحديث الميزانية</Button>
 </Space>;
}
