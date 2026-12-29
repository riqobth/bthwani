import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Form,Input,Modal,Space,Tag,Typography} from 'antd';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {inspectSuspensionCommands,quarantineSuspensionEntry,removeSuspensionCommand,saveSuspensionCommand,validSuspensionReason,type InvalidSuspensionEntry,type SuspensionCommand} from './store-suspension-checkpoint';

type Client=ReturnType<typeof productClient>;
type Store={id:number;name:string};
type Props={client:Client;session:Session;selected:Store|null;onClose:()=>void;
 onOpen:(store:Store)=>void;onUnauthorized:()=>void;onForbidden:()=>void};
type Suspension=Awaited<ReturnType<Client['operatorStoreSuspension']>>;

export function StoreSuspensionControls(props:Props){
 return <OperatorWriteScope client={props.client} session={props.session} active
  onUnauthorized={props.onUnauthorized} onForbidden={props.onForbidden}>
  {scope=><Workspace key={scope} {...props} scope={scope}/>}
 </OperatorWriteScope>;
}

function Workspace({scope,selected,onOpen,onClose,...props}:Props&{scope:string}){
 const [pending,setPending]=useState<SuspensionCommand[]|null>(null);
 const [invalid,setInvalid]=useState<InvalidSuspensionEntry[]>([]);
 const [quarantine,setQuarantine]=useState<InvalidSuspensionEntry|null>(null);
 const [failed,setFailed]=useState(false);
 const refresh=useCallback(()=>{
  try{const result=inspectSuspensionCommands(localStorage,scope);setPending(result.commands);setInvalid(result.invalid);setFailed(false)}
  catch{setPending(null);setInvalid([]);setFailed(true)}
 },[scope]);
 useEffect(()=>{
  refresh();
  const changed=()=>refresh();
  window.addEventListener('storage',changed);
  window.addEventListener('focus',changed);
  return ()=>{window.removeEventListener('storage',changed);window.removeEventListener('focus',changed)};
 },[refresh]);
 return <>
  {failed?<Alert type="warning" showIcon title="تعذّر فتح سجل محاولات التعليق المحفوظة."
   action={<Button onClick={refresh}>إعادة التحقق</Button>}/>:null}
  {invalid.map(entry=><Alert key={entry.key} type="warning" showIcon
   title={entry.storeId===null?'محاولة تعليق محفوظة تالفة':`محاولة تعليق محفوظة تالفة · المتجر #${entry.storeId}`}
   description="قد تكون محاولة سابقة نُفذت. راجع الحالة قبل نقل السجل إلى الأرشيف."
   action={<Button onClick={()=>setQuarantine(entry)}>مراجعة السجل التالف</Button>}/>)}
  {pending?.map(command=><Alert key={command.storeId} type="warning" showIcon
   title={`نتيجة تغيير استقبال الطلبات غير محسومة · المتجر #${command.storeId}`}
   action={<Button onClick={()=>onOpen({id:command.storeId,name:`المتجر #${command.storeId}`})}>التحقق من الطلب نفسه</Button>}/>)}
  {selected?<Editor key={selected.id} {...props} scope={scope} store={selected}
   pending={pending?.find(command=>command.storeId===selected.id)}
   storageReady={pending!==null&&(!!pending.find(command=>command.storeId===selected.id)||!invalid.some(entry=>entry.storeId===null||entry.storeId===selected.id))}
   onClose={onClose} onCheckpointChange={refresh}/>:null}
  {quarantine?<QuarantineReview key={quarantine.key} {...props} scope={scope} entry={quarantine}
   onClose={()=>setQuarantine(null)} onDone={()=>{setQuarantine(null);refresh()}}/>:null}
 </>;
}

function QuarantineReview({client,session,scope,entry,onClose,onDone,onUnauthorized,onForbidden}:{
 client:Client;session:Session;scope:string;entry:InvalidSuspensionEntry;onClose:()=>void;onDone:()=>void;
 onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [state,setState]=useState<Suspension>();
 const [attempt,setAttempt]=useState(0);
 const [error,setError]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt repeats the scoped read.
 useEffect(()=>{
  const alive=capture();
  if(entry.storeId===null)return;
  let active=true;
  void client.operatorStoreSuspension(session,entry.storeId).then(value=>{
   if(active&&alive())setState(value);
  },e=>{
   if(!active||!alive())return;
   handle(e);setError('تعذّر التحقق من الحالة الحالية. أعد المحاولة قبل الأرشفة.');
  });
  return ()=>{active=false};
 },[client,session,entry.storeId,attempt,capture,handle]);
 function archive(){
  if(entry.storeId!==null&&!state)return;
  try{quarantineSuspensionEntry(localStorage,scope,entry,crypto.randomUUID());onDone()}
  catch{setError('تغيّر السجل أو تعذّر حفظ الأرشيف. حدّث السجل قبل المتابعة.')}
 }
 return <Modal open title="مراجعة سجل التعليق التالف" onCancel={onClose} mask={{closable:false}} footer={null}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Alert type="warning" showIcon title="قد يكون الطلب السابق نُفذ بالفعل."
    description="تُنقل النسخة التالفة إلى الأرشيف مع الحفاظ عليها. لا يغيّر هذا الإجراء حالة المتجر."/>
   {entry.storeId===null?<Typography.Text>تعذّر تحديد المتجر من السجل المحفوظ.</Typography.Text>:
    state?<Typography.Text>{`الحالة الحالية للمتجر #${entry.storeId} · ${state.state==='active'?'غير معلّق من المنصة':'معلّق من المنصة'} · الإصدار ${state.revision}`}</Typography.Text>:
     <Typography.Text role="status">جارٍ التحقق من حالة المتجر…</Typography.Text>}
   {error?<Alert type="warning" title={error} action={<Button onClick={onClose}>إغلاق ومراجعة السجل</Button>}/>:null}
   <Space wrap>
    <Button type="primary" disabled={entry.storeId!==null&&!state||!!error} onClick={archive}>تأكيد نقل السجل إلى الأرشيف</Button>
    {error&&entry.storeId!==null?<Button onClick={()=>{setState(undefined);setError('');setAttempt(n=>n+1)}}>إعادة التحقق</Button>:null}
    <Button onClick={onClose}>إلغاء</Button>
   </Space>
  </Space>
 </Modal>;
}

function Editor({client,session,scope,store,pending,storageReady,onClose,onCheckpointChange,onUnauthorized,onForbidden}:{
 client:Client;session:Session;scope:string;store:Store;pending?:SuspensionCommand;storageReady:boolean;
 onClose:()=>void;onCheckpointChange:()=>void;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [current,setCurrent]=useState<Suspension>();
 const [loading,setLoading]=useState(false);
 const [busy,setBusy]=useState(false);
 const [denied,setDenied]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [reason,setReason]=useState('');
 const [review,setReview]=useState<{state:'active'|'suspended';reason:string;revision:string}|null>(null);
 const generation=useRef(0);
 const writing=useRef(false);
 const load=useCallback(async()=>{
  const n=++generation.current;
  const alive=capture();
  setLoading(true);setCurrent(undefined);setDenied(false);setError('');setReview(null);
  try{
   const value=await client.operatorStoreSuspension(session,store.id);
   if(!alive()||generation.current!==n)return;
   setCurrent(value);
  }catch(e){
   if(!alive()||generation.current!==n)return;
   if(e instanceof ServiceError&&[401,403,404].includes(e.status)){
    setDenied(true);handle(e);
    setError('لا تتوفر صلاحية إدارة استقبال طلبات هذا المتجر.');
   }else setError('تعذّر تحميل حالة استقبال الطلبات. أعد التحقق.');
  }finally{if(alive()&&generation.current===n)setLoading(false)}
 },[client,session,store.id,capture,handle]);
 useEffect(()=>{
  void load();
  return ()=>{generation.current++};
 },[load]);

 function prepare(){
  if(!current||!storageReady||pending||!validSuspensionReason(reason.trim()))return;
  setReview({state:current.state==='active'?'suspended':'active',reason:reason.trim(),revision:current.revision});
  setError('');setNotice('');
 }
 async function submit(existing?:SuspensionCommand){
  if(writing.current||!current||!storageReady||(!existing&&!review))return;
  const alive=capture();
  let command:SuspensionCommand;
  try{
   if(existing)command=existing;
   else if(review)command={storeId:store.id,requestId:crypto.randomUUID(),...review};
   else return;
   saveSuspensionCommand(localStorage,scope,command);
  }catch{setError('تعذّر حفظ محاولة آمنة. لم يُرسل التغيير.');return}
  writing.current=true;setBusy(true);setError('');setNotice('');setReview(null);
  onCheckpointChange();
  try{
   const {requestId,revision,state,reason:why}=command;
   await client.setStoreSuspension(session,store.id,{requestId,revision,state,reason:why});
   try{removeSuspensionCommand(localStorage,scope,command)}
   catch{if(alive())setError('تم تأكيد التغيير وتعذّر تنظيف الطلب المحفوظ. أعد التحقق من الطلب نفسه.')}
   if(!alive())return;
   onCheckpointChange();setReason('');setNotice('تم تأكيد تغيير استقبال الطلبات.');
   await load();
  }catch(e){
   if(!alive())return;
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    try{removeSuspensionCommand(localStorage,scope,command);onCheckpointChange()}
    catch{setError('تعذّر تنظيف الطلب المحفوظ. أعد التحقق.');return}
    await load();setError('لم يُقبل التغيير. راجع الحالة الحالية قبل المحاولة مجددًا.');
   }else{
    if(e instanceof ServiceError&&[401,403].includes(e.status))handle(e);
    await load();
    if(alive())setError('لم تتأكد نتيجة التغيير. احتفظنا بالطلب الأصلي للتحقق منه.');
   }
  }finally{writing.current=false;if(alive())setBusy(false)}
 }
 const next=current?.state==='active'?'suspended':'active';
 return <Modal open title={`استقبال طلبات ${store.name}`} onCancel={()=>{if(!busy)onClose()}}
  closable={!busy} mask={{closable:false}} footer={null} destroyOnHidden>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">يوقف تعليق المنصة استقبال الطلبات الجديدة فقط. تبقى ساعات المتجر وإعداداته مستقلة. يمكن استكمال الطلبات القائمة حيث يكون ذلك آمنًا ومخوّلًا. أحِل الطلبات المتأثرة بمخاطر السلامة إلى الدعم.</Typography.Text>
   {loading?<Typography.Text role="status">جارٍ التحقق من الحالة…</Typography.Text>:null}
   {error?<Alert type="warning" showIcon title={error}/>:null}
   {notice?<Alert type="success" showIcon title={notice}/>:null}
   {!storageReady?<Alert type="warning" title="سجل المحاولات غير متاح. لا يمكن إرسال تغيير جديد."/>:null}
   {current&&!denied?<>
    <Space wrap>
     <Typography.Text strong>الحالة الحالية</Typography.Text>
     <Tag color={current.state==='active'?'success':'warning'}>{current.state==='active'?'غير معلّق من المنصة':'معلّق من المنصة للطلبات الجديدة'}</Tag>
    </Space>
    {current.reason?<Typography.Text>{`السبب المسجل · ${current.reason}`}</Typography.Text>:null}
    {pending?<Alert type="warning" showIcon title="توجد محاولة لم تتأكد نتيجتها."
      description={`${pending.state==='active'?'استئناف':'تعليق'} استقبال الطلبات الجديدة · ${pending.reason}`}
      action={<Button disabled={busy} loading={busy} onClick={()=>void submit(pending)}>التحقق من الطلب نفسه</Button>}/>:
     review?<Space orientation="vertical" style={{width:'100%'}}>
      <Alert type="info" showIcon title={review.state==='active'?'تأكيد استئناف استقبال الطلبات الجديدة':'تأكيد تعليق استقبال الطلبات الجديدة'}
       description={`السبب · ${review.reason}`}/>
      <Space wrap>
       <Button type="primary" loading={busy} onClick={()=>void submit()}>تأكيد التغيير</Button>
       <Button disabled={busy} onClick={()=>setReview(null)}>رجوع</Button>
      </Space>
     </Space>:<Form layout="vertical" onFinish={prepare}>
      <Form.Item label="سبب التغيير" htmlFor="store-suspension-reason" required>
       <Input.TextArea id="store-suspension-reason" value={reason} maxLength={500} rows={3}
        placeholder="أدخل سببًا تشغيليًا دون بيانات شخصية" disabled={busy||!storageReady}
        onChange={e=>setReason(e.target.value)}/>
       {reason.trim()&&!validSuspensionReason(reason.trim())?<Typography.Text type="danger">أدخل سببًا من سطر واحد لا يتجاوز ٥٠٠ حرف.</Typography.Text>:null}
      </Form.Item>
      <Button type="primary" htmlType="submit" disabled={busy||!storageReady||!validSuspensionReason(reason.trim())}>
       {next==='suspended'?'مراجعة تعليق الطلبات الجديدة':'مراجعة استئناف الطلبات الجديدة'}
      </Button>
     </Form>}
   </>:null}
   <Button disabled={busy||loading} onClick={()=>void load()}>تحديث الحالة</Button>
  </Space>
 </Modal>;
}
