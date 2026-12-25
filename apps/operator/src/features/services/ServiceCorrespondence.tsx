import {useEffect,useRef,useState} from "react";
import {Alert,Button,Input,Space,Tag,Typography} from "antd";
import {ServiceError,validOrderMessageBody,parcelQuoteTimeLabel,type productClient,type ServiceRequest,type Session} from "@bthwani/api-client";
import {useOperatorScopedAccess} from "../session/useOperatorScopedAccess";

type Client=ReturnType<typeof productClient>;
type Page=Awaited<ReturnType<Client["listOperatorServiceCorrespondence"]>>;
type Command={requestId:string;body:string};

// The session and verified account scope isolate private drafts across users.
const pending=new WeakMap<Session,Map<string,Command>>();
const drafts=new WeakMap<Session,Map<string,string>>();
const sessionKeys=new WeakMap<Session,number>();
let nextSessionKey=0;
function sessionKey(session:Session){
 let key=sessionKeys.get(session);
 if(key===undefined){key=++nextSessionKey;sessionKeys.set(session,key)}
 return key;
}
export function canSendServiceCorrespondence(status:ServiceRequest["status"]){
 return status==="requested"||status==="quoted"||status==="accepted"||status==="in_progress";
}
type Props={client:Client;session:Session;scope:string;id:number;status:ServiceRequest["status"];
 onUnauthorized:()=>void;onForbidden:()=>void;onChanged:()=>void};
export function ServiceCorrespondence(props:Props){
 const {session,scope,id}=props;
 return <Correspondence key={`${sessionKey(session)}:${scope}:${id}`} {...props}/>;
}
function Correspondence({client,session,scope,id,status,onUnauthorized,onForbidden,onChanged}:Props){
 const key=`${scope}:${id}`;
 let entries=pending.get(session);
 if(!entries){entries=new Map();pending.set(session,entries)}
 const saved=entries;
 let draftEntries=drafts.get(session);
 if(!draftEntries){draftEntries=new Map();drafts.set(session,draftEntries)}
 const privateDrafts=draftEntries;
 const [command,setCommand]=useState<Command|undefined>(()=>saved.get(key));
 const [body,setBody]=useState(()=>saved.get(key)?.body??privateDrafts.get(key)??"");
 const [page,setPage]=useState<Page>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState("");
 const [notice,setNotice]=useState("");
 const [busy,setBusy]=useState(false);
 const [foreground,setForeground]=useState(true);
 const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
 const live=useRef(true),writing=useRef(false),generation=useRef(0);
 async function verify(){
  await client.me(session);
  if(client.context(session)!==scope)throw new ServiceError(401);
 }
 function auth(e:unknown){
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setPage(undefined);
   handleScopedError(e);
   if(e.status===403)setError("لا تتوفر صلاحية مراسلة هذا الطلب لهذا الحساب.");
   return true;
  }
  return false;
 }
 useEffect(()=>{
  live.current=true;
  if(typeof window==="undefined"||typeof document==="undefined")return ()=>{live.current=false;generation.current++};
  const suspend=()=>{
   generation.current++;setPage(undefined);setNotice("");setError("");setForeground(false);
  };
  const resume=()=>{
   if(document.visibilityState!=="visible")return;
   generation.current++;setPage(undefined);setForeground(true);setVersion(v=>v+1);
  };
  const visibility=()=>{if(document.visibilityState==="visible")resume();else suspend()};
  window.addEventListener("blur",suspend);
  window.addEventListener("focus",resume);
  document.addEventListener("visibilitychange",visibility);
  if(document.visibilityState!=="visible")suspend();
  return ()=>{
   live.current=false;generation.current++;
   window.removeEventListener("blur",suspend);window.removeEventListener("focus",resume);
   document.removeEventListener("visibilitychange",visibility);
  };
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A version change refreshes authorized correspondence.
 useEffect(()=>{
  let active=true;
  let readSequence=0,loading=false;
  const n=++generation.current;
  setPage(undefined);setError("");
  if(!foreground)return;
  async function load(){
   if(loading)return;
   loading=true;
   const read=++readSequence;
   try{
    await verify();
    const result=await client.listOperatorServiceCorrespondence(session,id,before);
    await verify();
    if(active&&live.current&&n===generation.current&&read===readSequence)setPage(result);
   }catch(e){
    if(!active||!live.current||n!==generation.current||read!==readSequence)return;
    setPage(undefined);
    const denied=e instanceof ServiceError&&[401,403,404].includes(e.status);
    if(!auth(e))setError(denied?"لا يتوفر الوصول إلى مراسلات هذا الطلب. تحقق من الحساب أو اختر طلبًا آخر."
     :"تعذّر التحقق من سجل المراسلات. أعد المحاولة.");
   }finally{loading=false}
  }
  void load();
  const timer=setInterval(()=>void load(),15000);
  return ()=>{active=false;generation.current++;clearInterval(timer)};
 },[client,session,scope,id,before,version,foreground]);
 function reload(){setPage(undefined);setVersion(v=>v+1)}
 function changeBody(value:string){
  setBody(value);
  if(value)privateDrafts.set(key,value);else privateDrafts.delete(key);
 }
 async function send(){
  if(writing.current||!page||!foreground||(!command&&!canSendServiceCorrespondence(status)))return;
  const text=body.trim();
  if(!command&&!validOrderMessageBody(text))return;
  const intent=command??{requestId:crypto.randomUUID(),body:text};
  saved.set(key,intent);setCommand(intent);
  writing.current=true;setBusy(true);setNotice("");
  const n=generation.current;
  const current=()=>live.current&&n===generation.current;
  try{
   await verify();
   if(!current())return;
   await client.sendOperatorServiceCorrespondence(session,id,intent);
   await verify();
   if(!current())return;
   if(saved.get(key)===intent){saved.delete(key);privateDrafts.delete(key)}
   setCommand(undefined);setBody("");setNotice("سُجّلت الرسالة.");
   setBefore(undefined);setBack([]);reload();
  }catch(e){
   if(!current())return;
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    if(saved.get(key)===intent)saved.delete(key);
    setCommand(undefined);
    setNotice("تعذّر إرسال الرسالة. راجع حالة الطلب قبل المحاولة.");
    onChanged();
    setBefore(undefined);setBack([]);reload();
   }else if(e instanceof ServiceError&&e.status===429){
    setNotice("بلغت حد الإرسال المؤقت. أعد محاولة الرسالة نفسها لاحقًا.");
   }else if(e instanceof ServiceError&&[401,403,404].includes(e.status)){
    setPage(undefined);
    if(!auth(e))setError("لا يتوفر الوصول إلى مراسلات هذا الطلب. تحقق من الحساب أو اختر طلبًا آخر.");
   }else setNotice("لم تتأكد نتيجة الإرسال. أعد محاولة الرسالة نفسها.");
  }finally{
   writing.current=false;
   if(live.current)setBusy(false);
  }
 }
 const last=page?.items.at(-1);
 return <Space orientation="vertical" size="middle" style={{width:"100%"}}>
  <Typography.Text strong>مراسلات طلب الخدمة</Typography.Text>
  <Space wrap>
   <Button disabled={busy} onClick={reload}>تحديث المراسلات</Button>
   {back.length?<Button disabled={busy} onClick={()=>{
    setPage(undefined);setBefore(back.at(-1));setBack(v=>v.slice(0,-1));
   }}>الأحدث</Button>:null}
   {page?.more&&last?<Button disabled={busy} onClick={()=>{
    setPage(undefined);setBack(v=>[...v,before]);setBefore(last.id);
   }}>الأقدم</Button>:null}
  </Space>
  {error?<Alert type="warning" title={error} action={<Button onClick={reload}>إعادة التحقق</Button>}/>:null}
  {!page&&!error?<Typography.Text type="secondary">جارٍ تحميل المراسلات…</Typography.Text>:null}
  {page?<>
   {!page.items.length?<Typography.Text type="secondary">لا توجد رسائل لهذا الطلب بعد.</Typography.Text>:null}
   {page.items.map(m=><Space key={`${m.serviceRequestId}:${m.id}`} orientation="vertical" size="small" style={{width:"100%"}}>
    <Space wrap><Tag>{m.role==="customer"?"العميل":"المشغّل"}</Tag>
     <Typography.Text type="secondary">{parcelQuoteTimeLabel(m.sentAt)}</Typography.Text></Space>
    <Typography.Paragraph style={{overflowWrap:"anywhere"}}>{m.body}</Typography.Paragraph>
   </Space>)}
   {notice?<Alert type="info" title={notice} showIcon/>:null}
   {canSendServiceCorrespondence(status)||command?<>
    <label htmlFor={`service-correspondence-${id}`}>رسالة إلى العميل</label>
    <Input.TextArea id={`service-correspondence-${id}`} value={body} onChange={e=>changeBody(e.target.value)}
     disabled={busy||!!command} maxLength={2000} autoSize={{minRows:2,maxRows:6}}/>
    {body&&!validOrderMessageBody(body.trim())?<Alert type="warning" title="أدخل رسالة صالحة حتى 1000 حرف دون فواصل أسطر."/>:null}
    <Button type="primary" aria-busy={busy} disabled={busy||!foreground||(!command&&!validOrderMessageBody(body.trim()))}
     onClick={()=>void send()}>{busy?"جارٍ الإرسال…":command?"إعادة محاولة الرسالة نفسها":"إرسال الرسالة"}</Button>
   </>:<Typography.Text type="secondary">أُغلقت المراسلة لهذا الطلب. يبقى السجل متاحًا للقراءة.</Typography.Text>}
  </>:null}
 </Space>;
}
