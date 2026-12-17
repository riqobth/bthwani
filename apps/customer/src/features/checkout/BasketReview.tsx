import { ServiceError,type PublishedStore } from '@bthwani/api-client';
import { Body,Button,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import type { Client } from '@bthwani/ui-expo/delivery-board';
import { useEffect,useState } from 'react';
import type { Cart,StoreCarts } from '../cart/cart';
import { basketPage,inspectBasket } from './basket-review';
import type { ReviewOutcome } from './basket-review-flow';

type Shop=Client['shop'];
type Read=Awaited<ReturnType<Shop>>|'unavailable'|'not-found';

function BasketStatus({id,cart,shop,busy,onOpen}:{id:number;cart:Cart;shop:Shop;busy:boolean;onOpen:(id:number)=>void}){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{shop:Shop;attempt:number;result:Read}>();
 const result=read?.shop===shop&&read.attempt===attempt?read.result:undefined;
 useEffect(()=>{
  if(busy)return;
  let active=true;
  const report=(result:Read)=>{if(active)setRead({shop,attempt,result})};
  void shop(id).then(report,error=>report(error instanceof ServiceError&&error.status===404?'not-found':'unavailable'));
  return ()=>{active=false};
 },[id,shop,attempt,busy]);
 const review=result&&typeof result==='object'?inspectBasket(result.store,result.offers,cart):undefined;
 return <Stack testID={`basket-review-${id}`} gap="sm" padding="lg" radius="card" background="surface">
  <ItemTitle align="right">{result&&typeof result==='object'?result.store.name:`المتجر رقم ${id}`}</ItemTitle>
  <Body align="right">{Object.keys(cart).length} أصناف</Body>
  {result===undefined?<Body role="status" align="right">جارٍ التحقق من عروض هذا المتجر.</Body>:null}
  {result==='unavailable'?<Body role="alert" color="warning" align="right">تعذّر التحقق من هذا المتجر. لم تتغير سلته.</Body>:null}
  {result==='not-found'?<Body role="alert" color="warning" align="right">هذا المتجر غير متاح حاليًا.</Body>:null}
  {review?.kind==='changed'?<Body role="alert" color="warning" align="right">راجع الأسعار أو الكميات في سلة هذا المتجر.</Body>:null}
  {review?.kind==='closed'?<Body role="status" color="warning" align="right">المتجر لا يستقبل طلبًا من هذه السلة حاليًا.</Body>:null}
  {review?.kind==='pickup-required'?<Body role="status" color="warning" align="right">هذه السلة المجانية تتطلب الاستلام من المتجر، وهو غير متاح الآن.</Body>:null}
  {review?.kind==='reviewed'?<Body align="right" emphasis="strong">مجموع أصناف المتجر: {review.total} {review.currency}</Body>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="tonal" disabled={busy} onPress={()=>onOpen(id)}>فتح سلة المتجر</Button>
   {result!==undefined?<Button variant="ghost" disabled={busy} onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>:null}
  </Row>
 </Stack>;
}

export function BasketReview({carts,shop,busy,onOpen,onClose,outcomes,stores}:{
 carts:StoreCarts;shop:Shop;busy:boolean;onOpen:(id:number)=>void;onClose:()=>void;outcomes:ReviewOutcome[];stores:PublishedStore[];
}){
 const [requested,setRequested]=useState(0);
 const {page,pages,count,entries}=basketPage(carts,requested);
 const names=new Map(stores.map(store=>[store.id,store.name]));
 return <Stack gap="md" testID="basket-review">
  <SectionTitle align="right">مراجعة سلال المتاجر</SectionTitle>
  <Body align="right">لكل متجر طلب وتأكيد منفصلان. هذه المراجعة لا تحجز منتجات ولا تخصم أي مبلغ.</Body>
  {outcomes.length>0?<Stack gap="sm">
   <SectionTitle align="right">الطلبات المسجّلة أثناء هذه المراجعة</SectionTitle>
   {outcomes.map(({storeId,orderId})=><Stack key={orderId} testID={`basket-review-order-${orderId}`} gap="xs" padding="md" radius="card" background="surface">
    <ItemTitle align="right">{names.get(storeId)??`المتجر رقم ${storeId}`}</ItemTitle>
    <Body align="right">سُجّل الطلب رقم {orderId}. راجع تفاصيله في طلباتي.</Body>
   </Stack>)}
  </Stack>:null}
  {count===0?<Body align="right">لا توجد سلال محفوظة.</Body>:null}
  {entries.map(([id,cart])=><BasketStatus key={id} id={Number(id)} cart={cart} shop={shop} busy={busy} onOpen={onOpen}/>)}
  {pages>1?<Row gap="sm" flexWrap="wrap" alignItems="center">
   <Button variant="ghost" disabled={page===0||busy} onPress={()=>setRequested(page-1)}>السلال السابقة</Button>
   <Body align="right">صفحة {page+1} من {pages}</Body>
   <Button variant="ghost" disabled={page+1>=pages||busy} onPress={()=>setRequested(page+1)}>السلال التالية</Button>
  </Row>:null}
  <Button variant="ghost" disabled={busy} onPress={onClose}>العودة إلى المتاجر</Button>
 </Stack>;
}
