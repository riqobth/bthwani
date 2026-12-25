import {uuid} from 'expo';
import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,parcelQuoteTimeLabel,ServiceError,type Session,type ShoppingRequest} from '@bthwani/api-client';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Banner,Body,Button,Card,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {clearShoppingCheckpoint,readShoppingCheckpoint,saveShoppingCheckpoint,type ShoppingCheckpoint} from './shopping-checkpoint';
import {shoppingFingerprint} from './shopping-fingerprint';

const labels:Record<string,string>={
 draft:'بانتظار المراجعة',quoted:'عرض بانتظار موافقتك',accepted:'تم قبول العرض',
 purchasing:'جارٍ الشراء',purchase_unknown:'نتيجة الشراء قيد التحقق',purchased:'تم الشراء',
 received_hub:'وصل إلى المركز',grouped_assigned:'أُسند للتوصيل المحلي',delivered:'تم التسليم',cancelled:'ملغي',
};

export function GlobalShoppingScreen({client,session,scope,person}:{client:Client;session:Session;scope:string;person:number}){
 const [items,setItems]=useState<ShoppingRequest[]>([]);
 const [before,setBefore]=useState<number>();
 const [previous,setPrevious]=useState<(number|undefined)[]>([]);
 const [checkpoint,setCheckpoint]=useState<ShoppingCheckpoint>();
 const [creating,setCreating]=useState(false);
 const [url,setUrl]=useState(''),[options,setOptions]=useState(''),[quantity,setQuantity]=useState('1');
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false),[blocked,setBlocked]=useState(true);
 const writing=useRef(false),alive=useRef(false);
 const load=useCallback(async(cursor?:number)=>{
  const rows=await client.customerShoppingRequests(session,cursor);
  if(alive.current)setItems(rows);
  return rows;
 },[client,session]);
 const recover=useCallback(async()=>{
  const saved=readShoppingCheckpoint(scope,person);
  if(alive.current)setCheckpoint(saved);
  if(!saved)return;
  try{
   const found=await client.customerShoppingRequestByKey(session,saved.requestId);
   clearShoppingCheckpoint(scope,person,saved.requestId);
   if(alive.current){
    setMessage('تم العثور على الطلب المحفوظ رقم '+found.id+'.');
    setCheckpoint(readShoppingCheckpoint(scope,person));
   }
  }catch(error){
   if(error instanceof ServiceError&&error.status===404){
    if(alive.current)setMessage('لم تتأكد نتيجة الإرسال السابق. أدخل البيانات الأصلية لإعادة محاولة الطلب نفسه.');
   }else throw error;
  }
 },[client,session,scope,person]);
 const initialize=useCallback(async()=>{
  setBlocked(true);
  try{await recover();await load();if(alive.current)setBlocked(false)}
  catch{if(alive.current)setMessage('تعذر التحقق من الطلبات أو استعادة الإرسال السابق. أعد التحقق.')}
 },[recover,load]);
 useEffect(()=>{
  alive.current=true;void initialize();
  return ()=>{alive.current=false};
 },[initialize]);
 async function submit(){
  const qty=Number(quantity),productUrl=url.trim(),optionsText=options.trim();
  if(!/^https?:\/\//.test(productUrl)||!Number.isSafeInteger(qty)||qty<1||productUrl.length>2048||Array.from(optionsText).length>500){
   setMessage('أدخل رابطًا صحيحًا وكمية موجبة وخيارات مختصرة.');return;
  }
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  let newKey:string|undefined;
  try{
   const requestId=checkpoint?.requestId??uuid.v4();
   const fingerprint=await shoppingFingerprint(requestId,productUrl,optionsText,qty);
   if(checkpoint&&checkpoint.fingerprint!==fingerprint){
    setMessage('البيانات تختلف عن الطلب السابق. أعد إدخال البيانات الأصلية.');return;
   }
   if(!checkpoint){
    const saved={requestId,fingerprint};
    saveShoppingCheckpoint(scope,person,saved);newKey=requestId;setCheckpoint(saved);
   }
   const result=await client.createShoppingRequest(session,{requestId,productUrl,optionsText,quantity:qty});
   clearShoppingCheckpoint(scope,person,requestId);
   if(!alive.current)return;
   setCheckpoint(readShoppingCheckpoint(scope,person));setUrl('');setOptions('');setQuantity('1');setCreating(false);
   setMessage('تم إرسال الطلب رقم '+result.id+'.');setBefore(undefined);setPrevious([]);
   try{await load()}catch{setBlocked(true);setMessage('تم الإرسال. تعذر تحديث القائمة، أعد التحقق.')}
  }catch(error){
   if(error instanceof ServiceError&&error.status===400&&newKey){
    clearShoppingCheckpoint(scope,person,newKey);
    if(alive.current)setCheckpoint(readShoppingCheckpoint(scope,person));
   }
   if(alive.current)setMessage(error instanceof ServiceError&&error.status===400
    ?'لم تُقبل البيانات. تحقق من الرابط والكمية، ثم أعد التحقق من الطلب المحفوظ.'
    :'لم تتأكد نتيجة الإرسال. تحقّق من الطلب المحفوظ قبل إعادة المحاولة.');
  }finally{writing.current=false;if(alive.current)setBusy(false)}
 }
 async function action(row:ShoppingRequest,kind:'accept'|'cancel'){
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  let uncertain=false;
  try{
   if(kind==='accept'&&row.quote)await client.acceptShoppingQuote(session,row.id,{revision:row.revision,quoteRevision:row.quote.revision});
   else if(kind==='cancel')await client.cancelShoppingRequest(session,row.id,row.revision);
   setMessage(kind==='accept'?'تم قبول العرض.':'تم إلغاء الطلب.');
  }catch{uncertain=true}
  try{
   const rows=await load(before),current=rows.find(item=>item.id===row.id);
   if(uncertain){
    const confirmed=kind==='cancel'?current?.state==='cancelled':
     !!row.quote&&current?.acceptedQuoteRevision===row.quote.revision;
    setMessage(confirmed?(kind==='accept'?'تم التحقق من قبول العرض.':'تم التحقق من إلغاء الطلب.'):
     'تعذر تأكيد العملية. راجع الحالة المحدثة قبل المحاولة مجددًا.');
   }
  }catch{
   if(alive.current){setBlocked(true);setItems([]);setMessage('تعذر تحديث حالة الطلب. أعد التحقق قبل المتابعة.')}
  }finally{
   writing.current=false;if(alive.current)setBusy(false);
  }
 }
 async function move(cursor:number|undefined,history:(number|undefined)[]){
  if(writing.current)return;
  setBusy(true);
  try{await load(cursor);setBefore(cursor);setPrevious(history)}
  catch{setMessage('تعذر تحميل الصفحة. أعد المحاولة.')}
  finally{setBusy(false)}
 }
 return <Stack padding="lg" gap="md">
  {message?<Banner tone="info">{message}</Banner>:null}
  {blocked||checkpoint?<Button variant="secondary" disabled={busy} onPress={()=>void initialize()}>التحقق من الطلبات المحفوظة</Button>:null}
  {!blocked&&!checkpoint&&!creating&&items.length>0?
   <Button variant="primary" disabled={busy} onPress={()=>setCreating(true)}>طلب تسوق جديد</Button>:null}
  {!blocked&&(creating||checkpoint||items.length===0)?<Card><Stack gap="sm">
   <SectionTitle>طلب تسوق جديد</SectionTitle>
   <Field label="رابط المنتج" value={url} onChangeText={setUrl} placeholder="https://..." autoCapitalize="none"/>
   <Field label="الخيارات" value={options} onChangeText={setOptions} placeholder="اللون أو المقاس"/>
   <Field label="الكمية" value={quantity} onChangeText={setQuantity} keyboardType="number-pad"/>
   <Button variant="primary" disabled={busy} onPress={()=>void submit()}>{checkpoint?'إعادة محاولة الطلب نفسه':'إرسال الطلب'}</Button>
   {creating&&!checkpoint?<Button variant="ghost" disabled={busy} onPress={()=>{setCreating(false);setUrl('');setOptions('');setQuantity('1')}}>إغلاق النموذج</Button>:null}
  </Stack></Card>:null}
  {items.map(row=><Card key={row.id}><Stack gap="sm">
   <Body emphasis="strong">{'طلب رقم '+row.id+' · '+labels[row.state]}</Body>
   <Body>{row.productUrl}</Body><Body>{'الكمية: '+row.quantity+' · '+row.optionsText}</Body>
   {row.quote?<Stack gap="xs">
    <Body>{'تكلفة المنتج · '+formatMoney(row.quote.productMinor,row.quote.currency)}</Body>
    <Body>{'الشحن الدولي · '+formatMoney(row.quote.internationalShipMinor,row.quote.currency)}</Body>
    <Body>{'الرسوم والضرائب · '+formatMoney(row.quote.dutiesFeesMinor,row.quote.currency)}</Body>
    <Body>{'التوصيل المحلي · '+formatMoney(row.quote.localDeliveryMinor,row.quote.currency)}</Body>
    <Body emphasis="strong">{'الإجمالي · '+formatMoney(row.quote.productMinor+row.quote.internationalShipMinor+row.quote.dutiesFeesMinor+row.quote.localDeliveryMinor,row.quote.currency)}</Body>
    <Body>{'صلاحية العرض حتى '+new Date(row.quote.expiresAt).toLocaleString('ar')}</Body>
    <Body>{row.quote.estimatedDeliveryAt?'التسليم المتوقع بتوقيت اليمن · '+parcelQuoteTimeLabel(row.quote.estimatedDeliveryAt):'موعد التسليم غير محدد. يلزم عرض جديد.'}</Body>
    {row.state==='quoted'?<Button variant="primary" disabled={busy||blocked||!row.quote.estimatedDeliveryAt||
      Date.parse(row.quote.expiresAt)<=Date.now()||Date.parse(row.quote.estimatedDeliveryAt)<=Date.now()} onPress={()=>void action(row,'accept')}>قبول العرض المعروض</Button>:null}
   </Stack>:null}
   {['draft','quoted','accepted'].includes(row.state)?<Button variant="secondary" disabled={busy||blocked} onPress={()=>void action(row,'cancel')}>إلغاء الطلب</Button>:null}
  </Stack></Card>)}
  {items.length===50?<Button variant="secondary" disabled={busy} onPress={()=>void move(items.at(-1)?.id,[...previous,before])}>الصفحة التالية</Button>:null}
  {previous.length?<Button variant="ghost" disabled={busy} onPress={()=>void move(previous.at(-1),previous.slice(0,-1))}>الصفحة السابقة</Button>:null}
 </Stack>;
}
