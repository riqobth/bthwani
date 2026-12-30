import {useEffect,useState} from 'react';
import {formatMoney,type PublicDiscountQuote,type ReviewedCheckout,type Session,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

export type AutomaticDiscountReview=NonNullable<ReviewedCheckout['automaticDiscountReview']>;
export function discountReview(quote:PublicDiscountQuote):AutomaticDiscountReview {
 const d=quote.discount;
 return d?{campaignId:d.campaignId,code:d.code,discountMinor:d.discountMinor}:{discountMinor:0};
}

export function usePublicDiscount(api:ReturnType<typeof productClient>|undefined,storeId:number,subtotal:number|null,currency:string|undefined,enabled:boolean,owner?:string,revision=0,session?:Session){
 const [attempt,setAttempt]=useState(0);
 const key=api&&enabled&&subtotal!==null&&currency?JSON.stringify([storeId,subtotal,currency,owner,revision,attempt]):null;
 const [state,setState]=useState<{key:string;quote?:PublicDiscountQuote;failed?:boolean}>();
 useEffect(()=>{
  if(!key||!api||subtotal===null||!currency)return;
  let active=true;
  void api.publicStoreDiscountQuote(storeId,subtotal,currency,session).then(
   quote=>{if(active)setState({key,quote})},()=>{if(active)setState({key,failed:true})});
  return ()=>{active=false};
 },[api,storeId,subtotal,currency,key,session]);
 const current=state?.key===key?state:undefined;
 return {quote:current?.quote,failed:!!current?.failed,ready:!key||!!current?.quote,retry:()=>{setState(undefined);setAttempt(n=>n+1)}};
}

export function PublicDiscountNotice({review,currency}:{review:ReturnType<typeof usePublicDiscount>;currency:string|undefined}){
 if(review.failed)return <Stack gap="xs"><Body role="alert" color="warning">تعذر التحقق من الخصم العام قبل التأكيد.</Body>
  <Button variant="secondary" onPress={review.retry}>إعادة التحقق من الخصم</Button></Stack>;
 if(!review.ready)return <Body role="status" color="muted">جارٍ التحقق من أفضل خصم متاح…</Body>;
 if(!review.quote?.discount||!currency)return null;
 const d=review.quote.discount;
 return <Body role="status">خصم {d.title} · {formatMoney(d.discountMinor,currency)}{d.firstOrderOnly?' · أول طلب من المتجر':''}</Body>;
}
