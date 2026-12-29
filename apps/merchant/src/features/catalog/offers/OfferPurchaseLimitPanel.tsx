import {useCallback,useEffect,useRef,useState} from 'react';
import {parseIntegerInput,ServiceError,type OfferPurchaseLimit,type OfferPurchaseLimitInput} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import type {GTINAccess} from '../identity/GTINLookup';

export function OfferPurchaseLimitPanel({access,itemId,blocked=false}:{access:GTINAccess;itemId:number;blocked?:boolean}){
 const {client,session,storeId}=access;
 const [current,setCurrent]=useState<OfferPurchaseLimit>();
 const [raw,setRaw]=useState('');
 const [attempt,setAttempt]=useState<OfferPurchaseLimitInput>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const running=useRef(false);
 const load=useCallback(async()=>{
  const value=await client.offerPurchaseLimit(session,storeId,itemId);
  setCurrent(value);setRaw(value.limit===null?'':String(value.limit));
 },[client,session,storeId,itemId]);
 useEffect(()=>{
  let active=true;
  client.offerPurchaseLimit(session,storeId,itemId).then(value=>{
   if(active){setCurrent(value);setRaw(value.limit===null?'':String(value.limit));}
  }).catch(()=>{if(active)setMessage('تعذر تحميل حد الشراء. أعد المحاولة.');});
  return ()=>{active=false;};
 },[client,session,storeId,itemId]);
 const value=raw.trim()===''?null:parseIntegerInput(raw,1,2147483647);
 const valid=raw.trim()===''||value!==null;
 function refresh(){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');
  void load().then(()=>setAttempt(undefined)).catch(()=>setMessage('تعذر تحميل حد الشراء. أعد المحاولة.'))
   .finally(()=>{running.current=false;setBusy(false);});
 }
 async function save(){
  if(running.current||blocked||!current||(!attempt&&(!valid||value===current.limit)))return;
  const command=attempt??{limit:value,revision:current.revision};
  running.current=true;setBusy(true);setAttempt(command);setMessage('');
  try{
   const result=await client.setOfferPurchaseLimit(session,storeId,itemId,command);
   setCurrent(result);setRaw(result.limit===null?'':String(result.limit));setAttempt(undefined);
   setMessage('تم حفظ حد الشراء.');
  }catch(error){
   if(error instanceof ServiceError&&[400,404,409].includes(error.status)){
    setAttempt(undefined);setCurrent(undefined);void load().catch(()=>setCurrent(undefined));
    setMessage('لم يُقبل التعديل. راجع الحد الحالي قبل المحاولة.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد التعديل نفسه أو تحقق من الحد الحالي.');
  }finally{running.current=false;setBusy(false);}
 }
 return <Stack gap="xs">
  <Body emphasis="strong">حد الشراء لكل طلب</Body>
  <Body color="muted">اختياري. اترك الحقل فارغًا للسماح بأي كمية متاحة من المخزون.</Body>
  {current?<>
   <Field aria-label="حد الشراء لكل طلب" keyboardType="numeric" value={raw} disabled={blocked||busy||!!attempt}
    onChangeText={text=>{setRaw(text);setMessage('');}}/>
   <Body color="muted">الوحدة · {current.unit}</Body>
   {!valid?<Body role="alert" color="danger">أدخل عددًا صحيحًا موجبًا.</Body>:null}
   <Button disabled={blocked||busy||(!attempt&&(!valid||value===current.limit))} onPress={()=>void save()}>
    {attempt?'إعادة تأكيد الحد':'حفظ حد الشراء'}
   </Button>
  </>:null}
  {message?<Banner tone={attempt?'warning':'info'} role="status">{message}</Banner>:null}
  {(!current||attempt)?<Button variant="secondary" disabled={blocked||busy} onPress={refresh}>التحقق من الحد الحالي</Button>:null}
 </Stack>;
}
