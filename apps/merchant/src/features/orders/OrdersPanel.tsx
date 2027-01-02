import {OrderSafetyGate} from '@bthwani/ui/order-safety';
import {OrderPreparationEstimate} from '@bthwani/ui/preparation-estimate';
import {CancellationReview} from './CancellationReview';
import {StoreOrderItemRemoval} from './StoreOrderItemRemoval';
import {StoreOrderDeliveryReschedule} from './StoreOrderDeliveryReschedule';
import {orderPackLabel} from '@bthwani/ui/shared/order-measurement';
import {ReturnInspectionPanel} from './ReturnInspectionPanel';
import {StoreCustodyReturn} from './StoreCustodyReturn';
import {InspectedRefundReadback} from '@bthwani/ui/inspected-refund';
import type {CaptainDispatchIntent} from './dispatch-recovery';
import {BthwaniCaptainPicker} from './BthwaniCaptainPicker';
import {OrderExportPanel} from './OrderExportPanel';
import {DraftOrdersPanel} from './DraftOrdersPanel';
import {ExternalDeliveryPanel} from './ExternalDeliveryPanel';
import {OrderStockReview} from './OrderStockReview';
import {merchantOrderGuidance} from './order-priority';
import {StoreOrderAttentionPanel} from './StoreOrderAttentionPanel';
import { useState } from 'react';
import { ScrollView } from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import { spacing } from '@bthwani/design-system';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import { Badge, Banner, Button, Card, EmptyState, SectionTitle, Body, Field, Row, SkeletonCard, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import {formatMoney,parseIntegerInput,type Order,type OrderPageFilter,type OrderTransitionInput,type ReturnInspectionInput} from '@bthwani/api-client';
import type { ProductClient as Client, Session } from '@bthwani/api-client';
import { OrderConversation } from '@bthwani/ui/order-conversation';

type Props = {
 client:Client;
 session:Session;
 storeId:number;
 storeName?:string;
 storeCity?:string;
 storeAddress?:string;
 orders: Order[] | null;
 filter:OrderPageFilter;
 lookup:number|null;
 conversationLookup:number|null;
 onLookup:(id:number)=>void;
 onCloseLookup:()=>void;
 onFilter:(value:OrderPageFilter)=>void;
 onOlder?:()=>void;
 onNewer?:()=>void;
 pickupEnabled?: boolean;
 busy: boolean;
 onRefresh: () => void;
 attentionRevision:number;
 attentionActive:boolean;
 onDispatchCaptain:(orderId:number,intent:CaptainDispatchIntent)=>Promise<boolean>;
 onAcknowledgeReview:(id:number)=>void;
 onRecordReturn:(orderId:number,itemId:number,input:ReturnInspectionInput)=>void;
 onTransition: (orderId: number, input: OrderTransitionInput) => void;
};

const statusLabel: Record<Order['status'], string> = {
 pending: 'بانتظار القبول',
 accepted: 'مقبول',
 ready: 'جاهز للتسليم',
 completed: 'مكتمل',
 cancelled: 'ملغي من العميل',
 rejected: 'مرفوض'
};

const deliveryLabel: Record<NonNullable<Order['deliveryStatus']>, string> = {
 expired: 'انتهت مهلة العرض. يمكنك إعادة توزيع المهمة.',
 withdrawn: 'تم سحب العرض. يمكنك اختيار كابتن آخر أو إعادة التوزيع التلقائي.',
 offered: 'بانتظار قبول كابتن',
 assigned: 'قبل الكابتن المهمة. تحقّق من حضوره قبل الإذن بالاستلام.',
 authorized: 'بانتظار تأكيد الكابتن استلام الطلب',
 picked_up: 'الطلب مع الكابتن بانتظار تأكيد العميل',
 returned: 'أكّد المتجر استلام الشحنة المرتجعة',
 delivered: 'أكّد العميل استلام الطلب'
};

export function OrdersPanel({ client,session,storeId,storeName,storeCity,storeAddress,orders, filter, lookup, conversationLookup, onLookup, onCloseLookup, onFilter, onOlder, onNewer, pickupEnabled, busy, onRefresh, attentionRevision, attentionActive, onDispatchCaptain, onTransition, onAcknowledgeReview, onRecordReturn }: Props) {
 const theme=useDesignTheme();
 const filters=[['all','كل طلبات المتجر'],['active','طلبات قيد التنفيذ'],['pending','بانتظار القبول'],['past','طلبات المتجر السابقة'],['follow_up','تحتاج متابعة']] as const;
 const [lookupText,setLookupText]=useState('');
 const [showTools,setShowTools]=useState(false);
 const [expandedPastTools,setExpandedPastTools]=useState<Record<number,boolean>>({});
 const lookupNumber=parseIntegerInput(lookupText,1,Number.MAX_SAFE_INTEGER);
 const [confirmation,setConfirmation]=useState<{id:number;revision:string;action:'reject'|'reoffer'}>();
 function ask(order:Order,action:'reject'|'reoffer'){
  setConfirmation({id:order.id,revision:order.revision,action});
 }
 return (
  <Stack gap="md">
   <SectionTitle>طلبات المتجر</SectionTitle>
   <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:spacing.xs,paddingVertical:spacing.xxs}}>
    {filters.map(([id,label])=><Button compact key={id} selected={id===filter&&lookup===null} disabled={busy} variant={id===filter&&lookup===null?'tonal':'secondary'} onPress={()=>{if(id!==filter||lookup!==null){setConfirmation(undefined);setLookupText('');onFilter(id)}}}>{label}</Button>)}
   </ScrollView>
   <Row gap="xs" alignItems="center" flexWrap="wrap" testID="merchant-order-lookup">
    <Stack flex={1} minHeight={36}>
     <Field compact aria-label="رقم الطلب" placeholder="بحث برقم الطلب" keyboardType="numeric"
      returnKeyType="search" onSubmitEditing={()=>{if(!busy&&lookupNumber!==null){setConfirmation(undefined);onLookup(lookupNumber)}}}
      value={lookupText} onChangeText={setLookupText} disabled={busy}/>
    </Stack>
    <Button compact variant="secondary" disabled={busy||lookupNumber===null} onPress={()=>{
     if(lookupNumber!==null){setConfirmation(undefined);onLookup(lookupNumber)}
    }}>بحث</Button>
    {lookup!==null?<Button compact variant="ghost" disabled={busy} onPress={()=>{setConfirmation(undefined);setLookupText('');onCloseLookup()}}>العودة</Button>:null}
    <Button compact variant="ghost" disabled={busy} onPress={()=>{setConfirmation(undefined);onRefresh()}}>تحديث</Button>
   </Row>
   {lookup!==null?<Body size="caption" role="status">نتيجة البحث عن الطلب رقم {lookup}</Body>:
    filter==='follow_up'?<Body size="caption" color="muted">بلاغات بانتظار تأكيد الاستلام، ومرتجعات مستلمة بانتظار الفحص.</Body>:null}
   {lookup===null&&attentionActive?<StoreOrderAttentionPanel client={client} session={session} storeId={storeId}
    revision={attentionRevision} active={attentionActive} busy={busy} onLookup={onLookup}/>:null}
   {orders===null?(busy?<Stack gap="sm">
    <Body role="status" color="muted">جارٍ قراءة طلبات المتجر…</Body>
    <SkeletonCard lines={3}/>
   </Stack>:
    <Banner tone="warning">تعذّر عرض طلبات المتجر. أعد المحاولة.</Banner>):orders.length === 0 ? (
    <EmptyState icon={<Feather name="clipboard" size={24} color={theme.accent}/>}
     title={lookup!==null?'لا يوجد طلب بهذا الرقم لهذا المتجر.':onNewer?'لا توجد طلبات أقدم في هذه الصفحة.':filter==='active'?'لا توجد طلبات قيد التنفيذ.':filter==='past'?'لا توجد طلبات سابقة.':filter==='follow_up'?'لا توجد طلبات تحتاج متابعة الآن.':'لا توجد طلبات لهذا المتجر بعد.'}/>
   ) : (
    orders.map(order => {
     const report=order.afterDeliveryReview;
     const guidance=merchantOrderGuidance(order);
     const decision=confirmation?.id===order.id&&confirmation.revision===order.revision?confirmation:undefined;
     return (
     <Card key={order.id} gap="xs" padding="md">
      <Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <Body emphasis="strong">طلب #{order.id}</Body>
        <Badge tone={order.status==='completed'?'success':order.status==='pending'?'warning':order.status==='cancelled'||order.status==='rejected'?'danger':'accent'}>{statusLabel[order.status]??order.status}</Badge>
        <Badge tone="neutral">{`${order.items.length} ${order.items.length===1?'صنف':'أصناف'}`}</Badge>
       </Row>
       <Body emphasis="strong">{formatMoney(order.totalMinor,order.currency)}</Body>
      </Row>
      <OrderPreparationEstimate client={client} session={session} orderId={order.id} deferred/>
      {guidance?<Body size="caption" color="muted">{guidance}</Body>:null}
      {order.appliedCoupon?<Body color="success">{`كوبون مطبّق (${order.appliedCoupon.code}): خصم \u2066${formatMoney(order.appliedCoupon.discountMinor,order.currency)}\u2069 من \u2066${formatMoney(order.appliedCoupon.subtotalMinor,order.currency)}\u2069`}</Body>:null}
      {order.handoverMethod||report?<Row gap="xs" flexWrap="wrap">
       {order.handoverMethod==='delivery'?<Badge tone="neutral">توصيل</Badge>:
        order.handoverMethod==='pickup'?<Badge tone="neutral">استلام</Badge>:null}
       {report?<Badge tone="warning">بلاغ ما بعد التسليم</Badge>:null}
      </Row>:null}
      {order.totalMinor===0?<Body>لا يتطلب دفعًا · الاستلام من المتجر</Body>:null}
      {order.paymentSplit?<Row gap="xs" flexWrap="wrap" alignItems="center" padding="xs" background="tint" radius="control">
       <Body size="caption" emphasis="strong">محفظة {formatMoney(order.paymentSplit.walletMinor,order.currency)}</Body>
       <Body size="caption" color="muted">·</Body>
       <Body size="caption" emphasis="strong">نقد {formatMoney(order.paymentSplit.cashMinor,order.currency)}</Body>
       <Body size="caption" color="muted">·</Body>
       <Body size="caption" color="muted">{{unpaid:'بانتظار حجز المحفظة',wallet_held:'المحفظة محجوزة والنقد عند التسليم',
        cash_collected:'تم تسجيل تحصيل النقد',settled:'تمت التسوية',released:'أُعيدت حصة المحفظة'}[order.paymentSplit.state]??order.paymentSplit.state}</Body>
      </Row>:null}
      {order.handoverMethod==='delivery'&&order.deliveryDestination?<Body>توصيل إلى: {order.deliveryDestination.cityName} — {order.deliveryDestination.serviceAreaName} · {order.deliveryDestination.recipientName} · {order.deliveryDestination.address}</Body>:
       order.handoverMethod==='pickup'?<Body>{order.pickupLocation?
     `الاستلام من: ${order.pickupLocation.name} · ${order.pickupLocation.cityName} — ${order.pickupLocation.serviceAreaName} · ${order.pickupLocation.address}`:
     'طريقة التسليم: الاستلام من المتجر'}</Body>:null}
      <AssignedVehicleLabel vehicle={order.assignedVehicle}/>
      {order.deliverySource?<Body>جهة التوصيل: {order.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'}</Body>:null}
      {order.deliveryStatus ? (
       <Body>{deliveryLabel[order.deliveryStatus]??order.deliveryStatus}</Body>
      ) : null}
      {report?<Stack gap="xs" padding="sm" borderWidth={1} borderColor="border" radius="medium">
       <Body>بلاغ ما بعد التسليم: {{missing_item:'صنف ناقص',wrong_item:'صنف مختلف',damaged_item:'صنف تالف'}[report.reason]??report.reason}</Body>
       {report.acknowledgedAt?<Body role="status">تم تأكيد استلام البلاغ.</Body>:<>
        <Body>التأكيد للاستلام فقط؛ لا يوافق على إرجاع أو استرداد.</Body>
        <Button disabled={busy} onPress={()=>onAcknowledgeReview(order.id)}>تأكيد استلام البلاغ</Button>
       </>}
      </Stack>:null}
      <ReturnInspectionPanel order={order} busy={busy} onRecord={(itemId,input)=>onRecordReturn(order.id,itemId,input)}/>
      <StoreCustodyReturn key={`${storeId}:${order.id}:${client.context(session)}`} client={client} session={session}
       storeId={storeId} order={order} busy={busy} onChanged={onRefresh}/>
      <InspectedRefundReadback readFull={client.merchantInspectedWalletRefund} readPartial={client.merchantPartialInspectedWalletRefund} session={session} order={order}/>
      <Stack gap="xs" padding="sm" background="canvas" radius="medium" borderWidth={1} borderColor="border">
       {order.items.map(line => (
        <Stack key={line.itemId} gap="xxs"><Body size="caption">
         • {line.title} · {line.measuredQuantity?line.measuredQuantity.requestedBase+' '+line.measuredQuantity.baseUnit:'× '+line.quantity} ({formatMoney(line.lineTotalMinor,order.currency)}){line.packMeasurement?` · ${orderPackLabel(line.packMeasurement,line.quantity)}`:''}
        </Body>
        {line.preparationNote?<Body size="caption" color="muted">ملاحظة تحضير الصنف · {line.preparationNote}</Body>:null}</Stack>
       ))}
      </Stack>
      <OrderConversation key={order.id+':'+String(conversationLookup===order.id)} client={client} session={session} orderId={order.id} storeId={order.storeId}
       initialOpen={conversationLookup===order.id} canSend={['pending','accepted','ready'].includes(order.status)}/>
      <OrderSafetyGate client={client} session={session} id={order.id} revision={order.revision}
       enabled={['pending','accepted','ready'].includes(order.status)}
       whenHeld={order.status==='pending'?(decision?.action==='reject'?<CancellationReview key={storeId+':'+order.id+':'+order.revision}
        client={client} session={session} storeId={storeId} order={order} busy={busy}
        onBack={()=>setConfirmation(undefined)} onConfirm={()=>{setConfirmation(undefined);onTransition(order.id,{action:'reject',revision:decision.revision})}}/>:
        <Button disabled={busy} onPress={()=>ask(order,'reject')}>مراجعة رفض الطلب</Button>):null}>
      {['pending','accepted','ready'].includes(order.status)?<>
       <OrderStockReview client={client} session={session} order={order} busy={busy} snapshot={orders} onTransition={onTransition}/>
       {order.appliedCoupon?.fundingSource!=='platform'?<StoreOrderItemRemoval key={storeId+':'+order.id+':'+client.context(session)} client={client} session={session} order={order} busy={busy} onChanged={onRefresh}/>:null}
       <StoreOrderDeliveryReschedule key={'reschedule:'+storeId+':'+order.id+':'+client.context(session)} client={client} session={session} order={order} busy={busy} onChanged={onRefresh}/>
      </>:<>
       <Row justifyContent="flex-start">
        <Button compact variant="ghost" expanded={!!expandedPastTools[order.id]} onPress={()=>setExpandedPastTools(prev=>({...prev,[order.id]:!prev[order.id]}))}>
         {expandedPastTools[order.id]?'إخفاء أدوات الطلب':'أدوات الطلب'}
        </Button>
       </Row>
       {expandedPastTools[order.id]?<>
        {order.appliedCoupon?.fundingSource!=='platform'?<StoreOrderItemRemoval key={storeId+':'+order.id+':'+client.context(session)} client={client} session={session} order={order} busy={busy} onChanged={onRefresh}/>:null}
        <StoreOrderDeliveryReschedule key={'reschedule:'+storeId+':'+order.id+':'+client.context(session)} client={client} session={session} order={order} busy={busy} onChanged={onRefresh}/>
       </>:null}
      </>}
      {decision?.action==='reject' ? <CancellationReview key={storeId+':'+order.id+':'+order.revision} client={client} session={session} storeId={storeId} order={order} busy={busy}
       onBack={()=>setConfirmation(undefined)} onConfirm={()=>{setConfirmation(undefined);onTransition(order.id,{action:'reject',revision:decision.revision})}}/> : decision ? (
       <Stack gap="sm">
        <Body role="status">
         {order.deliveryStatus==='authorized'?'ألغِ إذن الاستلام فقط إذا كانت الشحنة لا تزال في المتجر.':
           'سيُلغى إسناد المهمة إلى الكابتن الحالي.'}
        </Body>
        <Button variant="danger" disabled={busy} onPress={()=>{
         setConfirmation(undefined);
         onTransition(order.id,{action:decision.action,revision:decision.revision});
        }}>{order.deliveryStatus==='authorized'?'أؤكد أن الشحنة في المتجر':'تأكيد إلغاء الإسناد'}</Button>
        <Button variant="ghost" disabled={busy} onPress={()=>setConfirmation(undefined)}>رجوع</Button>
       </Stack>
      ) : (
      <>
      {order.status === 'pending' && order.acceptanceReady !== true ? (
       <Body color="muted">راجع حالة الدفع ودفعات المخزون قبل القبول. حدّث الطلب أو راجع الدفعات للتحقق.</Body>
      ) : null}
      <Stack flexDirection="row" flexWrap="wrap" gap="sm">
       {order.status === 'pending' ? (
        <>
         <Button
          variant="primary"
          disabled={busy || order.acceptanceReady !== true}
          onPress={() => onTransition(order.id, { action: 'accept', revision: order.revision })}
         >
          قبول الطلب
         </Button>
         <Button
          disabled={busy}
          onPress={() => ask(order,'reject')}
         >
          رفض الطلب
         </Button>
        </>
       ) : null}
       {order.status === 'accepted' ? (
        <Button
         variant="primary"
         disabled={busy}
         onPress={() => onTransition(order.id, { action: 'mark_ready', revision: order.revision })}
        >
         تجهيز الطلب
        </Button>
       ) : null}
       {order.deliveryStatus === 'assigned' ? (
        <>
         <Button variant="primary" disabled={busy}
          onPress={() => onTransition(order.id, { action: 'authorize', revision: order.revision })}>
          السماح بالاستلام
         </Button>
         <Button disabled={busy}
          onPress={() => ask(order,'reoffer')}>
          إعادة عرض المهمة
         </Button>
        </>
       ) : null}
       {order.deliveryStatus === 'authorized' ? (
        <Button disabled={busy} onPress={()=>ask(order,'reoffer')}>إلغاء إذن الاستلام</Button>
       ) : null}
       {order.status === 'ready' && (order.deliveryStatus === 'offered' || order.deliveryStatus === 'expired' || order.deliveryStatus === 'withdrawn') && order.handoverMethod === 'delivery' && order.deliverySource === 'bthwani' ? (
        <BthwaniCaptainPicker client={client} session={session} order={order} disabled={busy} onDispatch={onDispatchCaptain} />
       ) : null}
       {order.status === 'ready' && !order.deliveryStatus ? (
        order.handoverMethod === 'delivery' ? (
         <Stack gap="xs">
          <Body color="muted">طلب توصيل — بانتظار طلب التوصيل من العميل.</Body>
          {order.deliverySource === 'bthwani' ? (
           <BthwaniCaptainPicker client={client} session={session} order={order} disabled={busy} onDispatch={onDispatchCaptain} />
          ) : null}
         </Stack>
        ) :
        order.handoverMethod == null && order.totalMinor > 0 && pickupEnabled !== true ?
        <Body color="warning">{pickupEnabled===false?'الاستلام من المتجر غير متاح. يمكن للعميل إلغاء الطلب وإعادة المراجعة.':'تعذّر التحقق من الاستلام. حدّث الطلبات قبل الإكمال.'}</Body> :
        <Button
         variant="primary"
         disabled={busy}
         onPress={() => onTransition(order.id, { action: 'complete', revision: order.revision })}
        >
         {order.handoverMethod==='pickup'&&(order.paymentStatus==='cash_due'||order.paymentSplit?.state==='wallet_held')
          ?'تأكيد استلام النقد وتسليم الطلب':'إكمال الطلب'}
        </Button>
       ) : null}
      </Stack>
      </>
      )}
      </OrderSafetyGate>
     </Card>
     );
    })
   )}
   {onNewer||onOlder?<Row gap="sm" flexWrap="wrap">
    {onNewer?<Button disabled={busy} variant="ghost" onPress={()=>{setConfirmation(undefined);onNewer()}}>الصفحة الأحدث</Button>:null}
    {onOlder?<Button disabled={busy} onPress={()=>{setConfirmation(undefined);onOlder()}}>عرض طلبات أقدم</Button>:null}
   </Row>:null}
   <Row justifyContent="flex-start">
    <Button compact variant="tonal" expanded={showTools} onPress={()=>setShowTools(v=>!v)}>
     {showTools?'إخفاء الأدوات الإضافية':'المزيد: التصدير، المسودات، والتوصيل الخارجي'}
    </Button>
   </Row>
   {showTools?<>
    <OrderExportPanel client={client} session={session} storeId={storeId} busy={busy}/>
    <DraftOrdersPanel client={client} session={session} storeId={storeId} disabled={busy}/>
    <ExternalDeliveryPanel client={client} session={session} storeId={storeId} storeName={storeName ?? ''} storeCity={storeCity} storeAddress={storeAddress}/>
   </>:null}
  </Stack>
 );
}
