import {useEffect,useRef,useState} from 'react';
import {isDefiniteWriteRejection, type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Stack} from '@bthwani/ui/components';
import {CustomerReviewPanel,StoreReviewList} from './StoreReviews';
import type { ProductClient as Client } from '@bthwani/api-client';
import {StorefrontRatingButton,StorefrontRatingDialog} from '@bthwani/ui/storefront-rating';

export function StoreRatingSummary({client,id,compact=false,hero=false}:{client:Client;id:number;compact?:boolean;hero?:boolean}){
 const [rating,setRating]=useState<Awaited<ReturnType<Client['storeRating']>>|null>();
 const [version,setVersion]=useState(0);
 const [open,setOpen]=useState(false);
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.storeRating(id).then(r=>{if(live)setRating(r)}).catch(()=>{if(live)setRating(null)});
  return ()=>{live=false};
 },[client,id,version]);
 if(rating===undefined)return <Body role="status" color={hero?'onBrandMuted':'muted'}>جارٍ تحميل التقييم…</Body>;
 if(rating===null)return <Button compact variant="secondary" onPress={()=>setVersion(v=>v+1)}>إعادة تحميل تقييم المتجر</Button>;
 return <>
  <StorefrontRatingButton count={rating.count} total={rating.total} compact={compact} hero={hero} onPress={()=>setOpen(true)}/>
  {open?<StorefrontRatingDialog rating={rating} onClose={()=>setOpen(false)}>
   <StoreReviewList client={client} id={id}/>
  </StorefrontRatingDialog>:null}
 </>;
}

export function OrderStoreRatingPanel({client,session,id}:{client:Client;session:Session;id:number}){
 const [rating,setRating]=useState<Awaited<ReturnType<Client['orderStoreRating']>>>();
 const [selected,setSelected]=useState<number>(),[editing,setEditing]=useState(false);
 const [confirm,setConfirm]=useState(false),[photoPending,setPhotoPending]=useState(false);
 const [command,setCommand]=useState<{score:number;revision?:string}>();
 const [error,setError]=useState(''),[version,setVersion]=useState(0),[busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.orderStoreRating(session,id).then(r=>{if(live)setRating(r)}).catch(()=>{
   if(live)setError('تعذّر تحميل تقييم الطلب.')
  });
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  const intent=command??(selected===undefined?undefined:{score:selected,revision:rating?.revision??undefined});
  if(writing.current||!intent)return;
  writing.current=true;setBusy(true);setCommand(intent);setError('');
  try{
   const result=await client.orderStoreRating(session,id,intent.score,intent.revision);
   setRating(result);setConfirm(false);setEditing(false);setCommand(undefined);setSelected(undefined);
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    setCommand(undefined);setConfirm(false);setEditing(false);
    setError('تعذّر حفظ التقييم. حدّث بيانات الطلب.');setVersion(v=>v+1);
   }else setError('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card testID="order-store-rating" gap="sm">
  <Body emphasis="strong">تقييم المتجر</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {!rating?<Button compact variant="secondary" onPress={()=>{setError('');setVersion(v=>v+1)}}>إعادة قراءة التقييم</Button>:
   confirm||command?<><Banner tone="info">{'التقييم المختار '+(command?.score??selected)+' من 5.'}{rating.score!==null?' تبقى النسخة المنشورة من المراجعة حتى اعتماد التعديل.':''}</Banner>
    <Button disabled={busy} onPress={()=>void submit()}>{command?'إعادة محاولة التقييم':'تأكيد التقييم'}</Button>
    {!command?<Button compact variant="secondary" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   rating.score!==null&&!editing?<><Badge tone="success">{'تقييمك المسجّل '+rating.score+' من 5'}</Badge>
    <Button variant="secondary" disabled={photoPending} onPress={()=>{setSelected(rating.score??undefined);setEditing(true);setError('')}}>تعديل التقييم</Button></>:
   <><Body>اختر تقييمًا من 1 إلى 5.</Body>
    <Stack gap="xs">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Stack>
    <Button disabled={selected===undefined||selected===rating.score||busy} onPress={()=>setConfirm(true)}>مراجعة التقييم</Button>
    {editing?<Button compact variant="secondary" onPress={()=>{setEditing(false);setSelected(undefined)}}>إلغاء التعديل</Button>:null}</>}
  {rating?.score!=null&&!editing?<CustomerReviewPanel key={id+':'+rating.revision} client={client} session={session} id={id} onPendingChange={setPhotoPending}/>:null}
 </Card>;
}
