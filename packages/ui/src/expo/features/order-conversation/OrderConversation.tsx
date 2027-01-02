import Feather from '@expo/vector-icons/Feather';
import { uuid } from 'expo';
import { useCallback,useEffect,useRef,useState } from 'react';
import {AppState,Pressable,View} from 'react-native';
import { isDefiniteWriteRejection, ServiceError,validOrderMessageBody,type OrderAudio,type OrderDocument,type ConversationVisual,type OrderMessagePage,type ProductClient as Client,type Session } from '@bthwani/api-client';
import { controlMetrics,radii } from '@bthwani/design-system';
import { Body,Button,Field,Row,Stack } from '../../components/primitives';
import { useDesignTheme } from '../../theme/provider';
import {useProductDateTime} from '../../date-time/provider';
import { VoicePlayback, VoiceRecorder } from './VoiceMessage';
import {VisualPicker,VisualPlayback} from './VisualMessage';
import {ConversationVisualAttachment} from './ConversationVisualAttachment';
import {pickOrderDocument} from './document-file';
import {shareOrderDocument} from './share-document';
import {localSimulation} from '../../development/local-simulation';
import {beginConversationMedia,conversationCommands,conversationDrafts,endConversationMedia,type ConversationCommand as Pending} from './conversation-memory';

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
 const theme=useDesignTheme();
 const formatDate=useProductDateTime();
 const [open,setOpen]=useState(initialOpen);
 const [showAttach,setShowAttach]=useState(false);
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
 const pickingRef=useRef(false);
 const setPickingState=useCallback((value:boolean)=>{
  if(value&&!pickingRef.current)beginConversationMedia();
  else if(!value&&pickingRef.current)endConversationMedia();
  pickingRef.current=value;setPicking(value);
 },[]);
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
 const recordingRef=useRef(false);
 const setRecordingState=useCallback((value:boolean)=>{
  if(value&&!recordingRef.current)beginConversationMedia();
  else if(!value&&recordingRef.current)endConversationMedia();
  recordingRef.current=value;setRecording(value);
 },[]);
 useEffect(()=>()=>{
  if(pickingRef.current){pickingRef.current=false;endConversationMedia()}
  if(recordingRef.current){recordingRef.current=false;endConversationMedia()}
 },[]);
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
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   // Do not unmount pickers or invalidate in-flight media/permission results
   // when the system picker or permission dialog briefly backgrounds the app.
   if(pickingRef.current||recordingRef.current){
    if(active&&!sending)void load();
    return;
   }
   accessEpoch.current++;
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
  setPickingState(true);setNotice('');
  try{
   const doc=await pickOrderDocument();
   if(doc&&epoch===accessEpoch.current){setDocument(doc);setShowAttach(false)}
  }catch{setNotice('تعذّر اختيار المستند. اختر ملف PDF لا يتجاوز 5 ميغابايت.')}
  finally{setPickingState(false)}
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
 return <Stack gap="xs" testID={`order-conversation-${orderId}`}>
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Button compact variant="ghost" expanded={open} onPress={()=>{setRecordingState(false);setShowAttach(false);setRead(undefined);accessEpoch.current++;setOpen(v=>!v)}}>{open?'إغلاق محادثة الطلب':'محادثة الطلب'}</Button>
   {open&&before===undefined&&page!==undefined&&page!=='unavailable'&&page.items[0]?<Button compact variant="ghost" disabled={marking||sending}
    onPress={()=>{if(page.items[0])void markRead(page.items[0].id)}}>تحديد كمقروء</Button>:null}
  </Row>
  {open?<Stack gap="sm" padding="sm" borderWidth={1} borderColor="border" radius="card" background="canvas">
   {notice?<Body size="caption" color="muted" role="status">{notice}</Body>:null}
   {page===undefined?<Body size="caption" color="muted" role="status">جارٍ تحميل المحادثة…</Body>:
    page==='unavailable'?<Stack gap="xs" alignItems="flex-start">
     <Body size="caption" role="alert" color="warning">تعذّرت قراءة المحادثة.</Body>
     <Button compact variant="secondary" disabled={sending} onPress={()=>setVersion(n=>n+1)}>إعادة القراءة</Button>
    </Stack>:<>
     {!page.items.length?<Body size="caption" color="muted" align="center">لا توجد رسائل بعد. اكتب رسالتك بالأسفل.</Body>:
      <Stack gap="xs">
       {[...page.items].reverse().map(message=>{
        const mine=message.role===(storeId===undefined?'customer':'merchant');
        return <View key={message.id} style={{alignSelf:mine?'flex-start':'flex-end',maxWidth:'85%',paddingHorizontal:12,paddingVertical:8,
         borderRadius:radii.card,borderWidth:mine?0:1,borderColor:theme.border,
         backgroundColor:mine?theme.tint:theme.surface,gap:4}}>
         <Body size="caption" emphasis="strong" color={mine?'accent':'muted'}>{message.role==='customer'?'العميل':'التاجر'}</Body>
         <Body>{message.body}</Body>
         {message.audio?<MessageAudio client={client} session={session} orderId={orderId} storeId={storeId} messageId={message.id}/>:null}
         {message.image||message.video?<ConversationVisualAttachment kind={message.video?'video':'image'}
          load={()=>client.orderVisual(session,orderId,storeId,message.id,message.video?'video':'image')}/>:null}
         {message.document?<MessageDocument client={client} session={session} orderId={orderId} storeId={storeId} messageId={message.id}/>:null}
         <Body size="caption" color="muted">{formatDate(message.sentAt)}</Body>
        </View>;
       })}
      </Stack>}
     {back.length||page.more?<Row gap="xs" justifyContent="center">
      {back.length?<Button compact disabled={sending} variant="ghost" onPress={()=>{
       setBefore(back.at(-1));setBack(v=>v.slice(0,-1));
      }}>الأحدث</Button>:null}
      {page.more?<Button compact disabled={sending} variant="ghost" onPress={()=>{
       const last=page.items.at(-1)?.id;
       if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}
      }}>الأقدم</Button>:null}
     </Row>:null}
    </>}
   {(canSend||pending)&&page!==undefined&&page!=='unavailable'?<Stack gap="xs">
    {showAttach&&!pending&&!audio&&!document&&!visual?<Row gap="sm" alignItems="center" flexWrap="wrap">
     <VoiceRecorder compact disabled={sending||picking} onReady={value=>{setAudio(value);setShowAttach(false)}} onBusy={setRecordingState}/>
     <VisualPicker compact disabled={sending||recording||picking} onReady={value=>{setVisual(value);setShowAttach(false)}} onBusy={setPickingState}/>
     <Pressable accessibilityRole="button" accessibilityLabel="اختيار مستند PDF"
      disabled={sending||recording||picking}
      onPress={()=>void selectDocument()}
      style={{width:40,height:40,alignItems:'center',justifyContent:'center',borderRadius:radii.pill,
       backgroundColor:theme.tint,borderWidth:1,borderColor:theme.border,opacity:sending||recording||picking?0.5:1}}>
      <Feather name="file-text" size={18} color={theme.accent} accessible={false}/>
     </Pressable>
    </Row>:null}
    {visual?<Stack gap="xs" padding="xs" background="surface" radius="control" borderWidth={1} borderColor="border"><VisualPlayback visual={visual}/>
     <Row gap="xs">
      <Button compact flex={1} variant="primary" disabled={sending||!!pending} onPress={()=>void send()}>إرسال</Button>
      <Button compact variant="ghost" disabled={sending||!!pending} onPress={()=>setVisual(null)}>حذف</Button>
     </Row>
    </Stack>:null}
    {document?<Stack gap="xs" padding="xs" background="surface" radius="control" borderWidth={1} borderColor="border">
     <Body size="caption">تم اختيار مستند PDF.</Body>
     <Row gap="xs">
      <Button compact flex={1} variant="primary" disabled={sending||!!pending} onPress={()=>void send()}>إرسال</Button>
      <Button compact variant="ghost" disabled={sending||!!pending} onPress={()=>setDocument(null)}>حذف</Button>
     </Row>
    </Stack>:null}
    {audio?<Stack gap="xs" padding="xs" background="surface" radius="control" borderWidth={1} borderColor="border">
     <VoicePlayback audio={audio}/>
     <Row gap="xs">
      <Button compact flex={1} variant="primary" disabled={sending||!!pending} onPress={()=>void send()}>إرسال</Button>
      <Button compact variant="ghost" disabled={sending||!!pending} onPress={()=>setAudio(null)}>حذف</Button>
     </Row>
    </Stack>:null}
    {(!audio&&!document&&!visual)||pending?<Row alignItems="center" gap="xs">
     {!pending?<Pressable accessibilityRole="button" accessibilityLabel={showAttach?'إغلاق المرفقات':'إرفاق ملف أو تسجيل صوتي'}
      onPress={()=>setShowAttach(v=>!v)} disabled={sending||recording||picking}
      style={{width:40,height:40,borderRadius:radii.pill,backgroundColor:showAttach?theme.tint:theme.surface,
       borderWidth:1,borderColor:showAttach?theme.accent:theme.controlBorder,alignItems:'center',justifyContent:'center'}}>
      <Feather name={showAttach?'x':'paperclip'} size={18} color={showAttach?theme.accent:theme.muted} accessible={false}/>
     </Pressable>:null}
     <Stack flex={1}>
      <Field compact aria-label="نص الرسالة" placeholder="اكتب رسالة…" value={draft} onChangeText={setDraft}
       maxLength={1000} disabled={sending||!!pending}/>
     </Stack>
     <Pressable accessibilityRole="button" accessibilityLabel={pending?'إعادة محاولة الرسالة نفسها':'إرسال الرسالة'}
      disabled={sending||recording||picking||(!pending&&!validOrderMessageBody(draft.trim()))}
      onPress={()=>void send()}
      style={{width:40,height:Math.max(40,controlMetrics.compactHeight-4),borderRadius:radii.pill,
       backgroundColor:sending||recording||picking||(!pending&&!validOrderMessageBody(draft.trim()))?theme.disabled:theme.action,
       alignItems:'center',justifyContent:'center'}}>
      <Feather name="send" size={18}
       color={sending||recording||picking||(!pending&&!validOrderMessageBody(draft.trim()))?theme.disabledText:theme.onAction}
       accessible={false}/>
     </Pressable>
    </Row>:null}
   </Stack>:null}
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
