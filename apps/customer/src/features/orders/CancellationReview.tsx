import {useCallback,useEffect,useRef,useState} from 'react';
import {router} from 'expo-router';
import type {ProductClient,Session,Order,OrderCancellationPreview} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

export function CancellationReview({client,session,order,busy,onConfirm,onBack}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;
 onConfirm:(preview:OrderCancellationPreview)=>void;onBack:()=>void;
}){
 const [preview,setPreview]=useState<OrderCancellationPreview>();
 const [failed,setFailed]=useState(false);
 const generation=useRef(0);
 const {id,revision}=order;
 const load=useCallback(async()=>{
  const run=++generation.current;
  setPreview(undefined);setFailed(false);
  try{
   const value=await client.customerOrderCancellationPreview(session,id);
   if(generation.current===run){
    if(value.orderId!==id||value.revision!==revision)setFailed(true);else setPreview(value);
   }
  }catch{if(generation.current===run)setFailed(true)}
 },[client,session,id,revision]);
 useEffect(()=>{
  void load();
  return ()=>{++generation.current};
 },[load]);
 const effect=preview?.effect;
 const reason=preview?.reason;
 return <Stack gap="sm">
  {!preview&&!failed?<Body role="status">جارٍ التحقق من إمكانية الإلغاء…</Body>:null}
  {failed?<Body role="alert" color="warning">تعذّر التحقق من الإلغاء أو تغيّرت حالة الطلب. حدّث الطلب قبل المتابعة.</Body>:null}
  {preview&&!preview.allowed?<Body role="status" color="warning">{reason==='financial_review'?'تحتاج حالة الدفع إلى مراجعة الدعم.':
   reason==='custody'?'لا يمكن الإلغاء بعد انتقال حيازة الطلب.':
   reason==='unconfigured'?'لم تُحدد سياسة الإلغاء لهذا الطلب.':'لا تسمح حالة الطلب أو السياسة بالإلغاء المباشر.'}</Body>:null}
  {preview?.allowed?<><Body role="status">لا تُفرض رسوم إلغاء. {effect==='release_hold'?'سيُعاد مبلغ المحفظة المحجوز.':
   effect==='unpaid'?'لم يُحجز مبلغ من المحفظة.':'تُراجع حالة المبلغ قبل تسويته.'}</Body>
   <Button variant="danger" disabled={busy||!effect} onPress={()=>onConfirm(preview)}>تأكيد الإلغاء</Button></>:null}
  {failed||preview&&!preview.allowed?<>
   <Button variant="secondary" disabled={busy} onPress={()=>void load()}>إعادة التحقق</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>router.replace({pathname:'/',params:{supportOrder:String(order.id)}})}>التواصل مع دعم الطلب</Button>
  </>:null}
  <Button variant="ghost" disabled={busy} onPress={onBack}>تراجع</Button>
 </Stack>;
}
