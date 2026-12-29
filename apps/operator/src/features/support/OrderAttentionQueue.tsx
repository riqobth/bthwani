import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Popconfirm,Space,Tag,Typography} from 'antd';
import {useLocation} from 'react-router';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {isDefiniteWriteRejection,ServiceError,validOrderMessageBody,type OrderAttentionEscalation,
 type OrderAttentionEscalationPage,type productClient,type Session} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {MessageValidation} from './MessageValidation';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;
 onForbidden:()=>void;onOpenOrder:(id:number)=>void};
type Command={id:number;requestId:string;reason:string};
const prefix=(scope:string)=>`bthwani.order-attention-resolution.v1.${scope}.`;
function valid(c:unknown):c is Command{
 if(!c||typeof c!=='object')return false;
 const v=c as Record<string,unknown>;
 return Object.keys(v).length===3&&Number.isSafeInteger(v.id)&&Number(v.id)>0&&typeof v.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId)&&
  v.requestId!=='00000000-0000-0000-0000-000000000000'&&typeof v.reason==='string'&&validOrderMessageBody(v.reason);
}
function saved(scope:string):Command[]{
 const start=prefix(scope),out:Command[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(!key?.startsWith(start))continue;
  const c:unknown=JSON.parse(localStorage.getItem(key)??'null');
  if(!valid(c)||key!==start+c.id)throw new Error('Invalid resolution checkpoint');
  out.push(c);
 }
 return out;
}
function checkpoint(scope:string,c:Command,remove=false){
 if(!valid(c))throw new Error('Invalid resolution');
 const key=prefix(scope)+c.id,raw=JSON.stringify(c),existing=localStorage.getItem(key);
 if(existing!==null&&existing!==raw)throw new Error('Resolution changed');
 if(remove){localStorage.removeItem(key);return}
 localStorage.setItem(key,raw);
 if(localStorage.getItem(key)!==raw)throw new Error('Resolution not saved');
}
const label=(kind:OrderAttentionEscalation['kind'])=>kind==='accept_escalation'?'عدم رد المتجر':'تأخر استلام الطلب';

export function OrderAttentionQueue(props:Props){
 const {pathname}=useLocation();
 const active=pathname==='/support'||pathname.startsWith('/support/');
 return <OperatorWriteScope {...props} active={active}>{scope=><Workspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}
function Workspace({client,session,scope,onUnauthorized,onForbidden,onOpenOrder}:Props&{scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [state,setState]=useState<'open'|'resolved'|'all'>('open');
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [selected,setSelected]=useState<number>();
 const [page,setPage]=useState<OrderAttentionEscalationPage>();
 const [detail,setDetail]=useState<OrderAttentionEscalation>();
 const [commands,setCommands]=useState<Command[]>([]);
 const [reason,setReason]=useState('');
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [denied,setDenied]=useState(false);
 const [busy,setBusy]=useState(false);
 const [version,setVersion]=useState(0);
 const writing=useRef(false);
 const generation=useRef('');
 const displayed=useRef('');
 useEffect(()=>{
  // Keep the queue current while it is visible. Stop polling on denial,
  // navigation, or detail selection so a draft remains undisturbed.
  if(denied||selected!==undefined)return;
  const refresh=()=>{if(document.visibilityState==='visible'&&!writing.current)setVersion(v=>v+1)};
  const timer=window.setInterval(refresh,15000);
  document.addEventListener('visibilitychange',refresh);
  window.addEventListener('focus',refresh);
  return ()=>{window.clearInterval(timer);document.removeEventListener('visibilitychange',refresh);window.removeEventListener('focus',refresh)};
 },[denied,selected]);
 const fail=useCallback((e:unknown)=>{
  if(handle(e)&&e instanceof ServiceError){
   setPage(undefined);setDetail(undefined);setCommands([]);setReason('');
   if(e.status===403){setDenied(true);setError('لا تتوفر صلاحية مراجعة إحالات الطلبات.')}
   return;
  }
  setError('تعذّر تحميل إحالات الطلبات أو طلبات الحل المحفوظة.');
 },[handle]);
 useEffect(()=>{
  // The refresh version is part of the request identity, including repeated reads of the same page.
  const n=JSON.stringify([state,before,selected,version]);generation.current=n;
  let live=true;
  const view=JSON.stringify([state,before,selected]);
  if(displayed.current!==view){displayed.current=view;setPage(undefined);setDetail(undefined)}
  setError('');
  const load=selected===undefined?client.listOperatorOrderAttention(session,state,before):client.readOperatorOrderAttention(session,selected);
  void load.then(result=>{
   if(!live||n!==generation.current)return;
   const pending=saved(scope);
   setDenied(false);setCommands(pending);
   if('items' in result)setPage(result);
   else{setDetail(result);setReason(pending.find(c=>c.id===result.id)?.reason??'')}
  }).catch(e=>{if(live&&n===generation.current)fail(e)});
  return ()=>{live=false};
 },[client,session,scope,state,before,selected,version,fail]);
 function select(id?:number){
  if(writing.current)return;
  setSelected(id);setReason('');setNotice('');setError('');
 }
 async function resolve(){
  if(selected===undefined||writing.current)return;
  const text=reason.trim(),existing=commands.find(c=>c.id===selected);
  if(!existing&&!validOrderMessageBody(text))return;
  const command=existing??{id:selected,requestId:crypto.randomUUID(),reason:text};
  const current=capture();
  try{checkpoint(scope,command)}catch{setError('تعذّر حفظ طلب الحل للاسترداد.');return}
  setCommands(saved(scope));writing.current=true;setBusy(true);setNotice('');setError('');
  try{
   const result=await client.resolveOperatorOrderAttention(session,selected,{requestId:command.requestId,reason:command.reason});
   checkpoint(scope,command,true);
   if(!current())return;
   setCommands(saved(scope));setDetail(result);setReason('');setNotice('سُجّل حل الإحالة.');
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    try{checkpoint(scope,command,true)}catch{/* Preserve a changed checkpoint. */}
    if(current()){setCommands(saved(scope));setNotice('تعذّر تسجيل الحل. حدّث الإحالة.');setVersion(v=>v+1);if(e.status===401||e.status===403)fail(e)}
   }else if(current())setNotice('لم يتأكد تسجيل الحل. أعد محاولة الطلب نفسه.');
  }finally{writing.current=false;if(current())setBusy(false)}
 }
 if(denied)return null;
 const pending=commands.find(c=>c.id===selected);
 return <Card title="إحالات تأخر الطلبات"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Text type="secondary">مراجعة داخلية للمواعيد. تسجيل الحل لا يلغي الطلب أو يغيّر الدفع.</Typography.Text>
  <Space wrap>
   {selected!==undefined?<Button disabled={busy} onClick={()=>select()}>العودة إلى الإحالات</Button>:null}
   <Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث</Button>
  </Space>
  {error?<Alert type="error" title={error}/>:null}
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {selected===undefined?<>
   <Space wrap>{(['open','resolved','all'] as const).map(s=><Button key={s} disabled={busy} aria-pressed={s===state}
    type={s===state?'primary':'default'} onClick={()=>{setState(s);setBefore(undefined);setBack([])}}>
    {s==='open'?'مفتوحة':s==='resolved'?'محلولة':'جميع الإحالات'}</Button>)}</Space>
   {commands.map(c=><Button key={c.id} disabled={busy} onClick={()=>select(c.id)}>استرداد طلب حل الإحالة #{c.id}</Button>)}
   {page?page.items.length===0?<Typography.Text type="secondary">لا توجد إحالات في هذه الصفحة.</Typography.Text>:
    page.items.map(e=><Card size="small" key={e.id} title={label(e.kind)} extra={<Tag>{e.state==='open'?'مفتوحة':'محلولة'}</Tag>}>
     <Space wrap><Typography.Text>طلب <bdi>#{e.orderId}</bdi> · متجر <bdi>#{e.storeId}</bdi></Typography.Text>
      <Button onClick={()=>select(e.id)}>عرض الإحالة</Button></Space>
    </Card>):!error?'جارٍ التحميل…':null}
   <Space wrap>
    {back.length?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
    {page?.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>إحالات أقدم</Button>:null}
   </Space>
  </>:detail?<>
   <Typography.Title level={4}>{label(detail.kind)}</Typography.Title>
   <Typography.Text>إحالة #{detail.id} · متجر #{detail.storeId} · سياسة #{detail.policyVersion}</Typography.Text>
   <Typography.Text type="secondary">الموعد · {formatProductDateTime(detail.dueAt)}</Typography.Text>
   <Tag color={detail.active?'warning':'default'}>{detail.active?'سبب الإحالة قائم':'سبب الإحالة لم يعد قائمًا'}</Tag>
   <Button disabled={busy||!!pending||!!reason.trim()} onClick={()=>onOpenOrder(detail.orderId)}>عرض الطلب #{detail.orderId}</Button>
   {detail.state==='resolved'?<Typography.Text>حُلّت بواسطة #{detail.resolvedBy} · {detail.reason}</Typography.Text>:null}
   {detail.state==='open'&&!detail.active&&!pending?<Typography.Text type="secondary">تغيّرت حالة الطلب. لا يلزم تسجيل حل لهذه الإحالة.</Typography.Text>:null}
   {(detail.state==='open'&&detail.active)||pending?<>
    <label htmlFor="order-attention-reason">سبب تسجيل الحل</label>
    <Input.TextArea id="order-attention-reason" value={reason} disabled={busy||!!pending} onChange={e=>setReason(e.target.value)}/>
    <MessageValidation value={reason}/>
    <Popconfirm title="تسجيل حل الإحالة؟" onConfirm={()=>void resolve()}>
     <Button type="primary" disabled={busy||(!pending&&!validOrderMessageBody(reason.trim()))}>
      {pending?'إعادة محاولة الحل نفسه':'تسجيل الحل'}</Button>
    </Popconfirm>
   </>:null}
  </>:!error?'جارٍ تحميل الإحالة…':null}
 </Space></Card>;
}
