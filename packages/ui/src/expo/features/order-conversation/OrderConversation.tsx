import { uuid } from 'expo';
import { useCallback,useEffect,useRef,useState } from 'react';
import {AppState} from 'react-native';
import { isDefiniteWriteRejection, ServiceError,validOrderMessageBody,type OrderAudio,type OrderDocument,type ConversationVisual,type OrderMessagePage,type ProductClient as Client,type Session } from '@bthwani/api-client';
import { Body,Button,Field,Row,Stack } from '../../components/primitives';
import {useProductDateTime} from '../../date-time/provider';
import { VoicePlayback, VoiceRecorder } from './VoiceMessage';
import {VisualPicker,VisualPlayback} from './VisualMessage';
import {ConversationVisualAttachment} from './ConversationVisualAttachment';
import {pickOrderDocument} from './document-file';
import {shareOrderDocument} from './share-document';
import {localSimulation} from '../../development/local-simulation';
import {conversationCommands,conversationDrafts,type ConversationCommand as Pending} from './conversation-memory';

type ConversationProps={
 client:Client;session:Session;orderId:number;storeId?:number;canSend:boolean;initialOpen?:boolean;
};
export function OrderConversation(props:ConversationProps){
 const {client,session,orderId,storeId}=props;
 const identity=client.context(session);
 if(!identity)return null;
 const scope=[identity,storeId??'customer',orderId].join(':');
 return <ScopedOrderConversation key={scope} {...props} scope={scope}/>;
}
function ScopedOrderConversation({client,session,orderId,storeId,canSend,scope,initialOpen=false}:ConversationProps&{scope:string}){
 const formatDate=useProductDateTime();
 const [open,setOpen]=useState(initialOpen);
 const [pending,setPending]=useState<Pending|null>(()=>conversationCommands.get(scope)??null);
 const [draft,setDraftState]=useState(()=>pending?.audio||pending?.document||pending?.visual?'':pending?.body??conversationDrafts.get(scope)??'');
 const setDraft=useCallback((value:string)=>{
  if(value)conversationDrafts.set(scope,value);else conversationDrafts.delete(scope);
  setDraftState(value);
 },[scope]);
 const [audio,setAudio]=useState<OrderAudio|null>(()=>pending?.audio??null);
 const [document,setDocument]=useState<OrderDocument|null>(()=>pending?.document??null);
 const [visual,setVisual]=useState<ConversationVisual|null>(()=>pending?.visual??null);
 const [picking,setPicking]=useState(false);
 const remember=useCallback((command:Pending|null)=>{
  if(command)conversationCommands.set(scope,command);else conversationCommands.delete(scope);
  setPending(command);
 },[scope]);
 const accessEpoch=useRef(0);
 const clearPrivateDraft=useCallback(()=>{
  accessEpoch.current++;
  setDraft('');setAudio(null);setDocument(null);setVisual(null);remember(null);
 },[remember,setDraft]);
 const [sending,setSending]=useState(false);
 const [recording,setRecording]=useState(false);
 const writing=useRef(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;page:OrderMessagePage|'unavailable'}>();
 const [notice,setNotice]=useState('');
 const [marking,setMarking]=useState(false);
 const key=`${String(before??'newest')}:${version}`;
 const page=read?.key===key?read.page:undefined;
 useEffect(()=>{
  if(!open)return;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   const attempt=++generation;
   const epoch=accessEpoch.current;
   try{
    const result=await client.orderMessages(session,orderId,storeId,before);
    if(!live||!active||attempt!==generation||epoch!==accessEpoch.current)return;
    setRead({key,page:result});
   }catch(error){
    if(!live||!active||attempt!==generation||epoch!==accessEpoch.current)return;
    setRead({key,page:'unavailable'});
    if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
     clearPrivateDraft();setNotice('لم تعد المحادثة متاحة لهذا الحساب.');
     return;
    }
   }
   if(live&&active&&attempt===generation&&before===undefined)timer=setTimeout(()=>void load(),8000);
  }
  const subscription=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;accessEpoch.current++;
   if(timer!==undefined)clearTimeout(timer);
   setRead(undefined);
   if(active&&!sending)void load();
  });
  if(active&&!sending)void load();
  return ()=>{live=false;generation++;subscription.remove();if(timer!==undefined)clearTimeout(timer)};
 },[open,sending,client,session,orderId,storeId,before,key,clearPrivateDraft]);
 async function send(){
  if(writing.current||recording||picking||!canSend&&!pending)return;
  const body=draft.trim();
  if(!pending&&!audio&&!document&&!visual&&!validOrderMessageBody(body))return;
  const command:Pending=pending??(visual?{requestId:uuid.v4(),body:visual.mediaType==='video/mp4'?'فيديو مسجل':'صورة',visual}:audio?{requestId:uuid.v4(),body:'رسالة صوتية',audio}:
   document?{requestId:uuid.v4(),body:'مستند PDF',document}:{requestId:uuid.v4(),body});
 writing.current=true;remember(command);setSending(true);setNotice('');
  try{
   if(command.visual)await client.sendOrderVisual(session,orderId,storeId,command.requestId,command.visual);
   else if(command.document)await client.sendOrderDocument(session,orderId,storeId,command.requestId,command.document);
   else if(command.audio)await client.sendOrderAudio(session,orderId,storeId,command.requestId,command.audio);
   else await client.sendOrderMessage(session,orderId,storeId,command.requestId,command.body);
   remember(null);if(command.visual)setVisual(null);else if(command.document)setDocument(null);else if(command.audio)setAudio(null);else setDraft('');setNotice('تم تسجيل الرسالة.');
   setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }catch(error){
   if(isDefiniteWriteRejection(error)){
    if([401,403,404].includes(error.status))clearPrivateDraft();else remember(null);
    setNotice('تعذّر إرسال الرسالة. حدّث المحادثة وتحقق من حالة الطلب.');
   }else setNotice('لم يتأكد الإرسال. أعد محاولة الرسالة نفسها للتحقق منها.');
   setVersion(n=>n+1);
  }finally{writing.current=false;setSending(false)}
 }
 async function selectDocument(){
  if(picking||sending||recording||pending)return;
  const epoch=accessEpoch.current;
  setPicking(true);setNotice('');
  try{const doc=await pickOrderDocument();if(doc&&epoch===accessEpoch.current)setDocument(doc)}
  catch{setNotice('تعذّر اختيار المستند. اختر ملف PDF لا يتجاوز 1 ميغابايت.')}
  finally{setPicking(false)}
 }
 async function markRead(throughId:number){
  if(marking||writing.current)return;
  setMarking(true);setNotice('');
  try{
   await client.markMessagesRead(session,orderId,storeId,throughId);
   setNotice('تم تحديد الرسائل المعروضة وما قبلها كمقروءة.');
  }catch(error){
   if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
    clearPrivateDraft();setRead({key,page:'unavailable'});
    setNotice('لم تعد المحادثة متاحة لهذا الحساب.');
   }else setNotice('لم يتأكد تحديث حالة القراءة. يمكنك إعادة المحاولة.');
  }
  finally{setMarking(false)}
 }
 return <Stack gap="sm" testID={`order-conversation-${orderId}`}>
  <Button variant="ghost" expanded={open} onPress={()=>{setRecording(false);setRead(undefined);accessEpoch.current++;setOpen(v=>!v)}}>{open?'إغلاق محادثة الطلب':'محادثة الطلب'}</Button>
  {open?<Stack gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
   {notice?<Body role="status">{notice}</Body>:null}
   {page===undefined?<Body role="status">جارٍ قراءة المحادثة…</Body>:
    page==='unavailable'?<Stack gap="xs">
     <Body role="alert">تعذّرت قراءة المحادثة.</Body>
     <Button disabled={sending} onPress={()=>setVersion(n=>n+1)}>إعادة القراءة</Button>
    </Stack>:<>
     {!page.items.length?<Body>لا توجد رسائل في هذه الصفحة.</Body>:null}
     {[...page.items].reverse().map(message=><Stack key={message.id} gap="xs" padding="sm" radius="medium"
      background={message.role===(storeId===undefined?'customer':'merchant')?'tint':'surface'}>
      <Body emphasis="strong">{message.role==='customer'?'العميل':'التاجر'}</Body>
      <Body>{message.body}</Body>
      {message.audio?<MessageAudio client={client} session={session} orderId={orderId} storeId={storeId} messageId={message.id}/>:null}
      {message.image||message.video?<ConversationVisualAttachment kind={message.video?'video':'image'}
       load={()=>client.orderVisual(session,orderId,storeId,message.id,message.video?'video':'image')}/>:null}
      {message.document?<MessageDocument client={client} session={session} orderId={orderId} storeId={storeId} messageId={message.id}/>:null}
      <Body color="muted">{formatDate(message.sentAt)}</Body>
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
    {!pending&&!audio&&!document&&!visual?<VoiceRecorder disabled={sending||picking} onReady={setAudio} onBusy={setRecording}/>:null}
    {!pending&&!audio&&!document&&!visual?<Button variant="secondary" disabled={sending||recording||picking}
     onPress={()=>void selectDocument()}>اختيار مستند PDF</Button>:null}
    {!pending&&!audio&&!document&&!visual?<VisualPicker disabled={sending||recording||picking} onReady={setVisual} onBusy={setPicking}/>:null}
    {visual?<Stack gap="sm"><VisualPlayback visual={visual}/>
     <Button disabled={sending||!!pending} onPress={()=>void send()}>إرسال الوسائط</Button>
     <Button variant="ghost" disabled={sending||!!pending} onPress={()=>setVisual(null)}>حذف الوسائط المختارة</Button>
    </Stack>:null}
    {document?<Stack gap="sm">
     <Body>تم اختيار مستند PDF للمحادثة.</Body>
     <Button disabled={sending||!!pending} onPress={()=>void send()}>إرسال المستند</Button>
     <Button variant="ghost" disabled={sending||!!pending} onPress={()=>setDocument(null)}>حذف المستند المختار</Button>
    </Stack>:null}
    {audio?<Stack gap="sm">
     <VoicePlayback audio={audio}/>
     <Button disabled={sending||!!pending} onPress={()=>void send()}>إرسال التسجيل الصوتي</Button>
     <Button variant="ghost" disabled={sending||!!pending} onPress={()=>setAudio(null)}>حذف التسجيل</Button>
    </Stack>:null}
    <Field aria-label="نص الرسالة" label="نص الرسالة" value={draft} onChangeText={setDraft}
     maxLength={1000} disabled={sending||!!pending}/>
    {(!audio&&!document&&!visual)||pending?<Button variant="primary" disabled={sending||recording||picking||(!pending&&!validOrderMessageBody(draft.trim()))}
     onPress={()=>void send()}>{pending?'إعادة محاولة الرسالة نفسها':'إرسال الرسالة'}</Button>:null}
   </>:null}
  </Stack>:null}
 </Stack>;
}

function MessageDocument({client,session,orderId,storeId,messageId}:{
 client:Client;session:Session;orderId:number;storeId?:number;messageId:number;
}){
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState(false);
 const [saved,setSaved]=useState(false);
 async function share(){
  if(busy)return;
  setBusy(true);setError(false);
  try{const result=await shareOrderDocument(await client.orderDocument(session,orderId,storeId,messageId));setSaved(result==='saved')}
  catch{setError(true)}
  finally{setBusy(false)}
 }
 return <Stack gap="xs">
  <Button disabled={busy} onPress={()=>void share()}>{localSimulation?'حفظ المستند التجريبي محليًا':'تنزيل أو مشاركة المستند'}</Button>
  {saved&&localSimulation?<Body role="status">تم حفظ نسخة محلية.</Body>:null}
  {error?<Body role="alert">تعذّر تحميل المستند أو مشاركته.</Body>:null}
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
