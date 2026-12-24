import {uuid} from 'expo';
import {useEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,validOrderMessageBody,type ServiceRequest,type Session} from '@bthwani/api-client';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {Badge,Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui-expo/components';
import type {Client} from '@bthwani/ui-expo/delivery-board';

type Command={requestId:string;body:string};
type Page=Awaited<ReturnType<Client['listCustomerServiceCorrespondence']>>;

// Private drafts stay in this process and are scoped to the verified account.
const pending=new WeakMap<Session,Map<string,Command>>();
const drafts=new WeakMap<Session,Map<string,string>>();
const sessionKeys=new WeakMap<Session,number>();
let nextSessionKey=0;
function sessionKey(session:Session){
 let key=sessionKeys.get(session);
 if(key===undefined){key=++nextSessionKey;sessionKeys.set(session,key)}
 return key;
}
export function canSendServiceCorrespondence(status:ServiceRequest['status']){
 return status==='requested'||status==='quoted'||status==='accepted'||status==='in_progress';
}
export function ServiceCorrespondence(props:{
 client:Client;session:Session;scope:string;person:number;id:number;status:ServiceRequest['status'];onChanged:()=>void;
}){
 const {session,scope,person,id}=props;
 return <Correspondence key={`${sessionKey(session)}:${scope}:${person}:${id}`} {...props}/>;
}
function Correspondence({client,session,scope,person,id,status,onChanged}:{
 client:Client;session:Session;scope:string;person:number;id:number;status:ServiceRequest['status'];onChanged:()=>void;
}){
 const date=useProductDateTime();
 const key=`${scope}:${person}:${id}`;
 let entries=pending.get(session);
 if(!entries){entries=new Map();pending.set(session,entries)}
 const saved=entries;
 let draftEntries=drafts.get(session);
 if(!draftEntries){draftEntries=new Map();drafts.set(session,draftEntries)}
 const privateDrafts=draftEntries;
 const [command,setCommand]=useState<Command|undefined>(()=>saved.get(key));
 const [body,setBody]=useState(()=>saved.get(key)?.body??privateDrafts.get(key)??'');
 const [page,setPage]=useState<Page>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const [foreground,setForeground]=useState(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const live=useRef(true),writing=useRef(false),generation=useRef(0);
 async function verify(){
  const profile=await client.me(session);
  if(profile.personId!==person||client.context(session)!==scope)throw new ServiceError(401);
 }
 useEffect(()=>{
  live.current=true;
  const sub=AppState.addEventListener('change',state=>{
   generation.current++;
   setPage(undefined);setNotice('');setError('');
   setForeground(state==='active');
   if(state==='active')setVersion(v=>v+1);
  });
  return ()=>{live.current=false;generation.current++;sub.remove()};
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A version change refreshes the authorized history.
 useEffect(()=>{
  let active=true;
  let readSequence=0,loading=false;
  const n=++generation.current;
  setPage(undefined);setError('');
  if(!foreground)return;
  async function load(){
   if(loading)return;
   loading=true;
   const read=++readSequence;
   try{
    await verify();
    const result=await client.listCustomerServiceCorrespondence(session,id,before);
    await verify();
    if(active&&live.current&&n===generation.current&&read===readSequence)setPage(result);
   }catch(e){
    if(active&&live.current&&n===generation.current&&read===readSequence){
     setPage(undefined);
     setError(e instanceof ServiceError&&[401,403,404].includes(e.status)
      ?'لا يتوفر الوصول إلى مراسلات هذا الطلب. تحقق من الحساب أو اختر طلبًا آخر.'
      :'تعذّر التحقق من سجل المراسلات. أعد المحاولة.');
    }
   }finally{loading=false}
  }
  void load();
  const timer=setInterval(()=>void load(),15000);
  return ()=>{active=false;generation.current++;clearInterval(timer)};
 },[client,session,scope,person,id,before,version,foreground]);
 function reload(){setPage(undefined);setVersion(v=>v+1)}
 function changeBody(value:string){
  setBody(value);
  if(value)privateDrafts.set(key,value);else privateDrafts.delete(key);
 }
 async function send(){
  if(writing.current||!page||!foreground||(!command&&!canSendServiceCorrespondence(status)))return;
  const text=body.trim();
  if(!command&&!validOrderMessageBody(text))return;
  const intent=command??{requestId:uuid.v4(),body:text};
  saved.set(key,intent);setCommand(intent);
  writing.current=true;setBusy(true);setNotice('');
  const n=generation.current;
  const current=()=>live.current&&n===generation.current;
  try{
   await verify();
   if(!current())return;
   await client.sendCustomerServiceCorrespondence(session,id,intent);
   await verify();
   if(!current())return;
   if(saved.get(key)===intent){saved.delete(key);privateDrafts.delete(key)}
   setCommand(undefined);setBody('');setNotice('سُجّلت الرسالة.');
   setBefore(undefined);setBack([]);reload();
  }catch(e){
   if(!current())return;
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    if(saved.get(key)===intent)saved.delete(key);
    setCommand(undefined);
    setNotice('تعذّر إرسال الرسالة. راجع حالة الطلب قبل المحاولة.');
    onChanged();
    setBefore(undefined);setBack([]);reload();
   }else if(e instanceof ServiceError&&e.status===429){
    setNotice('بلغت حد الإرسال المؤقت. أعد محاولة الرسالة نفسها لاحقًا.');
   }else if(e instanceof ServiceError&&[401,403,404].includes(e.status)){
    setPage(undefined);setError('تعذّر التحقق من صلاحية الوصول. أعد التحقق من السجل.');
   }else setNotice('لم تتأكد نتيجة الإرسال. أعد محاولة الرسالة نفسها.');
  }finally{
   writing.current=false;
   if(live.current)setBusy(false);
  }
 }
 const last=page?.items.at(-1);
 return <Stack gap="sm" background="surface" borderWidth={1} borderColor="border" radius="card" padding="md">
  <Body emphasis="strong">مراسلات طلب الخدمة</Body>
  <Row gap="xs" flexWrap="wrap">
   <Button compact variant="secondary" disabled={busy} onPress={reload}>تحديث المراسلات</Button>
   {back.length?<Button compact variant="ghost" disabled={busy} onPress={()=>{
    setPage(undefined);setBefore(back.at(-1));setBack(v=>v.slice(0,-1));
   }}>الأحدث</Button>:null}
   {page?.more&&last?<Button compact variant="ghost" disabled={busy} onPress={()=>{
    setPage(undefined);setBack(v=>[...v,before]);setBefore(last.id);
   }}>الأقدم</Button>:null}
  </Row>
  {error?<><Banner tone="warning" role="alert">{error}</Banner><Button onPress={reload}>إعادة التحقق</Button></>:null}
  {!page&&!error?<Body role="status" color="muted">جارٍ تحميل المراسلات…</Body>:null}
  {page?<Stack gap="sm">
   {!page.items.length?<Body color="muted">لا توجد رسائل لهذا الطلب بعد.</Body>:null}
   {page.items.map(m=><Stack key={`${m.serviceRequestId}:${m.id}`} gap="xs">
    <Row gap="xs" flexWrap="wrap" alignItems="center">
     <Badge tone={m.role==='customer'?'accent':'neutral'}>{m.role==='customer'?'العميل':'المشغّل'}</Badge>
     <Body size="caption" color="muted">{date(m.sentAt)}</Body>
    </Row><Body>{m.body}</Body>
   </Stack>)}
   {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
   {canSendServiceCorrespondence(status)||command?<Stack gap="xs">
    <Field label="رسالة إلى المشغّل" value={body} onChangeText={changeBody} multiline maxLength={2000} disabled={busy||!!command}/>
    {body&&!validOrderMessageBody(body.trim())?<Banner tone="warning" role="alert">أدخل رسالة صالحة حتى 1000 حرف دون فواصل أسطر.</Banner>:null}
    <Button variant="primary" disabled={busy||(!command&&!validOrderMessageBody(body.trim()))} onPress={()=>void send()}>
     {command?'إعادة محاولة الرسالة نفسها':'إرسال الرسالة'}
    </Button>
   </Stack>:<Body color="muted">أُغلقت المراسلة لهذا الطلب. يبقى السجل متاحًا للقراءة.</Body>}
  </Stack>:null}
 </Stack>;
}
