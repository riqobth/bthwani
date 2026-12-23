import {uuid} from 'expo';
import {SupportNotifications} from './SupportNotifications';
import {router} from 'expo-router';
import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,parseIntegerInput,validOrderMessageBody,type SupportCaseList,type SupportCasePage,type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,Field,ItemTitle,Row,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {searchSupportPage} from './support-page-search';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';

type Command={requestId:string;subject:string;body:string};
const pending=new WeakMap<Session,Map<string,Command>>();
const scopeIds=new WeakMap<object,number>();
let nextScopeId=0;
function scopeId(value:object){
 let id=scopeIds.get(value);
 if(id===undefined){id=++nextScopeId;scopeIds.set(value,id)}
 return id;
}
type Props={client:Client;session:Session;orderId?:number};
export function CustomerSupport(props:Props){
 const {client,session,orderId}=props;
 return <ScopedCustomerSupport key={`${scopeId(client)}:${scopeId(session)}:${orderId??'none'}`} {...props}/>;
}
function ScopedCustomerSupport({client,session,orderId}:Props){
 const formatDate=useProductDateTime();
 const [selected,setSelected]=useState<number>();
 const [lookup,setLookup]=useState('');
 const [query,setQuery]=useState('');
 const [creating,setCreating]=useState(!!orderId);
 const [list,setList]=useState<SupportCaseList>();
 const [detail,setDetail]=useState<SupportCasePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 const key=creating?`create:${orderId}`:`reply:${selected}`;
 const [command,setCommand]=useState<Command|null>(()=>pending.get(session)?.get(key)??null);
 const [subject,setSubject]=useState(command?.subject??'');
 const [body,setBody]=useState(command?.body??'');
 const remember=useCallback((value:Command|null)=>{
  let map=pending.get(session);if(!map){map=new Map();pending.set(session,map)}
  if(value)map.set(key,value);else map.delete(key);
  setCommand(value);
 },[session,key]);
 function reset(id?:number,create=false){
  const next=create?'create:'+orderId:'reply:'+id;
  const saved=pending.get(session)?.get(next)??null;
  setSelected(id);setCreating(create);setCommand(saved);setSubject(saved?.subject??'');setBody(saved?.body??'');
  setBefore(undefined);setBack([]);setDetail(undefined);setList(undefined);setError('');setNotice('');setVersion(v=>v+1);
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: version explicitly requests a fresh server read.
 useEffect(()=>{
  let live=true;setError('');setDetail(undefined);setList(undefined);
  if(creating)return ()=>{live=false};
  const load=selected?client.supportCase(session,selected,false,before):client.supportCases(session,false,before);
  void load.then(result=>{if(live){if('case' in result)setDetail(result);else setList(result)}})
   .catch(()=>{if(live)setError('تعذّر تحميل حالات الدعم. أعد المحاولة.')});
  return ()=>{live=false};
 },[client,session,selected,creating,before,version]);
 const titleValid=validOrderMessageBody(subject.trim())&&Array.from(subject.trim()).length<=120;
 const bodyValid=validOrderMessageBody(body.trim());
 async function submit(){
  if(writing.current)return;
  const title=subject.trim(),message=body.trim();
  if(!validOrderMessageBody(message)||creating&&(!validOrderMessageBody(title)||Array.from(title).length>120||!orderId))return;
  const intent=command??{requestId:uuid.v4(),subject:title,body:message};
  remember(intent);writing.current=true;setBusy(true);setNotice('');
  try{
   if(creating&&orderId){
    const c=await client.createSupportCase(session,orderId,intent.requestId,intent.subject,intent.body);
    remember(null);reset(c.id);setNotice('سُجّلت حالة الدعم.');
   }else if(selected){
    await client.replySupportCase(session,selected,false,intent.requestId,intent.body);
    remember(null);setBody('');setBefore(undefined);setBack([]);setVersion(v=>v+1);setNotice('سُجّل الرد.');
   }
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    remember(null);setNotice('تعذّر الإرسال. تحقق من حالة الطلب والدعم.');
   }else setNotice('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 const lookupId=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const page=detail??list;
 const visible=list?searchSupportPage(list.items,query):[];
 const tail=page?.items.at(-1);
 return <Card gap="md" padding="lg" testID="customer-support">
  <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
   <ItemTitle>دعم الطلبات</ItemTitle>
   <Row gap="xs" flexWrap="wrap">
    <Button compact variant="ghost" disabled={busy} onPress={()=>reset()}>حالات الدعم</Button>
    {!creating?<Button compact variant="ghost" disabled={busy} onPress={()=>setVersion(v=>v+1)}>تحديث حالات الدعم</Button>:null}
    {orderId?<Button compact variant="ghost" disabled={busy} onPress={()=>router.replace('/')}>العودة إلى الصفحة الرئيسية</Button>:null}
    {orderId&&!creating?<Button compact variant="tonal" disabled={busy} onPress={()=>reset(undefined,true)}>فتح حالة للطلب {orderId}</Button>:null}
   </Row>
  </Row>
  {!creating?<SupportNotifications client={client} session={session} onOpen={id=>reset(id)} refresh={version}/>:null}
  {!creating&&!selected?<Stack gap="xs">
   <Field label="رقم حالة الدعم" value={lookup} onChangeText={setLookup} keyboardType="number-pad" disabled={busy}/>
   {lookup.trim()&&lookupId===null?<Banner tone="warning" role="alert">أدخل رقم حالة صحيحًا أكبر من صفر.</Banner>:null}
   <Button variant="secondary" disabled={busy||lookupId===null} onPress={()=>{if(lookupId!==null)reset(lookupId)}}>فتح الحالة بالرقم</Button>
  </Stack>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {error?<Stack gap="xs"><Banner tone="warning" role="alert">{error}</Banner><Button variant="secondary" onPress={()=>setVersion(v=>v+1)}>إعادة القراءة</Button></Stack>:null}
  {creating?<Body emphasis="strong">حالة دعم للطلب {orderId}</Body>:selected?
   detail?<Stack gap="sm">
    <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
     <Body emphasis="strong">{detail.case.subject}</Body>
     <Badge tone={detail.case.state==='open'?'accent':'success'}>{detail.case.state==='open'?'مفتوحة':'محلولة'}</Badge>
    </Row>
    {detail.case.state==='resolved'?<Banner tone="success">{`سبب الحل · ${detail.case.resolution??'غير مسجل'}`}</Banner>:null}
    {[...detail.items].reverse().map(m=><Card key={m.id} gap="xs" padding="sm">
     <Row justifyContent="space-between" alignItems="center" gap="xs" flexWrap="wrap">
      <Badge tone={m.role==='customer'?'accent':'neutral'}>{m.role==='customer'?'العميل':'الدعم'}</Badge>
      <Body size="caption" color="muted">{formatDate(m.createdAt)}</Body>
     </Row>
     <Body>{m.body}</Body>
    </Card>)}
   </Stack>:!error?<Stack gap="xs"><Body role="status" color="muted">جارٍ التحميل…</Body><SkeletonCard lines={2}/></Stack>:null:
   list?list.items.length?<Stack gap="xs">
    <Field label="البحث في حالات الصفحة" value={query} onChangeText={setQuery}/>
    {query?<Button compact variant="ghost" onPress={()=>setQuery('')}>مسح بحث الدعم</Button>:null}
    {!visible.length?<EmptyState role="status" title="لا توجد حالات مطابقة في هذه الصفحة."/>:null}
    {visible.map(c=><Row key={c.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
     <Button flex={1} variant="secondary" disabled={busy} onPress={()=>reset(c.id)}>حالة {c.id} · {c.subject} · طلب {c.orderId}</Button>
     <Badge tone={c.state==='open'?'accent':'success'}>{c.state==='open'?'مفتوحة':'محلولة'}</Badge>
    </Row>)}
   </Stack>:<EmptyState title="لا توجد حالات دعم." description="يمكنك فتح حالة دعم جديدة من صفحة أي طلب."/>:!error?<Stack gap="xs"><Body role="status" color="muted">جارٍ التحميل…</Body><SkeletonCard lines={2}/></Stack>:null}
  {!creating&&page&&(back.length>0||(page.more&&tail))?<Row gap="xs" flexWrap="wrap">
   {back.length?<Button variant="secondary" disabled={busy} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page.more&&tail?<Button variant="secondary" disabled={busy} onPress={()=>{setBack(v=>[...v,before]);setBefore(selected?tail.id:('latestMessageId' in tail?tail.latestMessageId:tail.id))}}>الأقدم</Button>:null}
  </Row>:null}
  {creating||detail?.case.state==='open'?<Stack gap="sm">
   {creating?<Field label="عنوان المشكلة" value={subject} onChangeText={setSubject} disabled={!!command||busy}/>:null}
   <Field label={creating?'وصف المشكلة':'الرد'} value={body} onChangeText={setBody} disabled={!!command||busy} multiline/>
   {subject&&creating&&!titleValid?<Banner tone="warning" role="alert">أدخل عنوانًا دون فواصل أسطر أو محارف غير صالحة، حتى 120 حرفًا.</Banner>:null}
   {body&&!bodyValid?<Banner tone="warning" role="alert">أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.</Banner>:null}
   <Button variant="primary" disabled={busy||!bodyValid||creating&&!titleValid} onPress={()=>void submit()}>{command?'إعادة محاولة الإرسال':creating?'إرسال الحالة':'إرسال الرد'}</Button>
  </Stack>:null}
 </Card>;
}
