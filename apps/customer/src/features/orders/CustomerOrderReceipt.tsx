import { router } from 'expo-router';
import { useCallback,useState } from 'react';
import { ServiceError, type Order,type AfterDeliveryReason,type ReturnCondition } from '@bthwani/api-client';
import { Body, Button, Stack } from '@bthwani/ui-expo/components';
import { DeliveryBoard, partialBoardRead, type Client,type Commit } from '@bthwani/ui-expo/delivery-board';
import { OrderStoreRatingPanel } from '../stores/StoreRating';
import { CustomerOrderSummary } from './CustomerOrder';
import {OrderConversation} from '@bthwani/ui-expo/order-conversation';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';

type Receipt = Order | 'missing' | 'unavailable';

export function openOrderReceipt(id:number){
 router.replace({pathname:'/',params:{order:String(id)}});
}

function OrdersLink(){
 return <Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{orders:'1'}})}>العودة إلى طلباتي</Button>;
}

export function CustomerOrderReceipt({rawID,onLogout}:{rawID:unknown;onLogout:()=>void}){
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):NaN;
 const load=useCallback(async(api:Client,session:Parameters<Client['customerOrderByID']>[0])=>{
  try{
   return [await api.customerOrderByID(session,id,true,true)??'missing'] satisfies Receipt[];
  }catch(error){
   const retryable=error instanceof ServiceError?[502,503,504].includes(error.status):error instanceof TypeError;
   if(retryable)return partialBoardRead<Receipt>(['unavailable'],error);
   throw error;
  }
 },[id]);

 if(!Number.isSafeInteger(id))return <Stack padding="lg" gap="md">
  <Body role="alert">رابط الطلب غير صالح.</Body>
  <OrdersLink/>
 </Stack>;

 return <DeliveryBoard<Receipt> enrollmentRole="customer" title="إيصال الطلب"
  subtitle="ملخص الطلب المسجّل وحالته الحالية."
  empty="هذا الطلب غير متاح لهذا الحساب." market={()=> <OrdersLink/>}
  load={load} onLogout={onLogout}
  render={([entry],_send,busy,commit,reader)=> <Stack testID="customer-order-receipt" gap="md" background="surface" padding="lg" radius="card">
   {entry==='unavailable'?<Body role="status">تعذّر تحميل الإيصال. حاول التحديث.</Body>:
    !entry||entry==='missing'?<Body role="status">هذا الطلب غير متاح لهذا الحساب.</Body>:
    <>
     <CustomerOrderSummary order={entry}/>
     {entry.status==='ready'&&['authorized','picked_up'].includes(entry.deliveryStatus??'')?
      <LiveDeliveryLocation client={reader.client} session={reader.session} id={entry.id}/>:null}
     <OrderConversation client={reader.client} session={reader.session} orderId={entry.id}
      canSend={['pending','accepted','ready'].includes(entry.status)}/>
     <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{supportOrder:String(entry.id)}})}>التواصل مع دعم الطلب</Button>
     {entry.status==='completed'?<OrderStoreRatingPanel key={entry.id} client={reader.client} session={reader.session} id={entry.id}/>:null}
     {entry.status==='completed'?<AfterDeliveryPanel key={entry.id} order={entry} busy={busy} commit={commit}/>:null}
    </>}
  </Stack>}/>;
}


const reasonLabel:Record<AfterDeliveryReason,string>={
 missing_item:'صنف ناقص',wrong_item:'صنف مختلف',damaged_item:'صنف تالف',
};
const conditionLabel:Record<ReturnCondition,string>={
 damaged:'تالف',different_item:'صنف مختلف',apparently_intact:'سليم ظاهريًا',inconclusive:'تعذّر تحديد الحالة',
};
function AfterDeliveryPanel({order,busy,commit}:{order:Order;busy:boolean;commit:Commit}){
 const [open,setOpen]=useState(false);
 const [reason,setReason]=useState<AfterDeliveryReason>();
 const report=order.afterDeliveryReview;
 if(report)return <Stack gap="xs">
  <Body>بلاغ الطلب: {reasonLabel[report.reason]}</Body>
  <Body role="status">{report.acknowledgedAt?'أكّد المتجر استلام البلاغ.':'البلاغ مسجّل وبانتظار استلام المتجر.'}</Body>
  {order.returnedItems?.map(row=><Body key={row.itemId}>
   {order.items.find(line=>line.itemId===row.itemId)?.title}: استلم المتجر {row.quantity}{row.condition?' · نتيجة الفحص: '+conditionLabel[row.condition]:' · بانتظار الفحص'}
  </Body>)}
  <Body color="muted">لا يغيّر البلاغ مبلغ الطلب ولا يعني الموافقة على استرداد.</Body>
 </Stack>;
 if(!open)return <Button disabled={busy} variant="secondary" onPress={()=>setOpen(true)}>الإبلاغ عن مشكلة في الطلب</Button>;
 return <Stack gap="sm">
  <Body>اختر المشكلة التي وجدتها بعد استلام الطلب. سيصل البلاغ إلى المتجر دون تعديل الطلب أو الدفع.</Body>
  {(Object.keys(reasonLabel) as AfterDeliveryReason[]).map(value=><Button key={value}
   disabled={busy} selected={reason===value} variant={reason===value?'primary':'secondary'}
   onPress={()=>setReason(value)}>{reasonLabel[value]}</Button>)}
  <Button disabled={busy||!reason} onPress={()=>{
   if(!reason)return;
   commit(async(api,session)=>{
    await api.reportAfterDeliveryReview(session,order.id,reason);
    return 'تم تسجيل البلاغ. لا يترتب عليه استرداد تلقائي.';
   },'الطلب غير مؤهل أو عليه بلاغ سابق. راجع الإيصال المحدّث.');
  }}>إرسال البلاغ</Button>
  <Button disabled={busy} variant="ghost" onPress={()=>{setOpen(false);setReason(undefined)}}>رجوع دون إرسال</Button>
 </Stack>;
}
