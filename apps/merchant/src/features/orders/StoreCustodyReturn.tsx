import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {isDefiniteWriteRejection,validDraftText,type Order,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';

type Command={requestId:string;expectedRevision:number;action:'confirm';reason:string};
type ReturnState=Awaited<ReturnType<ProductClient['merchantStoreCustodyReturn']>>;

function validCommand(v:unknown):v is Command{
 if(!v||typeof v!=='object'||Array.isArray(v))return false;
 const c=v as Command;
 return Object.keys(c).length===4&&typeof c.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(c.requestId)&&
  Number.isSafeInteger(c.expectedRevision)&&c.expectedRevision>0&&c.action==='confirm'&&
  typeof c.reason==='string'&&c.reason===c.reason.trim()&&Array.from(c.reason).length>=1&&
  Array.from(c.reason).length<=1000&&validDraftText(c.reason);
}

function commandSlot(scope:string|undefined,storeId:number,orderId:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const native=Platform.OS!=='web';
  return createCommandSlot<Command>({prefix:'bthwani.merchant.safety-custody-return.v1.',scope,
   entityKey:`${storeId}.${orderId}`,storage:native?nativeCommandStorage:webCommandStorage,
   environment:native?nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''):undefined,
   validate:validCommand,requestId:c=>c.requestId});
 }catch{return null}
}

export function StoreCustodyReturn({client,session,storeId,order,onChanged,busy}:{
 client:ProductClient;session:Session;storeId:number;order:Order;onChanged:()=>void;busy:boolean;
}){
 const scope=client.context(session);
 const slot=commandSlot(scope,storeId,order.id);
 const [pending,setPending]=useState<Command|'unavailable'|null>(()=>slot?.read()??(slot?null:'unavailable'));
 const [opened,setOpened]=useState(()=>pending!==null&&pending!=='unavailable');
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{revision:string;attempt:number;value:ReturnState}>();
 const [failed,setFailed]=useState(false);
 const [sending,setSending]=useState(false);
 const [message,setMessage]=useState('');
 const [reason,setReason]=useState('تأكيد استلام المتجر للشحنة المرتجعة');
 const writing=useRef(false),generation=useRef(0);
 const {id,revision}=order;
 const value=read?.revision===revision&&read.attempt===attempt?read.value:undefined;
 const reload=useCallback(()=>setAttempt(n=>n+1),[]);
 useEffect(()=>{
  if(!opened)return;
  const run=++generation.current;
  const activeSlot=commandSlot(scope,storeId,id);
  void client.merchantStoreCustodyReturn(session,storeId,id).then(result=>{
   if(generation.current!==run)return;
   const saved=activeSlot?.read()??(activeSlot?null:'unavailable');
   if(saved&&saved!=='unavailable'&&result.confirmation?.requestId===saved.requestId){
    activeSlot?.remove(saved.requestId);
   }
   setPending(activeSlot?.read()??(activeSlot?null:'unavailable'));
   setRead({revision,attempt,value:result});setFailed(false);
  },()=>{if(generation.current===run)setFailed(true)});
  return ()=>{generation.current++};
 },[opened,client,session,storeId,id,revision,attempt,scope]);

 async function submit(saved?:Command){
  if(writing.current||busy||!value||!slot)return;
  let command=saved;
  if(!command){
   const candidate={requestId:supportsMerchantRequestId()?merchantRequestId():'',expectedRevision:value.revision,
    action:'confirm' as const,reason:reason.trim()};
   if(value.state!=='requested'||!validCommand(candidate))return;
   if(!slot.write(candidate)){setPending(slot.read()??'unavailable');setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل التأكيد.');return}
   command=candidate;
  }
  writing.current=true;setSending(true);setPending(command);setMessage('');
  const run=generation.current;
  try{
   await client.commandMerchantStoreCustodyReturn(session,storeId,id,command);
   slot.remove(command.requestId);
   if(generation.current!==run){setPending(slot.read());reload();return}
   setPending(slot.read());setMessage('تأكد استلام الشحنة المرتجعة.');reload();onChanged();
  }catch(error){
   if(generation.current!==run)return;
   if(isDefiniteWriteRejection(error)&&[400,409].includes(error.status)){
    slot.remove(command.requestId);setPending(slot.read());
    setMessage('لم يُقبل التأكيد. حدّث حالة الحيازة قبل المتابعة.');reload();
   }else setMessage('لم تتأكد النتيجة. تحقّق من المحاولة المحفوظة قبل إرسال تأكيد جديد.');
  }finally{writing.current=false;setSending(false)}
 }

 if(!opened){
  if(order.deliveryStatus!=='picked_up'&&order.deliveryStatus!=='returned')return null;
  return <Button variant="secondary" disabled={busy} onPress={()=>setOpened(true)}>مراجعة إرجاع الحيازة للمتجر</Button>;
 }
 return <Stack gap="sm">
  <Body emphasis="strong">إرجاع الحيازة للمتجر</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning" role="alert">تعذّر قراءة سجل المحاولات. لا يمكن إرسال تأكيد جديد.</Banner>:null}
  {failed?<Banner tone="warning" role="alert">تعذّر التحقق من حالة الإرجاع.</Banner>:
   !value?<Body role="status">جارٍ التحقق من حالة الإرجاع…</Body>:null}
  {value?.state==='returned'?<Body role="status">تأكد استلام المتجر للشحنة المرتجعة.</Body>:null}
  {value?.state==='none'?<Body color="muted">لا يوجد طلب إرجاع حيازة مسجّل.</Body>:null}
  {pending&&pending!=='unavailable'&&value?<Button disabled={busy||sending} onPress={()=>void submit(pending)}>التحقق من التأكيد المحفوظ</Button>:null}
  {value?.state==='requested'&&!pending?<>
   <Body>طلب الكابتن إعادة الشحنة. أكّد فقط بعد استلامها فعليًا في المتجر. لا يغيّر التأكيد حالة الدفع أو يمنح استردادًا.</Body>
   {value.request?.reason?<Body color="muted">سبب الطلب · {value.request.reason}</Body>:null}
   <Field label="سبب تأكيد الاستلام" value={reason} maxLength={1000} disabled={busy||sending} onChangeText={setReason}/>
   <Button disabled={busy||sending||!supportsMerchantRequestId()||!reason.trim()||!validDraftText(reason.trim())}
    onPress={()=>void submit()}>أؤكد استلام الشحنة فعليًا</Button>
  </>:null}
  <Button variant="secondary" disabled={busy||sending} onPress={reload}>تحديث حالة الإرجاع</Button>
  {!pending?<Button variant="ghost" disabled={busy||sending} onPress={()=>{setOpened(false);setMessage('')}}>إغلاق المراجعة</Button>:null}
 </Stack>;
}
