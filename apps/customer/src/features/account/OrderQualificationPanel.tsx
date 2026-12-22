import {useEffect,useState} from 'react';
import {type OrderQualification,type Session,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';

type Props={
 client:ReturnType<typeof productClient>;
 session:Session;
};

// Mount this panel only inside the verified account workspace.
export function OrderQualificationPanel({client,session}:Props){
 const [progress,setProgress]=useState<OrderQualification>();
 const [failed,setFailed]=useState(false);
 const [revision,setRevision]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: revision triggers an explicit retry
 useEffect(()=>{
  let current=true;
  setProgress(undefined);setFailed(false);
  void client.orderQualification(session).then(
   value=>{if(current)setProgress(value)},
   ()=>{if(current)setFailed(true)}
  );
  return ()=>{current=false};
 },[client,session,revision]);
 return <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
  <SectionTitle>تقدّم التحقق من الطلبات</SectionTitle>
  {progress?<>
   <Body>الطلبات المكتملة التي تم التحقق من دفعها {progress.verifiedSuccessfulOrderCount} من 3</Body>
   {progress.requiresReview?
    <Body color="warning" role="status">تحتاج أدلة بعض الطلبات المكتملة إلى مراجعة.</Body>:
    progress.verifiedSuccessfulOrderCount===3?
     <Body color="muted">اكتمل عدد الطلبات المطلوب للتأهل للطلبات المعتادة.</Body>:
     <Body color="muted">يُحدّث التقدّم بعد اكتمال الطلب والتحقق من الدفع.</Body>}
  </>:failed?<>
   <Body role="status" color="muted">تعذّر تحميل تقدّم التحقق.</Body>
   <Button variant="ghost" onPress={()=>setRevision(n=>n+1)}>إعادة تحميل التقدّم</Button>
  </>:<Body role="status" color="muted">جارٍ تحميل التقدّم…</Body>}
 </Stack>;
}
