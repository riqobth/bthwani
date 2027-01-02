import {useCallback,useEffect,useState} from 'react';
import {Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';
import type {Session,ProductClient} from '@bthwani/api-client';

export function CaptainServicePanel({client,session}:{client:ProductClient;session:Session}){
 const [value,setValue]=useState<Awaited<ReturnType<ProductClient['availability']>>>();
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const load=useCallback(async()=>{
  try{setValue(await client.availability(session));setError('')}
  catch{setError('تعذر تحميل النشاط. أعد المحاولة.')}
 },[client,session]);
 useEffect(()=>{void load()},[load]);
 async function request(){
  if(!value||value.service==='unassigned'||busy)return;
  setBusy(true);
  try{
   await client.requestCaptainService(session,value.service==='delivery'?'passenger':'delivery');
   await load();
  }catch{
   await load();
   setError('تعذر تأكيد الطلب. تحقق من حالته قبل إعادة المحاولة.');
  }finally{setBusy(false)}
 }
 const label=(service:string)=>service==='delivery'?'التوصيل والتسوق':service==='passenger'?'نقل الركاب':'غير محدد';
 return <Stack gap="md"><Card gap="sm">
  <SectionTitle>نشاط الكابتن</SectionTitle>
  {value?<><Body>النشاط الحالي · {label(value.service)}</Body>
   {value.service==='delivery'?<Body color="muted">تتطلب مهام التوصيل والتسوق دراجة نارية موثقة ومحددة.</Body>:null}
   {value.requestedService!=='none'?<Body>طلب تغيير إلى {label(value.requestedService)} قيد المراجعة.</Body>:
    value.service!=='unassigned'?<>
     <Body color="muted">يُفعّل النشاط الجديد بعد موافقة المشغل وانتهاء المهام الجارية.</Body>
     <Button disabled={busy} onPress={()=>void request()}>طلب التغيير إلى {label(value.service==='delivery'?'passenger':'delivery')}</Button>
    </>:null}
  </>:null}
  {error?<><Body role="alert" color="warning">{error}</Body><Button variant="secondary" onPress={()=>void load()}>تحديث الحالة</Button></>:null}
 </Card></Stack>;
}
