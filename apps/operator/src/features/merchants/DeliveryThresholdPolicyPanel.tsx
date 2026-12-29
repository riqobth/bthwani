import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Modal,Space,Typography} from 'antd';
import {
 ServiceError,validPublishDeliveryThresholdPolicyInput,
 type DeliveryThresholdPolicy,type PublishDeliveryThresholdPolicyInput,type productClient,type Session,
} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;onUnauthorized:()=>void;onForbidden:()=>void};
export const deliveryThresholdScopeDescription='تحدد المنصة الحدود الاختيارية التي يستطيع المتجر اعتمادها. لا تُنشئ هذه السياسة اتفاقية تمويل أو تفوّض تحصيل رسوم التوصيل.';
export function DeliveryThresholdPolicyPanel(props:Props){
 return <OperatorWriteScope {...props}>{scope=><Editor {...props} scope={scope}/>}</OperatorWriteScope>;
}
function Editor({client,session,scope,onUnauthorized,onForbidden}:Props&{scope:string}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [policy,setPolicy]=useState<DeliveryThresholdPolicy>();
 const [draft,setDraft]=useState<{minimum:boolean;free:boolean}>();
 const [base,setBase]=useState(0);
 const [pending,setPending]=useState<PublishDeliveryThresholdPolicyInput|'unavailable'|null>(null);
 const [review,setReview]=useState<PublishDeliveryThresholdPolicyInput|null>(null);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState(''),[error,setError]=useState('');
 const generation=useRef(0),writing=useRef(false);
 const key=`bthwani.operator.delivery-threshold-policy.v1.${scope}`;
 function readPending():PublishDeliveryThresholdPolicyInput|'unavailable'|null{
  try{const raw=localStorage.getItem(key);if(raw===null)return null;
   const value:unknown=JSON.parse(raw);return validPublishDeliveryThresholdPolicyInput(value)?value:'unavailable';
  }catch{return 'unavailable'}
 }
 async function load(){
  const n=++generation.current;setError('');
  try{
   const saved=readPending();
   const result=await client.operatorDeliveryThresholdPolicy(session);
   if(n!==generation.current)return;
   setPolicy(result);setPending(saved);
  }catch(e){
   if(n!==generation.current)return;
   setPolicy(undefined);setDraft(undefined);setReview(null);
   if(!handle(e))setError('تعذّر تحميل سياسة حدود التوصيل.');
  }
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: the account-scoped editor remounts when its owner changes.
 useEffect(()=>{void load();return ()=>{generation.current++}},[scope]);
 function prepare(){
  if(!policy||!draft||pending||busy)return;
  if(base!==policy.version){setError('تغيّر إصدار السياسة. ألغِ المسودة وراجع الإصدار الحالي.');return}
  try{setReview({requestId:crypto.randomUUID(),expectedVersion:base,
   allowStoreMinimum:draft.minimum,allowStoreFreeThreshold:draft.free});setError('')}
  catch{setError('تعذّر إنشاء معرّف آمن للطلب.')}
 }
 async function publish(command:PublishDeliveryThresholdPolicyInput){
  if(writing.current)return;
  writing.current=true;generation.current++;setBusy(true);setError('');setMessage('');
  let sent=false;
  try{
   const saved=readPending();
   if(saved==='unavailable'||(saved&&JSON.stringify(saved)!==JSON.stringify(command)))throw new Error('Checkpoint unavailable');
   const raw=JSON.stringify(command);localStorage.setItem(key,raw);
   if(localStorage.getItem(key)!==raw)throw new Error('Checkpoint unavailable');
   setPending(command);sent=true;
   await client.publishOperatorDeliveryThresholdPolicy(session,command);
   if(localStorage.getItem(key)===raw)localStorage.removeItem(key);
   setPending(null);setDraft(undefined);setReview(null);setMessage('تم تأكيد نشر السياسة.');await load();
  }catch(e){
   setReview(null);
   if(sent&&e instanceof ServiceError&&[400,409].includes(e.status)){
    if(localStorage.getItem(key)===JSON.stringify(command))localStorage.removeItem(key);
    setPending(null);setDraft(undefined);setMessage('رُفض الطلب. راجع إصدار السياسة الحالي.');await load();
   }else{
    handle(e);setError(sent?'لم تتأكد نتيجة النشر. أعد تأكيد الطلب نفسه.':'تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');
    setPending(readPending());
   }
  }finally{writing.current=false;setBusy(false)}
 }
 const labels=(minimum:boolean,free:boolean)=><Space orientation="vertical" size="small">
  <Typography.Text>السماح بحد أدنى للمتجر · {minimum?'مسموح':'غير مسموح'}</Typography.Text>
  <Typography.Text>السماح بحد التوصيل المجاني · {free?'مسموح':'غير مسموح'}</Typography.Text>
 </Space>;
 return <Card title="سياسة حدود توصيل المتاجر" data-testid="delivery-threshold-policy"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Paragraph>{deliveryThresholdScopeDescription}</Typography.Paragraph>
  {error&&<Alert type="warning" showIcon title={error}/>}
  {message&&<Alert type="info" showIcon title={message}/>}
  {!policy&&!error&&<Typography.Text role="status">جارٍ تحميل السياسة…</Typography.Text>}
  {policy&&<><Typography.Text type="secondary">{policy.version? `الإصدار ${policy.version}`:'لم يُنشر إصدار بعد'}</Typography.Text>
   {labels(policy.allowStoreMinimum,policy.allowStoreFreeThreshold)}</>}
  {pending==='unavailable'&&<Alert type="warning" title="تعذّر قراءة محاولة النشر المحفوظة."/>}
  {pending&&pending!=='unavailable'&&<Alert type="warning" title="توجد محاولة نشر لم تتأكد نتيجتها"
   description={labels(pending.allowStoreMinimum,pending.allowStoreFreeThreshold)}
   action={<Button disabled={busy} onClick={()=>setReview(pending)}>مراجعة المحاولة</Button>}/>}
  {!draft?<Button type="primary" disabled={!policy||!!pending||busy} onClick={()=>{
   if(!policy)return;setBase(policy.version);setDraft({minimum:policy.allowStoreMinimum,free:policy.allowStoreFreeThreshold});
  }}>إنشاء إصدار سياسة</Button>:<>
   <Checkbox checked={draft.minimum} disabled={busy} onChange={e=>setDraft({...draft,minimum:e.target.checked})}>السماح بحد أدنى للمتجر</Checkbox>
   <Checkbox checked={draft.free} disabled={busy} onChange={e=>setDraft({...draft,free:e.target.checked})}>السماح بحد التوصيل المجاني</Checkbox>
   <Space><Button type="primary" disabled={busy||!!pending||!policy||base!==policy.version} onClick={prepare}>مراجعة النشر</Button>
    <Button disabled={busy} onClick={()=>setDraft(undefined)}>إلغاء المسودة</Button></Space>
  </>}
  <Button disabled={busy} onClick={()=>void load()}>تحديث السياسة</Button>
  <Modal open={!!review} title="تأكيد نشر سياسة حدود التوصيل" onCancel={()=>{if(!busy)setReview(null)}}
   footer={<Space><Button disabled={busy} onClick={()=>setReview(null)}>رجوع</Button>
    <Button type="primary" loading={busy} onClick={()=>{if(review)void publish(review)}}>تأكيد النشر</Button></Space>}>
   {review&&labels(review.allowStoreMinimum,review.allowStoreFreeThreshold)}
  </Modal>
 </Space></Card>;
}
