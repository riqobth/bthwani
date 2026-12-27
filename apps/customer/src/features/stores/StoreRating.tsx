import {useEffect,useRef,useState} from 'react';
import {ServiceError,type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Stack} from '@bthwani/ui-expo/components';
import {CustomerReviewPanel,StoreReviewList} from './StoreReviews';
import type { ProductClient as Client } from '@bthwani/api-client';
import {StorefrontRatingButton,StorefrontRatingDialog} from '@bthwani/ui-expo/storefront-rating';

export function StoreRatingSummary({client,id,compact=false}:{client:Client;id:number;compact?:boolean}){
 const [rating,setRating]=useState<Awaited<ReturnType<Client['storeRating']>>|null>();
 const [version,setVersion]=useState(0);
 const [open,setOpen]=useState(false);
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.storeRating(id).then(r=>{if(live)setRating(r)}).catch(()=>{if(live)setRating(null)});
  return ()=>{live=false};
 },[client,id,version]);
 if(rating===undefined)return <Body role="status" color="muted">جارٍ تحميل التقييم…</Body>;
 if(rating===null)return <Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة تحميل تقييم المتجر</Button>;
 return <>
  <StorefrontRatingButton count={rating.count} total={rating.total} compact={compact} onPress={()=>setOpen(true)}/>
  {open?<StorefrontRatingDialog rating={rating} onClose={()=>setOpen(false)}>
   <StoreReviewList client={client} id={id}/>
  </StorefrontRatingDialog>:null}
 </>;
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
 return <Card gap="sm">
  <Body emphasis="strong">تقييم المتجر</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {score===undefined?<Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة قراءة التقييم</Button>:
   score!==null?<Badge tone="success">{`تقييمك المسجّل ${score} من 5`}</Badge>:
   confirm?<><Banner tone="info">{`سيُنشر تقييم ${selected} من 5 ضمن متوسط المتجر. لا يمكن تغييره بعد الحفظ.`}</Banner>
    <Button disabled={busy} onPress={()=>void submit()}>{uncertain?'إعادة محاولة التقييم':'تأكيد التقييم'}</Button>
    {!uncertain?<Button variant="ghost" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   <><Body>اختر تقييمًا من 1 إلى 5.</Body>
    <Stack gap="xs">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Stack>
    <Button disabled={selected===undefined||busy} onPress={()=>setConfirm(true)}>مراجعة التقييم</Button></>}
  {score!==undefined&&score!==null?<CustomerReviewPanel client={client} session={session} id={id}/>:null}
 </Card>;
}
