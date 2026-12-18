import { uuid } from 'expo';
import { useCallback,useEffect,useRef,useState } from 'react';
import { ServiceError,validOrderMessageBody,type OrderAudio,type OrderMessagePage,type Session } from '@bthwani/api-client';
import { Body,Button,Field,Row,Stack } from '../../components';
import {useProductDateTime} from '../../date-time/provider';
import { VoicePlayback, VoiceRecorder } from './VoiceMessage';
import type { Client } from '../delivery-board';

type Pending={requestId:string;body:string;audio?:OrderAudio};
// Keep uncertain commands across board refreshes without storing message text
// on the device. A new authenticated session cannot access the old map.
const pendingBySession=new WeakMap<Session,Map<string,Pending>>();
export function OrderConversation({client,session,orderId,storeId,canSend,initialOpen=false}:{
 client:Client;session:Session;orderId:number;storeId?:number;canSend:boolean;initialOpen?:boolean;
}){
 const formatDate=useProductDateTime();
 const [open,setOpen]=useState(initialOpen);
 const pendingKey=String(storeId??'customer')+':'+orderId;
 const [pending,setPending]=useState<Pending|null>(()=>pendingBySession.get(session)?.get(pendingKey)??null);
 const [draft,setDraft]=useState(()=>pending?.audio?'':pending?.body??'');
 const [audio,setAudio]=useState<OrderAudio|null>(()=>pending?.audio??null);
 const remember=useCallback((command:Pending|null)=>{
  let commands=pendingBySession.get(session);
  if(!commands){commands=new Map();pendingBySession.set(session,commands)}
  if(command)commands.set(pendingKey,command);else commands.delete(pendingKey);
  setPending(command);
 },[session,pendingKey]);
 const [sending,setSending]=useState(false);
 const [recording,setRecording]=useState(false);
 const writing=useRef(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;page:OrderMessagePage|'unavailable'}>();
 const [notice,setNotice]=useState('');
 const [marking,setMarking]=useState(false);
 const key=String(before??'newest')+':'+version;
 const page=read?.key===key?read.page:undefined;
 useEffect(()=>{
  if(!open||sending)return;
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const result=await client.orderMessages(session,orderId,storeId,before);
    if(!live)return;
    setRead({key,page:result});
   }catch(error){
    if(!live)return;
    setRead({key,page:'unavailable'});
    if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
     setDraft('');setAudio(null);remember(null);setNotice('لم تعد المحادثة متاحة لهذا الحساب.');
     return;
    }
   }
   if(live&&before===undefined)timer=setTimeout(()=>void load(),8000);
  }
  void load();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[open,sending,client,session,orderId,storeId,before,key,remember]);
 async function send(){
  if(writing.current||recording||!canSend&&!pending)return;
  const body=draft.trim();
  if(!pending&&!audio&&!validOrderMessageBody(body))return;
  const command:Pending=pending??(audio?{requestId:uuid.v4(),body:'رسالة صوتية',audio}:{requestId:uuid.v4(),body});
 writing.current=true;remember(command);setSending(true);setNotice('');
  try{
   if(command.audio)await client.sendOrderAudio(session,orderId,storeId,command.requestId,command.audio);
   else await client.sendOrderMessage(session,orderId,storeId,command.requestId,command.body);
   remember(null);if(command.audio)setAudio(null);else setDraft('');setNotice('تم تسجيل الرسالة.');
   setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }catch(error){
   if(error instanceof ServiceError&&[400,401,403,404,409].includes(error.status)){
    remember(null);setNotice('تعذّر إرسال الرسالة. حدّث المحادثة وتحقق من حالة الطلب.');
   }else setNotice('لم يتأكد الإرسال. أعد محاولة الرسالة نفسها للتحقق منها.');
   setVersion(n=>n+1);
  }finally{writing.current=false;setSending(false)}
 }
 async function markRead(throughId:number){
  if(marking||writing.current)return;
  setMarking(true);setNotice('');
  try{
   await client.markMessagesRead(session,orderId,storeId,throughId);
   setNotice('تم تحديد الرسائل المعروضة وما قبلها كمقروءة.');
  }catch{setNotice('لم يتأكد تحديث حالة القراءة. يمكنك إعادة المحاولة.');}
  finally{setMarking(false)}
 }
 return <Stack gap="sm" testID={`order-conversation-${orderId}`}>
  <Button variant="ghost" expanded={open} onPress={()=>{setRecording(false);setOpen(v=>!v)}}>{open?'إغلاق محادثة الطلب':'محادثة الطلب'}</Button>
  {open?<Stack gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
   {notice?<Body align="right" role="status">{notice}</Body>:null}
   {page===undefined?<Body align="right" role="status">جارٍ قراءة المحادثة…</Body>:
    page==='unavailable'?<Stack gap="xs">
     <Body align="right" role="alert">تعذّرت قراءة المحادثة.</Body>
     <Button disabled={sending} onPress={()=>setVersion(n=>n+1)}>إعادة القراءة</Button>
    </Stack>:<>
     {!page.items.length?<Body align="right">لا توجد رسائل في هذه الصفحة.</Body>:null}
     {[...page.items].reverse().map(message=><Stack key={message.id} gap="xs" padding="sm" radius="medium"
      background={message.role===(storeId===undefined?'customer':'merchant')?'tint':'surface'}>
      <Body align="right" emphasis="strong">{message.role==='customer'?'العميل':'التاجر'}</Body>
      <Body align="right">{message.body}</Body>
      {message.audio?<MessageAudio client={client} session={session} orderId={orderId} storeId={storeId} messageId={message.id}/>:null}
      <Body align="right" color="muted">{formatDate(message.sentAt)}</Body>
     </Stack>)}
     {before===undefined&&page.items[0]?<Button variant="ghost" disabled={marking||sending}
      onPress={()=>{if(page.items[0])void markRead(page.items[0].id)}}>تحديد الرسائل كمقروءة</Button>:null}
     <Row gap="sm" flexWrap="wrap">
      {back.length?<Button disabled={sending} variant="ghost" onPress={()=>{
       setBefore(back.at(-1));setBack(v=>v.slice(0,-1));
      }}>الرسائل الأحدث</Button>:null}
      {page.more?<Button disabled={sending} onPress={()=>{
       const last=page.items.at(-1)?.id;
       if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}
      }}>الرسائل الأقدم</Button>:null}
     </Row>
    </>}
   {(canSend||pending)&&page!==undefined&&page!=='unavailable'?<>
    {!pending&&!audio?<VoiceRecorder disabled={sending} onReady={setAudio} onBusy={setRecording}/>:null}
    {audio?<Stack gap="sm">
     <VoicePlayback audio={audio}/>
     <Button disabled={sending||!!pending} onPress={()=>void send()}>إرسال التسجيل الصوتي</Button>
     <Button variant="ghost" disabled={sending||!!pending} onPress={()=>setAudio(null)}>حذف التسجيل</Button>
    </Stack>:null}
    <Field align="right" aria-label="نص الرسالة" label="نص الرسالة" value={draft} onChangeText={setDraft}
     maxLength={1000} disabled={sending||!!pending}/>
    {!audio||pending?<Button variant="primary" disabled={sending||recording||(!pending&&!validOrderMessageBody(draft.trim()))}
     onPress={()=>void send()}>{pending?'إعادة محاولة الرسالة نفسها':'إرسال الرسالة'}</Button>:null}
   </>:null}
  </Stack>:null}
 </Stack>;
}

function MessageAudio({client,session,orderId,storeId,messageId}:{
 client:Client;session:Session;orderId:number;storeId?:number;messageId:number;
}){
 const [audio,setAudio]=useState<OrderAudio>();
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState(false);
 const active=useRef(true);
 useEffect(()=>{active.current=true;return ()=>{active.current=false}},[]);
 async function load(){
  if(busy)return;
  setBusy(true);setError(false);
  try{const result=await client.orderAudio(session,orderId,storeId,messageId);if(active.current)setAudio(result)}
  catch{if(active.current)setError(true)}
  finally{if(active.current)setBusy(false)}
 }
 return audio?<VoicePlayback audio={audio}/>:<Stack gap="xs">
  <Button disabled={busy} onPress={()=>void load()}>{busy?'جارٍ تحميل التسجيل':'تحميل الرسالة الصوتية للتشغيل'}</Button>
  {error?<Body role="alert">تعذّر تحميل التسجيل.</Body>:null}
 </Stack>;
}
