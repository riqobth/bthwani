import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {formatMoney,isDefiniteWriteRejection,type Order,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Row,Stack} from '@bthwani/ui/components';

type Decision={
 requestId:string;
 expectedRevision:string;
 proposalId:string;
 accept:boolean;
 acceptFeeDelta:boolean;
};

const keychain={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
function validDecision(value:unknown):value is Decision{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const v=value as Partial<Decision>;
 return Object.keys(v).length===5&&
  typeof v.requestId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId)&&
  typeof v.proposalId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.proposalId)&&
  typeof v.expectedRevision==='string'&&/^[1-9][0-9]*$/.test(v.expectedRevision)&&
  typeof v.accept==='boolean'&&typeof v.acceptFeeDelta==='boolean';
}

function slot(scope:string|undefined,id:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 const partition=Platform.OS==='web'?globalThis.location.origin:
  JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]);
 const environment=Array.from(partition,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
 const key=`bthwani.customer.delivery-reschedule.v1.${scope}.${environment}.${id}`;
 const readRaw=()=>Platform.OS==='web'?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,keychain)||null;
 const writeRaw=(raw:string|null)=>{
  if(Platform.OS==='web'){
   if(raw===null)globalThis.sessionStorage.removeItem(key);else globalThis.sessionStorage.setItem(key,raw);
  }else SecureStore.setItem(key,raw??'',keychain);
 };
 return {
  read():Decision|null{
   const raw=readRaw();if(!raw)return null;
   const value:unknown=JSON.parse(raw);if(!validDecision(value))throw new Error('Invalid checkpoint');
   return value;
  },
  write(value:Decision){
   if(!validDecision(value)||readRaw())return false;
   const raw=JSON.stringify(value);writeRaw(raw);return readRaw()===raw;
  },
  clear(requestId:string){
   try{
    if(this.read()?.requestId!==requestId)return false;
    writeRaw(null);return !readRaw();
   }catch{return false}
  },
 };
}

function formatWindow(start:string,end:string){
 try{
  const s=new Date(start).toLocaleString('ar-SA',{dateStyle:'short',timeStyle:'short'});
  const e=new Date(end).toLocaleString('ar-SA',{timeStyle:'short'});
  return `${s} – ${e}`;
 }catch{return `${start} – ${end}`}
}

type Proposal=NonNullable<Awaited<ReturnType<ProductClient['readOrderDeliveryReschedule']>>>;

export function CustomerDeliveryReschedule({client,session,order,busy,onChanged,onRefresh}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;onChanged?:()=>void;onRefresh?:()=>void;
}){
 const [opened,setOpened]=useState(false);
 const [proposal,setProposal]=useState<Proposal|null>(null);
 const [pending,setPending]=useState<Decision|null>(null);
 const [feeConsent,setFeeConsent]=useState(false);
 const [storageFailed,setStorageFailed]=useState(false);
 const [loading,setLoading]=useState(false);
 const [notice,setNotice]=useState('');
 const active=useRef(true);
 const generation=useRef(0);
 const lock=useRef(false);
 const scope=client.context(session);
 const matchesOrder=!!proposal&&proposal.orderId===order.id&&proposal.expectedRevision===order.revision;

 const load=useCallback(async()=>{
  const run=++generation.current;
  setLoading(true);setNotice('');
  try{
   const saved=slot(scope,order.id);
   if(!saved)throw new Error('Storage unavailable');
   const command=saved.read();
   const value=await client.readOrderDeliveryReschedule(session,order.id);
   if(!active.current||run!==generation.current)return;
   if(command&&value?.proposalId===command.proposalId&&
      value.state===(command.accept?'accepted':'rejected')){
    if(saved.clear(command.requestId)){
     setPending(null);onChanged?.();
    }else{
     setPending(command);setNotice('تأكد القرار، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');
    }
   }else setPending(command);
   setProposal(value);setStorageFailed(false);
  }catch{if(active.current&&run===generation.current){setNotice('تعذّر قراءة اقتراح الموعد البديل. أعد التحقق قبل المتابعة.');setStorageFailed(true)}}
  finally{if(active.current&&run===generation.current)setLoading(false)}
 },[client,session,scope,order.id,onChanged]);

 useEffect(()=>{
  active.current=true;
  let recover=false;
  try{recover=!!slot(scope,order.id)?.read()}catch{recover=true}
  if(recover){setOpened(true);void load()}
  return ()=>{active.current=false;generation.current++};
 },[scope,order.id,load]);

 async function decide(accept:boolean){
  if(lock.current||busy||storageFailed||(!pending&&(proposal?.state!=='pending'||!matchesOrder)))return;
  const saved=slot(scope,order.id);if(!saved)return;
  let command=pending;
  if(!command){
   if(!proposal)return;
   const needsFeeConsent=accept&&proposal.feeDeltaMinor!==0;
   if(needsFeeConsent&&!feeConsent){
    setNotice('وافق على فرق الرسوم أولًا قبل قبول الموعد البديل.');return;
   }
   if(Platform.OS==='web'&&typeof globalThis.crypto?.randomUUID!=='function'){
    setNotice('تعذّر إنشاء معرّف آمن للمحاولة.');return;
   }
   command={
    requestId:uuid.v4(),
    expectedRevision:proposal.expectedRevision,
    proposalId:proposal.proposalId,
    accept,
    acceptFeeDelta:needsFeeConsent?feeConsent:false,
   };
   try{if(!saved.write(command))throw new Error('Checkpoint unavailable')}
   catch{setNotice('تعذّر حفظ محاولة آمنة. لم يُرسل القرار.');return}
  }
  lock.current=true;setPending(command);setLoading(true);setNotice('');
  try{
   const result=await client.decideOrderDeliveryReschedule(session,order.id,command);
   const cleared=saved.clear(command.requestId);
   if(!active.current)return;
   setProposal(result);
   if(!cleared){
    setNotice('تأكد القرار، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');return;
   }
   setPending(null);setFeeConsent(false);
   setNotice(command.accept?'تم قبول الموعد البديل.':'تم رفض الموعد البديل مع الاحتفاظ بالموعد والالتزامات السابقة.');
   onChanged?.();
  }catch(error){
   if(isDefiniteWriteRejection(error)){
    const cleared=saved.clear(command.requestId);
    if(active.current){
     if(cleared){setPending(null);await load();setNotice('تعذّر تنفيذ القرار أو تغيّر الطلب. راجع الحالة الحالية.')}
     else setNotice('تعذّر إغلاق سجل المحاولة. أعد التحقق من الحالة.');
    }
   }else if(active.current)setNotice('لم تتأكد النتيجة. تحقق من الحالة أو أعد إرسال القرار نفسه.');
  }finally{lock.current=false;if(active.current)setLoading(false)}
 }

 if(order.handoverMethod!=='delivery')return null;
 if(!opened)return <Button variant="ghost" disabled={busy} onPress={()=>{setOpened(true);void load()}}>مراجعة إعادة جدولة التوصيل</Button>;

 const blockedByCoord=proposal?.requiresDeliveryCoordination&&!proposal.deliveryCoordinated;
 const needsFee=!!proposal&&proposal.feeDeltaMinor!==0;

 return <Stack gap="sm">
  {loading?<Body role="status">جارٍ التحقق من اقتراح إعادة الجدولة…</Body>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {proposal?<>
   <Body emphasis="strong">اقتراح موعد توصيل بديل</Body>
   <Body>الموعد المقترح · {formatWindow(proposal.proposedWindowStart,proposal.proposedWindowEnd)}</Body>
   {proposal.originalWindowStart&&proposal.originalWindowEnd?
    <Body color="muted">الموعد السابق · {formatWindow(proposal.originalWindowStart,proposal.originalWindowEnd)}</Body>:null}
   <Body>السبب · {proposal.reason}</Body>
   {needsFee?<Body>فرق الرسوم · {formatMoney(proposal.feeDeltaMinor,proposal.currency)}</Body>:<Body color="muted">بدون فرق في رسوم التوصيل.</Body>}
   {blockedByCoord?<Body role="status" color="warning">بانتظار تأكيد التنسيق مع جهة التوصيل قبل قبول الموعد.</Body>:null}
   {proposal.state==='pending'&&!matchesOrder&&!pending?<Stack gap="xs">
    <Body role="alert" color="warning">تغيّرت بيانات الطلب المعروضة. حدّث الطلب قبل اتخاذ القرار.</Body>
    {onRefresh?<Button variant="secondary" disabled={busy||loading} onPress={onRefresh}>تحديث بيانات الطلب</Button>:null}
   </Stack>:null}
   {proposal.state==='pending'&&matchesOrder&&!pending&&!storageFailed?<>
    {needsFee&&!blockedByCoord?
     <Button variant="secondary" selected={feeConsent} disabled={busy||loading} onPress={()=>setFeeConsent(v=>!v)}>
      {feeConsent?'✓ تمت الموافقة على فرق الرسوم':'الموافقة على فرق الرسوم قبل القبول'}
     </Button>:null}
    <Row gap="sm" flexWrap="wrap">
     <Button disabled={busy||loading||!!blockedByCoord||(needsFee&&!feeConsent)} onPress={()=>void decide(true)}>قبول الموعد البديل</Button>
     <Button variant="secondary" disabled={busy||loading} onPress={()=>void decide(false)}>رفض الموعد البديل</Button>
    </Row>
   </>:null}
   {proposal.state!=='pending'?<Body role="status">{{
    accepted:'تم قبول الموعد البديل وتطبيقه على الطلب.',
    rejected:proposal.rejectionPath==='cancellation_policy'
     ?'تم رفض الموعد البديل. يمكنك مراجعة سياسة الإلغاء.'
     :`تم رفض الموعد البديل. تواصل مع الدعم برقم الطلب ${order.id}.`,
    stale:'تغيّر الطلب أو تعيين المندوب ولم يعد الاقتراح صالحًا.',
   }[proposal.state]}</Body>:null}
  </>:!loading&&!storageFailed?<Body role="status">لا يوجد اقتراح إعادة جدولة لهذا الطلب.</Body>:null}
  {pending?<Button disabled={busy||loading||storageFailed} onPress={()=>void decide(pending.accept)}>
   {pending.accept?'إعادة إرسال القبول نفسه':'إعادة إرسال الرفض نفسه'}
  </Button>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث حالة الجدولة</Button>
   {!pending?<Button variant="ghost" disabled={busy||loading} onPress={()=>setOpened(false)}>إغلاق المراجعة</Button>:null}
  </Row>
 </Stack>;
}
