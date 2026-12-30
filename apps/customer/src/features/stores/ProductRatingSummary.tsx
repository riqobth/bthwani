import {useEffect,useState} from 'react';
import type {productClient} from '@bthwani/api-client';
import {Body} from '@bthwani/ui/components';

export function ProductRatingSummary({client,id}:{client:ReturnType<typeof productClient>;id:number}){
 const [rating,setRating]=useState<{count:number;total:number}>();
 useEffect(()=>{
  let live=true;setRating(undefined);
  void client.offerProductRating(id).then(v=>{if(live)setRating(v)}).catch(()=>{});
  return ()=>{live=false};
 },[client,id]);
 if(!rating)return null;
 return <Body color="muted">{rating.count?
  'تقييم المنتج '+(rating.total/rating.count).toFixed(1)+' من 5 · '+rating.count+' تقييم':'لا توجد تقييمات للمنتج بعد'}</Body>;
}
