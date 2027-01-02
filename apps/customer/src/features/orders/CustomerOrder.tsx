import Feather from '@expo/vector-icons/Feather';
import {orderPackLabel} from '@bthwani/ui/shared/order-measurement';
import { useState } from 'react';
import { View } from 'react-native';
import {radii} from '@bthwani/design-system';
import {useDesignTheme} from '@bthwani/ui/theme';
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
import {canCancelOrder,canPayOrder,type OrderActionKind} from './order-action';
import {OrderWalletReview} from './OrderWalletReview';

const statusTone={pending:'warning',accepted:'accent',ready:'accent',completed:'success',rejected:'danger',cancelled:'neutral'} as const;
const paymentTone:Record<NonNullable<Order['paymentStatus']>,'neutral'|'accent'|'success'|'warning'|'danger'>={
 not_required:'success',unpaid:'warning',cash_due:'warning',held:'accent',
 released:'neutral',settled:'success',cash_collected:'success',cash_handed_over:'success',
};
const progress={withdrawn:'تم سحب عرض التوصيل.',expired:'انتهت مهلة عرض التوصيل دون قبول.',offered:'بانتظار كابتن',assigned:'قَبِل الكابتن المهمة',authorized:'بانتظار الاستلام من المتجر',picked_up:'مع الكابتن',delivered:'تم التسليم',returned:'أُعيد الطلب إلى المتجر للمراجعة'};
const progressTone={withdrawn:'neutral',expired:'warning',offered:'warning',assigned:'accent',authorized:'accent',picked_up:'accent',delivered:'success',returned:'warning'} as const;

function displayMoney(minor:number|bigint,currency:string){
 return `\u2066${formatMoney(minor,currency).replace(' ','\u00A0')}\u2069`;
}

export function OrderMilestones({order}:{order:Order}){
 const theme=useDesignTheme();
 const milestones=customerOrderMilestones(order);
 if(!milestones.length)return null;
 const iconName=order.status==='completed'?'check-circle':order.status==='cancelled'||order.status==='rejected'?'x-circle':order.deliveryStatus==='picked_up'?'truck':order.status==='ready'?'package':'clock';
 const heroBg=order.status==='completed'?theme.successSurface:order.status==='cancelled'||order.status==='rejected'?theme.dangerSurface:theme.tint;
 const heroColor=order.status==='completed'?theme.success:order.status==='cancelled'||order.status==='rejected'?theme.danger:theme.accent;
 const activeIndex=milestones.findIndex(step=>step.state==='current');
 return <Stack gap="md">
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Row alignItems="center" gap="sm" flex={1}>
    <View style={{width:40,height:40,borderRadius:radii.pill,backgroundColor:heroBg,alignItems:'center',justifyContent:'center'}}>
     <Feather name={iconName} size={20} color={heroColor} accessible={false}/>
    </View>
    <Stack gap="xs" flex={1}>
     <ItemTitle>{order.deliveryStatus?(progress[order.deliveryStatus]??order.deliveryStatus):(status[order.status]??order.status)}</ItemTitle>
     <Body size="caption" color="muted">{`طلب رقم ${order.id} · المتجر #${order.storeId}`}</Body>
    </Stack>
   </Row>
   {!order.paymentSplit&&order.paymentStatus?<Badge tone={paymentTone[order.paymentStatus]??'neutral'}>{order.paymentStatus==='held'?'مدفوع':order.paymentStatus==='unpaid'?'غير مدفوع':(payment[order.paymentStatus]??order.paymentStatus)}</Badge>:null}
  </Row>
  <Stack gap="xs">
   <View style={{flexDirection:'row',alignItems:'center'}}>
    {milestones.map((step,index)=>{
     const done=step.state==='done';
     const current=step.state==='current';
     const last=index===milestones.length-1;
     const dotBg=done?theme.success:current?theme.accent:theme.surface;
     const dotBorder=done?theme.success:current?theme.accent:theme.controlBorder;
     return <View key={step.label} style={{flex:last?undefined:1,flexDirection:'row',alignItems:'center'}}>
      <View accessibilityLabel={`${step.label} — ${current?'الآن':done?'مكتمل':'لاحقًا'}`}
       style={{width:20,height:20,borderRadius:radii.pill,backgroundColor:dotBg,borderWidth:2,borderColor:dotBorder,alignItems:'center',justifyContent:'center'}}>
       {done?<Feather name="check" size={11} color={theme.onAction} accessible={false}/>:
        current?<View style={{width:6,height:6,borderRadius:radii.pill,backgroundColor:theme.onAction}}/>:null}
      </View>
      {!last?<View style={{flex:1,height:2,backgroundColor:done||(activeIndex>index)?theme.success:theme.border}}/>:null}
     </View>;
    })}
   </View>
   <Row alignItems="center" justifyContent="space-between" gap="xs">
    <Body size="caption" color="accent" emphasis="strong">{milestones[Math.max(activeIndex,0)]?.label}</Body>
    <Body size="caption" color="muted">{activeIndex>=0?`الخطوة ${activeIndex+1} من ${milestones.length}`:`${milestones.length} مراحل`}</Body>
   </Row>
  </Stack>
 </Stack>;
}

export function CustomerOrderSummary({order,showPrices=false,compact=false}:{order:Order;showPrices?:boolean;compact?:boolean}){
 const {id,deliveryStatus:stage}=order;
 return <>
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
   <ItemTitle>طلب رقم {id}</ItemTitle>
   <Body size="caption" color="muted">المتجر #{order.storeId}</Body>
  </Row>
  <Row flexWrap="wrap" gap="xs">
   <Badge tone={stage?(progressTone[stage]??'neutral'):(statusTone[order.status]??'neutral')}>{stage?(progress[stage]??stage):(status[order.status]??order.status)}</Badge>
   {!compact&&!order.paymentSplit&&order.paymentStatus?<Badge tone={paymentTone[order.paymentStatus]??'neutral'}>{payment[order.paymentStatus]??order.paymentStatus}</Badge>:null}
  </Row>
  {!compact&&order.handoverMethod==='delivery'&&order.deliveryDestination?<Body size="caption" color="muted">توصيل إلى: {order.deliveryDestination.cityName} — {order.deliveryDestination.serviceAreaName} · {order.deliveryDestination.recipientName} · {order.deliveryDestination.address}</Body>:
   !compact&&order.handoverMethod==='pickup'?<Body size="caption" color="muted">{order.pickupLocation?
     `الاستلام من: ${order.pickupLocation.name} · ${order.pickupLocation.cityName} — ${order.pickupLocation.serviceAreaName} · ${order.pickupLocation.address}`:
     'طريقة التسليم: الاستلام من المتجر'}</Body>:null}
  {!compact?<AssignedVehicleLabel vehicle={order.assignedVehicle}/>:null}
  {!compact&&order.deliverySource?<Body size="caption" color="muted">جهة التوصيل: {order.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'}</Body>:null}
  {compact?<Body color="muted">{order.items.length} أصناف · {order.handoverMethod==='pickup'?'استلام من المتجر':order.handoverMethod==='delivery'?'توصيل':'طريقة التسليم غير محددة'}</Body>:
   <Stack gap="xs" borderTopWidth={1} borderColor="border" padding="xs">
    {order.items.map(item=><Stack key={item.itemId} gap="xs">
     <Row alignItems="flex-start" justifyContent="space-between" gap="sm">
      <Stack flex={1} gap="xs">
       <Body emphasis="strong">{item.title}</Body>
       <Body size="caption" color="muted">
        {item.measuredQuantity?`${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit}`:`${item.quantity} × ${item.unit}`}
        {item.packMeasurement?` · ${orderPackLabel(item.packMeasurement,item.quantity)}`:''}
        {showPrices&&!item.measuredQuantity?` · ${displayMoney(item.unitPriceMinor,order.currency)} للوحدة`:''}
       </Body>
      </Stack>
      {showPrices?<Body emphasis="strong">{displayMoney(item.lineTotalMinor,order.currency)}</Body>:null}
     </Row>
     {item.preparationNote?<Body size="caption" color="muted">ملاحظة تحضير · {item.preparationNote}</Body>:null}
    </Stack>)}
   </Stack>}
  {!compact&&order.appliedCoupon?<Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap"
   background="successSurface" radius="control" padding="xs">
   <Body size="caption" color="success" emphasis="strong">{`كوبون مطبّق (${order.appliedCoupon.code})`}</Body>
   <Body size="caption" color="success" emphasis="strong">{`− ${displayMoney(order.appliedCoupon.discountMinor,order.currency)}`}</Body>
  </Row>:null}
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap" borderTopWidth={1} borderColor="border" padding="xs">
   <Body emphasis="strong">الإجمالي</Body>
   <ItemTitle>{displayMoney(order.totalMinor,order.currency)}</ItemTitle>
  </Row>
  {!compact&&order.paymentSplit?<Stack gap="xs" background="tint" radius="control" padding="xs">
   <Row justifyContent="space-between" gap="sm"><Body size="caption" color="muted">حصة المحفظة</Body><Body size="caption" emphasis="strong">{displayMoney(order.paymentSplit.walletMinor,order.currency)}</Body></Row>
   <Row justifyContent="space-between" gap="sm"><Body size="caption" color="muted">حصة النقد</Body><Body size="caption" emphasis="strong">{displayMoney(order.paymentSplit.cashMinor,order.currency)}</Body></Row>
   <Body size="caption" color="muted">{splitPaymentLabel[order.paymentSplit.state]??order.paymentSplit.state}</Body>
  </Stack>:null}
 </>;
}

export function OrderDeliveryControls({order,send,busy}:{
 order:Order;send:Send;busy:boolean;
}){
 const [code,setCode]=useState('');
 const [scanning,setScanning]=useState(false);
 const {id,revision,deliveryStatus:stage}=order;
 const provedCode=parseHandoffProofInput(code);
 const canRequestDelivery=order.handoverMethod==='delivery'&&order.deliverySource==='bthwani';
 const storeManagedDelivery=order.handoverMethod==='delivery'&&order.deliverySource==='store';
 return <>
  {canWithdrawPlatformDelivery(order)?<Button disabled={busy} variant="secondary" onPress={()=>send(id,{action:'withdraw',revision})}>سحب طلب التوصيل</Button>:null}
  {order.status==='ready'&&!stage&&(order.paymentStatus==='held'||order.paymentStatus==='cash_due')&&order.handoverMethod!=='pickup'?(storeManagedDelivery?<Body color="muted">يتولى المتجر توصيل الطلب. تابع حالته هنا أو تواصل مع دعم الطلب.</Body>:canRequestDelivery?<Button disabled={busy} variant="primary" onPress={()=>send(id,{action:'request',revision})}>{order.paymentSplit?'طلب التوصيل وتحصيل حصة النقد':order.paymentStatus==='cash_due'?'طلب التوصيل للدفع نقدًا':'طلب توصيل بعد الدفع'}</Button>:<Body color="warning">لا يوجد عنوان توصيل محفوظ لهذا الطلب. يمكنك مراجعة إمكانية الإلغاء أو التنسيق للاستلام من المتجر.</Body>):null}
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
 </>;
}

export function CustomerOrder({client,session,order,send,busy,actionPending,onAction,onChanged,onRefresh,onRescheduleDecision}:{
 client:ProductClient;session:Session;
 order:Order;send:Send;busy:boolean;actionPending:boolean;onChanged?:(outcome:ItemRemovalOutcome)=>void;onRefresh?:()=>void;onRescheduleDecision?:(orderId:number,accepted:boolean)=>void;onAction:(order:Order,kind:OrderActionKind,preview?:OrderCancellationPreview)=>void
}){
 const [details,setDetails]=useState(false);
 const [confirm,setConfirm]=useState<'pay'|'cancel'|'pickup'>();
 const {id,revision}=order;
 const canCancel=canCancelOrder(order);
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
  <OrderSafetyGate client={client} session={session} id={id} revision={revision} enabled={['pending','accepted','ready'].includes(order.status)}>
  {!confirm?<CustomerItemRemoval key={`${client.context(session)}:${order.id}`} client={client} session={session} order={order} busy={busy||actionPending} onChanged={onChanged} onRefresh={onRefresh}/>:null}
  {!confirm?<CustomerDeliveryReschedule key={`reschedule:${client.context(session)}:${order.id}`} client={client} session={session} order={order} busy={busy||actionPending} onChanged={onRefresh} onRefresh={onRefresh} onDecision={onRescheduleDecision}/>:null}
  {!confirm&&canPayOrder(order)?
   <Button disabled={busy||actionPending} onPress={()=>setConfirm('pay')}>الدفع بالمحفظة</Button>:null}
  {confirm==='pay'&&!actionPending?<OrderWalletReview key={`${client.context(session)}:${order.id}:${order.revision}`}
   client={client} session={session} order={order} busy={busy} onBack={()=>setConfirm(undefined)}
   onConfirm={()=>{setConfirm(undefined);onAction(order,'pay')}}/>:null}
  <OrderDeliveryControls order={order} send={send} busy={busy}/>
  </OrderSafetyGate>
 </Card>;
}
