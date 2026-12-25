import {useEffect,useMemo,useState} from 'react';
import {ServiceError,type Order,type Session,type StoreOrderAttention,type StoreOrderAttentionReason} from '@bthwani/api-client';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Body,Button,Card,Stack} from '@bthwani/ui-expo/components';

const labels:Record<StoreOrderAttentionReason,string>={
 accept:'مراجعة قبول الطلب',
 custody:'التحقق من حضور الكابتن قبل السماح بالاستلام',
 report:'تأكيد استلام بلاغ ما بعد التسليم',
 inspect:'فحص المرتجع المستلم',
 prepare:'تجهيز الطلب',
 pickup:'التحقق من تسليم الطلب للعميل',
 dispatch:'مراجعة توزيع مهمة التوصيل',
};

type Props={
 client:Client;
 session:Session;
 storeId:number;
 orders:Order[]|null;
 busy:boolean;
 onLookup:(id:number)=>void;
};

export function StoreOrderAttentionPanel({client,session,storeId,orders,busy,onLookup}:Props){
 const [attempt,setAttempt]=useState(0);
 const request=useMemo(()=>({client,session,storeId,orders,busy,attempt}),[client,session,storeId,orders,busy,attempt]);
 const [read,setRead]=useState<{request:typeof request;value:StoreOrderAttention|'denied'|'failed'}>();
 useEffect(()=>{
  if(request.busy)return;
  let active=true;
  void request.client.storeOrderAttention(request.session,request.storeId).then(value=>{
   if(active)setRead({request,value});
  }).catch(error=>{
   if(active)setRead({request,value:error instanceof ServiceError&&[401,403,404].includes(error.status)?'denied':'failed'});
  });
  return ()=>{active=false};
 },[request]);
 const value=read?.request===request?read.value:undefined;
 return <Card gap="sm" padding="md" testID="merchant-order-attention">
  <Body emphasis="strong">طلبات تحتاج إجراءً في المتجر</Body>
  <Body color="muted">الأقدم أولًا ضمن كل نوع من الإجراءات، عبر جميع صفحات الطلبات.</Body>
  {!value?<Body role="status" color="muted">جارٍ قراءة الأولويات…</Body>:
   value==='denied'?<Body role="status" color="warning">لا يمكنك قراءة أولويات هذا المتجر. تحقق من صلاحية الوصول.</Body>:
   value==='failed'?<Body role="status" color="warning">تعذّرت قراءة أولويات المتجر. أعد المحاولة.</Body>:
   <Stack gap="sm">
    {value.items.length===0?<Body role="status">لا توجد إجراءات معلّقة للمتجر الآن.</Body>:
     value.items.map(item=><Button key={item.orderId} variant="secondary" disabled={busy}
      onPress={()=>onLookup(item.orderId)}>{`طلب #${item.orderId} · ${labels[item.reason]}`}</Button>)}
    {value.more?<Body color="muted">توجد طلبات أخرى تحتاج إلى إجراء.</Body>:null}
   </Stack>}
  <Button variant="ghost" disabled={busy} onPress={()=>setAttempt(n=>n+1)}>تحديث أولويات الطلبات</Button>
 </Card>;
}
