import {OrderSafetyQueue} from '../orders/OrderSafetyControls';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography,Popconfirm,Tag} from 'antd';
import {isDefiniteWriteRejection, ServiceError,parseIntegerInput,validOrderMessageBody,type productClient,type Session,type SupportCaseList,type SupportCasePage,type SupportResponsibilityCommand} from '@bthwani/api-client';

import {StoreSupportRead} from './StoreSupportRead';
import {EscalationPanel} from './EscalationPanel';
import {MessageValidation} from './MessageValidation';
import {InternalNotes} from './InternalNotes';
import {ResponsibilityPanel} from './ResponsibilityPanel';
import {ResponsibilityQueue} from './ResponsibilityQueue';
import {OrderAttentionQueue} from './OrderAttentionQueue';
import {CaptainAppealsPanel} from './CaptainAppealsPanel';
import {SupportTempAccessPanel} from './SupportTempAccessPanel';
import {matchesSearch} from '@bthwani/ui/shared/search-text';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {ServiceFilterControl} from '../../ui/service-filter';

type Client=ReturnType<typeof productClient>;
export function SupportPanel({client,session,onUnauthorized,onForbidden,initialCaseId,openViewKey,onSupportChanged,onOpenOrder}:{client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;initialCaseId?:number;openViewKey?:string;onSupportChanged?:()=>Promise<void>;onOpenOrder:(id:number)=>void}){
 const [filter,setFilter]=useState<'all'|'open'|'resolved'|'escalated'>('open');
 const [service,setService]=useState<'all'|'shopping'|'rides'>('all');
 const [selected,setSelected]=useState<number>();
 const [lookup,setLookup]=useState('');
 const [query,setQuery]=useState('');
 const [list,setList]=useState<SupportCaseList>();
 const [detail,setDetail]=useState<SupportCasePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [body,setBody]=useState('');
 const [explanation,setExplanation]=useState('');
 const [resolutionLocked,setResolutionLocked]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const pending=useRef(new Map<number,{requestId:string;body:string}>());
 const escalations=useRef(new Map<number,{requestId:string;reason:string}>());
 const responsibilityPending=useRef(new Map<number,SupportResponsibilityCommand>());
 const notePending=useRef(new Map<number,{requestId:string;body:string}>());
 const [locked,setLocked]=useState(false);
 const writing=useRef(false);
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const sequence=useRef(0);
 function failure(e:unknown){
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setList(undefined);setDetail(undefined);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية الوصول إلى حالات الدعم لهذا الحساب.');
   return;
  }
  setError('تعذّر تحميل الحالة. أعد القراءة.');
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh server read.
 useEffect(()=>{
  const n=++sequence.current;setList(undefined);setDetail(undefined);setError('');
  const load=selected?client.supportCase(session,selected,true,before):client.supportCases(session,true,before,filter,undefined,service==='all'?undefined:service);
  void load.then(p=>{if(n===sequence.current){if('case' in p)setDetail(p);else setList(p)}})
   .catch(e=>{if(n===sequence.current)failure(e)});
  return ()=>{sequence.current++};
 },[client,session,selected,before,version,filter,service]);
 function select(id?:number){
  if(writing.current)return;
  const saved=id?pending.current.get(id):undefined;
  setSelected(id);setExplanation('');setResolutionLocked(false);setBefore(undefined);setBack([]);setBody(saved?.body??'');setLocked(!!saved);setNotice('');setError('');
 }
 const appliedOpenView=useRef<string|undefined>(undefined);
 useEffect(()=>{
  if(!openViewKey){appliedOpenView.current=undefined;return}
  if(appliedOpenView.current===openViewKey||busy)return;
  // Keep an in-progress reply or resolution until the Operator leaves it.
  if(selected&&(locked||resolutionLocked||body.trim()||explanation.trim())){
   setNotice('احفظ الرد أو ارجع إلى الحالات لعرض القائمة المفتوحة.');
   return;
  }
  appliedOpenView.current=openViewKey;
  setSelected(undefined);setFilter('open');setService('all');setBefore(undefined);setBack([]);
  setBody('');setExplanation('');setNotice('');setError('');
 },[openViewKey,busy,selected,locked,resolutionLocked,body,explanation]);
 const appliedTarget=useRef<number|undefined>(undefined);
 // biome-ignore lint/correctness/useExhaustiveDependencies: select restores the pending command for the requested case.
 useEffect(()=>{
  if(initialCaseId===undefined){appliedTarget.current=undefined;return}
  if(busy||appliedTarget.current===initialCaseId)return;
  appliedTarget.current=initialCaseId;
  select(initialCaseId);
 },[initialCaseId,busy]);
 async function reply(){
  if(!selected||writing.current)return;
  const text=body.trim();if(!validOrderMessageBody(text))return;
  const command=pending.current.get(selected)??{requestId:crypto.randomUUID(),body:text};
  pending.current.set(selected,command);setLocked(true);writing.current=true;setBusy(true);setNotice('');
  try{
   await client.replySupportCase(session,selected,true,command.requestId,command.body);
   pending.current.delete(selected);setLocked(false);setBody('');setBefore(undefined);setBack([]);setVersion(v=>v+1);setNotice('سُجّل الرد.');
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    pending.current.delete(selected);setLocked(false);setNotice('تعذّر إرسال الرد. حدّث الحالة.');
    if(e.status===401||e.status===403)failure(e);
   }else setNotice('لم يتأكد الإرسال. أعد محاولة الرد نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 async function resolve(){
  if(!selected||writing.current||locked)return;
  const note=explanation.trim();if(!validOrderMessageBody(note))return;
  writing.current=true;setBusy(true);setResolutionLocked(true);setNotice('');
  let refreshCounts=true;
  try{
   await client.resolveSupportCase(session,selected,note);
   setResolutionLocked(false);setExplanation('');setVersion(v=>v+1);setNotice('حُلّت الحالة.');
  }catch(e){
   if(isDefiniteWriteRejection(e))setResolutionLocked(false);
   setVersion(v=>v+1);setNotice('تحقق من الحالة المحدّثة قبل إعادة المحاولة.');
   if(e instanceof ServiceError&&[401,403].includes(e.status)){refreshCounts=false;failure(e)}
  }finally{
   writing.current=false;setBusy(false);
   // A lost response can still have resolved the case on the server.
   if(refreshCounts&&onSupportChanged)void onSupportChanged();
  }
 }
 const lookupId=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const page=detail??list;const tail=page?.items.at(-1);
 const visibleCases=list?.items.filter(c=>!query.trim()||matchesSearch(query,[
  c.id,c.orderId??'',c.rideId??'',c.productReport?.title??'',c.subject,c.state==='open'?'مفتوحة':'محلولة',
 ]));
 return <Space orientation="vertical" style={{width:'100%'}}>
 {!selected?<CodDiscrepanciesPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onOpenOrder={onOpenOrder}/>:null}
 <Card title={selected?"تفاصيل حالة الدعم":"حالات الدعم"}><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Space wrap>{selected?<Button disabled={busy} onClick={()=>select()}>العودة إلى الحالات</Button>:null}
   <Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث</Button>
   {back.length?<Button disabled={busy} onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page?.more&&tail?<Button disabled={busy} onClick={()=>{setBack(v=>[...v,before]);setBefore(selected?tail.id:('latestMessageId' in tail?tail.latestMessageId:tail.id))}}>الأقدم</Button>:null}
  </Space>
  {!selected?<Space wrap>
   {(['all','open','resolved','escalated'] as const).map(value=><Button key={value} type={filter===value?'primary':'default'} aria-pressed={filter===value} disabled={busy}
    onClick={()=>{setFilter(value);setBefore(undefined);setBack([])}}>{value==='all'?'جميع الحالات':value==='open'?'الحالات المفتوحة':value==='resolved'?'الحالات المحلولة':'الحالات المصعّدة'}</Button>)}
  </Space>:null}
  {!selected?<ServiceFilterControl value={service} disabled={busy} services={['shopping','rides']} onChange={value=>{
   if(value==='all'||value==='shopping'||value==='rides'){setService(value);setBefore(undefined);setBack([])}
  }}/>:null}
  {!selected?<Space wrap><Input placeholder="رقم حالة الدعم" inputMode="numeric" aria-label="رقم حالة الدعم" value={lookup} onChange={e=>setLookup(e.target.value)}/>
   <Button disabled={busy||lookupId===null} onClick={()=>{if(lookupId!==null)select(lookupId)}}>فتح الحالة بالرقم</Button></Space>:null}
  {!selected?<Input.Search aria-label="البحث في حالات الصفحة" placeholder="البحث بالعنوان أو رقم الطلب أو الرحلة" allowClear
   value={query} onChange={e=>setQuery(e.target.value)}/>:null}
  {!selected&&lookup.trim()&&lookupId===null?<Typography.Text type="danger" role="alert">أدخل رقم حالة صحيحًا أكبر من صفر.</Typography.Text>:null}
  {error?<Alert type="error" title={error}/>:null}
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {selected?detail?<><Typography.Title level={4}>{detail.case.subject} · {detail.case.orderId!==null?'طلب '+detail.case.orderId:detail.case.rideId!==undefined?'رحلة '+detail.case.rideId:'بلاغ منتج'}</Typography.Title>
   {detail.case.warrantyItemId!==undefined?<Typography.Text type="secondary">
    طلب ضمان للصنف #{detail.case.warrantyItemId} · {detail.case.warrantyPolicyRevision?('نسخة الضمان '+detail.case.warrantyPolicyRevision):'لا توجد نسخة ضمان محفوظة'}
   </Typography.Text>:null}
   {detail.warrantyPolicy?<Card size="small" title="شروط الضمان المحفوظة">
    <Typography.Text>{detail.warrantyPolicy.arabic}</Typography.Text>
   </Card>:null}
   {detail.case.orderId!==null?<Button disabled={busy||locked||resolutionLocked||!!body.trim()||!!explanation.trim()}
    onClick={()=>{const id=detail.case.orderId;if(id!==null)onOpenOrder(id)}}>عرض الطلب #{detail.case.orderId}</Button>:null}
   {detail.case.rideId!==undefined?<Typography.Text>{`${detail.case.reporterRole==='captain'?'بلاغ الكابتن · ':''}الرحلة #${detail.case.rideId}`}</Typography.Text>:null}
   {detail.case.productReport?<Typography.Text>بلاغ المنتج · {detail.case.productReport.title} · {detail.case.productReport.label}</Typography.Text>:null}
   {body.trim()||explanation.trim()?<Typography.Text type="secondary">احفظ الرد أو امسح النص قبل فتح الطلب.</Typography.Text>:null}
   <Typography.Text>{detail.case.state==='open'?'مفتوحة':'محلولة'}</Typography.Text>
   {detail.case.state==='resolved'?<Typography.Text>سبب الحل · {detail.case.resolution??'غير مسجل'}</Typography.Text>:null}
   {[...detail.items].reverse().map(m=><Card className="operator-message" size="small" key={m.id} title={m.role==='customer'?'العميل':m.role==='captain'?'الكابتن':'المشغل'} extra={<Typography.Text type="secondary">{formatProductDateTime(m.createdAt)}</Typography.Text>}>{m.body}</Card>)}
   {detail.case.orderId!==null&&detail.case.state==='open'?<StoreSupportRead client={client} session={session} caseId={detail.case.id}/>:null}
   <EscalationPanel key={'escalation-'+detail.case.id} client={client} session={session} id={detail.case.id} open={detail.case.state==='open'}
    pending={escalations.current} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
   {detail.case.orderId!==null?<ResponsibilityPanel key={'responsibility-'+detail.case.id} client={client} session={session} id={detail.case.id}
    orderId={detail.case.orderId} itemId={detail.case.warrantyItemId??null} pending={responsibilityPending.current}
    onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
   <InternalNotes key={'notes-'+detail.case.id} client={client} session={session} id={detail.case.id} open={detail.case.state==='open'}
    pending={notePending.current} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
   {detail.case.state==='open'?<><Input.TextArea aria-label="الرد" value={body} disabled={busy||locked||resolutionLocked} onChange={e=>setBody(e.target.value)}/>
    <MessageValidation value={body}/>
    <Space><Button type="primary" disabled={busy||resolutionLocked||!validOrderMessageBody(body.trim())} onClick={()=>void reply()}>{locked?'إعادة محاولة الرد':'إرسال الرد'}</Button>
    </Space>
    <Typography.Text>سبب الحل الظاهر للعميل</Typography.Text>
    <Typography.Text type="secondary">حتى 1000 حرف دون فواصل أسطر.</Typography.Text>
    <Input.TextArea aria-label="سبب الحل" value={explanation} disabled={busy||resolutionLocked} onChange={e=>setExplanation(e.target.value)}/>
    <MessageValidation value={explanation}/>
    <Popconfirm title="حل الحالة وإيقاف الردود؟" onConfirm={()=>void resolve()}><Button disabled={busy||locked||!validOrderMessageBody(explanation.trim())}>{resolutionLocked?'إعادة محاولة الحل':'حل الحالة'}</Button></Popconfirm></>:null}
  </>:!error?'جارٍ التحميل…':null:
  <><OrderSafetyQueue client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onOpenOrder={onOpenOrder}/><OrderAttentionQueue client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onOpenOrder={onOpenOrder}/><ResponsibilityQueue client={client} session={session} onOpenCase={select} onUnauthorized={onUnauthorized}/><CaptainAppealsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
  {list?visibleCases?.length?<div className="operator-case-list">
   <div className="operator-case-head"><span>الحالة</span><span>الطلب</span><span>الإجراء</span></div>
   {visibleCases.map(c=><div className="operator-case-row" key={c.id}>
    <div><Typography.Text strong>{c.subject}</Typography.Text><div><Typography.Text type="secondary">حالة #{c.id}</Typography.Text></div></div>
    <div>{c.orderId!==null?<Button type="link" onClick={()=>{if(c.orderId!==null)onOpenOrder(c.orderId)}}>طلب #{c.orderId}</Button>:c.rideId!==undefined?<Typography.Text>{`${c.reporterRole==='captain'?'بلاغ الكابتن · ':''}الرحلة #${c.rideId}`}</Typography.Text>:<Typography.Text>منتج · {c.productReport?.title}</Typography.Text>}<div><Tag color={c.state==='open'?'warning':'success'}>{c.state==='open'?'مفتوحة':'محلولة'}</Tag></div></div>
    <Button disabled={busy} onClick={()=>select(c.id)}>عرض التفاصيل</Button>
   </div>)}
  </div>:<Typography.Text type="secondary">{query.trim()?'لا توجد حالات مطابقة في هذه الصفحة.':'لا توجد حالات دعم ضمن هذا التصنيف.'}</Typography.Text>:!error?'جارٍ التحميل…':null}</>}
 </Space></Card><SupportTempAccessPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/></Space>;
}
import {CodDiscrepanciesPanel} from '../finance/CodDiscrepanciesPanel';
