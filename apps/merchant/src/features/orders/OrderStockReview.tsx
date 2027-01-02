import { useEffect, useRef, useState } from 'react';
import { Body, Button, Stack } from '@bthwani/ui/components';
import type { Order, OrderTransitionInput, ProductClient as Client, Session } from '@bthwani/api-client';

type Page = Awaited<ReturnType<Client['storeOrderStockReview']>>;
type Review = {
 client: Client; session: Session; snapshot: Order[]; revision: string;
 lots: Page['lots']; next: string | null; loading: boolean; failed: boolean;
};

export function OrderStockReview({client,session,order,busy,snapshot,onTransition}:{client:Client;session:Session;order:Order;busy:boolean;snapshot:Order[];onTransition:(id:number,input:OrderTransitionInput)=>void}) {
 const [review,setReview]=useState<Review>();
 const [confirmation,setConfirmation]=useState<string>();
 const request=useRef(0);
 useEffect(()=>()=>{request.current++},[]);
 const current=review?.client===client&&review.session===session&&review.snapshot===snapshot&&review.revision===order.revision?review:undefined;
 async function load(after?:string){
  const id=++request.current;
  const base:Review={client,session,snapshot,revision:order.revision,lots:after?current?.lots??[]:[],next:after??null,loading:true,failed:false};
  setReview(base);
  try {
   const result=await client.storeOrderStockReview(session,order.storeId,order.id,after);
   if(request.current===id)setReview({...base,lots:[...base.lots,...result.lots],next:result.next,loading:false});
  } catch {
   if(request.current===id)setReview({...base,loading:false,failed:true});
  }
 }
 return <Stack gap="xs">
  {current?.lots.length?<Body role="alert" color="warning">يتضمن الطلب دفعات محجوزة منتهية أو موقوفة البيع. راجعها قبل التسليم. لم تتغير حالة الطلب.</Body>:null}
  {current?.lots.map(lot=><Body key={lot.lotId}>{lot.code} · {lot.quantity} {lot.unit} · {lot.stopped?'بيع الدفعة موقوف':`انتهاء الصلاحية ${lot.expiresOn}`}</Body>)}
  {current?.lots.some(lot=>lot.stopped)?<Body color="warning">راجع الإلغاء الآمن مع الدعم. إذا استلم الكابتن الشحنة، استخدم مسار إرجاع الحيازة قبل الإلغاء.</Body>:null}
  {current&&!current.loading&&!current.failed&&current.lots.length===0?<Body role="status" color="muted">لم نجد دفعات محجوزة منتهية أو موقوفة البيع.</Body>:null}
  {current?.failed?<Body role="alert" color="warning">تعذّر التحقق من صلاحية الدفعات المحجوزة.</Body>:null}
  {current?.lots.length&&!current.lots.some(lot=>lot.stopped)&&!current.failed&&!current.loading&&
   (!order.deliveryStatus||['offered','expired','withdrawn'].includes(order.deliveryStatus)) ?
   confirmation===order.revision?<Stack gap="xs">
    <Body role="status">سيُستبدل المحجوز المنتهي بدفعات صالحة مسجلة في الموقع نفسه إن توفرت.</Body>
    <Button disabled={busy} onPress={()=>{setConfirmation(undefined);onTransition(order.id,{action:'replace_expired_lots',revision:order.revision})}}>تأكيد استبدال الدفعات</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setConfirmation(undefined)}>رجوع</Button>
   </Stack>:<Button disabled={busy} onPress={()=>setConfirmation(order.revision)}>استبدال الدفعات المنتهية</Button>:null}
  {current?.lots.length&&order.deliveryStatus&&['assigned','authorized','picked_up'].includes(order.deliveryStatus)?
   <Body color="warning">إذا كانت المهمة مسندة، أعد عرضها قبل استبدال الدفعات. بعد الاستلام راجع مسار التسليم.</Body>:null}
  {current?.next?<Button variant="ghost" compact disabled={busy||current.loading} onPress={()=>void load(current.next??undefined)}>
   {current.loading?'جارٍ مراجعة الدفعات…':current.failed?'إعادة مراجعة الدفعات':'عرض دفعات أخرى'}
  </Button>:null}
  <Button variant="secondary" compact disabled={busy||current?.loading} onPress={()=>void load()}>
   {current?.loading&&!current.next?'جارٍ مراجعة الدفعات…':current?.failed&&!current.next?'إعادة مراجعة الدفعات':'مراجعة دفعات الطلب'}
  </Button>
 </Stack>;
}
