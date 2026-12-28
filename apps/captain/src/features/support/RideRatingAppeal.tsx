import {useRef,useState} from 'react';
import {uuid} from 'expo';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';

export function RideRatingAppeal({rideId,score,client,session}:{
 rideId:number;score:number;client:ReturnType<typeof productClient>;session:Session;
}){
 const [open,setOpen]=useState(false);
 const [reason,setReason]=useState('');
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [submitted,setSubmitted]=useState(false);
 const attempt=useRef<{requestId:string;reason:string}|undefined>(undefined);
 const sending=useRef(false);
 const original=`تقييم الرحلة #${rideId}: ${score}/5`;
 async function submit(){
  if(sending.current||!reason.trim())return;
  const request=attempt.current??{requestId:uuid.v4(),reason:reason.trim()};
  attempt.current=request;sending.current=true;setBusy(true);setMessage('');
  try{
   const appeal=await client.submitCaptainAppeal(session,{
    requestId:request.requestId,targetType:'rating',targetRef:`ride-rating:${rideId}`,
    originalDecision:original,reason:request.reason,
   });
   setSubmitted(true);setMessage(`تم تسجيل الاعتراض #${appeal.id}.`);attempt.current=undefined;
  }catch(error){
   if(error instanceof ServiceError&&error.status>=400&&error.status<500){
    attempt.current=undefined;
    setMessage(error.status===409?'تعذّر تسجيل الاعتراض. راجع اعتراضاتك أو حدّث سجل الرحلات.':'تعذّر تسجيل الاعتراض لهذا التقييم.');
   }else{
    setMessage('لم نتأكد من نتيجة الإرسال. أعد المحاولة بالبيانات نفسها.');
   }
  }finally{sending.current=false;setBusy(false);}
 }
 return <Stack gap="xs">
  <Body color="muted">{original}</Body>
  {!open&&!submitted?<Button compact variant="ghost" onPress={()=>setOpen(true)}>الاعتراض على التقييم</Button>:null}
  {open&&!submitted?<Stack gap="xs">
   <Field label="سبب الاعتراض" value={reason} maxLength={1000} disabled={busy||!!attempt.current} onChangeText={setReason}/>
   <Button disabled={busy||!reason.trim()} onPress={()=>void submit()}>{busy?'جارٍ الإرسال…':'إرسال الاعتراض'}</Button>
   {!attempt.current?<Button compact variant="ghost" disabled={busy} onPress={()=>{setOpen(false);setMessage('');}}>رجوع</Button>:null}
  </Stack>:null}
  {message?<Banner tone={submitted?'success':'warning'} role="status">{message}</Banner>:null}
 </Stack>;
}
