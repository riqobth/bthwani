import {uuid} from 'expo';
import {SupportNotifications} from './SupportNotifications';
import {router} from 'expo-router';
import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,parseIntegerInput,validOrderMessageBody,type SupportCaseList,type SupportCasePage,type Session} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {searchSupportPage} from './support-page-search';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';

type Command={requestId:string;subject:string;body:string};
const pending=new WeakMap<Session,Map<string,Command>>();
export function CustomerSupport({client,session,orderId}:{client:Client;session:Session;orderId?:number}){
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
 return <Stack gap="md" padding="md" background="surface" radius="card" testID="customer-support">
  <ItemTitle>دعم الطلبات</ItemTitle>
  {!creating?<SupportNotifications client={client} session={session} onOpen={id=>reset(id)} refresh={version}/>:null}
  <Button variant="ghost" disabled={busy} onPress={()=>reset()}>حالات الدعم</Button>
  {!creating?<Button variant="ghost" disabled={busy} onPress={()=>setVersion(v=>v+1)}>تحديث حالات الدعم</Button>:null}
  {orderId?<Button variant="ghost" disabled={busy} onPress={()=>router.replace('/')}>العودة إلى الصفحة الرئيسية</Button>:null}
  {orderId&&!creating?<Button disabled={busy} onPress={()=>reset(undefined,true)}>فتح حالة للطلب {orderId}</Button>:null}
  {!creating&&!selected?<Stack gap="xs">
   <Field label="رقم حالة الدعم" value={lookup} onChangeText={setLookup} keyboardType="number-pad" disabled={busy}/>
   {lookup.trim()&&lookupId===null?<Body role="alert" color="warning">أدخل رقم حالة صحيحًا أكبر من صفر.</Body>:null}
   <Button variant="secondary" disabled={busy||lookupId===null} onPress={()=>{if(lookupId!==null)reset(lookupId)}}>فتح الحالة بالرقم</Button>
  </Stack>:null}
  {notice?<Body role="status">{notice}</Body>:null}
  {error?<><Body role="alert">{error}</Body><Button onPress={()=>setVersion(v=>v+1)}>إعادة القراءة</Button></>:null}
  {creating?<Body>حالة دعم للطلب {orderId}</Body>:selected?
   detail?<><Body emphasis="strong">{detail.case.subject} · {detail.case.state==='open'?'مفتوحة':'محلولة'}</Body>
    {detail.case.state==='resolved'?<Body>سبب الحل · {detail.case.resolution??'غير مسجل'}</Body>:null}
    {[...detail.items].reverse().map(m=><Stack key={m.id} gap="xs" padding="sm" radius="medium" background={m.role==='customer'?'tint':'surface'}>
     <Body emphasis="strong">{m.role==='customer'?'العميل':'الدعم'}</Body><Body color="muted">{formatDate(m.createdAt)}</Body><Body>{m.body}</Body>
    </Stack>)}</>:!error?<Body role="status">جارٍ التحميل…</Body>:null:
   list?list.items.length?<Stack gap="xs">
    <Field label="البحث في حالات الصفحة" value={query} onChangeText={setQuery}/>
    {query?<Button compact variant="ghost" onPress={()=>setQuery('')}>مسح بحث الدعم</Button>:null}
    {!visible.length?<Body role="status">لا توجد حالات مطابقة في هذه الصفحة.</Body>:null}
    {visible.map(c=><Button key={c.id} variant="secondary" disabled={busy} onPress={()=>reset(c.id)}>حالة {c.id} · {c.subject} · طلب {c.orderId} · {c.state==='open'?'مفتوحة':'محلولة'}</Button>)}
   </Stack>:<Body>لا توجد حالات دعم.</Body>:!error?<Body role="status">جارٍ التحميل…</Body>:null}
  {!creating&&page?<Stack gap="xs">
   {back.length?<Button variant="secondary" disabled={busy} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page.more&&tail?<Button variant="secondary" disabled={busy} onPress={()=>{setBack(v=>[...v,before]);setBefore(selected?tail.id:('latestMessageId' in tail?tail.latestMessageId:tail.id))}}>الأقدم</Button>:null}
  </Stack>:null}
  {creating||detail?.case.state==='open'?<Stack gap="sm">
   {creating?<Field label="عنوان المشكلة" value={subject} onChangeText={setSubject} disabled={!!command||busy}/>:null}
   <Field label={creating?'وصف المشكلة':'الرد'} value={body} onChangeText={setBody} disabled={!!command||busy} multiline/>
   {subject&&creating&&!titleValid?<Body role="alert" color="warning">أدخل عنوانًا دون فواصل أسطر أو محارف غير صالحة، حتى 120 حرفًا.</Body>:null}
   {body&&!bodyValid?<Body role="alert" color="warning">أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.</Body>:null}
   <Button disabled={busy||!bodyValid||creating&&!titleValid} onPress={()=>void submit()}>{command?'إعادة محاولة الإرسال':creating?'إرسال الحالة':'إرسال الرد'}</Button>
  </Stack>:null}
 </Stack>;
}
