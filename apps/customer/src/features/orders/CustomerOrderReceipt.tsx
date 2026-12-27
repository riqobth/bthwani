import { router } from 'expo-router';
import { useCallback,useState } from 'react';
import { ServiceError, type Order,type AfterDeliveryReason,type ReturnCondition } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Stack } from '@bthwani/ui-expo/components';
import { DeliveryBoard, partialBoardRead, type Client,type Commit } from '@bthwani/ui-expo/delivery-board';
import { OrderStoreRatingPanel } from '../stores/StoreRating';
import {ReorderButton} from './ReorderReview';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import { CustomerOrderSummary } from './CustomerOrder';
import {OrderConversation} from '@bthwani/ui-expo/order-conversation';
import {CustomerArrivalNotice} from '@bthwani/ui-expo/delivery-arrival';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';
import {shareOrderReceipt} from './share-order-receipt';
import {InspectedRefundReadback} from '@bthwani/ui-expo/inspected-refund';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';
import {orderReceiptText} from './order-receipt-text';

type Receipt = Order | 'missing' | 'unavailable';

export function openOrderReceipt(id:number,fromBasket=false){
 router.replace({pathname:'/',params:{order:String(id),...(fromBasket?{fromBasket:'1'}:{})}});
}

function OrdersLink({fromBasket=false}:{fromBasket?:boolean}){
 if(fromBasket)return <Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{cart:'1'}})}>العودة إلى السلال</Button>;
 return <Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{orders:'1'}})}>العودة إلى طلباتي</Button>;
}

function ReceiptDownload({order}:{order:Order}){
 const [error,setError]=useState(false);
 const [busy,setBusy]=useState(false);
 const [preview,setPreview]=useState(false);
 if(localSimulation)return <Stack gap="xs">
  <Button variant="secondary" onPress={()=>setPreview(v=>!v)}>{preview?'إخفاء ملخص الطلب':'عرض ملخص الطلب التجريبي'}</Button>
  {preview?<Body>{orderReceiptText(order)}</Body>:null}
 </Stack>;
 async function share(){
  if(busy)return;
  setBusy(true);setError(false);
  try{await shareOrderReceipt(order)}catch{setError(true)}finally{setBusy(false)}
 }
 return <Stack gap="xs">
  <Button variant="secondary" disabled={busy} onPress={()=>void share()}>تنزيل أو مشاركة ملخص الطلب</Button>
  {error?<Banner tone="warning" role="alert">تعذّر تنزيل الملخص أو مشاركته. أعد المحاولة.</Banner>:null}
 </Stack>;
}

export function CustomerOrderReceipt({rawID,onLogout,fromBasket=false,book}:{rawID:unknown;onLogout:()=>void;fromBasket?:boolean;book:CartDraftBook}){
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):Number.NaN;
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
  <Banner tone="warning" role="alert">رابط الطلب غير صالح.</Banner>
  <OrdersLink fromBasket={fromBasket}/>
 </Stack>;

 return <DeliveryBoard<Receipt> enrollmentRole="customer" title="إيصال الطلب"
  subtitle="ملخص الطلب المسجّل وحالته الحالية."
  empty="هذا الطلب غير متاح لهذا الحساب." market={()=> <OrdersLink fromBasket={fromBasket}/>}
  load={load} onLogout={onLogout}
  render={([entry],_send,busy,commit,reader)=> <Card testID="customer-order-receipt" gap="md">
   {entry==='unavailable'?<Banner tone="warning" role="status">تعذّر تحميل الإيصال. حاول التحديث.</Banner>:
    !entry||entry==='missing'?<Banner tone="info" role="status">هذا الطلب غير متاح لهذا الحساب.</Banner>:
    <>
     <CustomerOrderSummary order={entry} showPrices/>
     {entry.status==='ready'&&entry.deliveryStatus==='picked_up'?
      <CustomerArrivalNotice client={reader.client} session={reader.session} id={entry.id}/>:null}
     <ReceiptDownload order={entry}/>
     {reader.scope?<ReorderButton order={entry} client={reader.client} scope={reader.scope} book={book} busy={busy}/>:null}
     {entry.status==='ready'&&['authorized','picked_up'].includes(entry.deliveryStatus??'')?
      <LiveDeliveryLocation client={reader.client} session={reader.session} id={entry.id}/>:null}
     <OrderConversation client={reader.client} session={reader.session} orderId={entry.id}
      canSend={['pending','accepted','ready'].includes(entry.status)}/>
     <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{supportOrder:String(entry.id)}})}>التواصل مع دعم الطلب</Button>
     {entry.status==='completed'?<OrderStoreRatingPanel key={entry.id} client={reader.client} session={reader.session} id={entry.id}/>:null}
     {entry.status==='completed'?<InspectedRefundReadback key={entry.id} readFull={reader.client.customerInspectedWalletRefund} readPartial={reader.client.customerPartialInspectedWalletRefund} session={reader.session} order={entry}/>:null}
     {entry.status==='completed'?<AfterDeliveryPanel key={entry.id} order={entry} busy={busy} commit={commit}/>:null}
    </>}
  </Card>}/>;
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
 if(report)return <Card gap="xs">
  <Badge tone={report.acknowledgedAt?'success':'warning'}>{report.acknowledgedAt?'تم استلام البلاغ':'بانتظار استلام المتجر'}</Badge>
  <Body emphasis="strong">بلاغ الطلب: {reasonLabel[report.reason]}</Body>
  <Banner tone={report.acknowledgedAt?'success':'info'} role="status">
   {report.acknowledgedAt?'أكّد المتجر استلام البلاغ.':'البلاغ مسجّل وبانتظار استلام المتجر.'}
  </Banner>
  {order.returnedItems?.map(row=><Body key={row.itemId}>
   {order.items.find(line=>line.itemId===row.itemId)?.title}: استلم المتجر {row.quantity}{row.condition?` · نتيجة الفحص: ${conditionLabel[row.condition]}`:' · بانتظار الفحص'}
  </Body>)}
  <Body color="muted">لا يغيّر البلاغ مبلغ الطلب ولا يعني الموافقة على استرداد.</Body>
 </Card>;
 if(!open)return <Button disabled={busy} variant="secondary" onPress={()=>setOpen(true)}>الإبلاغ عن مشكلة في الطلب</Button>;
 return <Card gap="sm">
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
 </Card>;
}
