import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {formatMoney,isDefiniteWriteRejection,validDraftText,type Order,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';

type Command={
 requestId:string;
 expectedRevision:string;
 proposedWindowStart:string;
 proposedWindowEnd:string;
 feeDeltaMinor:number;
 reason:string;
};

const MAX_MINOR=9007199254740991;
function validCommand(value:unknown):value is Command{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const v=value as Partial<Command>;
 return Object.keys(v).length===6&&
  typeof v.requestId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId)&&
  v.requestId!=='00000000-0000-0000-0000-000000000000'&&
  typeof v.expectedRevision==='string'&&/^[1-9][0-9]*$/.test(v.expectedRevision)&&
  typeof v.proposedWindowStart==='string'&&!Number.isNaN(Date.parse(v.proposedWindowStart))&&
  typeof v.proposedWindowEnd==='string'&&Date.parse(v.proposedWindowEnd)>Date.parse(v.proposedWindowStart)&&
  typeof v.feeDeltaMinor==='number'&&Number.isSafeInteger(v.feeDeltaMinor)&&
  v.feeDeltaMinor>=-MAX_MINOR&&v.feeDeltaMinor<=MAX_MINOR&&
  typeof v.reason==='string'&&Array.from(v.reason).length>=1&&Array.from(v.reason).length<=240&&
  v.reason.trim()===v.reason&&validDraftText(v.reason);
}

function formatWindow(start:string,end:string){
 try{
  const s=new Date(start).toLocaleString('ar-SA',{dateStyle:'short',timeStyle:'short'});
  const e=new Date(end).toLocaleString('ar-SA',{timeStyle:'short'});
  return `${s} – ${e}`;
 }catch{return `${start} – ${end}`}
}

type Proposal=NonNullable<Awaited<ReturnType<ProductClient['readStoreOrderDeliveryReschedule']>>>;

export function StoreOrderDeliveryReschedule({client,session,order,busy,onChanged}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;onChanged:()=>void;
}){
 const scope=client.context(session);
 const slot=useMemo(()=>{
  if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
  try{
   const native=Platform.OS!=='web';
   return createCommandSlot<Command>({prefix:'bthwani.merchant.delivery-reschedule.v1.',scope,
    entityKey:`${order.storeId}.${order.id}`,storage:native?nativeCommandStorage:webCommandStorage,
    environment:native?nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''):undefined,
    validate:validCommand,requestId:v=>v.requestId});
  }catch{return null}
 },[scope,order.storeId,order.id]);
 const [opened,setOpened]=useState(false);
 const [proposal,setProposal]=useState<Proposal|null>(null);
 const [pending,setPending]=useState<Command|'unavailable'|null>(null);
 const [windowStart,setWindowStart]=useState('');
 const [windowEnd,setWindowEnd]=useState('');
 const [feeDeltaText,setFeeDeltaText]=useState('0');
 const [reason,setReason]=useState('');
 const [review,setReview]=useState(false);
 const [loading,setLoading]=useState(false);
 const [loaded,setLoaded]=useState(false);
 const [notice,setNotice]=useState('');
 const lock=useRef(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);

 async function load(){
  const run=++generation.current;
  setLoading(true);setLoaded(false);setNotice('');
  try{
   const saved=slot?.read()??(slot?null:'unavailable');
   const value=await client.readStoreOrderDeliveryReschedule(session,order.storeId,order.id);
   if(run!==generation.current)return;
   if(saved&&saved!=='unavailable'&&value?.proposalId===saved.requestId){
    slot?.remove(saved.requestId);
    if(slot?.read()===null){
     setPending(null);setWindowStart('');setWindowEnd('');setFeeDeltaText('0');setReason('');setReview(false);
    }else{
     setPending(saved);setNotice('تأكد الاقتراح، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');
    }
   }else setPending(saved);
   setProposal(value);setLoaded(true);
  }catch{if(run===generation.current)setNotice('تعذّر قراءة اقتراح إعادة الجدولة. أعد التحقق قبل المتابعة.')}
  finally{if(run===generation.current)setLoading(false)}
 }

 async function submit(){
  if(lock.current||busy||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   const parsedFee=Number(feeDeltaText.trim()||'0');
   const candidate={
    requestId:'11111111-1111-1111-1111-111111111111',
    expectedRevision:order.revision,
    proposedWindowStart:windowStart.trim(),
    proposedWindowEnd:windowEnd.trim(),
    feeDeltaMinor:parsedFee,
    reason:reason.trim(),
   };
   if(!review||!supportsMerchantRequestId()||!validCommand(candidate))return;
   command={...candidate,requestId:merchantRequestId()};
   try{if(!slot.write(command))throw new Error('Checkpoint unavailable')}
   catch{setNotice('تعذّر حفظ محاولة آمنة. لم يُرسل الاقتراح.');return}
  }
  lock.current=true;setPending(command);setLoading(true);setNotice('');
  try{
   const value=await client.proposeStoreOrderDeliveryReschedule(session,order.storeId,order.id,command);
   slot.remove(command.requestId);setProposal(value);
   if(slot.read()!==null){
    setNotice('تأكد الاقتراح، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');return;
   }
   setPending(null);setWindowStart('');setWindowEnd('');setFeeDeltaText('0');setReason('');setReview(false);
   setNotice('أُرسل اقتراح الموعد البديل. لن يتغير الموعد حتى تكتمل الموافقات المطلوبة.');onChanged();
  }catch(error){
   if(isDefiniteWriteRejection(error)){
    slot.remove(command.requestId);setReview(false);
    if(slot.read()===null){
     setPending(null);setNotice('تعذّر إرسال الاقتراح. تحقق من حالة الطلب والموعد المقترح.');
    }else setNotice('تعذّر إغلاق سجل المحاولة. أعد التحقق.');
   }else setNotice('لم تتأكد النتيجة. تحقق من الاقتراح أو أعد إرسال المحاولة نفسها.');
  }finally{lock.current=false;setLoading(false)}
 }

 async function coordinate(confirmed:boolean){
  if(lock.current||busy||!proposal||proposal.state!=='pending'||!supportsMerchantRequestId())return;
  lock.current=true;setLoading(true);setNotice('');
  try{
   const value=await client.coordinateOrderDeliveryReschedule(session,order.storeId,order.id,{
    requestId:merchantRequestId(),
    expectedRevision:proposal.expectedRevision,
    proposalId:proposal.proposalId,
    confirmed,
   });
   setProposal(value);
   setNotice(confirmed?'تم تأكيد التنسيق مع جهة التوصيل.':'تم رفض التنسيق وأُلغي الاقتراح.');
   onChanged();
  }catch{
   setNotice('تعذّر تسجيل تنسيق التوصيل. أعد التحقق من الحالة الحالية.');
  }finally{lock.current=false;setLoading(false)}
 }

 const eligible=order.handoverMethod==='delivery'&&['pending','accepted','ready'].includes(order.status);
 if(!eligible)return null;
 if(!opened)return <Button variant="ghost" disabled={busy} onPress={()=>{setOpened(true);void load()}}>
  اقتراح موعد توصيل بديل
 </Button>;
 const canPropose=!proposal||proposal.state==='accepted'||proposal.state==='rejected'||proposal.state==='stale';
 const parsedFee=Number(feeDeltaText.trim()||'0');
 const formValid=validCommand({
  requestId:'11111111-1111-1111-1111-111111111111',
  expectedRevision:order.revision,
  proposedWindowStart:windowStart.trim(),
  proposedWindowEnd:windowEnd.trim(),
  feeDeltaMinor:parsedFee,
  reason:reason.trim(),
 });

 return <Stack gap="sm">
  {loading?<Body role="status">جارٍ التحقق من اقتراح إعادة الجدولة…</Body>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning" role="alert">تعذّر قراءة سجل المحاولات. لا يمكن إرسال اقتراح جديد.</Banner>:null}
  {proposal?<Stack gap="xs">
   <Body emphasis="strong">اقتراح إعادة جدولة التوصيل</Body>
   <Body>الموعد المقترح · {formatWindow(proposal.proposedWindowStart,proposal.proposedWindowEnd)}</Body>
   {proposal.originalWindowStart&&proposal.originalWindowEnd?
    <Body color="muted">الموعد السابق · {formatWindow(proposal.originalWindowStart,proposal.originalWindowEnd)}</Body>:null}
   <Body>السبب · {proposal.reason}</Body>
   {proposal.feeDeltaMinor!==0?
    <Body>فرق الرسوم · {formatMoney(proposal.feeDeltaMinor,proposal.currency)}</Body>:
    <Body color="muted">بدون فرق في رسوم التوصيل.</Body>}
   {proposal.requiresDeliveryCoordination?
    <Body role="status">{proposal.deliveryCoordinated?'تم تأكيد التنسيق مع جهة التوصيل.':'بانتظار التنسيق مع جهة التوصيل المعينة.'}</Body>:null}
   <Body role="status">{{
    pending:'بانتظار موافقة العميل.',
    accepted:'وافق العميل وطُبّق الموعد الجديد.',
    rejected:proposal.rejectionPath==='cancellation_policy'?'رفض العميل. تُتبع سياسة الإلغاء.':'رفض العميل. يُحال الطلب للدعم.',
    stale:'تغيّر الطلب أو تعيين المندوب وأصبح الاقتراح غير صالح.',
   }[proposal.state]}</Body>
   {proposal.state==='pending'&&proposal.requiresDeliveryCoordination&&!proposal.deliveryCoordinated?
    <Row gap="sm" flexWrap="wrap">
     <Button variant="secondary" disabled={busy||loading||!supportsMerchantRequestId()} onPress={()=>void coordinate(true)}>تأكيد تنسيق التوصيل</Button>
     <Button variant="ghost" disabled={busy||loading||!supportsMerchantRequestId()} onPress={()=>void coordinate(false)}>تعذّر التنسيق</Button>
    </Row>:null}
  </Stack>:null}
  {pending&&pending!=='unavailable'?<Stack gap="xs">
   <Body>محاولة معلقة للموعد · {formatWindow(pending.proposedWindowStart,pending.proposedWindowEnd)}</Body>
   <Button disabled={busy||loading} onPress={()=>void submit()}>إعادة إرسال الاقتراح نفسه</Button>
  </Stack>:null}
  {loaded&&canPropose&&!pending?<Stack gap="sm">
   <Body color="muted">اقترح موعدًا بديلًا متاحًا عند التأخر. لا يُطبّق إلا بعد موافقة العميل والتنسيق مع جهة التوصيل.</Body>
   <Field label="بداية الموعد (ISO 8601)" placeholder="2026-12-30T15:00:00Z" value={windowStart} disabled={busy||loading||review} onChangeText={setWindowStart}/>
   <Field label="نهاية الموعد (ISO 8601)" placeholder="2026-12-30T16:00:00Z" value={windowEnd} disabled={busy||loading||review} onChangeText={setWindowEnd}/>
   <Field label="فرق الرسوم بأصغر وحدة (0 إن لم يتغير)" value={feeDeltaText} disabled={busy||loading||review} onChangeText={setFeeDeltaText}/>
   <Field label="سبب إعادة الجدولة" value={reason} maxLength={240} disabled={busy||loading||review} onChangeText={setReason}/>
   {review?<Stack gap="xs">
    <Body role="status">إرسال اقتراح الموعد البديل للعميل؟ لن يتغير الموعد حتى استكمال الموافقات.</Body>
    <Button disabled={busy||loading} onPress={()=>void submit()}>إرسال الاقتراح</Button>
    <Button variant="ghost" disabled={busy||loading} onPress={()=>setReview(false)}>تعديل الاقتراح</Button>
   </Stack>:<Button disabled={busy||loading||!supportsMerchantRequestId()||!slot||!formValid} onPress={()=>setReview(true)}>مراجعة الاقتراح</Button>}
  </Stack>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث حالة الجدولة</Button>
   <Button variant="ghost" disabled={busy||loading} onPress={()=>setOpened(false)}>إغلاق الجدولة</Button>
  </Row>
 </Stack>;
}
