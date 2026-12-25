import {uuid} from 'expo';
import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,type productClient,type Session,type ShoppingGroupDelivery,type ShoppingGroupConfirmInput} from '@bthwani/api-client';
import {Body,Button,Card,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {clearShoppingGroupCommand,shoppingGroupCommand} from '@bthwani/ui-expo/shopping-group-command';

type Props={client:ReturnType<typeof productClient>;session:Session;scope:string;onChanged:()=>Promise<unknown>};
export function ShoppingDeliveries({client,session,scope,onChanged}:Props){
 const [items,setItems]=useState<ShoppingGroupDelivery[]>([]),[before,setBefore]=useState<number>(),[next,setNext]=useState<number|null>(null);
 const [error,setError]=useState(''),live=useRef(true),generation=useRef(0);
 const load=useCallback(async()=>{
  const n=++generation.current;
  try{
   const page=await client.customerShoppingDeliveryItems(session,before);
   if(live.current&&n===generation.current){setItems(page.items);setNext(page.next);setError('')}
  }catch{if(live.current&&n===generation.current){setItems([]);setNext(null);setError('تعذر التحقق من طلبات التسليم. أعد المحاولة.')}}
 },[client,session,before]);
 useEffect(()=>{live.current=true;void load();return()=>{live.current=false;generation.current++}},[load]);
 const changed=async()=>{await load();await onChanged()};
 return <Stack gap="sm">
  {items.length||error?<SectionTitle>تأكيد تسليم التسوق</SectionTitle>:null}
  {error?<Body color="muted">{error}</Body>:null}
  {items.map(item=><Delivery key={item.groupId+':'+item.requestId+':'+item.revision} {...{client,session,scope,item}} onChanged={changed}/>)}
  {before!==undefined||next?<Stack flexDirection="row" gap="sm">
   <Button disabled={before===undefined} onPress={()=>setBefore(undefined)}>الأحدث</Button>
   <Button disabled={!next} onPress={()=>setBefore(next??undefined)}>طلبات أقدم</Button>
  </Stack>:null}
 </Stack>;
}
function Delivery({client,session,scope,item,onChanged}:{client:Props['client'];session:Session;scope:string;item:ShoppingGroupDelivery;onChanged:()=>Promise<unknown>}){
 const [proof,setProof]=useState(''),[notice,setNotice]=useState(''),[busy,setBusy]=useState(false);
 const [pending,setPending]=useState<ShoppingGroupConfirmInput>(),[until,setUntil]=useState(0);
 const writing=useRef(false),live=useRef(true);
 const purpose='confirm.'+item.groupId+'.'+item.requestId+'.'+item.revision;
 useEffect(()=>{live.current=true;return()=>{live.current=false}},[]);
 useEffect(()=>{
  if(!until)return;
  const timer=setTimeout(()=>setUntil(0),Math.max(0,until-Date.now()));
  return()=>clearTimeout(timer);
 },[until]);
 async function send(input:ShoppingGroupConfirmInput,retry=false){
  if(writing.current)return;
  writing.current=true;setBusy(true);setNotice('');
  try{
   const result=await client.confirmShoppingGroupDelivery(session,item.groupId,item.requestId,input);
   if(!live.current)return;
   setPending(undefined);setProof('');
   if('proofRejected'in result){
    clearShoppingGroupCommand(scope,purpose);
    setUntil(Date.now()+result.retryAfterSeconds*1000);setNotice('الرمز غير صحيح أو المحاولة مؤجلة. انتظر قليلًا ثم تحقق من الرمز.');
   }else{
    clearShoppingGroupCommand(scope,purpose);setNotice('تم تأكيد التسليم.');await onChanged();
   }
  }catch(e){
   if(!live.current)return;
   if(e instanceof ServiceError&&[400,403,404,409].includes(e.status)&&!(retry&&e.status===403)){
    clearShoppingGroupCommand(scope,purpose);setPending(undefined);setProof('');
    setNotice('تغيرت حالة الطلب. جارٍ تحديثها.');await onChanged();
   }else{
    setPending(input);setNotice('لم تتأكد نتيجة التأكيد. أعد محاولة العملية نفسها.');await onChanged();
   }
  }finally{writing.current=false;if(live.current)setBusy(false)}
 }
 function confirm(){
  if(writing.current||until||!/^[0-9A-F]{8}$/.test(proof))return;
  try{
   const commandId=shoppingGroupCommand(scope,purpose,()=>uuid.v4());
   void send({commandId,itemRevision:item.revision,proof});
  }catch{setNotice('تعذر حفظ هوية العملية على الجهاز. أعد المحاولة.')}
 }
 return <Card gap="sm">
  <Body emphasis="strong">{'طلب '+item.requestId}</Body>
  {notice?<Body color="muted">{notice}</Body>:null}
  {item.state==='return_pending'?<Body>الطرد في طريقه للعودة إلى المركز.</Body>:<>
   <Body>بعد استلام الطرد، أدخل رمز التسليم الذي يعرضه الكابتن.</Body>
   <Field label="رمز التسليم" value={proof} onChangeText={v=>setProof(v.toUpperCase().replace(/[^0-9A-F]/g,'').slice(0,8))}
    autoCapitalize="characters" autoCorrect={false} disabled={busy||!!pending}/>
   {pending?<Button disabled={busy} onPress={()=>void send(pending,true)}>إعادة محاولة التأكيد نفسه</Button>:
    <Button variant="primary" disabled={busy||!!until||proof.length!==8} onPress={confirm}>تأكيد استلام الطرد</Button>}
  </>}
 </Card>;
}

export function LegacyDeliveryConfirmation({client,session,scope,id,revision,onChanged}:{
 client:Props['client'];session:Session;scope:string;id:number;revision:number;onChanged:()=>Promise<unknown>
}){
 const [busy,setBusy]=useState(false),[notice,setNotice]=useState(''),[uncertain,setUncertain]=useState(false);
 const writing=useRef(false);
 const purpose='legacy.'+id+'.'+revision;
 async function confirm(){
  if(writing.current)return;
  writing.current=true;setBusy(true);
  try{
   const commandId=shoppingGroupCommand(scope,purpose,()=>uuid.v4());
   await client.confirmLegacyShoppingDelivery(session,id,{commandId,revision});
   clearShoppingGroupCommand(scope,purpose);setUncertain(false);setNotice('تم تسجيل تأكيد الاستلام.');await onChanged();
  }catch(e){
   if(e instanceof ServiceError&&[400,403,404,409].includes(e.status)&&!(uncertain&&e.status===403)){
    clearShoppingGroupCommand(scope,purpose);setUncertain(false);setNotice('تغيرت حالة الطلب. أعد التحقق منها.');await onChanged();
   }else{setUncertain(true);setNotice('لم تتأكد نتيجة العملية. أعد محاولة التأكيد نفسه.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="xs">
  <Body color="muted">هذا تسليم سابق لا توجد له عهدة موثقة. أكد الاستلام فقط إذا استلمت الطرد بالفعل.</Body>
  {notice?<Body color="muted">{notice}</Body>:null}
  <Button variant="primary" disabled={busy} onPress={()=>void confirm()}>{uncertain?'إعادة محاولة التأكيد نفسه':'تأكيد استلام الطلب السابق'}</Button>
 </Stack>;
}
