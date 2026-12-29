import {useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {isDefiniteWriteRejection,validDraftText,type ProductClient,type Session,type StoreCustodyReturn,type StoreCustodyReturnCommand} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';

const secureOptions={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
type Command=StoreCustodyReturnCommand&{action:'request'};
function valid(c:unknown):c is Command{
 if(!c||typeof c!=='object'||Array.isArray(c))return false;
 const v=c as Command;
 return Object.keys(v).length===4&&typeof v.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(v.requestId)&&
  Number.isSafeInteger(v.expectedRevision)&&v.expectedRevision>0&&v.action==='request'&&
  typeof v.reason==='string'&&v.reason===v.reason.trim()&&Array.from(v.reason).length>0&&
  Array.from(v.reason).length<=1000&&validDraftText(v.reason);
}
function storageKey(scope:string|undefined,id:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return undefined;
 const environment=Platform.OS==='web'?'':[
  process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL
 ].map(value=>{try{return Array.from(new URL(value??'').origin,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('')}catch{return ''}}).join('_');
 if(Platform.OS!=='web'&&(!environment||environment.startsWith('_')||environment.endsWith('_')))return undefined;
 return 'bthwani.captain.custody-return.v1.'+environment+'.'+scope+'.'+id;
}
async function read(key:string):Promise<Command|null|'unavailable'>{
 try{
  const raw=Platform.OS==='web'?localStorage.getItem(key):await SecureStore.getItemAsync(key,secureOptions);
  if(raw===null)return null;
  const value:unknown=JSON.parse(raw);return valid(value)?value:'unavailable';
 }catch{return 'unavailable'}
}
async function save(key:string,c:Command){
 if(await read(key)!==null)throw new Error('Pending command');
 const raw=JSON.stringify(c);
 if(Platform.OS==='web')localStorage.setItem(key,raw);else await SecureStore.setItemAsync(key,raw,secureOptions);
 const saved=await read(key);if(!saved||saved==='unavailable'||saved.requestId!==c.requestId)throw new Error('Storage unavailable');
}
async function remove(key:string,id:string){
 const saved=await read(key);if(!saved||saved==='unavailable'||saved.requestId!==id)return;
 if(Platform.OS==='web')localStorage.removeItem(key);else await SecureStore.deleteItemAsync(key,secureOptions);
}

export function CaptainCustodyReturn({client,session,orderId}:{client:ProductClient;session:Session;orderId:number}){
 const scope=client.context(session),key=storageKey(scope,orderId);
 const [value,setValue]=useState<StoreCustodyReturn>();
 const [pending,setPending]=useState<Command|null|'unavailable'>('unavailable');
 const [reason,setReason]=useState('تعذّر التسليم بأمان، طلب إرجاع الشحنة للمتجر');
 const [message,setMessage]=useState(''),[review,setReview]=useState(false),[busy,setBusy]=useState(false);
 const [attempt,setAttempt]=useState(0);const writing=useRef(false),generation=useRef(0);
 useEffect(()=>{
  void attempt;
  if(!key){setMessage('تعذّر التحقق من الحساب. تواصل مع الدعم.');return}
  const run=++generation.current;
  setValue(undefined);
  void Promise.all([read(key),client.captainStoreCustodyReturn(session,orderId)]).then(async([saved,result])=>{
   if(generation.current!==run)return;
   if(saved&&saved!=='unavailable'&&result.request?.requestId===saved.requestId){await remove(key,saved.requestId);saved=await read(key)}
   if(generation.current!==run)return;
   setPending(saved);setValue(result);
  },()=>{if(generation.current===run)setMessage('تعذّر التحقق من الحيازة. أعد المحاولة أو تواصل مع الدعم.')});
  return ()=>{generation.current++};
 },[client,session,orderId,key,attempt]);
 async function submit(saved?:Command){
  if(writing.current||!key||!value)return;
  const c=saved??{requestId:uuid.v4(),expectedRevision:value.revision,action:'request' as const,reason:reason.trim()};
  if(!valid(c)||(!saved&&value.state!=='none'))return;
  writing.current=true;setBusy(true);setMessage('');
  try{
   if(!saved)await save(key,c);
   setPending(c);
   await client.commandCaptainStoreCustodyReturn(session,orderId,c);
   await remove(key,c.requestId);setPending(await read(key));
   setMessage('سُجّل طلب الإرجاع. سلّم الشحنة للمتجر ليؤكد استلامها.');setReview(false);
   setAttempt(n=>n+1);
  }catch(e){
   if(isDefiniteWriteRejection(e)&&[400,409].includes(e.status)){
    await remove(key,c.requestId);setPending(await read(key));setReview(false);
    setMessage('لم يُقبل الطلب. حدّث حالة الحيازة قبل المتابعة.');setAttempt(n=>n+1);
   }else{setPending(await read(key));setMessage('لم تتأكد النتيجة. تحقّق من المحاولة نفسها قبل المتابعة.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm">
  <Body emphasis="strong">إرجاع الحيازة إلى المتجر</Body>
  <Body color="muted">احتفظ بالشحنة بأمان إلى أن يستلمها المتجر ويؤكد الاستلام. تظل التسوية قيد المراجعة.</Body>
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
  {pending==='unavailable'?<Body color="warning">تعذّر قراءة سجل المحاولة. تواصل مع الدعم قبل إرسال طلب جديد.</Body>:
   pending?<Button disabled={busy} onPress={()=>void submit(pending)}>التحقق من طلب الإرجاع المحفوظ</Button>:
   value?.state==='requested'?<Body role="status">طلب الإرجاع مسجّل. ينتظر تأكيد المتجر.</Body>:
   value?.state==='returned'?<Body role="status">أكد المتجر استلام الشحنة.</Body>:
   value?.state==='none'?<>{review?<Stack gap="sm">
    <Body>أكّد أنك ستعيد الشحنة إلى المتجر، مع بقاء الطلب موقوفًا.</Body>
    <Field label="سبب الإرجاع" value={reason} onChangeText={setReason} maxLength={1000}/>
    <Button disabled={busy||!validDraftText(reason.trim())||!reason.trim()} onPress={()=>void submit()}>تأكيد طلب الإرجاع</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setReview(false)}>رجوع</Button>
   </Stack>:<Button disabled={busy} onPress={()=>setReview(true)}>مراجعة طلب الإرجاع</Button>}</>:null}
  <Button variant="ghost" disabled={busy} onPress={()=>setAttempt(n=>n+1)}>تحديث حالة الحيازة</Button>
 </Stack>;
}
