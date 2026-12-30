import {formatMoney,ServiceError,type PlatformOfferState,type Session,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,EmptyState,SectionTitle,Stack} from '@bthwani/ui/components';
import {useEffect,useRef,useState} from 'react';

type Props={client:ReturnType<typeof productClient>;session:Session;storeId:number;disabled:boolean};
const labels={proposed:'بانتظار موافقتك',consented:'بانتظار تفعيل المنصة',active:'مفعّل',revoked:'ملغى',owner_changed:'تغيرت ملكية المتجر'};
export function StorePlatformOffers(props:Props){
 return <OfferReview key={props.client.context(props.session)+':'+props.storeId} {...props}/>;
}
function OfferReview({client,session,storeId,disabled}:Props){
 const [state,setState]=useState<PlatformOfferState|null>(null),[review,setReview]=useState<string|null>(null);
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const generation=useRef(0),lock=useRef(false);
 async function read(n:number){
  const result=await client.storePlatformOffers(session,storeId);
  if(n===generation.current)setState(result);
  return result;
 }
 async function load(){
  if(lock.current)return;
  const n=++generation.current;lock.current=true;setBusy(true);setMessage('');setReview(null);setState(null);
  try{await read(n)}catch{if(n===generation.current)setMessage('تعذر تحميل العروض. أعد المحاولة.')}
  finally{if(n===generation.current){lock.current=false;setBusy(false)}}
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: keyed by store and session
 useEffect(()=>{void load();return()=>{generation.current++;lock.current=false}},[]);
 async function consent(id:string){
  if(lock.current||disabled||review!==id)return;
  const n=++generation.current;lock.current=true;setBusy(true);setReview(null);setMessage('');
  try{await client.consentPlatformOffer(session,storeId,id)}catch(e){
   if(e instanceof ServiceError&&e.status===401){setState(null);setMessage('سجّل الدخول مجددًا لعرض العروض.');lock.current=false;setBusy(false);return}
  }
  try{
   const result=await read(n);
   if(n===generation.current)setMessage(result.versions.some(v=>v.versionId===id&&['consented','active'].includes(v.state))?
    'سُجلت موافقتك. تستطيع المنصة تفعيل العرض بعد مراجعتها.':'لم تتأكد الموافقة. راجع الحالة قبل المحاولة.');
  }catch{if(n===generation.current){setState(null);setMessage('تعذر التحقق من النتيجة. حدّث الحالة قبل المحاولة.')}}
  finally{if(n===generation.current){lock.current=false;setBusy(false)}}
 }
 return <Card padding="lg" gap="md">
  <SectionTitle>عروض تموّلها المنصة</SectionTitle>
  <Body color="muted">راجع شروط عرض الطلب الأول وميزانيته قبل الموافقة. التفعيل بيد المنصة. التغطية التجريبية للاستلام والدفع بالمحفظة.</Body>
  {message?<Banner>{message}</Banner>:null}
  <Button variant="secondary" disabled={busy} onPress={()=>void load()}>تحديث العروض</Button>
  {busy?<Body role="status">جارٍ تحميل الحالة…</Body>:null}
  {state?.versions.length===0?<EmptyState title="لا توجد عروض بانتظار المراجعة"/>:null}
  {state?.versions.map(v=><Stack key={v.versionId} gap="sm">
   <SectionTitle>{v.title}</SectionTitle>
   <Body>{v.code} · {labels[v.state]}</Body>
   <Body>الخصم {v.discountType==='fixed_minor'?formatMoney(v.discountValue,v.currency):`${v.discountValue/100}%`} · الحد الأدنى {formatMoney(v.minSubtotalMinor,v.currency)}</Body>
   <Body color="muted">الميزانية {formatMoney(v.budgetMinor,v.currency)} · المستخدم {formatMoney(v.spentMinor,v.currency)}</Body>
   <Body color="muted">{new Date(v.startsAt).toLocaleString('ar')} – {new Date(v.endsAt).toLocaleString('ar')}</Body>
   {v.state==='proposed'?(review===v.versionId?<Stack gap="sm">
    <Body>هل توافق على شروط هذا العرض لمتجرك؟</Body>
    <Button disabled={busy||disabled} onPress={()=>void consent(v.versionId)}>تأكيد الموافقة</Button>
    <Button variant="ghost" onPress={()=>setReview(null)}>رجوع</Button>
   </Stack>:<Button variant="secondary" disabled={busy||disabled} onPress={()=>setReview(v.versionId)}>مراجعة الموافقة</Button>):null}
  </Stack>)}
 </Card>;
}
