import {useEffect,useRef,useState} from 'react';
import {ServiceError,type ProductClient,type Session,type SyntheticPrizeWheelState} from '@bthwani/api-client';
import {Banner,Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';

export function CustomerSyntheticPrizeWheel({client,session}:{client:ProductClient;session:Session}){
 const [state,setState]=useState<SyntheticPrizeWheelState>();
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const generation=useRef(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry reloads the saved wheel state.
 useEffect(()=>{
  const n=++generation.current;setState(undefined);setError('');setBusy(false);
  void client.readSyntheticPrizeWheel(session).then(v=>{if(n===generation.current)setState(v)},e=>{
   if(n===generation.current)setError(e instanceof ServiceError&&e.status===404?'العجلة التجريبية غير متاحة حاليًا.':'تعذر قراءة العجلة التجريبية.');
  });
  return()=>{generation.current++};
 },[client,session,attempt]);
 async function spin(){
  if(busy||!state||state.result)return;
  const n=generation.current;setBusy(true);setError('');
  try{
   await client.spinSyntheticPrizeWheel(session);
   const v=await client.readSyntheticPrizeWheel(session);
   if(n===generation.current)setState(v);
  }catch(e){
   if(n===generation.current){
    setError(e instanceof ServiceError&&e.status===409?'الميزانية المتبقية لا تغطي أكبر جائزة.':'لم تتأكد النتيجة. حدّث الحالة لاستعادتها.');
    setState(undefined);
   }
  }finally{if(n===generation.current)setBusy(false)}
 }
 return <Stack testID="synthetic-prize-wheel" gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
  <SectionTitle>عجلة الجوائز التجريبية</SectionTitle>
  <Body color="muted">مشاركة مجانية واحدة. النقاط افتراضية منفصلة عن نقاط الشراء ولا تحمل قيمة مالية.</Body>
  {state?<><Body>الاحتمالات {state.odds.map(o=>o.points+' نقطة '+o.chancesBps/100+'٪').join(' · ')}</Body>
   <Body color="muted">{'المتبقي من الميزانية التجريبية '+state.remainingPoints+' نقطة'}</Body>
   {state.result?<Banner tone="info" role="status">{'نتيجتك المحفوظة '+state.result.prizeUnits+' نقطة تجريبية.'}</Banner>:
    state.remainingPoints<Math.max(...state.odds.map(o=>o.points))?<Banner tone="info">انتهت سعة المشاركة التجريبية.</Banner>:
    <Button disabled={busy} onPress={()=>void spin()}>{busy?'جارٍ السحب…':'تدوير عجلة الجوائز التجريبية'}</Button>}
  </>:null}
  {!state&&!error?<Body role="status" color="muted">جارٍ تحميل حالة العجلة…</Body>:null}
  {error?<><Banner tone="warning" role="alert">{error}</Banner>
   <Button variant="secondary" disabled={busy} onPress={()=>setAttempt(v=>v+1)}>تحديث حالة العجلة</Button></>:null}
 </Stack>;
}
