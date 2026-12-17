import { router } from 'expo-router';
import { useCallback } from 'react';
import { ServiceError, type Order } from '@bthwani/api-client';
import { Body, Button, Stack } from '@bthwani/ui-expo/components';
import { DeliveryBoard, partialBoardRead, type Client } from '@bthwani/ui-expo/delivery-board';
import { CustomerOrderSummary } from './CustomerOrder';

type Receipt = Order | 'missing' | 'unavailable';

export function openOrderReceipt(id:number){
 router.replace({pathname:'/',params:{order:String(id)}});
}

function OrdersLink(){
 return <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى طلباتي</Button>;
}

export function CustomerOrderReceipt({rawID,onLogout}:{rawID:unknown;onLogout:()=>void}){
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):NaN;
 const load=useCallback(async(api:Client,session:Parameters<Client['customerOrderByID']>[0])=>{
  try{
   return [await api.customerOrderByID(session,id)??'missing'] satisfies Receipt[];
  }catch(error){
   const retryable=error instanceof ServiceError?[502,503,504].includes(error.status):error instanceof TypeError;
   if(retryable)return partialBoardRead<Receipt>(['unavailable'],error);
   throw error;
  }
 },[id]);

 if(!Number.isSafeInteger(id))return <Stack padding="lg" gap="md">
  <Body role="alert" align="right">رابط الطلب غير صالح.</Body>
  <OrdersLink/>
 </Stack>;

 return <DeliveryBoard<Receipt> enrollmentRole="customer" title="إيصال الطلب"
  subtitle="ملخص الطلب المسجّل وحالته الحالية."
  empty="هذا الطلب غير متاح لهذا الحساب." market={()=> <OrdersLink/>}
  load={load} onLogout={onLogout}
  render={([entry])=> <Stack testID="customer-order-receipt" gap="md" background="surface" padding="lg" radius="card">
   {entry==='unavailable'?<Body role="status" align="right">تعذّر تحميل الإيصال. حاول التحديث.</Body>:
    !entry||entry==='missing'?<Body role="status" align="right">هذا الطلب غير متاح لهذا الحساب.</Body>:
    <CustomerOrderSummary order={entry}/>}
  </Stack>}/>;
}
