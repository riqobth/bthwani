import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {ServiceError,type Session,type StoreDiscoveryLocation,type productClient} from '@bthwani/api-client';

export function StoreDiscoveryLocationRead({client,session,id}:{client:ReturnType<typeof productClient>;session:Session;id:number}){
 const [attempt,setAttempt]=useState(0);
 const [busy,setBusy]=useState(false);
 const [notice,setNotice]=useState('');
 const [reason,setReason]=useState('');
 const generation=useRef(0);
 const [older,setOlder]=useState<{client:typeof client;session:Session;id:number;attempt:number;
  reviews:NonNullable<StoreDiscoveryLocation['reviews']>;done:boolean}>();
 const [read,setRead]=useState<{client:typeof client;session:Session;id:number;attempt:number;location:StoreDiscoveryLocation|null}>();
 const current=read?.client===client&&read.session===session&&read.id===id&&read.attempt===attempt?read:undefined;
 useEffect(()=>{
  const generationId=++generation.current;
  setReason('');setNotice('');
  setOlder(undefined);setBusy(false);
  let live=true;
  void client.operatorStoreDiscoveryLocation(session,id).then(location=>{if(live)setRead({client,session,id,attempt,location})},
   ()=>{if(live)setRead({client,session,id,attempt,location:null})});
  return ()=>{live=false;if(generation.current===generationId)generation.current++};
 },[client,session,id,attempt]);
 async function review(approve:boolean){
  const loc=current?.location;
  const explanation=reason.trim();
  if(!loc||busy||!explanation||loc.pendingLatitude==null||loc.pendingLongitude==null)return;
  const currentGeneration=generation.current;
  setBusy(true);setNotice('');
  try{
   const updated=await client.reviewOperatorStoreDiscoveryLocation(session,id,{revision:loc.revision,approve,reason:explanation});
   if(generation.current!==currentGeneration)return;
   setRead({client,session,id,attempt,location:updated});
   setReason('');setOlder(undefined);
   setNotice(approve?'تم اعتماد الموقع الجديد ونشره.':'تم رفض التعديل وإبقاء الموقع المنشور الحالي.');
  }catch(error){
   if(generation.current!==currentGeneration)return;
   try{
    const updated=await client.operatorStoreDiscoveryLocation(session,id);
    if(generation.current!==currentGeneration)return;
    setRead({client,session,id,attempt,location:updated});
    setOlder(undefined);
    const saved=updated.reviews?.some(r=>r.beforeRevision===loc.revision&&r.reason===explanation&&
     r.decision===(approve?'approved':'rejected'));
    if(saved)setReason('');
    setNotice(saved?'تم التحقق من تسجيل القرار.':'لم يتأكد تسجيل القرار. راجع الحالة الحالية قبل المحاولة.');
   }catch{
    if(generation.current!==currentGeneration)return;
    setNotice(error instanceof ServiceError&&error.status===409?'تغيّرت حالة الطلب. حدّث الموقع للمراجعة.':'تعذّر التحقق من نتيجة المراجعة. حدّث الموقع قبل المحاولة.');
    setRead({client,session,id,attempt,location:null});
   }
  }finally{if(generation.current===currentGeneration)setBusy(false)}
 }
 const loc=current?.location;
 const hasPending=loc?.pendingLatitude!=null&&loc?.pendingLongitude!=null;
 const history=older?.client===client&&older.session===session&&older.id===id&&older.attempt===attempt?older:undefined;
 const reviews=[...(loc?.reviews??[]),...(history?.reviews??[])];
 async function loadOlder(){
  const last=reviews.at(-1);
  if(!last||busy)return;
  const currentGeneration=generation.current;
  setBusy(true);
  try{
   const page=await client.operatorStoreDiscoveryLocation(session,id,last.beforeRevision);
   if(generation.current!==currentGeneration)return;
   const rows=page.reviews??[];
   setOlder({client,session,id,attempt,reviews:[...(history?.reviews??[]),...rows],done:rows.length<100});
  }catch{
   if(generation.current===currentGeneration)setNotice('تعذّر تحميل سجل المراجعات الأقدم. أعد المحاولة.');
  }finally{if(generation.current===currentGeneration)setBusy(false)}
 }
 return <Card size="small" title="موقع المتجر المنشور"><Space orientation="vertical">
  {notice?<Alert type="info" showIcon title={notice}/>:null}
  {!current||loc===undefined?<Typography.Text role="status">جارٍ تحميل الموقع…</Typography.Text>:loc===null?
   <Alert type="warning" title="تعذّر قراءة موقع المتجر المنشور."/>:<>
    <Typography.Text>{loc.city} · {loc.address}</Typography.Text>
    <Typography.Text>{loc.latitude!=null&&loc.longitude!=null?
     `النقطة المنشورة · ${loc.latitude}, ${loc.longitude}`:
     'لا توجد نقطة عامة منشورة.'}</Typography.Text>
    {hasPending?<>
     <Alert type="warning" showIcon title={`طلب تعديل معلّق · ${loc.pendingLatitude}, ${loc.pendingLongitude}`}/>
     <Input.TextArea aria-label="سبب قرار مراجعة الموقع" placeholder="سبب قرار مراجعة الموقع" maxLength={500}
      value={reason} disabled={busy} onChange={event=>setReason(event.target.value)}/>
     <Space wrap>
      <Button type="primary" loading={busy} disabled={!reason.trim()} onClick={()=>void review(true)}>اعتماد الموقع الجديد</Button>
      <Button danger disabled={busy||!reason.trim()} onClick={()=>void review(false)}>رفض التعديل</Button>
     </Space>
    </>:null}
    {reviews.map(review=><Typography.Text key={review.beforeRevision}>
     {review.decision==='approved'?'اعتماد':'رفض'} · المشغّل {review.actorId} · {review.reviewedAt} ·
     {' '}المتجر {review.storeId} · {review.beforeRevision} ← {review.afterRevision} ·
     {' '}نسخة الملف {review.profileRevision} · {review.reason}
    </Typography.Text>)}
    {!history?.done&&(history!==undefined||loc.reviews?.length===100)?
     <Button disabled={busy} onClick={()=>void loadOlder()}>تحميل مراجعات أقدم</Button>:null}
   </>}
  <Button disabled={busy} onClick={()=>{setNotice('');setAttempt(n=>n+1)}}>تحديث الموقع المنشور</Button>
 </Space></Card>;
}
