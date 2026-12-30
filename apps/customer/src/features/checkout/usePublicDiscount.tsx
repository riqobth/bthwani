import {useEffect,useState} from 'react';
import {formatMoney,type PublicDiscountQuote,type ReviewedCheckout,type Session,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

export type AutomaticDiscountReview=NonNullable<ReviewedCheckout['automaticDiscountReview']>;
export function discountReview(quote:PublicDiscountQuote):AutomaticDiscountReview {
 const d=quote.discount;
 return d?{campaignId:d.campaignId,code:d.code,discountMinor:d.discountMinor}:{discountMinor:0};
}

export function usePublicDiscount(api:ReturnType<typeof productClient>|undefined,storeId:number,subtotal:number|null,currency:string|undefined,enabled:boolean,owner?:string,revision=0,session?:Session,items?:{itemId:number;quantity:number}[],handoverMethod?:'pickup'|'delivery'){
 const [attempt,setAttempt]=useState(0);
 const itemKey=JSON.stringify(items??[]);
 const key=api&&enabled&&subtotal!==null&&currency?JSON.stringify([storeId,subtotal,currency,owner,revision,attempt,itemKey,handoverMethod]):null;
 const [state,setState]=useState<{key:string;quote?:PublicDiscountQuote;failed?:boolean}>();
 useEffect(()=>{
  if(!key||!api||subtotal===null||!currency)return;
  let active=true;
  void api.publicStoreDiscountQuote(storeId,subtotal,currency,session,JSON.parse(itemKey) as {itemId:number;quantity:number}[],handoverMethod).then(
   quote=>{if(active)setState({key,quote})},()=>{if(active)setState({key,failed:true})});
  return ()=>{active=false};
 },[api,storeId,subtotal,currency,key,session,itemKey,handoverMethod]);
 const current=state?.key===key?state:undefined;
 return {quote:current?.quote,failed:!!current?.failed,ready:!key||!!current?.quote,retry:()=>{setState(undefined);setAttempt(n=>n+1)}};
}

export function PublicDiscountNotice({review,currency,itemNames}:{review:ReturnType<typeof usePublicDiscount>;currency:string|undefined;itemNames?:Record<number,string>}){
 if(review.failed)return <Stack gap="xs"><Body role="alert" color="warning">تعذر التحقق من الخصم العام قبل التأكيد.</Body>
  <Button variant="secondary" onPress={review.retry}>إعادة التحقق من الخصم</Button></Stack>;
 if(!review.ready)return <Body role="status" color="muted">جارٍ التحقق من أفضل خصم متاح…</Body>;
 if(!review.quote?.discount||!currency)return null;
 const d=review.quote.discount;
 return <Stack gap="xs"><Body role="status">خصم {d.title} · {formatMoney(d.discountMinor,currency)}{d.firstOrderOnly?(d.fundingSource==='platform'?' · أول طلب من المنصة':' · أول طلب من المتجر'):''}</Body>
  {d.fundingSource==='platform'?<Body size="caption" color="muted">تغطية الخصم التجريبية متاحة للاستلام والدفع بالمحفظة.</Body>:null}
  {d.quantityAllocations?.filter(a=>a.rewardQuantity>0).map(a=><Body key={a.itemId} color="muted">
   {itemNames?.[a.itemId]??`صنف ${a.itemId}`} · مكافأة {a.rewardQuantity} · {formatMoney(a.discountMinor,currency)}</Body>)}
  {d.quantityFingerprint?<Body size="caption" color="muted">عند الإرجاع الجزئي تُحتسب وحدات المكافأة أولًا وفق الخصم المعتمد.</Body>:null}
 </Stack>;
}
