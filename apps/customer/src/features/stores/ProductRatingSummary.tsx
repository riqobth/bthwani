import {useEffect,useState} from 'react';
import type {productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {MediaImage} from '@bthwani/ui/media';

type Client=ReturnType<typeof productClient>;
export function ProductRatingSummary({client,id}:{client:Client;id:number}){
 const [rating,setRating]=useState<{count:number;total:number}>();
 const [open,setOpen]=useState(false);
 useEffect(()=>{
  let live=true;setRating(undefined);setOpen(false);
  void client.offerProductRating(id).then(v=>{if(live)setRating(v)}).catch(()=>{});
  return ()=>{live=false};
 },[client,id]);
 if(!rating)return null;
 return <Stack gap="xs">
  <Body color="muted">{rating.count?'تقييم المنتج '+(rating.total/rating.count).toFixed(1)+' من 5 · '+rating.count+' تقييم':'لا توجد تقييمات للمنتج بعد'}</Body>
  {rating.count>0?(open?<ProductReviewPhotos key={id} client={client} id={id}/>:
   <Button compact variant="secondary" onPress={()=>setOpen(true)}>عرض صور التقييمات</Button>):null}
 </Stack>;
}

function ProductReviewPhotos({client,id}:{client:Client;id:number}){
 const [before,setBefore]=useState<number>(),[page,setPage]=useState<Awaited<ReturnType<Client['publicProductReviewPhotos']>>>();
 const [error,setError]=useState(''),[version,setVersion]=useState(0);
 useEffect(()=>{
  void version;let live=true;setPage(undefined);setError('');
  void client.publicProductReviewPhotos(id,before).then(v=>{if(live)setPage(v)}).catch(()=>{if(live)setError('تعذّر تحميل صور التقييمات.')});
  return ()=>{live=false};
 },[client,id,before,version]);
 return <Stack gap="sm">
  {error?<><Body role="alert">{error}</Body><Button compact variant="secondary" onPress={()=>setVersion(v=>v+1)}>إعادة التحميل</Button></>:null}
  {page?.items.length===0?<Body color="muted">لا توجد صور تقييم منشورة.</Body>:null}
  {page?.items.map(item=><ProductReviewPhoto key={item.reviewId} client={client} id={id} item={item}/>)}
  {page?.more?<Button variant="secondary" onPress={()=>setBefore(page.items.at(-1)?.reviewId)}>صور أقدم</Button>:null}
  {before!==undefined?<Button compact variant="secondary" onPress={()=>setBefore(undefined)}>أحدث الصور</Button>:null}
 </Stack>;
}
function ProductReviewPhoto({client,id,item}:{client:Client;id:number;item:{reviewId:number;score:number}}){
 const [image,setImage]=useState<string>(),[busy,setBusy]=useState(false),[error,setError]=useState(false);
 async function show(){
  if(busy)return;setBusy(true);setError(false);
  try{setImage(await client.publicProductReviewPhotoImage(id,item.reviewId))}
  catch{setError(true)}finally{setBusy(false)}
 }
 return <Stack gap="xs" testID={`product-review-photo-${item.reviewId}`}>
  <Body>{'تقييم '+item.score+' من 5'}</Body>
  {image?<><MediaImage base64={image} label="صورة تقييم المنتج"/><Button compact variant="secondary" onPress={()=>setImage(undefined)}>إغلاق الصورة</Button></>:
   <Button variant="secondary" disabled={busy} onPress={()=>void show()}>عرض صورة التقييم</Button>}
  {error?<Body role="alert">تعذّر عرض الصورة.</Body>:null}
 </Stack>;
}
