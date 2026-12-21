import { useEffect, useRef, useState } from 'react';
import { Body, Button, Stack } from '@bthwani/ui-expo/components';
import type { Order, Session } from '@bthwani/api-client';
import type { Client } from '@bthwani/ui-expo/delivery-board';

type Page = Awaited<ReturnType<Client['storeOrderStockReview']>>;
type Review = {
 client: Client; session: Session; snapshot: Order[]; revision: string;
 lots: Page['lots']; next: string | null; loading: boolean; failed: boolean;
};

export function OrderStockReview({client,session,order,busy,snapshot}:{client:Client;session:Session;order:Order;busy:boolean;snapshot:Order[]}) {
 const [review,setReview]=useState<Review>();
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
  {current?.lots.length?<Body role="alert" color="warning">يتضمن الطلب دفعات محجوزة انتهت صلاحيتها. راجعها قبل التسليم. لم تتغير حالة الطلب.</Body>:null}
  {current?.lots.map(lot=><Body key={lot.lotId}>{lot.code} · {lot.quantity} {lot.unit} · انتهاء الصلاحية {lot.expiresOn}</Body>)}
  {current&&!current.loading&&!current.failed&&current.lots.length===0?<Body role="status" color="muted">لم نجد دفعات مسجلة محجوزة تجاوزت صلاحيتها.</Body>:null}
  {current?.failed?<Body role="alert" color="warning">تعذّر التحقق من صلاحية الدفعات المحجوزة.</Body>:null}
  {current?.next?<Button variant="ghost" compact disabled={busy||current.loading} onPress={()=>void load(current.next??undefined)}>
   {current.loading?'جارٍ مراجعة الدفعات…':current.failed?'إعادة مراجعة الدفعات':'عرض دفعات أخرى'}
  </Button>:null}
  <Button variant="ghost" compact disabled={busy||current?.loading} onPress={()=>void load()}>
   {current?.loading&&!current.next?'جارٍ مراجعة الدفعات…':current?.failed&&!current.next?'إعادة مراجعة الدفعات':'مراجعة دفعات الطلب'}
  </Button>
 </Stack>;
}
