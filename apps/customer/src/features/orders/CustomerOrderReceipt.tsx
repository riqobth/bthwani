import {OrderDeliveryRating} from './OrderDeliveryRating';
import {OrderProductRatings} from './OrderProductRatings';
import {OrderSafetyGate} from '@bthwani/ui/order-safety';
import {OrderPreparationEstimate} from '@bthwani/ui/preparation-estimate';
import { router } from 'expo-router';
import { useCallback,useState } from 'react';
import { ServiceError, type Order,type AfterDeliveryReason,type ReturnCondition } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Stack } from '@bthwani/ui/components';
import { DeliveryBoard, partialBoardRead, type Client,type Commit } from '@bthwani/ui/delivery-board';
import { OrderStoreRatingPanel } from '../stores/StoreRating';
import {ReorderButton} from './ReorderReview';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import { CustomerOrderSummary } from './CustomerOrder';
import {CustomerItemRemoval} from './CustomerItemRemoval';
import {CustomerDeliveryReschedule} from './CustomerDeliveryReschedule';
import {ItemRemovalNotice,type ItemRemovalOutcome} from './ItemRemovalNotice';
import {CustomerCaptainTip} from '../finance/CustomerCaptainTip';
import {OrderConversation} from '@bthwani/ui/order-conversation';
import {CustomerArrivalNotice} from '@bthwani/ui/delivery-arrival';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';
import {DeliveryTrackingShare} from './DeliveryTrackingShare';
import {shareOrderReceipt} from './share-order-receipt';
import {printOrderReceipt} from './print-order-receipt';
import {GiftReceiptAction} from './GiftReceiptAction';
import {InspectedRefundReadback} from '@bthwani/ui/inspected-refund';
import {localSimulation} from '@bthwani/ui/local-simulation';
import {StorePageContent,storePageLabels} from '@bthwani/ui/store-page-content';
import {orderReceiptText} from './order-receipt-text';
import {ReceiptPaymentActions} from './ReceiptPaymentActions';

type Receipt = Order | 'missing' | 'unavailable';

export function openOrderReceipt(id:number,fromBasket=false,fromNotifications=false){
 router.replace({pathname:'/',params:{order:String(id),...(fromBasket?{fromBasket:'1'}:{}),...(fromNotifications?{fromNotifications:'1'}:{})}});
}

function OrdersLink({fromBasket=false,fromNotifications=false}:{fromBasket?:boolean;fromNotifications?:boolean}){
 if(fromNotifications)return <Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}>العودة إلى الإشعارات</Button>;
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
  <Button variant="secondary" disabled={busy} onPress={()=>void print()}>طباعة ملخص الطلب</Button>
  {error?<Banner tone="warning" role="alert">تعذّرت طباعة الملخص. أعد المحاولة.</Banner>:null}
 </Stack>;
 async function share(){
  if(busy)return;
  setBusy(true);setError(false);
  try{await shareOrderReceipt(order)}catch{setError(true)}finally{setBusy(false)}
 }
 async function print(){
  if(busy)return;
  setBusy(true);setError(false);
  try{await printOrderReceipt(order)}catch{setError(true)}finally{setBusy(false)}
 }
 return <Stack gap="xs">
  <Button variant="secondary" disabled={busy} onPress={()=>void share()}>تنزيل أو مشاركة ملخص الطلب</Button>
  <Button variant="secondary" disabled={busy} onPress={()=>void print()}>طباعة ملخص الطلب</Button>
  {error?<Banner tone="warning" role="alert">تعذّر تنزيل الملخص أو مشاركته أو طباعته. أعد المحاولة.</Banner>:null}
 </Stack>;
}

export function CustomerOrderReceipt({rawID,onLogout,fromBasket=false,fromNotifications=false,book}:{rawID:unknown;onLogout:()=>void;fromBasket?:boolean;fromNotifications?:boolean;book:CartDraftBook}){
 const [change,setChange]=useState(0);
 const [rescheduleDecision,setRescheduleDecision]=useState<boolean>();
 const recordRescheduleDecision=useCallback((_id:number,accepted:boolean)=>setRescheduleDecision(accepted),[]);
 const refreshOrder=useCallback(()=>setChange(n=>n+1),[]);
 const [itemRemovalNotice,setItemRemovalNotice]=useState<ItemRemovalOutcome>();
 const refreshItemRemoval=useCallback((outcome:ItemRemovalOutcome)=>{
  setItemRemovalNotice(outcome);setChange(n=>n+1);
 },[]);
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):Number.NaN;
 // biome-ignore lint/correctness/useExhaustiveDependencies: A confirmed decision restarts the board read.
 const load=useCallback(async(api:Client,session:Parameters<Client['customerOrderByID']>[0])=>{
  try{
   return [await api.customerOrderByID(session,id,true,true)??'missing'] satisfies Receipt[];
  }catch(error){
   const retryable=error instanceof ServiceError?[502,503,504].includes(error.status):error instanceof TypeError;
   if(retryable)return partialBoardRead<Receipt>(['unavailable'],error);
   throw error;
  }
 },[id,change]);

 if(!Number.isSafeInteger(id))return <Stack padding="lg" gap="md">
  <Banner tone="warning" role="alert">رابط الطلب غير صالح.</Banner>
  <OrdersLink fromBasket={fromBasket} fromNotifications={fromNotifications}/>
 </Stack>;

 return <DeliveryBoard<Receipt> enrollmentRole="customer" title="إيصال الطلب"
  subtitle="ملخص الطلب المسجّل وحالته الحالية."
  empty="هذا الطلب غير متاح لهذا الحساب." renderWorkspace={()=> <OrdersLink fromBasket={fromBasket} fromNotifications={fromNotifications}/>}
  load={load} onLogout={onLogout}
  render={([entry],_send,busy,commit,reader)=> <Card testID="customer-order-receipt" gap="md">
   {entry==='unavailable'?<Banner tone="warning" role="status">تعذّر تحميل الإيصال. حاول التحديث.</Banner>:
    !entry||entry==='missing'?<Banner tone="info" role="status">هذا الطلب غير متاح لهذا الحساب.</Banner>:
    <>
     {rescheduleDecision!==undefined?<Banner tone="info" role="status">{rescheduleDecision?'تم قبول الموعد البديل وتحديث الطلب.':'تم رفض الموعد البديل.'}</Banner>:null}
     {itemRemovalNotice?<ItemRemovalNotice outcome={itemRemovalNotice}/>:null}
     <CustomerOrderSummary order={entry} showPrices/>
     {reader.scope?<ReceiptPaymentActions key={`${reader.scope}:payment:${entry.id}`}
      client={reader.client} session={reader.session} scope={reader.scope} order={entry} busy={busy} onRefresh={refreshOrder}/>:null}
     <OrderSafetyGate client={reader.client} session={reader.session} id={entry.id} revision={entry.revision}
      enabled={['pending','accepted','ready'].includes(entry.status)}>
      <CustomerItemRemoval key={reader.scope+':'+entry.id} client={reader.client} session={reader.session} order={entry} busy={busy} onChanged={refreshItemRemoval} onRefresh={refreshOrder}/>
     </OrderSafetyGate>
     {['pending','accepted','ready'].includes(entry.status)?<CustomerDeliveryReschedule
      key={reader.scope+':reschedule:'+entry.id} client={reader.client} session={reader.session}
      order={entry} busy={busy} onChanged={refreshOrder} onRefresh={refreshOrder} onDecision={recordRescheduleDecision}/>:null}
     <OrderPreparationEstimate client={reader.client} session={reader.session} orderId={entry.id}/>
     {reader.scope&&entry.status==='completed'&&entry.deliveryStatus==='delivered'?
      <CustomerCaptainTip key={reader.scope+':delivery:'+entry.id} client={reader.client} session={reader.session} scope={reader.scope} kind="delivery" id={entry.id}/>:null}
     {entry.status==='ready'&&entry.deliveryStatus==='picked_up'?
      <CustomerArrivalNotice client={reader.client} session={reader.session} id={entry.id}/>:null}
     <ReceiptDownload order={entry}/>
     {entry.gift&&entry.giftReceiptAvailable?<GiftReceiptAction key={`${reader.scope}:gift:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
     <ReceiptPolicies order={entry}/>
     {entry.status==='completed'?<Stack gap="xs">
      <Body emphasis="strong">طلب مراجعة الضمان</Body>
      <Body color="muted">يراجع الدعم أهلية الصنف. إرسال الطلب لا يوافق على استبدال أو استرداد.</Body>
      {entry.items.map(item=><Button key={item.itemId} variant="secondary" onPress={()=>router.replace({
       pathname:'/',params:{supportOrder:String(entry.id),warrantyItem:String(item.itemId)}
      })}>{'طلب ضمان · '+item.title}</Button>)}
     </Stack>:null}
     {reader.scope?<ReorderButton order={entry} client={reader.client} scope={reader.scope} book={book} busy={busy}/>:null}
     {entry.status==='ready'&&['authorized','picked_up'].includes(entry.deliveryStatus??'')?
      <LiveDeliveryLocation client={reader.client} session={reader.session} id={entry.id}/>:null}
     {reader.scope&&entry.handoverMethod==='delivery'?
      <DeliveryTrackingShare key={reader.scope+':tracking:'+entry.id} client={reader.client} session={reader.session} id={entry.id} disabled={busy} canCreate={entry.status==='ready'&&['authorized','picked_up'].includes(entry.deliveryStatus??'')}/>:null}
     <OrderConversation client={reader.client} session={reader.session} orderId={entry.id}
      canSend={['pending','accepted','ready'].includes(entry.status)}/>
     <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{supportOrder:String(entry.id)}})}>التواصل مع دعم الطلب</Button>
     {entry.status==='completed'?<OrderProductRatings key={reader.scope+':products:'+entry.id} client={reader.client} session={reader.session} id={entry.id}/>:null}
     {reader.scope&&entry.status==='completed'&&entry.handoverMethod==='delivery'&&entry.deliveryStatus==='delivered'?
      <OrderDeliveryRating key={`${reader.scope}:delivery-rating:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
     {reader.scope&&entry.status==='completed'?<OrderStoreRatingPanel key={`${reader.scope}:store-rating:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
     {entry.status==='completed'?<InspectedRefundReadback readFull={reader.client.customerInspectedWalletRefund} readPartial={reader.client.customerPartialInspectedWalletRefund} session={reader.session} order={entry}/>:null}
     {entry.status==='completed'?<AfterDeliveryPanel order={entry} busy={busy} commit={commit}/>:null}
    </>}
  </Card>}/>;
}


function ReceiptPolicies({order}:{order:Order}){
 const [open,setOpen]=useState<string>();
 if(order.storePolicies===undefined)return <Body color="muted">لا تتوفر نسخة محفوظة من شروط المتجر لهذا الطلب القديم.</Body>;
 if(!order.storePolicies.length)return <Body color="muted">لم تكن هناك صفحات شروط منشورة عند تأكيد الطلب.</Body>;
 return <Stack gap="xs">
  <Body emphasis="strong">شروط المتجر عند تأكيد الطلب</Body>
  {order.storePolicies.map(page=><Stack key={page.kind} gap="xs">
   <Button variant="secondary" expanded={open===page.kind} onPress={()=>setOpen(open===page.kind?undefined:page.kind)}>{storePageLabels[page.kind]}</Button>
   {open===page.kind?<StorePageContent page={page}/>:null}
  </Stack>)}
 </Stack>;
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
