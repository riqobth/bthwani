import {orderPackLabel} from '@bthwani/ui/shared/order-measurement';
import { useState } from 'react';
import type {ProductClient,Session,OrderCancellationPreview} from '@bthwani/api-client';
import {CancellationReview} from './CancellationReview';
import {CustomerItemRemoval} from './CustomerItemRemoval';
import {CustomerDeliveryReschedule} from './CustomerDeliveryReschedule';
import type {ItemRemovalOutcome} from './ItemRemovalNotice';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import {OrderSafetyGate} from '@bthwani/ui/order-safety';
import {OrderPreparationEstimate} from '@bthwani/ui/preparation-estimate';
import { Badge, Button, Card, ItemTitle, Field, Body, Row, Stack } from '@bthwani/ui/components';
import { formatMoney,parseHandoffProofInput, type Order } from '@bthwani/api-client';
import type { Send } from '@bthwani/ui/delivery-board';
import {DeliveryCodeScanner,deliveryScannerAvailable} from './DeliveryCodeScanner';
import {splitPaymentLabel,orderStatusLabel as status,orderPaymentLabel as payment} from './order-receipt-text';
import {canWithdrawPlatformDelivery,customerOrderGuidance,customerOrderMilestones} from './order-guidance';
import {canRequestPickupReplacement} from './pickup-journey';
import {canCancelOrder,type OrderActionKind} from './order-action';

const statusTone={pending:'warning',accepted:'accent',ready:'accent',completed:'success',rejected:'danger',cancelled:'neutral'} as const;
const progress={withdrawn:'تم سحب عرض التوصيل.',expired:'انتهت مهلة عرض التوصيل دون قبول.',offered:'بانتظار كابتن',assigned:'قَبِل الكابتن المهمة',authorized:'بانتظار الاستلام من المتجر',picked_up:'مع الكابتن',delivered:'تم التسليم',returned:'أُعيد الطلب إلى المتجر للمراجعة'};
const progressTone={withdrawn:'neutral',expired:'warning',offered:'warning',assigned:'accent',authorized:'accent',picked_up:'accent',delivered:'success',returned:'warning'} as const;

function OrderMilestones({order}:{order:Order}){
 const milestones=customerOrderMilestones(order);
 if(!milestones.length)return null;
 return <Stack gap="sm" padding="md" background="tint" radius="card">
  <ItemTitle>مسار الطلب</ItemTitle>
  {milestones.map(step=><Row key={step.label} alignItems="center" justifyContent="space-between" gap="sm">
   <Body color={step.state==='current'?'accent':step.state==='done'?'success':'muted'} emphasis={step.state==='current'?'strong':undefined}>
    {step.label}
   </Body>
   <Body size="caption" color={step.state==='current'?'accent':step.state==='done'?'success':'muted'}>
    {step.state==='current'?'الآن':step.state==='done'?'مكتمل':'لاحقًا'}
   </Body>
  </Row>)}
 </Stack>;
}

export function CustomerOrderSummary({order,showPrices=false,compact=false}:{order:Order;showPrices?:boolean;compact?:boolean}){
 const {id,deliveryStatus:stage}=order;
 return <>
  <ItemTitle>طلب رقم {id}</ItemTitle>
  <Row flexWrap="wrap" gap="xs">
   <Badge tone={stage?progressTone[stage]:statusTone[order.status]}>{stage?progress[stage]:status[order.status]}</Badge>
  </Row>
  {!compact&&order.handoverMethod==='delivery'&&order.deliveryDestination?<Body>توصيل إلى: {order.deliveryDestination.cityName} — {order.deliveryDestination.serviceAreaName} · {order.deliveryDestination.recipientName} · {order.deliveryDestination.address}</Body>:
   !compact&&order.handoverMethod==='pickup'?<Body>{order.pickupLocation?
     `الاستلام من: ${order.pickupLocation.name} · ${order.pickupLocation.cityName} — ${order.pickupLocation.serviceAreaName} · ${order.pickupLocation.address}`:
     'طريقة التسليم: الاستلام من المتجر'}</Body>:null}
  {!compact?<AssignedVehicleLabel vehicle={order.assignedVehicle}/>:null}
  {!compact&&order.deliverySource?<Body>جهة التوصيل: {order.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'}</Body>:null}
  {compact?<Body color="muted">{order.items.length} أصناف · {order.handoverMethod==='pickup'?'استلام من المتجر':order.handoverMethod==='delivery'?'توصيل':'طريقة التسليم غير محددة'}</Body>:order.items.map(item=><Stack key={item.itemId} gap="xs"><Body>{item.title} · {item.measuredQuantity?`${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit}`:`${item.quantity} × ${item.unit}`}{item.packMeasurement?` · ${orderPackLabel(item.packMeasurement,item.quantity)}`:''}
   {showPrices?item.measuredQuantity?` · ${formatMoney(item.lineTotalMinor,order.currency)}`:` · \u2066${formatMoney(item.unitPriceMinor,order.currency)}\u2069 للوحدة · \u2066${formatMoney(item.lineTotalMinor,order.currency)}\u2069`:''}</Body>
   {item.preparationNote?<Body color="muted">ملاحظة تحضير الصنف · {item.preparationNote}</Body>:null}</Stack>)}
  {!compact&&order.appliedCoupon?<Body color="success">{`كوبون مطبّق (${order.appliedCoupon.code}): خصم \u2066${formatMoney(order.appliedCoupon.discountMinor,order.currency)}\u2069 من \u2066${formatMoney(order.appliedCoupon.subtotalMinor,order.currency)}\u2069`}</Body>:null}
  <Body>المتجر رقم {order.storeId} · الإجمالي {`\u2066${formatMoney(order.totalMinor,order.currency)}\u2069`}</Body>
  {!compact&&order.paymentSplit?<>
   <Body>حصة المحفظة · {formatMoney(order.paymentSplit.walletMinor,order.currency)}</Body>
   <Body>حصة النقد · {formatMoney(order.paymentSplit.cashMinor,order.currency)}</Body>
   <Body>{splitPaymentLabel[order.paymentSplit.state]}</Body>
  </>:!compact&&order.paymentStatus?<Body>{payment[order.paymentStatus]}</Body>:null}
 </>;
}

export function CustomerOrder({client,session,order,send,busy,actionPending,onAction,onChanged,onRefresh,onRescheduleDecision}:{
 client:ProductClient;session:Session;
 order:Order;send:Send;busy:boolean;actionPending:boolean;onChanged?:(outcome:ItemRemovalOutcome)=>void;onRefresh?:()=>void;onRescheduleDecision?:(orderId:number,accepted:boolean)=>void;onAction:(order:Order,kind:OrderActionKind,preview?:OrderCancellationPreview)=>void
}){
 const [details,setDetails]=useState(false);
 const [confirm,setConfirm]=useState<'pay'|'cancel'|'pickup'>();
 const [code,setCode]=useState('');
 const [scanning,setScanning]=useState(false);
 const {id,revision,deliveryStatus:stage}=order;
 const provedCode=parseHandoffProofInput(code);
 const canCancel=canCancelOrder(order);
 const canRequestDelivery=order.handoverMethod==='delivery'&&order.deliverySource==='bthwani';
 const storeManagedDelivery=order.handoverMethod==='delivery'&&order.deliverySource==='store';
 const guidance=customerOrderGuidance(order);
 return <Card padding="lg" gap="md">
  <CustomerOrderSummary order={order} compact={!details}/>
  {details?<OrderMilestones order={order}/>:null}
  {details?<OrderPreparationEstimate client={client} session={session} orderId={id}/>:null}
  <Button compact variant="ghost" expanded={details} onPress={()=>setDetails(value=>!value)}>
   {details?'إخفاء تفاصيل الطلب':'عرض تفاصيل الطلب'}
  </Button>
  {guidance?<Body color="muted">{guidance}</Body>:null}
  {!confirm&&canRequestPickupReplacement(order)?<Button variant="secondary" disabled={busy||actionPending} onPress={()=>setConfirm('pickup')}>تغيير التوصيل إلى استلام</Button>:null}
  {!confirm&&canCancel?<Button disabled={busy||actionPending} onPress={()=>setConfirm('cancel')}>إلغاء الطلب</Button>:null}
  {confirm==='pickup'&&!actionPending?<Body color="muted">يتطلب الاستلام طلبًا جديدًا. راجع أثر إلغاء الطلب الحالي أولًا، ثم اختر الأصناف والاستلام في الطلب الجديد. لن تُنقل المدفوعات أو الأصناف تلقائيًا.</Body>:null}
  {(confirm==='cancel'||confirm==='pickup')&&!actionPending?<CancellationReview client={client} session={session} order={order} busy={busy}
   onBack={()=>setConfirm(undefined)} onConfirm={preview=>{setConfirm(undefined);onAction(order,'cancel',preview)}}/>:null}
  {canWithdrawPlatformDelivery(order)?<Button disabled={busy} onPress={()=>send(id,{action:'withdraw',revision})}>سحب طلب التوصيل</Button>:null}
  <OrderSafetyGate client={client} session={session} id={id} revision={revision} enabled={['pending','accepted','ready'].includes(order.status)}>
  {!confirm?<CustomerItemRemoval key={client.context(session)+':'+order.id} client={client} session={session} order={order} busy={busy||actionPending} onChanged={onChanged} onRefresh={onRefresh}/>:null}
  {!confirm?<CustomerDeliveryReschedule key={'reschedule:'+client.context(session)+':'+order.id} client={client} session={session} order={order} busy={busy||actionPending} onChanged={onRefresh} onRefresh={onRefresh} onDecision={onRescheduleDecision}/>:null}
  {!confirm&&order.paymentStatus==='unpaid'&&(!order.paymentSplit||order.paymentSplit.state==='unpaid')&&order.totalMinor>0&&['pending','accepted','ready'].includes(order.status)?
   <Button disabled={busy||actionPending} onPress={()=>setConfirm('pay')}>الدفع بالمحفظة</Button>:null}
  {confirm==='pay'&&!actionPending?<Stack gap="sm">
   <Button disabled={busy} variant="primary" onPress={()=>{
    setConfirm(undefined);onAction(order,'pay');
   }}>{`تأكيد حجز ${formatMoney(order.paymentSplit?.walletMinor??order.totalMinor,order.currency)}`}</Button>
   <Button disabled={busy} onPress={()=>setConfirm(undefined)}>تراجع</Button>
  </Stack>:null}
  {order.status==='ready'&&!stage&&(order.paymentStatus==='held'||order.paymentStatus==='cash_due')&&order.handoverMethod!=='pickup'?(storeManagedDelivery?<Body color="muted">يتولى المتجر توصيل الطلب. تابع حالته هنا أو تواصل مع دعم الطلب.</Body>:canRequestDelivery?<Button disabled={busy} onPress={()=>send(id,{action:'request',revision})}>{order.paymentSplit?'طلب التوصيل وتحصيل حصة النقد':order.paymentStatus==='cash_due'?'طلب التوصيل للدفع نقدًا':'طلب توصيل بعد الدفع'}</Button>:<Body color="warning">لا يوجد عنوان توصيل محفوظ لهذا الطلب. يمكنك مراجعة إمكانية الإلغاء أو التنسيق للاستلام من المتجر.</Body>):null}
  {stage==='expired'?(storeManagedDelivery?<Body color="muted">يتولى المتجر توصيل الطلب. تابع حالته هنا أو تواصل مع دعم الطلب.</Body>:canRequestDelivery?<Button disabled={busy} variant="primary" onPress={()=>send(id,{action:'request',revision})}>إعادة طلب التوصيل</Button>:<Body color="warning">لا يوجد عنوان توصيل محفوظ لهذا الطلب. يمكنك مراجعة إمكانية الإلغاء أو التنسيق للاستلام من المتجر.</Body>):null}
  {stage==='picked_up'?<>
   <Body>بعد استلام طلبك، أدخل الرمز المعروض لدى الكابتن لتأكيد التسليم.</Body>
   <Field aria-label="رمز التسليم" placeholder="رمز التسليم" align="center" autoCapitalize="none"
    autoCorrect={false} maxLength={8} value={code} disabled={busy} onChangeText={setCode}/>
   {deliveryScannerAvailable?(scanning?<DeliveryCodeScanner orderId={id}
    onCode={value=>{setCode(value);setScanning(false)}} onClose={()=>setScanning(false)}/>:<Button
     variant="secondary" disabled={busy} onPress={()=>setScanning(true)}>مسح رمز التسليم بالكاميرا</Button>):null}
   <Button disabled={busy||provedCode===null} variant="primary"
    onPress={()=>{if(provedCode!==null){send(id,{action:'receive',revision,handoffCode:provedCode});setCode('')}}}>تأكيد استلام الطلب</Button>
  </>:null}
  </OrderSafetyGate>
 </Card>;
}
