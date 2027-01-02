import Feather from '@expo/vector-icons/Feather';
import {OrderDeliveryRating} from './OrderDeliveryRating';
import {OrderProductRatings} from './OrderProductRatings';
import {OrderSafetyGate} from '@bthwani/ui/order-safety';
import {OrderPreparationEstimate} from '@bthwani/ui/preparation-estimate';
import { router } from 'expo-router';
import { useCallback,useState } from 'react';
import { Pressable } from 'react-native';
import { ServiceError, formatMoney, type Order,type AfterDeliveryReason,type ReturnCondition } from '@bthwani/api-client';
import { radii } from '@bthwani/design-system';
import { Badge, Banner, Body, Button, Card, ItemTitle, Row, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import { DeliveryBoard, partialBoardRead, type Client,type Commit } from '@bthwani/ui/delivery-board';
import { OrderStoreRatingPanel } from '../stores/StoreRating';
import {ReorderButton} from './ReorderReview';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import { CustomerOrderSummary, OrderDeliveryControls, OrderMilestones } from './CustomerOrder';
import {CustomerItemRemoval} from './CustomerItemRemoval';
import {CustomerDeliveryReschedule} from './CustomerDeliveryReschedule';
import {ItemRemovalNotice,type ItemRemovalOutcome} from './ItemRemovalNotice';
import {CustomerCaptainTip} from '../finance/CustomerCaptainTip';
import {OrderConversation} from '@bthwani/ui/order-conversation';
import {CustomerArrivalNotice} from '@bthwani/ui/delivery-arrival';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';
import {DeliveryTrackingShare} from './DeliveryTrackingShare';
import {shareOrderReceipt} from './share-order-receipt';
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

function OrdersLink({fromBasket=false,fromNotifications=false,flex}:{fromBasket?:boolean;fromNotifications?:boolean;flex?:number}){
 if(fromNotifications)return <Button flex={flex} variant="secondary" onPress={()=>router.replace({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}>العودة إلى الإشعارات</Button>;
 if(fromBasket)return <Button flex={flex} variant="secondary" onPress={()=>router.replace({pathname:'/',params:{cart:'1'}})}>العودة إلى السلال</Button>;
 return <Button flex={flex} variant="secondary" onPress={()=>router.replace({pathname:'/',params:{orders:'1'}})}>العودة إلى طلباتي</Button>;
}

function ReceiptDownload({order}:{order:Order}){
 const [error,setError]=useState(false);
 const [busy,setBusy]=useState(false);
 const [preview,setPreview]=useState(false);
 if(localSimulation)return <Stack gap="xs" alignItems="flex-start">
  <Button compact variant="ghost" onPress={()=>setPreview(v=>!v)}>{preview?'إخفاء ملخص الطلب':'عرض ملخص الطلب التجريبي'}</Button>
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

export function CustomerOrderReceipt({rawID,onLogout,fromBasket=false,fromNotifications=false,book}:{rawID:unknown;onLogout:()=>void;fromBasket?:boolean;fromNotifications?:boolean;book:CartDraftBook}){
 const theme=useDesignTheme();
 const [change,setChange]=useState(0);
 const [showReceiptDetails,setShowReceiptDetails]=useState(false);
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

 return <DeliveryBoard<Receipt> enrollmentRole="customer" title="الطلب في الطريق إليك"
  subtitle="تابع حالة طلبك وتواصل مع الكابتن أو المتجر."
  empty="هذا الطلب غير متاح لهذا الحساب." showRefresh={false}
  headerAction={<Pressable accessibilityRole="button" accessibilityLabel="الإشعارات"
   onPress={()=>router.replace({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}
   style={{width:38,height:38,borderRadius:radii.pill,backgroundColor:theme.tint,
    borderWidth:1,borderColor:theme.border,alignItems:'center',justifyContent:'center'}}>
   <Feather name="bell" size={18} color={theme.accent} accessible={false}/>
  </Pressable>}
  workspaceFooter={<Stack background="surface" borderTopWidth={1} borderColor="border" padding="sm">
   <Row gap="sm" alignItems="center">
    <OrdersLink flex={1} fromBasket={fromBasket} fromNotifications={fromNotifications}/>
    <Button flex={1} variant="primary" onPress={()=>router.replace({pathname:'/',params:{supportOrder:String(id)}})}>التواصل مع الدعم</Button>
   </Row>
  </Stack>}
  load={load} onLogout={onLogout}
  render={([entry],send,busy,commit,reader)=> <Stack testID="customer-order-receipt" gap="md">
   {entry==='unavailable'?<Card><Banner tone="warning" role="status">تعذّر تحميل الإيصال. حاول التحديث.</Banner></Card>:
    !entry||entry==='missing'?<Card><Banner tone="info" role="status">هذا الطلب غير متاح لهذا الحساب.</Banner></Card>:
    <>
     {rescheduleDecision!==undefined?<Banner tone="info" role="status">{rescheduleDecision?'تم قبول الموعد البديل وتحديث الطلب.':'تم رفض الموعد البديل.'}</Banner>:null}
     {itemRemovalNotice?<ItemRemovalNotice outcome={itemRemovalNotice}/>:null}
     <Card elevated padding="lg" gap="md">
      <OrderMilestones order={entry}/>
      <OrderPreparationEstimate client={reader.client} session={reader.session} orderId={entry.id}/>
      <OrderSafetyGate client={reader.client} session={reader.session} id={entry.id} revision={entry.revision}
       enabled={['pending','accepted','ready'].includes(entry.status)}>
       <OrderDeliveryControls order={entry} send={send} busy={busy}/>
      </OrderSafetyGate>
      {reader.scope?<ReceiptPaymentActions key={`${reader.scope}:payment:${entry.id}`}
       client={reader.client} session={reader.session} scope={reader.scope} order={entry} busy={busy} onRefresh={refreshOrder}/>:null}
     </Card>
     {entry.status==='ready'&&['authorized','picked_up'].includes(entry.deliveryStatus??'')?
      <Card padding="lg" gap="sm">
       <ItemTitle>التتبع المباشر</ItemTitle>
       {entry.deliveryStatus==='picked_up'?<CustomerArrivalNotice client={reader.client} session={reader.session} id={entry.id}/>:null}
       <LiveDeliveryLocation client={reader.client} session={reader.session} id={entry.id}/>
       {reader.scope&&entry.handoverMethod==='delivery'?
        <DeliveryTrackingShare key={`${reader.scope}:tracking:${entry.id}`} client={reader.client} session={reader.session} id={entry.id} disabled={busy} canCreate/>:null}
      </Card>:null}
     <Card padding="md" gap="sm">
      <OrderConversation client={reader.client} session={reader.session} orderId={entry.id}
       canSend={['pending','accepted','ready'].includes(entry.status)}/>
     </Card>
     <Card padding="md" gap="sm">
      <Row alignItems="center" justifyContent="space-between" gap="sm">
       <Button compact variant="ghost" expanded={showReceiptDetails} onPress={()=>setShowReceiptDetails(v=>!v)}>
        {showReceiptDetails?'إخفاء تفاصيل الإيصال':'تفاصيل الإيصال'}
       </Button>
       <Body emphasis="strong">{`\u2066${formatMoney(entry.totalMinor,entry.currency).replace(' ','\u00A0')}\u2069`}</Body>
      </Row>
      {showReceiptDetails?<>
       <CustomerOrderSummary order={entry} showPrices/>
       {entry.onTheWayRequest?<Stack gap="xs" background="tint" radius="control" padding="sm">
        <Body size="caption" emphasis="strong">طلب على طريقي</Body>
        <Body size="caption">{entry.onTheWayRequest}</Body>
       </Stack>:null}
       <OrderSafetyGate client={reader.client} session={reader.session} id={entry.id} revision={entry.revision}
        enabled={['pending','accepted','ready'].includes(entry.status)}>
        <CustomerItemRemoval key={`${reader.scope}:${entry.id}`} client={reader.client} session={reader.session} order={entry} busy={busy} onChanged={refreshItemRemoval} onRefresh={refreshOrder}/>
       </OrderSafetyGate>
       {['pending','accepted','ready'].includes(entry.status)?<CustomerDeliveryReschedule
        key={`${reader.scope}:reschedule:${entry.id}`} client={reader.client} session={reader.session}
        order={entry} busy={busy} onChanged={refreshOrder} onRefresh={refreshOrder} onDecision={recordRescheduleDecision}/>:null}
       <ReceiptDownload order={entry}/>
       {entry.gift&&entry.giftReceiptAvailable?<GiftReceiptAction key={`${reader.scope}:gift:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
       <ReceiptPolicies order={entry}/>
      </>:null}
     </Card>
     {entry.status==='completed'?<Card padding="lg" gap="md">
      <ItemTitle>بعد التسليم</ItemTitle>
      {reader.scope&&entry.deliveryStatus==='delivered'?
       <CustomerCaptainTip key={`${reader.scope}:delivery:${entry.id}`} client={reader.client} session={reader.session} scope={reader.scope} kind="delivery" id={entry.id}/>:null}
      <Stack gap="xs">
       <Body emphasis="strong">طلب مراجعة الضمان</Body>
       <Body size="caption" color="muted">يراجع الدعم أهلية الصنف. إرسال الطلب لا يوافق على استبدال أو استرداد.</Body>
       {entry.items.map(item=><Button key={item.itemId} variant="secondary" onPress={()=>router.replace({
        pathname:'/',params:{supportOrder:String(entry.id),warrantyItem:String(item.itemId)}
       })}>{`طلب ضمان · ${item.title}`}</Button>)}
      </Stack>
      {reader.scope?<ReorderButton order={entry} client={reader.client} scope={reader.scope} book={book} busy={busy}/>:null}
      <OrderProductRatings key={`${reader.scope}:products:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>
      {reader.scope&&entry.handoverMethod==='delivery'&&entry.deliveryStatus==='delivered'?
       <OrderDeliveryRating key={`${reader.scope}:delivery-rating:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
      {reader.scope?<OrderStoreRatingPanel key={`${reader.scope}:store-rating:${entry.id}`} client={reader.client} session={reader.session} id={entry.id}/>:null}
      <InspectedRefundReadback readFull={reader.client.customerInspectedWalletRefund} readPartial={reader.client.customerPartialInspectedWalletRefund} session={reader.session} order={entry}/>
      <AfterDeliveryPanel order={entry} busy={busy} commit={commit}/>
     </Card>:null}
    </>}
  </Stack>}/>;
}


function ReceiptPolicies({order}:{order:Order}){
 const [open,setOpen]=useState<string>();
 if(order.storePolicies===undefined)return <Body color="muted">لا تتوفر نسخة محفوظة من شروط المتجر لهذا الطلب القديم.</Body>;
 if(!order.storePolicies.length)return <Body size="caption" color="muted">لا توجد شروط إضافية منشورة لهذا الطلب.</Body>;
 return <Stack gap="xs">
  <Body emphasis="strong">شروط المتجر عند تأكيد الطلب</Body>
  {order.storePolicies.map(page=><Stack key={page.kind} gap="xs">
   <Button variant="secondary" expanded={open===page.kind} onPress={()=>setOpen(open===page.kind?undefined:page.kind)}>{storePageLabels[page.kind]??page.kind}</Button>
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
  <Body emphasis="strong">بلاغ الطلب: {reasonLabel[report.reason]??report.reason}</Body>
  <Banner tone={report.acknowledgedAt?'success':'info'} role="status">
   {report.acknowledgedAt?'أكّد المتجر استلام البلاغ.':'البلاغ مسجّل وبانتظار استلام المتجر.'}
  </Banner>
  {order.returnedItems?.map(row=><Body key={row.itemId}>
   {order.items.find(line=>line.itemId===row.itemId)?.title}: استلم المتجر {row.quantity}{row.condition?` · نتيجة الفحص: ${conditionLabel[row.condition]??row.condition}`:' · بانتظار الفحص'}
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
