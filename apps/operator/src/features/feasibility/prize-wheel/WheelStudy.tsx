import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,InputNumber,Space,Statistic,Typography} from 'antd';
import {ServiceError,type ProductClient,type Session,type SyntheticPrizeWheelBudgetUpdate,type SyntheticPrizeWheelState} from '@bthwani/api-client';
import {OperatorWriteScope} from '../../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../../session/useOperatorScopedAccess';

type Props={client:ProductClient;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function WheelStudy(props:Props){
 return <OperatorWriteScope {...props} active>{scope=><WheelWorkspace {...props} scope={scope}/>}</OperatorWriteScope>;
}
function WheelWorkspace({client,session,scope,onUnauthorized,onForbidden}:Props&{scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [state,setState]=useState<SyntheticPrizeWheelState>();
 const [failed,setFailed]=useState(false),[attempt,setAttempt]=useState(0);
 const [cap,setCap]=useState<number|null>(null),[review,setReview]=useState<SyntheticPrizeWheelBudgetUpdate>();
 const [pending,setPending]=useState<SyntheticPrizeWheelBudgetUpdate>();
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const lock=useRef(false);
 const key=`bthwani.operator.synthetic-wheel-budget.v1.${scope}`;
 useEffect(()=>{
  try{
   const raw=localStorage.getItem(key);
   if(raw){
    const cmd=JSON.parse(raw) as SyntheticPrizeWheelBudgetUpdate;
    if(typeof cmd.requestId!=='string'||!Number.isSafeInteger(cmd.expectedRevision)||!Number.isSafeInteger(cmd.budgetPoints))throw Error();
    setPending(cmd);
   }
  }catch{setMessage('تعذر قراءة الطلب المحفوظ. تحقق من تخزين المتصفح قبل التعديل.')}
 },[key]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry reloads the current budget.
 useEffect(()=>{
  let live=true;setState(undefined);setFailed(false);
  void client.readOperatorSyntheticPrizeWheel(session).then(v=>{if(live){setState(v);setCap(v.budgetPoints)}},e=>{
   if(live){handle(e);setFailed(true)}
  });
  return()=>{live=false};
 },[client,session,attempt,handle]);
 async function submit(cmd:SyntheticPrizeWheelBudgetUpdate){
  if(lock.current)return;
  const current=capture();
  lock.current=true;setBusy(true);setReview(undefined);setMessage('');
  try{
   localStorage.setItem(key,JSON.stringify(cmd));setPending(cmd);
   const next=await client.setOperatorSyntheticPrizeWheelBudget(session,cmd);
   localStorage.removeItem(key);
   if(current()){setPending(undefined);setState(next);setCap(next.budgetPoints);setMessage('تم حفظ الميزانية التجريبية.')}
  }catch(e){
   if(current()){
    handle(e);
    if(e instanceof ServiceError&&[400,409].includes(e.status)){
     localStorage.removeItem(key);setPending(undefined);setMessage('رُفض الطلب. حدّث الحالة وراجع الميزانية والنقاط الممنوحة.');
     setAttempt(v=>v+1);
    }else setMessage('لم تتأكد النتيجة. أعد إرسال الطلب نفسه بعد استعادة الاتصال.');
   }
  }finally{lock.current=false;if(current())setBusy(false)}
 }
 function prepare(){
  if(!state||cap===null||!Number.isSafeInteger(cap)||cap<Math.max(1,state.awardedPoints)||cap>1000000||cap===state.budgetPoints||pending)return;
  setReview({requestId:crypto.randomUUID(),expectedRevision:state.budgetRevision,budgetPoints:cap});
 }
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Paragraph>عجلة محلية مجانية بمشاركة واحدة لكل حساب. تُحفظ النتائج بنقاط تجريبية منفصلة عن نقاط الشراء ولا تُفعّل أموال حقيقية.</Typography.Paragraph>
  {failed?<Alert type="warning" showIcon title="تعذر قراءة العجلة التجريبية."/>:null}
  {message?<Alert type="info" showIcon title={message}/>:null}
  {state?<><Typography.Text>الاحتمالات {state.odds.map(o=>`${o.points} نقطة (${o.chancesBps/100}٪)`).join(' · ')}</Typography.Text>
   <Space wrap>
    <Card size="small"><Statistic title="الميزانية بالنقاط" value={state.budgetPoints}/></Card>
    <Card size="small"><Statistic title="النقاط الممنوحة" value={state.awardedPoints}/></Card>
    <Card size="small"><Statistic title="النقاط المتبقية" value={state.remainingPoints}/></Card>
   </Space>
   <Typography.Text>لا يمكن خفض الميزانية عن النقاط الممنوحة. تتوقف المشاركات الجديدة عند عدم كفاية المتبقي لأكبر جائزة.</Typography.Text>
   <Space wrap>
    <label htmlFor="synthetic-wheel-cap">الميزانية الجديدة بالنقاط</label>
    <InputNumber id="synthetic-wheel-cap" min={Math.max(1,state.awardedPoints)} max={1000000} precision={0} value={cap}
     disabled={busy||!!pending} onChange={v=>{setCap(v);setReview(undefined)}}/>
    <Button disabled={busy||!!pending||cap===null||cap===state.budgetPoints||cap<Math.max(1,state.awardedPoints)} onClick={prepare}>مراجعة الميزانية</Button>
   </Space>
   {review?<Card size="small" title="تأكيد تعديل الميزانية">
    <Typography.Paragraph>تغيير الميزانية من {state.budgetPoints} إلى {review.budgetPoints} نقطة تجريبية.</Typography.Paragraph>
    <Space><Button type="primary" onClick={()=>void submit(review)}>تأكيد التعديل</Button><Button onClick={()=>setReview(undefined)}>إلغاء</Button></Space>
   </Card>:null}
  </>:!failed?<Typography.Text>جارٍ تحميل حالة العجلة…</Typography.Text>:null}
  {pending?<Button loading={busy} onClick={()=>void submit(pending)}>إعادة إرسال الطلب المحفوظ</Button>:null}
  <Button disabled={busy} onClick={()=>setAttempt(v=>v+1)}>تحديث حالة العجلة</Button>
 </Space>;
}
