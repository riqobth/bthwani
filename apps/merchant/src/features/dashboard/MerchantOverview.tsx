import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {AppState,Pressable,View} from 'react-native';
import {controlMetrics,elevation,radii,spacing} from '@bthwani/design-system';
import {ServiceError} from '@bthwani/api-client';
import type {CatalogItem,DraftProfile,Order,productClient,Session,StoreAvailability} from '@bthwani/api-client';
import {StorePerformance} from './StorePerformance';
import {StoreOrderAttentionPanel} from '../orders/StoreOrderAttentionPanel';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,SectionTitle,SkeletonCard,Stack,Title} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {storeIntakeStatus,type IntakeAction} from './store-intake-status';
import {stockReviewCounts,type StockReviewFilter} from '../catalog/catalog-list';
import type {StoreSettingsSection} from './StoreSettingsNavigation';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;
const tones={pending:'warning',accepted:'accent',ready:'accent',completed:'success',cancelled:'neutral',rejected:'danger'} as const;

const intakeLabels:Record<IntakeAction,string>={
 details:'المتجر مسودة ولم يُنشر بعد.',
 review:'المتجر بانتظار مراجعة النشر.',
 operations:'استقبال الطلبات متوقف.',
 hours:'المتجر خارج ساعات العمل المحددة حاليًا.',
 delivery:'لا توجد طريقة استلام متاحة أو منطقة توصيل نشطة.',
 suspended:'أوقف المشغّل استقبال طلبات المتجر. تواصل مع الدعم للمراجعة.',
 offers:'لا توجد عروض مفعّلة لاستقبال الطلبات.',
 stock:'لا توجد كميات قابلة للبيع في العروض المفعّلة.',
 orderability:'لا يوجد عرض قابل للطلب الآن. راجع ساعات العروض وشروط الخدمة والدفع.',
};
const intakeLinks:Record<Exclude<IntakeAction,'suspended'|'offers'|'stock'|'orderability'>,string>={
 details:'فتح بيانات المتجر',review:'مراجعة طلب النشر',operations:'إعداد استقبال الطلبات',hours:'مراجعة ساعات العمل',delivery:'إعداد طرق الخدمة والمناطق',
};
type IntakeRead<T>={client:ReturnType<typeof productClient>;session:Session;storeId:number;revision:number;value:T|null;receivedAt?:string};

export function MerchantOverview({wide,orders,summary,attentionRevision,onRefreshSummary,busy,onOrders,onActiveOrders,onPendingOrders,onPastOrders,onOrder,client,session,storeId,onSettings,onOpenCatalog,onCatalogDenied}:{
 wide:boolean;orders:Order[]|'unavailable'|null;busy:boolean;onOrders:()=>void;onOrder:(id:number)=>void;
 summary:Awaited<ReturnType<ReturnType<typeof productClient>['storeOrderSummary']>>|null|undefined;onRefreshSummary:()=>void;onActiveOrders:()=>void;onPendingOrders:()=>void;onPastOrders:()=>void;
 attentionRevision:number;
 client:ReturnType<typeof productClient>;session:Session;storeId:number;
 onSettings:(section:StoreSettingsSection)=>Promise<boolean>;onOpenCatalog:(id:number|StockReviewFilter|null)=>Promise<boolean>;onCatalogDenied:()=>void;
}){
 const t=useDesignTheme();
 const [showDetails,setShowDetails]=useState(false);
 const formatDate=useProductDateTime();
 const [intakeRevision,setIntakeRevision]=useState(0);
 const [stockRevision,setStockRevision]=useState(0);
 const [profileRead,setProfileRead]=useState<IntakeRead<DraftProfile>>();
 const [availabilityRead,setAvailabilityRead]=useState<IntakeRead<StoreAvailability>>();
 const [readinessRead,setReadinessRead]=useState<IntakeRead<Awaited<ReturnType<typeof client.storeIntakeReadiness>>>>();
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  const scope={client,session,storeId,revision:intakeRevision};
  async function load(){
   const current=++generation;
   const valid=()=>live&&active&&current===generation;
   await Promise.all([
    client.profile(session,storeId).then(value=>{
     if(valid())setProfileRead({...scope,value,receivedAt:new Date().toISOString()});
    },()=>{if(valid())setProfileRead({...scope,value:null})}),
    client.storeAvailability(session,storeId).then(value=>{
     if(valid())setAvailabilityRead({...scope,value,receivedAt:new Date().toISOString()});
    },()=>{if(valid())setAvailabilityRead({...scope,value:null})}),
    client.storeIntakeReadiness(session,storeId).then(value=>{
     if(valid())setReadinessRead({...scope,value,receivedAt:new Date().toISOString()});
    },error=>{
     if(!valid())return;
     if(error instanceof ServiceError&&[401,403,404].includes(error.status))onCatalogDenied();
     setReadinessRead({...scope,value:null});
    }),
   ]);
   if(valid())timer=setTimeout(()=>void load(),30000);
  }
  const subscription=AppState.addEventListener('change',state=>{
   const next=state==='active';
   if(active===next)return;
   active=next;generation++;clearTimeout(timer);
   if(active)void load();
   else{setProfileRead(undefined);setAvailabilityRead(undefined);setReadinessRead(undefined)}
  });
  if(active)void load();
  return ()=>{live=false;generation++;subscription.remove();clearTimeout(timer)};
 },[client,session,storeId,intakeRevision,onCatalogDenied]);
 function current<T>(read:IntakeRead<T>|undefined){
  return read?.client===client&&read.session===session&&read.storeId===storeId&&read.revision===intakeRevision?read:undefined;
 }
 const currentProfile=current(profileRead),currentAvailability=current(availabilityRead),currentReadiness=current(readinessRead);
 const profile=currentProfile?.value,availability=currentAvailability?.value,readiness=currentReadiness?.value;
 const intake=storeIntakeStatus(profile??null,availability??null,readiness??null);
 const rows=Array.isArray(orders)?orders:[];
 const pendingCount=summary?.pending??0;
 const activeCount=summary?summary.accepted+summary.ready:0;
 const [stockRead,setStockRead]=useState<{client:typeof client;session:Session;storeId:number;revision:number;counts:ReturnType<typeof stockReviewCounts>|null;receivedAt?:string}>();
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  const publish=(items:CatalogItem[]|null)=>{
   setStockRead({client,session,storeId,revision:stockRevision,counts:items?stockReviewCounts(items):null,
    receivedAt:items?new Date().toISOString():undefined});
  };
  async function load(){
   const current=++generation;
   const valid=()=>live&&active&&current===generation;
   try{const items=await client.items(session,storeId);if(valid())publish(items)}
   catch(error){
    if(!valid())return;
    if(error instanceof ServiceError&&[401,403,404].includes(error.status))onCatalogDenied();
    publish(null);
   }
   if(valid())timer=setTimeout(()=>void load(),30000);
  }
  const subscription=AppState.addEventListener('change',state=>{
   const next=state==='active';
   if(active===next)return;
   active=next;generation++;clearTimeout(timer);
   if(active)void load();else setStockRead(undefined);
  });
  if(active)void load();
  return ()=>{live=false;generation++;subscription.remove();clearTimeout(timer)};
 },[client,session,storeId,stockRevision,onCatalogDenied]);
 const currentStock=stockRead?.client===client&&stockRead.session===session&&stockRead.storeId===storeId&&stockRead.revision===stockRevision?stockRead:undefined;
 const stockReview=currentStock?.counts;
 function openCatalog(target:number|StockReviewFilter|null){
  void onOpenCatalog(target).then(opened=>{if(!opened)setStockRevision(n=>n+1)});
 }
 function openSettings(section:StoreSettingsSection){
  void onSettings(section).then(opened=>{if(!opened){setIntakeRevision(n=>n+1);setStockRevision(n=>n+1)}});
 }
 function openIntake(action:IntakeAction){
  if(action==='stock'){openCatalog('empty');return}
  if(action==='offers'||action==='orderability'){openCatalog(null);return}
  if(action==='review'){openSettings('details');return}
  if(action!=='suspended')openSettings(action);
 }
 return <Stack gap="lg">
  <View testID="merchant-current-orders" style={{backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.xl,gap:spacing.lg,...elevation.card}}>
   <Row alignItems="center" gap="md">
    <Stack flex={1} gap="xs">
     <Row alignItems="center" gap="xs" flexWrap="wrap">
      <View style={{width:8,height:8,borderRadius:4,backgroundColor:intake.orderable?t.success:t.warning}}/>
      <Body size="caption" color="muted">نظرة عامة على المتجر</Body>
      {profile?<Badge tone={intake.orderable?'success':profile.stage==='draft'?'neutral':'warning'}>
       {intake.orderable?'منشور ويقبل الطلبات حاليًا':profile.stage==='published'?readiness?.contactOnly?'منشور · للتواصل فقط':readiness===null?'منشور · تعذر التحقق من الطلب':intake.complete?'منشور · الطلب غير متاح حاليًا':'منشور · جارٍ التحقق من الطلب':profile.stage==='submitted'?'قيد المراجعة':'مسودة'}
      </Badge>:null}
     </Row>
     <Title color="text">الطلبات الحالية</Title>
     {readiness&&profile?.stage==='published'?<Body size="caption" color="muted">
      {readiness.marketplace===true?'الظهور في السوق مسموح':readiness.marketplace===false?'الظهور في السوق غير مفعّل':'لم يُحدد إذن الظهور في السوق'}
     </Body>:null}
    </Stack>
    <Pressable accessibilityRole="button" accessibilityLabel="تحديث أعداد الطلبات" disabled={busy||summary===undefined}
     onPress={onRefreshSummary}
     style={({pressed})=>({width:40,height:40,borderRadius:radii.pill,borderWidth:1,borderColor:t.border,
      backgroundColor:pressed?t.tint:t.canvas,alignItems:'center',justifyContent:'center',opacity:busy||summary===undefined?0.5:1})}>
     <Feather name="refresh-cw" size={18} color={t.muted}/>
    </Pressable>
   </Row>
   {summary?<Row gap="md" flexWrap={wide?'nowrap':'wrap'}>
    <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${pendingCount} طلبات بانتظار القبول`} disabled={busy}
     onPress={onPendingOrders} style={({pressed})=>({flex:1,minWidth:140,minHeight:104,
      backgroundColor:pressed?t.control:pendingCount>0?t.warningSurface:t.tint,
      borderRadius:radii.card,borderWidth:1,borderColor:pendingCount>0?t.warningSurface:t.border,
      padding:spacing.lg,justifyContent:'space-between',gap:spacing.sm})}>
     <Row alignItems="center" justifyContent="space-between">
      <Body size="caption" color={pendingCount>0?'warning':'muted'} emphasis="strong">بانتظار القبول</Body>
      <View style={{width:32,height:32,borderRadius:radii.control,backgroundColor:t.surface,alignItems:'center',justifyContent:'center'}}>
       <Feather name="inbox" size={16} color={pendingCount>0?t.warning:t.accent}/>
      </View>
     </Row>
     <Title color={pendingCount>0?'warning':'accent'}>{pendingCount}</Title>
    </Pressable>
    <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${activeCount} طلبات قيد التجهيز والتسليم`} disabled={busy}
     onPress={onActiveOrders} style={({pressed})=>({flex:1,minWidth:140,minHeight:104,
      backgroundColor:pressed?t.control:t.canvas,
      borderRadius:radii.card,borderWidth:1,borderColor:t.border,
      padding:spacing.lg,justifyContent:'space-between',gap:spacing.sm})}>
     <Row alignItems="center" justifyContent="space-between">
      <Body size="caption" color="muted" emphasis="strong">قيد التجهيز والتسليم</Body>
      <View style={{width:32,height:32,borderRadius:radii.control,backgroundColor:t.tint,alignItems:'center',justifyContent:'center'}}>
       <Feather name="package" size={16} color={t.accent}/>
      </View>
     </Row>
     <Title color="text">{activeCount}</Title>
    </Pressable>
   </Row>:<Body role="status" color="muted">{summary===null?'تعذّر قراءة أعداد الطلبات. حدّث للمحاولة مجددًا.':'جارٍ قراءة أعداد الطلبات…'}</Body>}
   <View style={{height:1,backgroundColor:t.border,opacity:0.65}}/>
   <Stack flexDirection={wide?'row':'column'} alignItems={wide?'center':'stretch'} justifyContent="space-between" gap="sm">
    <Row gap="sm" flexWrap="wrap" alignItems="center">
     {summary?(pendingCount>0?<Button variant="primary" disabled={busy} onPress={onPendingOrders}>عرض الطلبات بانتظار القبول</Button>:
      activeCount>0?<Button variant="primary" disabled={busy} onPress={onActiveOrders}>عرض الطلبات الحالية</Button>:
      <Button variant="primary" disabled={busy} onPress={onOrders}>عرض جميع الطلبات</Button>):
      summary===null?<Button disabled={busy} onPress={onRefreshSummary}>إعادة قراءة الطلبات</Button>:null}
     {summary&&pendingCount>0&&activeCount>0?<Button variant="secondary" disabled={busy} onPress={onActiveOrders}>الطلبات الجارية</Button>:null}
    </Row>
    <Row gap="xs" flexWrap="wrap" alignItems="center">
     <Button compact variant="tonal" disabled={busy} onPress={()=>openCatalog(null)}>إدارة العروض</Button>
     <Button compact variant="tonal" disabled={busy} onPress={()=>openSettings('appearance')}>معاينة المظهر</Button>
     <Button compact variant="tonal" disabled={busy} onPress={()=>openSettings('operations')}>إعدادات الاستقبال</Button>
    </Row>
   </Stack>
   {summary?<Body size="caption" color="muted">آخر تحديث · {formatDate(summary.asOf)}</Body>:null}
  </View>
  <StoreOrderAttentionPanel client={client} session={session} storeId={storeId}
   revision={attentionRevision} active busy={busy} onLookup={onOrder}/>
  {(()=>{
   const tasks:{key:string;label:string;detail:string;count?:number;tone:'warning'|'danger'|'accent';icon:'inbox'|'alert-circle'|'trending-down'|'sliders';action:()=>void}[]=[];
   if(summary&&pendingCount>0)tasks.push({key:'pending-orders',label:'طلبات جديدة بانتظار القبول',detail:'راجع الطلبات واقبلها أو اعتذر عنها',count:pendingCount,tone:'accent',icon:'inbox',action:onPendingOrders});
   if(stockReview&&stockReview.empty>0)tasks.push({key:'empty-stock',label:'أصناف نفد مخزونها',detail:'حدّث الكمية لتعود للبيع',count:stockReview.empty,tone:'danger',icon:'alert-circle',action:()=>openCatalog('empty')});
   if(stockReview&&stockReview.low>0)tasks.push({key:'low-stock',label:'أصناف منخفضة المخزون',detail:'راجع الرصيد قبل نفاده',count:stockReview.low,tone:'warning',icon:'trending-down',action:()=>openCatalog('low')});
   const firstIntake=intake.actions.find(a=>a!=='suspended');
   if(firstIntake)tasks.push({key:`intake-${firstIntake}`,label:intakeLabels[firstIntake],
    detail:firstIntake==='offers'||firstIntake==='stock'||firstIntake==='orderability'?'إدارة العروض والمخزون':intakeLinks[firstIntake],
    count:intake.actions.length,tone:'warning',icon:'sliders',action:()=>openIntake(firstIntake)});
   if(tasks.length===0)return null;
   return <View testID="merchant-open-tasks" style={{backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,overflow:'hidden',...elevation.card}}>
    <Row alignItems="center" justifyContent="space-between" gap="sm" padding="lg">
     <SectionTitle>المهام المفتوحة</SectionTitle>
     <Badge tone="accent">{tasks.length}</Badge>
    </Row>
    {tasks.map(task=><Pressable key={task.key} accessibilityRole="button" accessibilityLabel={task.label} disabled={busy}
     onPress={task.action} style={({pressed})=>({minHeight:64,paddingVertical:spacing.md,paddingHorizontal:spacing.lg,
      borderTopWidth:1,borderTopColor:t.border,backgroundColor:pressed?t.tint:'transparent',
      flexDirection:'row',alignItems:'center',gap:spacing.md})}>
     <View style={{width:38,height:38,borderRadius:radii.control,alignItems:'center',justifyContent:'center',
      backgroundColor:task.tone==='danger'?t.dangerSurface:task.tone==='warning'?t.warningSurface:t.tint}}>
      <Feather name={task.icon} size={18} color={task.tone==='danger'?t.danger:task.tone==='warning'?t.warning:t.accent}/>
     </View>
     <Stack flex={1} gap="xxs">
      <Body emphasis="strong">{task.label}</Body>
      <Body size="caption" color="muted">{task.detail}</Body>
     </Stack>
     {task.count!==undefined?<Badge tone={task.tone}>{task.count}</Badge>:null}
     <Feather name="chevron-left" size={18} color={t.muted}/>
    </Pressable>)}
   </View>;
  })()}
  <Button variant="secondary" expanded={showDetails} onPress={()=>setShowDetails(v=>!v)}>
   {showDetails?'إخفاء تفاصيل المتجر':'تفاصيل المتجر والمخزون والإحصاءات'}</Button>
  {showDetails?<Card gap="sm">
   <SectionTitle>واجهة المتجر</SectionTitle>
   <Body color="muted">افتح إعدادات المظهر لمعاينة واجهة العميل وتعديل المسودة وإرسالها للمراجعة.</Body>
   <Button variant="secondary" disabled={busy} onPress={()=>openSettings('appearance')}>معاينة مظهر المتجر</Button>
  </Card>:null}
  {showDetails||intake.actions.length>0||profile===null||availability===null||readiness===null||readiness?.contactOnly?<Card testID="merchant-intake-status" padding="lg" gap="md">
   <Row alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>حالة استقبال الطلبات</SectionTitle></Stack>
    <Pressable accessibilityRole="button" accessibilityLabel="تحديث حالة الاستقبال" disabled={busy||profile===undefined||availability===undefined||readiness===undefined}
     onPress={()=>{setIntakeRevision(n=>n+1);setStockRevision(n=>n+1)}}
     style={{minWidth:controlMetrics.minWidth,minHeight:controlMetrics.minWidth,alignItems:'center',justifyContent:'center'}}>
     <Feather name="refresh-cw" size={20} color={t.accent}/>
    </Pressable>
   </Row>
   {profile===undefined||availability===undefined||readiness===undefined?<Body role="status" color="muted">جارٍ قراءة إعدادات الاستقبال…</Body>:null}
   {readiness===null?<Body role="alert" color="warning">تعذر التحقق من جاهزية العروض وحالة الاستقبال. حدّث الحالة للمحاولة مجددًا.</Body>:null}
   {readiness&&profile?.stage==='published'?<>
    {readiness.contactOnly?<Stack gap="xs">
     <Body role="status">المتجر منشور للتواصل فقط. إعدادات الطلب اختيارية في هذه الحالة.</Body>
     <Button compact variant="secondary" disabled={busy} onPress={()=>openSettings('details')}>إدارة إعدادات التواصل</Button>
    </Stack>:null}
   </>:null}
   {profile===null||availability===null?<Body role="alert" color="warning">{profile===null&&availability===null?'تعذّر التحقق من ملف المتجر وإعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.':profile===null?'تعذّر التحقق من ملف المتجر. حدّث الحالة للمحاولة مجددًا.':'تعذّر التحقق من إعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.'}</Body>:null}
   {intake.orderable?<Body role="status" color="success">يوجد عرض قابل للطلب حاليًا. تُراجع أهلية موقع العميل وطريقة الخدمة عند التأكيد.</Body>:null}
   {intake.actions.map(action=><Stack key={action} gap="xs">
     <Body role="status" color="warning">{intakeLabels[action]}</Body>
     {action==='operations'&&availability?.pauseReason?<Body color="muted">{availability.pauseReason}</Body>:null}
     {action!=='suspended'?<Button compact variant="ghost" disabled={busy}
      onPress={()=>openIntake(action)}>{action==='offers'||action==='stock'||action==='orderability'?'إدارة العروض والمخزون':intakeLinks[action]}</Button>:null}
     {action==='orderability'?<Button compact variant="ghost" disabled={busy}
      onPress={()=>openSettings('delivery')}>مراجعة طرق الخدمة</Button>:null}
    </Stack>)}
   {/* biome-ignore lint/complexity/useMathMinMax: ISO timestamp strings cannot use Math.min */}
   <Body size="caption" color="muted">{currentProfile?.receivedAt&&currentAvailability?.receivedAt?`وقت استلام آخر قراءة للإعدادات · ${formatDate(currentProfile.receivedAt<currentAvailability.receivedAt?currentProfile.receivedAt:currentAvailability.receivedAt)}. `:''}تُراجع صلاحية الأصناف والدفع وموقع العميل عند تأكيد الطلب.</Body>
  </Card>:null}
  {showDetails?<StorePerformance key={storeId} client={client} session={session} storeId={storeId} busy={busy} onOpenStock={openCatalog}
   onOpenOrders={filter=>{if(filter==='all')onOrders();else if(filter==='active')onActiveOrders();else if(filter==='pending')onPendingOrders();else onPastOrders()}}/>:null}
  {showDetails||stockReview&&(stockReview.empty+stockReview.low>0)?<Card testID="merchant-stock-review" padding="lg" gap="sm">
   <SectionTitle>مراجعة المخزون</SectionTitle>
   {stockReview===undefined?<Body role="status" color="muted">جارٍ قراءة إشارات المخزون…</Body>:
    stockReview===null?<Body role="status" color="warning">تعذّر قراءة إشارات المخزون الحالية.</Body>:<>
    {currentStock?.receivedAt?<Body size="caption" color="muted">وقت استلام قراءة المخزون · {formatDate(currentStock.receivedAt)}</Body>:null}
    {stockReview.empty+stockReview.low===0?<Body role="status" color="muted">لا توجد عروض تحتاج مراجعة المخزون حسب آخر قراءة.</Body>:null}
    {stockReview.empty>0?<Stack gap="xs">
     <Body role="status" color="warning">نفد مخزون {stockReview.empty} عروض حسب آخر قراءة.</Body>
     <Button variant="secondary" disabled={busy} onPress={()=>openCatalog('empty')}>عرض الأصناف النافدة</Button>
    </Stack>:null}
    {stockReview.low>0?<Stack gap="xs">
     <Body role="status" color="warning">مخزون {stockReview.low} عروض منخفض حسب آخر قراءة.</Body>
     <Button variant="secondary" disabled={busy} onPress={()=>openCatalog('low')}>عرض الأصناف منخفضة المخزون</Button>
    </Stack>:null}
   </>}
   <Button compact variant="ghost" disabled={busy||stockReview===undefined} onPress={()=>setStockRevision(n=>n+1)}>تحديث إشارات المخزون</Button>
  </Card>:null}
  {showDetails?<Card>
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>آخر الطلبات المعروضة</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy} onPress={onOrders}>عرض جميع الطلبات</Button>
   </Stack>
   {orders===null?<Stack gap="sm">
    <Body role="status" color="muted">جارٍ تحميل الطلبات…</Body>
    <SkeletonCard lines={2}/>
   </Stack>:orders==='unavailable'?<Banner tone="warning">تعذّر قراءة الطلبات الآن.</Banner>:
    rows.length===0?<EmptyState icon={<Feather name="clipboard" size={24} color={t.accent}/>} role="status" title="لا توجد طلبات معروضة لهذا المتجر."/>:rows.slice(0,5).map(order=>
     <Stack key={order.id} flexDirection="row" alignItems="center" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
      <Stack flex={1} gap="xs">
       <Body emphasis="strong">طلب رقم {order.id}</Body>
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <Badge tone={tones[order.status]}>{labels[order.status]}</Badge>
        <Body size="caption" color="muted">{order.items.length} أصناف</Body>
       </Row>
      </Stack>
      <Button compact variant="ghost" disabled={busy} onPress={()=>onOrder(order.id)}>عرض الطلب</Button>
     </Stack>)}
  </Card>:null}
 </Stack>;
}
