import {CaptainDeliveryReschedule} from './CaptainDeliveryReschedule';
import {CaptainCustodyReturn} from './CaptainCustodyReturn';
import {useOrderSafety,OrderSafetyNotice} from '@bthwani/ui/order-safety';
import {useEffect,useRef,useState} from 'react';
import {missionDestination} from '../navigation/mission-directions';
import {DirectionsButton} from '../navigation/DirectionsButton';
import {ArrivalPanel} from '../handover/ArrivalPanel';
import {TaskLocation} from '../navigation/TaskLocation';
import {DeliveryCodeQR} from '../handover/DeliveryCodeQR';
import Feather from '@expo/vector-icons/Feather';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import {Badge,Banner,Button,Card,ItemTitle,Body,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {localSimulation} from '@bthwani/ui/local-simulation';
import {trackingAvailable,useTracking,startTracking,stopTracking} from '../navigation/live-location';
import {formatMoney,type CaptainTask,type Session,type productClient} from '@bthwani/api-client';
import type {Send} from '@bthwani/ui/delivery-board';

const stageLabel={offered:'عرض جديد',assigned:'بانتظار إذن المتجر',authorized:'جاهز للاستلام',picked_up:'في الطريق للتسليم',delivered:'تم التسليم',expired:'منتهية',withdrawn:'مسحوبة'} as const;
const stageTone={offered:'warning',assigned:'warning',authorized:'accent',picked_up:'accent',delivered:'success',expired:'neutral',withdrawn:'neutral'} as const;
const nextStep={offered:'راجع منطقة التوصيل والمركبة قبل قبول العرض.',
 assigned:'انتظر إذن المتجر قبل استلام الطلب.',
 authorized:'تحقق من نقطة الاستلام واستلم الطلب من المتجر.',
 picked_up:'سلّم الطلب ثم اعرض رمز التسليم للعميل.',
 delivered:'اكتملت المهمة.',expired:'انتهت صلاحية العرض.',withdrawn:'سُحب العرض.'} as const;
export function Mission({task,send,busy:externalBusy,seconds,session,client,simulation=false,claimBlocked=false,vehicleBlocked=false,staleVehicle=false,refreshBoard}:{refreshBoard?:()=>void;client?:ReturnType<typeof productClient>;simulation?:boolean;claimBlocked?:boolean;vehicleBlocked?:boolean;staleVehicle?:boolean;task:CaptainTask;send:Send;busy:boolean;seconds:number;session:Session}){
 const tracked=useTracking();
 const [trackingBusy,setTrackingBusy]=useState(false);
 const [trackingError,setTrackingError]=useState('');
 async function toggleTracking(){
  if(trackingBusy||session.mode!=='native')return;
  setTrackingBusy(true);setTrackingError('');
  try{if(tracked===task.orderId)await stopTracking();else await startTracking(task.orderId,session.token,
   task.deliveryDestination?.latitude!=null&&task.deliveryDestination.longitude!=null?
    {latitude:task.deliveryDestination.latitude,longitude:task.deliveryDestination.longitude}:undefined);}
  catch(e){setTrackingError(e instanceof Error&&e.message==='location-remote-pending'
   ?'توقف جمع الموقع على الجهاز. ستُعاد محاولة إنهاء الجلسة عند الاتصال.'
   :tracked===task.orderId?'لم يتأكد إيقاف خدمة الموقع. أعد المحاولة أو أوقف إذن الموقع من إعدادات الجهاز.':'تعذّر بدء المشاركة. تحقق من أذونات الموقع والاتصال.');}
  finally{setTrackingBusy(false);}
 }
 const [show,setShow]=useState(false);
 const [showLocation,setShowLocation]=useState(false);
 const [showTaskDetails,setShowTaskDetails]=useState(false);
 const [declining,setDeclining]=useState<string>();
 const [confirmingPickup,setConfirmingPickup]=useState<string>();
 const destination=missionDestination(task);
 const directionKey=destination?`${task.orderId}:${task.stage}:${destination}`:undefined;
 const t=useDesignTheme();
 const formatDate=useProductDateTime();
 const {stage,revision,orderId}=task;
 const safety=useOrderSafety(client,session,orderId,revision,!simulation&&['offered','assigned','authorized','picked_up'].includes(stage));
 const busy=externalBusy||safety.refreshing;
 const refreshedHold=useRef<string|undefined>(undefined);
 useEffect(()=>{
  if(safety.state==='held'&&stage==='picked_up'&&!task.custodyReturnAvailable&&refreshBoard){
   const key=orderId+':'+revision;
   if(refreshedHold.current!==key){refreshedHold.current=key;refreshBoard()}
  }else if(safety.state==='clear')refreshedHold.current=undefined;
 },[safety.state,stage,task.custodyReturnAvailable,orderId,revision,refreshBoard]);

 useEffect(()=>{
  if((safety.state!=='held'&&!task.custodyReturnAvailable)||tracked!==orderId)return;
  void stopTracking().catch(()=>setTrackingError('لم يتأكد إيقاف مشاركة الموقع. أوقف إذن الموقع من إعدادات الجهاز إذا لزم الأمر.'));
 },[safety.state,task.custodyReturnAvailable,tracked,orderId]);
 if(safety.state!=='clear'||task.custodyReturnAvailable)return <Card gap="md">
  <ItemTitle>طلب رقم {orderId}</ItemTitle>
  <OrderSafetyNotice {...safety} retry={()=>{safety.retry();refreshBoard?.()}} state={task.custodyReturnAvailable?'held':safety.state}/>
  {trackingError?<Banner tone="warning" role="status">{trackingError}</Banner>:null}
  {stage==='picked_up'&&task.custodyReturnAvailable&&client?<Stack gap="sm">
   {task.pickupLocation?<><Body emphasis="strong">عنوان إرجاع الشحنة للمتجر</Body>
    <Body>{task.pickupLocation.name} · {task.pickupLocation.city}</Body>
    <Body color="muted">{task.pickupLocation.address}</Body>
    {!simulation?<DirectionsButton context={orderId+':custody-return'} busy={busy}
     destination={[task.pickupLocation.address,task.pickupLocation.city].join('، ')} label="الاتجاهات إلى المتجر"/>:null}
   </>:<Body color="warning">عنوان الإرجاع غير متوفر. تواصل مع الدعم لتأكيد الموقع.</Body>}
   <CaptainCustodyReturn key={`custody-return-${orderId}`} client={client} session={session} orderId={orderId}/>
  </Stack>:null}
  {safety.state==='held'&&(stage==='assigned'||stage==='offered')?<Stack gap="sm">
   {declining===revision?<><Body>أكّد أنك لم تستلم الطلب.</Body>
    <Button variant="danger" disabled={busy} onPress={()=>{setDeclining(undefined);send(orderId,{action:'decline',revision})}}>تأكيد ترك المهمة</Button>
    <Button variant="secondary" onPress={()=>setDeclining(undefined)}>رجوع</Button></>:
    <Button variant="secondary" disabled={busy} onPress={()=>setDeclining(revision)}>لا أستطيع استلام الطلب</Button>}
  </Stack>:null}
 </Card>;
 return <Card elevated={stage!=='offered'} gap="md">
  <Stack gap="sm">
   <Stack flexDirection="row" alignItems="center" gap="sm" flexWrap="wrap">
    <Feather name="navigation" size={22} color={t.accent}/>
    <Badge tone={stageTone[stage]}>{stageLabel[stage]}</Badge>
    {stage==='offered'&&task.targeted?<Badge tone="accent">عرض موجّه من المتجر</Badge>:null}
   </Stack>
   <ItemTitle>طلب رقم {orderId}</ItemTitle>
   {stage==='offered'?<Body color="muted">متجر رقم {task.storeId}</Body>:null}
   <Stack gap="xs" padding="sm" radius="control" background="tint">
    <Body color="accent" emphasis="strong">الخطوة التالية</Body>
    <Body>{stage==='authorized'&&!task.pickupLocation?'تواصل مع المتجر لتأكيد نقطة الاستلام قبل تسجيل الاستلام.':nextStep[stage]}</Body>
   </Stack>
  </Stack>
  {stage==='assigned'||stage==='authorized'||stage==='picked_up'?<Row alignItems="center" gap="xs">
   <Feather name="activity" size={16} color={t.accent}/>
   <Body size="caption" color="muted">
    {stage==='assigned'?'المرحلة ١ من ٣ · إذن المتجر':stage==='authorized'?'المرحلة ٢ من ٣ · استلام الطلب':'المرحلة ٣ من ٣ · تسليم للعميل'}
   </Body>
  </Row>:null}
  {task.deliveryWindow?<Body color="muted">موعد التوصيل المعتمد: {formatDate(task.deliveryWindow.start)} – {formatDate(task.deliveryWindow.end)}</Body>:null}
  {task.onTheWayRequest?<Stack gap="xs" padding="sm" radius="control" background="tint">
   <Body emphasis="strong">طلب على طريقي من العميل</Body>
   <Body>{task.onTheWayRequest}</Body>
   <Body size="caption" color="muted">طلب اختياري للتواصل فقط. لا يتضمن موافقة على شراء أو تحصيل مبلغ.</Body>
  </Stack>:null}
  {task.cashDue?<Body emphasis="strong">المبلغ المطلوب تحصيله عند التسليم · {formatMoney(task.cashDue.amountMinor,task.cashDue.currency)}</Body>:null}
  {stage==='offered'?<Stack background="highlight" radius="medium" padding="md" gap="xs">
   <Body color="onHighlight" emphasis="strong">متبقي للقبول {seconds} ثانية</Body>
   {task.deliveryArea?<Body color="onHighlight">منطقة التوصيل: {task.deliveryArea.cityName} — {task.deliveryArea.serviceAreaName}</Body>:null}
  </Stack>:null}
  {!simulation&&client&&['assigned','authorized','picked_up'].includes(stage)?<CaptainDeliveryReschedule key={`reschedule-${orderId}`} client={client} session={session} storeId={task.storeId} orderId={orderId} busy={busy}/>:null}
  {stage==='assigned'||stage==='authorized'||stage==='picked_up'?<Stack gap="md">
   {stage!=='picked_up'?<Stack flexDirection="row" gap="sm">
    <Feather name="map-pin" size={22} color={t.action}/>
    <Stack flex={1} gap="xs">
     <Body emphasis="strong">نقطة الاستلام</Body>
     {task.pickupLocation?<>
      <Body>{task.pickupLocation.name} · {task.pickupLocation.city}</Body>
      <Body color="muted">{task.pickupLocation.address}</Body>
      <Body color="muted">أكّد موقع الاستلام مع المتجر.</Body>
     </>:<Body color="muted">عنوان الاستلام غير متوفر.</Body>}
    </Stack>
   </Stack>:null}
   {task.deliveryDestination?<Stack flexDirection="row" gap="sm">
    <Feather name="map-pin" size={22} color={t.accent}/>
    <Stack flex={1} gap="xs"><Body emphasis="strong">نقطة التسليم</Body>
     <Body>{task.deliveryDestination.cityName} — {task.deliveryDestination.serviceAreaName}</Body>
     <Body color="muted">{task.deliveryDestination.recipientName} · {task.deliveryDestination.address}</Body>
    </Stack>
   </Stack>:null}
  </Stack>:null}
  {!simulation&&destination&&directionKey?<DirectionsButton context={directionKey} destination={destination}
    busy={externalBusy} label={'الاتجاهات إلى '+(stage==='authorized'?'نقطة الاستلام':'نقطة التسليم')}/>:null}
  {stage==='offered'?<Stack gap="sm">
   {claimBlocked?<Body role="status" color="muted">أكمل المهمة الجارية أو اتركها قبل قبول عرض آخر.</Body>:null}
   {staleVehicle?<Body role="status" color="muted">العرض مرتبط بمركبة سابقة. اطلب من المتجر إصدار عرض جديد.</Body>:null}
   <Button variant="primary" disabled={busy||seconds<=0||claimBlocked||vehicleBlocked||staleVehicle} onPress={()=>send(orderId,{action:'claim',revision})}>قبول المهمة</Button>
   {task.targeted?(declining===revision?<>
    <Body color="muted">عند الرفض، يمكن للمتجر إعادة طرح الطلب للتوزيع التلقائي أو اختيار كابتن آخر.</Body>
    <Button variant="danger" disabled={busy} onPress={()=>send(orderId,{action:'decline',revision})}>تأكيد رفض العرض</Button>
    <Button variant="secondary" onPress={()=>setDeclining(undefined)}>رجوع</Button>
   </>:<Button variant="secondary" disabled={busy||seconds<=0} onPress={()=>setDeclining(revision)}>رفض العرض الموجّه</Button>):null}
  </Stack>:null}
  {stage==='assigned'?<Stack gap="sm">
   {declining===revision?<>
    <Body>أكّد فقط إذا لم تستلم الطلب.</Body>
    <Button variant="danger" disabled={busy} onPress={()=>send(orderId,{action:'decline',revision})}>تأكيد ترك المهمة</Button>
    <Button variant="secondary" onPress={()=>setDeclining(undefined)}>رجوع</Button>
   </>:<Button variant="secondary" disabled={busy} onPress={()=>setDeclining(revision)}>لا أستطيع استلام الطلب</Button>}
  </Stack>:null}
  {stage==='authorized'?(task.pickupLocation
   ?<Button variant="primary" disabled={busy} onPress={()=>send(orderId,{action:'pickup',revision})}>استلمت الطلب من المتجر</Button>
   :<Stack gap="sm">
    <Body color="warning" role="status">لم يُسجّل عنوان الاستلام. تأكد من موقع الاستلام مع المتجر قبل تسجيل استلام الطلب.</Body>
    {confirmingPickup===revision?<>
     <Body>تواصل مع المتجر وتحقق من نقطة الاستلام واستلام الطلب فعليًا قبل المتابعة.</Body>
     <Button variant="primary" disabled={busy} onPress={()=>{setConfirmingPickup(undefined);send(orderId,{action:'pickup',revision})}}>أكدت الموقع مع المتجر واستلمت الطلب</Button>
     <Button variant="secondary" disabled={busy} onPress={()=>setConfirmingPickup(undefined)}>رجوع</Button>
    </>:<Button variant="secondary" disabled={busy} onPress={()=>setConfirmingPickup(revision)}>استلمت الطلب من المتجر</Button>}
   </Stack>):null}
  {!simulation&&client&&stage==='picked_up'?<ArrivalPanel key={`arrival-${orderId}`} client={client} session={session} id={orderId}
   destination={task.deliveryDestination?.latitude!=null&&task.deliveryDestination.longitude!=null?
    {latitude:task.deliveryDestination.latitude,longitude:task.deliveryDestination.longitude}:undefined}/>:null}
  {stage==='picked_up'?<Stack gap="sm">
   <Body>سلّم الطلب للعميل ثم أظهر له الرمز ليؤكد الاستلام من حسابه.</Body>
   {show?<Stack alignItems="center" gap="sm">
    <DeliveryCodeQR orderId={orderId} code={task.handoffCode??''}/>
    <ItemTitle align="center" emphasis="code">{task.handoffCode}</ItemTitle>
   </Stack>:null}
   <Button disabled={busy} onPress={()=>setShow(!show)}>{show?'إخفاء الرمز':'عرض رمز التسليم'}</Button>
  </Stack>:null}
  {stage==='assigned'||stage==='authorized'||stage==='picked_up'?<Stack gap="xs">
   <Button compact variant="ghost" expanded={showTaskDetails} onPress={()=>setShowTaskDetails(v=>!v)}>
    {showTaskDetails?'إخفاء تفاصيل المهمة':'تفاصيل المهمة'}</Button>
   {showTaskDetails?<Stack gap="sm">
    <AssignedVehicleLabel vehicle={task.assignedVehicle}/>
    <Body color="muted">متجر رقم {task.storeId}{task.deliverySource?' · '+(task.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'):''}</Body>
   </Stack>:null}
  </Stack>:null}
  {!simulation&&(stage==='authorized'||stage==='picked_up')?<Stack gap="sm">
   {trackingAvailable&&session.mode==='native'?<>
    <Body color="muted">{localSimulation?'تُحاكى مشاركة الموقع أثناء فتح التطبيق.':'يمكنك مشاركة موقعك مع صاحب الطلب أثناء المهمة. تتوقف المشاركة عند انتهاء المهمة أو إيقافها.'}</Body>
    <Button variant="secondary" disabled={trackingBusy||busy} onPress={()=>void toggleTracking()}>{tracked===orderId?'إيقاف مشاركة الموقع':'بدء مشاركة الموقع'}</Button>
    {trackingError?<Banner tone="warning" role="status">{trackingError}</Banner>:null}
   </>:null}
   <Button variant="secondary" disabled={busy} onPress={()=>setShowLocation(!showLocation)}>{showLocation?'إغلاق الخريطة':'عرض موقعي على الخريطة'}</Button>
   {showLocation?<TaskLocation/>:null}
  </Stack>:null}
 </Card>;
}
