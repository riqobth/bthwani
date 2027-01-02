import { formatMoney,ServiceError,type PublishedStore } from '@bthwani/api-client';
import { Body,Button,Card,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui/components';
import type { ProductClient as Client } from '@bthwani/api-client';
import { useEffect,useState,type ReactNode } from 'react';
import {draftQuantity,type Cart,type StoreCarts} from '../cart/cart';
import { basketPage,inspectBasket } from './basket-review';
import type { ReviewOutcome } from './basket-review-flow';
import { openOrderReceipt } from '../orders/CustomerOrderReceipt';

type Shop=Client['shop'];
type Read=Awaited<ReturnType<Shop>>|'unavailable'|'not-found';

function BasketStatus({id,cart,shop,busy,onOpen}:{id:number;cart:Cart;shop:Shop;busy:boolean;onOpen:(id:number)=>void}){
 const [attempt,setAttempt]=useState(0);
 const [expanded,setExpanded]=useState(false);
 const idsKey=Object.keys(cart).map(Number).sort((a,b)=>a-b).join(',');
 const [read,setRead]=useState<{shop:Shop;attempt:number;idsKey:string;result:Read}>();
 const result=read?.shop===shop&&read.attempt===attempt&&read.idsKey===idsKey?read.result:undefined;
 useEffect(()=>{
  if(busy)return;
  let active=true;
  const report=(result:Read)=>{if(active)setRead({shop,attempt,idsKey,result})};
  void shop(id,true,idsKey.split(',').map(Number)).then(report,error=>report(error instanceof ServiceError&&error.status===404?'not-found':'unavailable'));
  return ()=>{active=false};
 },[id,shop,attempt,busy,idsKey]);
 const review=result&&typeof result==='object'?inspectBasket(result.store,result.offers,cart):undefined;
 const lines=Object.values(cart);
 return <Card testID={`basket-review-${id}`} gap="sm" padding="lg">
  <ItemTitle>{result&&typeof result==='object'?result.store.name:`المتجر رقم ${id}`}</ItemTitle>
  <Body>{Object.keys(cart).length} أصناف</Body>
  {result===undefined?<Body role="status">جارٍ التحقق من عروض هذا المتجر.</Body>:null}
  {result==='unavailable'?<Body role="alert" color="warning">تعذّر التحقق من هذا المتجر. لم تتغير سلته.</Body>:null}
  {result==='not-found'?<Body role="alert" color="warning">هذا المتجر غير متاح حاليًا.</Body>:null}
  {review?.kind==='changed'?<Body role="alert" color="warning">راجع الأسعار أو الكميات في سلة هذا المتجر.</Body>:null}
  {review?.kind==='closed'?<Body role="status" color="warning">المتجر لا يستقبل طلبًا من هذه السلة حاليًا.</Body>:null}
  {review?.kind==='pickup-required'?<Body role="status" color="warning">هذه السلة المجانية تتطلب الاستلام من المتجر، وهو غير متاح الآن.</Body>:null}
  {review?.kind==='reviewed'?<>
   <Stack gap="xs">
    {(expanded?lines:lines.slice(0,3)).map(line=>{
     const quantity=draftQuantity(line);
     if(quantity===null)return null;
     return <Row key={line.itemId} alignItems="center" justifyContent="space-between" gap="sm">
      <Stack flex={1} gap="xs">
       <Body emphasis="strong">{line.expected.title}</Body>
       <Body color="muted">{quantity} × {line.expected.unit} · {formatMoney(line.expected.priceMinor,review.currency)}</Body>
      </Stack>
      <Body>{formatMoney(Number(BigInt(quantity)*BigInt(line.expected.priceMinor)),review.currency)}</Body>
     </Row>;
    })}
    {lines.length>3?<Button compact variant="ghost" expanded={expanded}
     onPress={()=>setExpanded(value=>!value)}>{expanded?'إخفاء بعض الأصناف':`عرض بقية الأصناف (${lines.length-3})`}</Button>:null}
   </Stack>
   <Stack gap="xs">
    <Body emphasis="strong">مجموع أصناف المتجر: {formatMoney(review.total,review.currency)}</Body>
    <Body size="caption" color="muted">* الإجمالي قبل رسوم التوصيل.</Body>
   </Stack>
  </>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="tonal" disabled={busy} onPress={()=>onOpen(id)}>فتح سلة المتجر</Button>
   {result!==undefined?<Button compact variant="secondary" disabled={busy} onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>:null}
  </Row>
 </Card>;
}

export function BasketReview({carts,shop,busy,onOpen,onClose,closeLabel="العودة إلى المتاجر",outcomes,stores,reminder}:{
 carts:StoreCarts;shop:Shop;busy:boolean;onOpen:(id:number)=>void;onClose:()=>void;closeLabel?:string;outcomes:ReviewOutcome[];stores:PublishedStore[];reminder?:ReactNode;
}){
 const [requested,setRequested]=useState(0);
 const {page,pages,count,entries}=basketPage(carts,requested);
 const names=new Map(stores.map(store=>[store.id,store.name]));
 return <Stack gap="md" testID="basket-review">
  <SectionTitle>مراجعة سلال المتاجر</SectionTitle>
  <Body>لكل متجر طلب وتأكيد منفصلان. هذه المراجعة لا تحجز منتجات ولا تخصم أي مبلغ.</Body>
  {outcomes.length>0?<Stack gap="sm">
   <SectionTitle>الطلبات المسجّلة أثناء هذه المراجعة</SectionTitle>
   {outcomes.map(({storeId,orderId})=><Stack key={orderId} testID={`basket-review-order-${orderId}`} gap="xs" padding="md" radius="card" background="surface">
    <ItemTitle>{names.get(storeId)??`المتجر رقم ${storeId}`}</ItemTitle>
    <Body>سُجّل الطلب رقم {orderId}.</Body>
    <Button compact variant="secondary" disabled={busy} onPress={()=>openOrderReceipt(orderId,true)}>عرض إيصال الطلب</Button>
   </Stack>)}
  </Stack>:null}
  {count===0?<Body>لا توجد سلال محفوظة.</Body>:null}
  {entries.map(([id,cart])=><BasketStatus key={id} id={Number(id)} cart={cart} shop={shop} busy={busy} onOpen={onOpen}/>)}
  {pages>1?<Row gap="sm" flexWrap="wrap" alignItems="center">
   <Button compact variant="secondary" disabled={page===0||busy} onPress={()=>setRequested(page-1)}>السلال السابقة</Button>
   <Body>صفحة {page+1} من {pages}</Body>
   <Button variant="secondary" disabled={page+1>=pages||busy} onPress={()=>setRequested(page+1)}>السلال التالية</Button>
  </Row>:null}
  {reminder}
  <Button compact variant="secondary" disabled={busy} onPress={onClose}>{closeLabel}</Button>
 </Stack>;
}
