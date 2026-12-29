import {useCallback,useEffect,useRef,useState} from 'react';
import type {ProductClient,Session,Order,OrderCancellationPreview} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

export function CancellationReview({client,session,storeId,order,busy,onConfirm,onBack}:{
 client:ProductClient;session:Session;storeId:number;order:Order;busy:boolean;onConfirm:()=>void;onBack:()=>void;
}){
 const [preview,setPreview]=useState<OrderCancellationPreview>();
 const [failed,setFailed]=useState(false);
 const [loading,setLoading]=useState(false);
 const generation=useRef(0);
 const {id,revision}=order;
 const load=useCallback(async()=>{
  const run=++generation.current;
  setPreview(undefined);setFailed(false);setLoading(false);
  try{
   const value=await client.merchantOrderCancellationPreview(session,storeId,id);
   if(generation.current===run){
    if(value.orderId!==id||value.revision!==revision)setFailed(true);
    else setPreview(value);
   }
  }catch{if(generation.current===run)setFailed(true)}
 },[client,session,storeId,id,revision]);
 useEffect(()=>{
  void load();
  return ()=>{++generation.current};
 },[load]);
 async function confirm(){
  if(!preview?.allowed||!preview.effect||loading||busy)return;
  const run=generation.current;
  setLoading(true);
  try{
   const fresh=await client.merchantOrderCancellationPreview(session,storeId,order.id);
   if(generation.current!==run)return;
   if(!fresh.allowed||fresh.orderId!==order.id||fresh.revision!==order.revision||
      fresh.policyVersion!==preview.policyVersion||fresh.effect!==preview.effect){setPreview(undefined);setFailed(true);return}
   onConfirm();
  }catch{if(generation.current===run){setPreview(undefined);setFailed(true)}}
  finally{if(generation.current===run)setLoading(false)}
 }
 return <Stack gap="sm">
  {!preview&&!failed?<Body role="status">جارٍ التحقق من إمكانية رفض الطلب…</Body>:null}
  {failed?<Body role="alert" color="warning">تعذّر التحقق أو تغيّرت حالة الطلب. حدّث الطلب قبل المتابعة.</Body>:null}
  {preview&&!preview.allowed?<Body role="status" color="warning">{preview.reason==='financial_review'?'تحتاج حالة الدفع إلى مراجعة الدعم.':
   preview.reason==='custody'?'لا يمكن الرفض بعد انتقال حيازة الطلب.':
   preview.reason==='unconfigured'?'لم تُحدد سياسة الإلغاء لهذا الطلب.':'لا تسمح حالة الطلب أو السياسة بالرفض المباشر.'}</Body>:null}
  {preview?.allowed?<><Body role="status">لا تُفرض رسوم إلغاء. {preview.effect==='release_hold'?'سيُعاد مبلغ المحفظة المحجوز.':
   preview.effect==='unpaid'?'لم يُحجز مبلغ من المحفظة.':'تُراجع حالة المبلغ قبل تسويته.'}</Body>
   <Button variant="danger" disabled={busy||loading||!preview.effect} onPress={()=>void confirm()}>تأكيد رفض الطلب</Button></>:null}
  {failed||preview&&!preview.allowed?<>
   <Button variant="secondary" disabled={busy} onPress={()=>void load()}>إعادة التحقق</Button>
   <Body color="muted">راجع الطلب وتواصل مع دعم المنصة مع رقم الطلب إذا احتاجت الحالة إلى مساعدة.</Body>
  </>:null}
  <Button variant="ghost" disabled={busy} onPress={onBack}>رجوع</Button>
 </Stack>;
}
