import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Modal,Space,Tag,Typography} from 'antd';
import {isDefiniteWriteRejection,type OperatorOrderSafety,type OrderSafetyEscalation,type OrderSafetyQueue as SafetyQueueData,
 type productClient,type Session} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {archiveSafetyEntry,inspectSafetyCommands,removeSafetyCommand,saveSafetyCommand,validSafetyReason,
 type InvalidSafetyEntry,type SafetyCommand} from './order-safety-checkpoint';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type ScopeProps=Props&{scope:string};

function readCheckpoints(scope:string){
 try{return {...inspectSafetyCommands(localStorage,scope),ready:true}}
 catch{return {commands:[] as SafetyCommand[],invalid:[] as InvalidSafetyEntry[],ready:false}}
}
function useCheckpoints(scope:string){
 const [snapshot,setSnapshot]=useState(()=>readCheckpoints(scope));
 const refresh=useCallback(()=>setSnapshot(readCheckpoints(scope)),[scope]);
 useEffect(()=>{
  window.addEventListener('storage',refresh);window.addEventListener('focus',refresh);
  return ()=>{window.removeEventListener('storage',refresh);window.removeEventListener('focus',refresh)};
 },[refresh]);
 return {...snapshot,refresh};
}

async function sendCommand({client,session,scope}:ScopeProps,c:SafetyCommand){
 saveSafetyCommand(localStorage,scope,c);
 try{
  if(c.kind==='order')await client.commandOperatorOrderSafety(session,c.target,{
   requestId:c.requestId,reason:c.reason,expectedVersion:c.expectedVersion as number,action:c.action as 'hold'|'release'});
  else await client.resolveOperatorOrderSafety(session,c.target,{requestId:c.requestId,reason:c.reason});
 }catch(e){
  if(isDefiniteWriteRejection(e)&&[400,409].includes(e.status))removeSafetyCommand(localStorage,scope,c);
  throw e;
 }
 removeSafetyCommand(localStorage,scope,c);
}

function ArchiveReview({entry,...props}:ScopeProps&{entry:InvalidSafetyEntry;close:()=>void;done:()=>void}){
 const {client,session,scope,close,done}=props;
 const [verified,setVerified]=useState(false),[error,setError]=useState('');
 useEffect(()=>{
  let live=true;
  if(entry.target===null||entry.kind===null){setVerified(true);return}
  const read=entry.kind==='order'?client.operatorOrderSafety(session,entry.target):client.readOperatorOrderSafety(session,entry.target);
  void read.then(()=>{if(live)setVerified(true)},()=>{if(live)setError('تعذّر التحقق من الحالة الحالية. أغلق المراجعة وأعد المحاولة.')});
  return ()=>{live=false};
 },[client,session,entry]);
 return <Modal open title="مراجعة سجل محاولة تالف" onCancel={close} footer={null} mask={{closable:false}}>
  <Space orientation="vertical">
   <Alert type="warning" title="قد تكون المحاولة السابقة نُفذت بالفعل."
    description="راجع الحالة الحالية قبل أرشفة السجل. تبقى النسخة التالفة محفوظة في الأرشيف المحلي."/>
   <Typography.Text>{entry.target? `المعرّف #${entry.target}`:'تعذّر تحديد المعرّف'}</Typography.Text>
   {error?<Alert type="error" title={error}/>:null}
   <Button disabled={!verified} onClick={()=>{try{archiveSafetyEntry(localStorage,scope,entry);done()}catch{setError('تغيّر السجل أو تعذّرت أرشفته.')}}}>تأكيد الأرشفة</Button>
  </Space>
 </Modal>;
}

function CheckpointAlerts({entries,onArchive}:{entries:InvalidSafetyEntry[];onArchive:(e:InvalidSafetyEntry)=>void}){
 return entries.map(e=><Alert key={e.key} type="warning" title="سجل محاولة سلامة تالف"
  action={<Button onClick={()=>onArchive(e)}>مراجعة السجل</Button>}/>);
}

export function OrderSafetyControls(props:Props&{orderId:number;canHold:boolean;onChanged:()=>void;returned:boolean}){
 return <OperatorWriteScope {...props} active>{scope=><SafetyEditor key={scope+props.orderId} {...props} scope={scope}/>}</OperatorWriteScope>;
}
function SafetyEditor(props:ScopeProps&{orderId:number;canHold:boolean;onChanged:()=>void;returned:boolean}){
 const {client,session,orderId,canHold,returned,scope,onUnauthorized,onForbidden,onChanged}=props;
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const checks=useCheckpoints(scope);
 const [value,setValue]=useState<OperatorOrderSafety>(),[reason,setReason]=useState(''),[error,setError]=useState('');
 const [busy,setBusy]=useState(false),[version,setVersion]=useState(0),[review,setReview]=useState<SafetyCommand>();
 const [archive,setArchive]=useState<InvalidSafetyEntry>();const writing=useRef(false);
 const pending=checks.commands.find(c=>c.kind==='order'&&c.target===orderId);
 const blocked=!checks.ready||checks.invalid.some(e=>e.kind===null||e.target===null||(e.kind==='order'&&e.target===orderId));
 useEffect(()=>{
  void version;let live=true;const current=capture();setValue(undefined);
  void client.operatorOrderSafety(session,orderId).then(v=>{if(live&&current())setValue(v)},e=>{
   if(live&&current()){handle(e);setError('تعذّر تحميل حالة السلامة.')}});
  return ()=>{live=false};
 },[client,session,orderId,version,capture,handle]);
 function prepare(){
  if(!value||blocked||pending||(returned||(!value.active&&!canHold))||!validSafetyReason(reason.trim())||(value.active&&!value.reviewed))return;
  setReview({kind:'order',target:orderId,requestId:crypto.randomUUID(),expectedVersion:value.version,
   action:value.active?'release':'hold',reason:reason.trim()});setError('');
 }
 async function submit(c:SafetyCommand){
  if(writing.current||blocked)return;
  const current=capture();writing.current=true;setBusy(true);setError('');
  try{await sendCommand(props,c);if(current()){setReason('');setReview(undefined);setVersion(n=>n+1);onChanged()}}
  catch(e){if(current()){handle(e);setReview(undefined);setError(isDefiniteWriteRejection(e)&&[400,404,409].includes(e.status)?
   'لم يُقبل التغيير. حدّث الحالة قبل المحاولة.':'لم تتأكد النتيجة. تحقّق من الطلب المحفوظ نفسه.');setVersion(n=>n+1)}}
  finally{writing.current=false;if(current()){setBusy(false);checks.refresh()}}
 }
 return <Card size="small" title="سلامة تنفيذ الطلب"><Space orientation="vertical" style={{width:'100%'}}>
  <CheckpointAlerts entries={checks.invalid} onArchive={setArchive}/>
  {archive?<ArchiveReview {...props} entry={archive} close={()=>setArchive(undefined)}
   done={()=>{setArchive(undefined);checks.refresh()}}/>:null}
  {error?<Alert type="warning" title={error}/>:null}
  {value?<><Tag color={value.active?'warning':'default'}>{value.active?'التنفيذ موقوف للسلامة':'لا يوجد إيقاف سلامة'}</Tag>
   {value.receipt?<Typography.Text>{value.receipt.reason}</Typography.Text>:null}
   {value.active&&!value.reviewed?<Typography.Text>يلزم تسجيل مراجعة الدعم قبل الاستئناف.</Typography.Text>:null}</>:null}
  {returned?<Alert type="warning" title="أُعيدت الحيازة للمتجر. يلزم استكمال المراجعة المالية والدعم قبل أي تسوية."/>:null}
  {pending?<Button loading={busy} disabled={blocked} onClick={()=>void submit(pending)}>التحقق من التغيير المحفوظ</Button>:
   review?<Space wrap><Typography.Text>{review.action==='hold'?'تأكيد الإيقاف وإحالة الطلب للدعم؟':'تأكيد استئناف التنفيذ؟'}</Typography.Text>
    <Button type="primary" loading={busy} disabled={!value||value.version!==review.expectedVersion||blocked}
     onClick={()=>void submit(review)}>تأكيد</Button><Button onClick={()=>setReview(undefined)}>رجوع</Button></Space>:
   value&&!returned&&(value.active||canHold)?<><Input.TextArea aria-label="سبب تغيير السلامة" placeholder="سبب تشغيلي دون بيانات شخصية" value={reason} maxLength={1000}
    onChange={e=>setReason(e.target.value)} rows={2}/>
    <Button type="primary" disabled={blocked||!validSafetyReason(reason.trim())||(value.active&&!value.reviewed)} onClick={prepare}>
     {value.active?'مراجعة الاستئناف':'مراجعة إيقاف التنفيذ'}</Button></>:null}
  <Button disabled={busy} onClick={()=>setVersion(n=>n+1)}>تحديث الحالة</Button>
 </Space></Card>;
}

export function OrderSafetyQueue(props:Props&{onOpenOrder:(id:number)=>void}){
 return <OperatorWriteScope {...props} active>{scope=><SafetyQueueWorkspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}
function SafetyQueueWorkspace(props:ScopeProps&{onOpenOrder:(id:number)=>void}){
 const {client,session,scope,onUnauthorized,onForbidden,onOpenOrder}=props;
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const checks=useCheckpoints(scope);
 const [state,setState]=useState<'open'|'resolved'|'all'>('open'),[before,setBefore]=useState<number>();
 const [page,setPage]=useState<SafetyQueueData>(),[version,setVersion]=useState(0),[error,setError]=useState('');
 const [selected,setSelected]=useState<OrderSafetyEscalation>(),[reason,setReason]=useState(''),[busy,setBusy]=useState(false);
 const [archive,setArchive]=useState<InvalidSafetyEntry>();const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;const current=capture();setPage(undefined);
  void client.listOperatorOrderSafety(session,state,before).then(p=>{if(live&&current())setPage(p)},e=>{
   if(live&&current()){handle(e);setError('تعذّر تحميل إحالات السلامة.')}});
  return ()=>{live=false};
 },[client,session,state,before,version,capture,handle]);
 async function open(id:number){
  const current=capture();setError('');
  try{const v=await client.readOperatorOrderSafety(session,id);if(current()){setSelected(v);setReason('')}}
  catch(e){if(current()){handle(e);setError('تعذّر قراءة الإحالة.')}}
 }
 async function submit(existing?:SafetyCommand){
  if(writing.current||!checks.ready)return;
  const text=reason.trim();if(!existing&&(!selected||!validSafetyReason(text)))return;
  const c=existing??{kind:'resolution' as const,target:selected!.id,requestId:crypto.randomUUID(),reason:text};
  const current=capture();writing.current=true;setBusy(true);setError('');
  try{await sendCommand(props,c);if(current()){await open(c.target);setReason('');setVersion(n=>n+1)}}
  catch(e){if(current()){handle(e);setError(isDefiniteWriteRejection(e)&&[400,404,409].includes(e.status)?
   'لم يُقبل الحل. حدّث الإحالة.':'لم تتأكد النتيجة. تحقّق من المحاولة المحفوظة.');setVersion(n=>n+1)}}
  finally{writing.current=false;if(current()){setBusy(false);checks.refresh()}}
 }
 const pending=checks.commands.find(c=>c.kind==='resolution'&&c.target===selected?.id);
 return <Card title="إحالات سلامة الطلبات"><Space orientation="vertical" style={{width:'100%'}}>
  <CheckpointAlerts entries={checks.invalid} onArchive={setArchive}/>
  {archive?<ArchiveReview {...props} entry={archive} close={()=>setArchive(undefined)} done={()=>{setArchive(undefined);checks.refresh()}}/>:null}
  {error?<Alert type="warning" title={error}/>:null}
  {checks.commands.filter(c=>c.kind==='order').map(c=><Button key={c.requestId} onClick={()=>onOpenOrder(c.target)}>استرداد تغيير الطلب #{c.target}</Button>)}
  {checks.commands.filter(c=>c.kind==='resolution').map(c=><Button key={c.requestId} onClick={()=>void open(c.target)}>استرداد حل الإحالة #{c.target}</Button>)}
  {selected?<><Typography.Text strong>طلب #{selected.orderId} · إحالة #{selected.id}</Typography.Text>
   <Typography.Text>{selected.reason}</Typography.Text>
   <Button onClick={()=>onOpenOrder(selected.orderId)}>عرض الطلب</Button>
   {pending?<Button loading={busy} onClick={()=>void submit(pending)}>التحقق من الحل المحفوظ</Button>:
    selected.state==='resolved'?<Typography.Text>الحل · {selected.resolution}</Typography.Text>:<>
     <Input.TextArea aria-label="نتيجة مراجعة السلامة" value={reason} maxLength={1000} rows={3} onChange={e=>setReason(e.target.value)}/>
     <Button type="primary" disabled={!checks.ready||!validSafetyReason(reason.trim())||
      checks.invalid.some(e=>e.kind===null||e.target===null||(e.kind==='resolution'&&e.target===selected.id))}
      loading={busy} onClick={()=>void submit()}>تسجيل نتيجة المراجعة</Button></>}
   <Button disabled={busy} onClick={()=>{setSelected(undefined);setReason('')}}>العودة للإحالات</Button>
  </>:<>
   <Space wrap>{(['open','resolved','all'] as const).map(s=><Button key={s} type={s===state?'primary':'default'}
    onClick={()=>{setState(s);setBefore(undefined)}}>{s==='open'?'مفتوحة':s==='resolved'?'محلولة':'الكل'}</Button>)}</Space>
   {page?page.items.length?page.items.map(e=><Button key={e.id} onClick={()=>void open(e.id)}>
    إحالة #{e.id} · طلب #{e.orderId} · {e.state==='open'?'مفتوحة':'محلولة'}</Button>):<Typography.Text>لا توجد إحالات.</Typography.Text>:null}
   {page?.more?<Button onClick={()=>setBefore(page.items.at(-1)?.id)}>إحالات أقدم</Button>:null}
   {before?<Button onClick={()=>setBefore(undefined)}>أحدث الإحالات</Button>:null}
  </>}
  <Button disabled={busy} onClick={()=>setVersion(n=>n+1)}>تحديث</Button>
 </Space></Card>;
}
