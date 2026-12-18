import {useEffect,useRef,useState} from 'react';
import {ServiceError,type Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {CustomerReviewPanel,StoreReviewList} from './StoreReviews';
import type {Client} from '@bthwani/ui-expo/delivery-board';

export function StoreRatingSummary({client,id}:{client:Client;id:number}){
 const [rating,setRating]=useState<{count:number;total:number}|null>();
 const [version,setVersion]=useState(0);
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.storeRating(id).then(r=>{if(live)setRating(r)}).catch(()=>{if(live)setRating(null)});
  return ()=>{live=false};
 },[client,id,version]);
 return <Stack gap="xs">{rating===undefined?null:rating===null?<Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة تحميل تقييم المتجر</Button>:
  <Body align="right" color="muted">{rating.count?('تقييم المتجر '+(rating.total/rating.count).toFixed(1)+' من 5 · '+rating.count+' تقييم'):'لا توجد تقييمات للمتجر بعد.'}</Body>}<StoreReviewList client={client} id={id}/></Stack>;
}

export function OrderStoreRatingPanel({client,session,id}:{client:Client;session:Session;id:number}){
 const [score,setScore]=useState<number|null>();
 const [selected,setSelected]=useState<number>();
 const [confirm,setConfirm]=useState(false);
 const [uncertain,setUncertain]=useState(false);
 const [error,setError]=useState('');
 const [version,setVersion]=useState(0);
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setScore(undefined);
  void client.orderStoreRating(session,id).then(r=>{if(live)setScore(r.score)}).catch(()=>{
   if(live){setScore(undefined);setError('تعذّر تحميل تقييم الطلب.')}
  });
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  if(writing.current||selected===undefined)return;
  writing.current=true;setBusy(true);setError('');
  try{
   const result=await client.orderStoreRating(session,id,selected);
   setScore(result.score);setConfirm(false);setUncertain(false);
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    setUncertain(false);setConfirm(false);setError('تعذّر حفظ التقييم. حدّث بيانات الطلب.');setVersion(v=>v+1);
   }else{setUncertain(true);setError('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm" padding="md" background="surface" radius="card">
  <Body align="right" emphasis="strong">تقييم المتجر</Body>
  {error?<Body role="alert" align="right">{error}</Body>:null}
  {score===undefined?<Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة قراءة التقييم</Button>:
   score!==null?<Body role="status" align="right">تقييمك المسجّل {score} من 5</Body>:
   confirm?<><Body align="right">سيُنشر تقييم {selected} من 5 ضمن متوسط المتجر. لا يمكن تغييره بعد الحفظ.</Body>
    <Button disabled={busy} onPress={()=>void submit()}>{uncertain?'إعادة محاولة التقييم':'تأكيد التقييم'}</Button>
    {!uncertain?<Button variant="ghost" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   <><Body align="right">اختر تقييمًا من 1 إلى 5.</Body>
    <Stack gap="xs">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Stack>
    <Button disabled={selected===undefined||busy} onPress={()=>setConfirm(true)}>مراجعة التقييم</Button></>}
  {score!==undefined&&score!==null?<CustomerReviewPanel client={client} session={session} id={id}/>:null}
 </Stack>;
}
