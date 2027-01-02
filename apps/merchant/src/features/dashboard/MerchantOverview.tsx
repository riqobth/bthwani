import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState,type ComponentProps} from 'react';
import {AppState,Pressable,ScrollView,useWindowDimensions,View} from 'react-native';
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
import type {WorkspaceSection} from './WorkspaceNavigation';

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

export function MerchantOverview({wide,orders,summary,attentionRevision,onRefreshSummary,busy,onOrders,onActiveOrders,onPendingOrders,onPastOrders,onOrder,client,session,storeId,onSettings,onOpenCatalog,onCatalogDenied,onNavigateSection}:{
 wide:boolean;orders:Order[]|'unavailable'|null;busy:boolean;onOrders:()=>void;onOrder:(id:number)=>void;
 summary:Awaited<ReturnType<ReturnType<typeof productClient>['storeOrderSummary']>>|null|undefined;onRefreshSummary:()=>void;onActiveOrders:()=>void;onPendingOrders:()=>void;onPastOrders:()=>void;
 attentionRevision:number;
 client:ReturnType<typeof productClient>;session:Session;storeId:number;
 onSettings:(section:StoreSettingsSection)=>Promise<boolean>;onOpenCatalog:(id:number|StockReviewFilter|null)=>Promise<boolean>;onCatalogDenied:()=>void;
 onNavigateSection?:(section:WorkspaceSection)=>void;
}){
 const t=useDesignTheme();
 const {width:windowWidth}=useWindowDimensions();
 const [slide,setSlide]=useState(0);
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
 const acceptedCount=summary?.accepted??0;
 const readyCount=summary?.ready??0;
 const activeCount=acceptedCount+readyCount;
 const totalFlowCount=pendingCount+acceptedCount+readyCount;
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
 return <Stack gap="md">
  {(()=>{
   const priority=
    summary&&pendingCount>0?{
     tone:'warning' as const,
     badge:'أولوية فورية',
     title:`لديك ${pendingCount} ${pendingCount===1?'طلب بانتظار قرارك':'طلبات بانتظار قرارك'} الآن`,
     subtitle:'الاستجابة السريعة ترفع رضا العملاء ومعدل قبول الطلبات.',
     cta:'راجع الطلبات الآن',
     icon:'inbox' as const,
     onAction:onPendingOrders,
    }:summary&&readyCount>0?{
     tone:'success' as const,
     badge:'جاهز للتسليم',
     title:`${readyCount} ${readyCount===1?'طلب جاهز للتسليم':'طلبات جاهزة للتسليم'} الآن`,
     subtitle:'تابع التسليم للعميل أو الكابتن دون تأخير.',
     cta:'عرض الطلبات الجارية',
     icon:'check-circle' as const,
     onAction:onActiveOrders,
    }:stockReview&&stockReview.empty>0?{
     tone:'danger' as const,
     badge:'تنبيه مخزون',
     title:`نفد مخزون ${stockReview.empty} ${stockReview.empty===1?'صنف':'أصناف'} من عروضك`,
     subtitle:'حدّث الكميات لتعود الأصناف للظهور والطلب فورًا.',
     cta:'تحديث المخزون',
     icon:'alert-circle' as const,
     onAction:()=>openCatalog('empty'),
    }:intake.actions.find(a=>a!=='suspended')?(()=>{
     const first=intake.actions.find(a=>a!=='suspended')!;
     return {
      tone:'warning' as const,
      badge:'إعداد مطلوب',
      title:intakeLabels[first],
      subtitle:'أكمل هذا الإجراء ليتمكن العملاء من الطلب دون عوائق.',
      cta:first==='offers'||first==='stock'||first==='orderability'?'إدارة العروض والمخزون':intakeLinks[first],
      icon:'sliders' as const,
      onAction:()=>openIntake(first),
     };
    })():{
     tone:'brand' as const,
     badge:'الوضع ممتاز',
     title:'متجرك يعمل بسلاسة ويستقبل الطلبات',
     subtitle:'لا توجد عوائق تشغيلية أو طلبات معلقة حاليًا.',
     cta:'عرض جميع الطلبات',
     icon:'zap' as const,
     onAction:onOrders,
    };
   const isBrand=priority.tone==='brand';
   const bg=isBrand?t.brand:priority.tone==='danger'?t.dangerSurface:priority.tone==='warning'?t.warningSurface:t.successSurface;
   const fg=isBrand?t.onBrand:priority.tone==='danger'?t.danger:priority.tone==='warning'?t.warning:t.success;
   const sub=isBrand?t.onBrandMuted:t.muted;
   const checks=[
    {key:'publish',label:'النشر',ok:profile?.stage==='published',onPress:()=>openSettings('details')},
    {key:'intake',label:'الاستقبال',ok:!!availability&&!intake.actions.includes('operations')&&!intake.actions.includes('hours'),onPress:()=>openSettings('operations')},
    {key:'delivery',label:'طرق الخدمة',ok:!intake.actions.includes('delivery'),onPress:()=>openSettings('delivery')},
    {key:'stock',label:'المخزون',ok:stockReview?stockReview.empty===0:false,onPress:()=>openCatalog('empty')},
    {key:'orderable',label:'قابلية الطلب',ok:!intake.actions.includes('offers')&&!intake.actions.includes('stock')&&!intake.actions.includes('orderability')&&(readiness?readiness.orderable:profile?.stage!=='published'),onPress:()=>openCatalog(null)},
   ];
   const readyScore=Math.round((checks.filter(c=>c.ok).length/checks.length)*100);
   const share=(n:number)=>totalFlowCount>0?Math.round((n/totalFlowCount)*100):0;
   const quickTiles:{key:string;label:string;icon:ComponentProps<typeof Feather>['name'];badge?:number;warn?:boolean;onPress:()=>void}[]=[
    {key:'orders',label:'الطلبات',icon:'clipboard',badge:pendingCount>0?pendingCount:undefined,onPress:onOrders},
    {key:'catalog',label:'المنتجات',icon:'box',onPress:()=>openCatalog(null)},
    {key:'promotions',label:'العروض',icon:'tag',onPress:()=>{if(onNavigateSection)onNavigateSection('promotions');else openCatalog(null)}},
    {key:'stock',label:'المخزون',icon:'layers',warn:!!(stockReview&&stockReview.empty>0),onPress:()=>openCatalog(stockReview?.empty?'empty':stockReview?.low?'low':null)},
    {key:'appearance',label:'المظهر',icon:'layout',onPress:()=>openSettings('appearance')},
    {key:'reports',label:'التقارير',icon:'bar-chart-2',onPress:()=>setShowDetails(true)},
    {key:'delivery',label:'التوصيل',icon:'truck',onPress:()=>openSettings('delivery')},
    {key:'finance',label:'المالية',icon:'credit-card',onPress:()=>{if(onNavigateSection)onNavigateSection('finance');else openSettings('details')}},
    {key:'staff',label:'الموظفون',icon:'users',onPress:()=>{if(onNavigateSection)onNavigateSection('staff');else openSettings('details')}},
   ];
   if(!wide){
    const cardW=Math.max(256,Math.min(340,windowWidth-spacing.lg*2));
    const snapStep=cardW+spacing.sm;
    const alertCount=(stockReview?.empty??0)+(stockReview?.low??0)+intake.actions.filter(a=>a!=='suspended').length;
    return <Stack gap="md">
     <Pressable accessibilityRole="button" accessibilityLabel={priority.title} disabled={busy} onPress={priority.onAction}
      style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:spacing.sm,minHeight:44,
       paddingHorizontal:spacing.md,paddingVertical:spacing.xs,borderRadius:radii.medium,
       borderWidth:1,borderColor:isBrand?t.border:fg,backgroundColor:pressed?t.control:bg})}>
      <Feather name={priority.icon} size={16} color={fg} accessible={false}/>
      <View style={{flex:1}}><Body size="caption" emphasis="strong" color={isBrand?'onBrand':priority.tone}>{priority.title}</Body></View>
      <Feather name="arrow-left" size={15} color={fg} accessible={false}/>
     </Pressable>
     <Stack gap="xs">
      <ScrollView horizontal showsHorizontalScrollIndicator={false} snapToInterval={snapStep} decelerationRate="fast"
       contentContainerStyle={{gap:spacing.sm}}
       onMomentumScrollEnd={e=>{
        const idx=Math.round(e.nativeEvent.contentOffset.x/snapStep);
        setSlide(Math.max(0,Math.min(2,idx)));
       }}>
       <View testID="merchant-current-orders" style={{width:cardW,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,overflow:'hidden',...elevation.raised}}>
        <View style={{height:4,backgroundColor:t.action}}/>
        <Stack padding="md" gap="sm">
         <Row alignItems="center" justifyContent="space-between">
          <Body emphasis="strong">مسار الطلبات الحيّ</Body>
          <Pressable accessibilityRole="button" accessibilityLabel="تحديث أعداد الطلبات" disabled={busy||summary===undefined} onPress={onRefreshSummary}>
           <Feather name="refresh-cw" size={14} color={t.muted}/>
          </Pressable>
         </Row>
         {summary?<>
          <Row gap="xs">
           <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${pendingCount} طلبات بانتظار القبول`} disabled={busy} onPress={onPendingOrders}
            style={{flex:1,alignItems:'center',paddingVertical:spacing.xs,borderRadius:radii.control,backgroundColor:pendingCount>0?t.warningSurface:t.canvas}}>
            <Title color={pendingCount>0?'warning':'text'}>{pendingCount}</Title>
            <Body size="caption" color={pendingCount>0?'warning':'muted'}>انتظار</Body>
           </Pressable>
           <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${acceptedCount} طلبات قيد التحضير`} disabled={busy} onPress={onActiveOrders}
            style={{flex:1,alignItems:'center',paddingVertical:spacing.xs,borderRadius:radii.control,backgroundColor:acceptedCount>0?t.tint:t.canvas}}>
            <Title color={acceptedCount>0?'accent':'text'}>{acceptedCount}</Title>
            <Body size="caption" color={acceptedCount>0?'accent':'muted'}>تحضير</Body>
           </Pressable>
           <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${readyCount} طلبات جاهزة للتسليم`} disabled={busy} onPress={onActiveOrders}
            style={{flex:1,alignItems:'center',paddingVertical:spacing.xs,borderRadius:radii.control,backgroundColor:readyCount>0?t.successSurface:t.canvas}}>
            <Title color={readyCount>0?'success':'text'}>{readyCount}</Title>
            <Body size="caption" color={readyCount>0?'success':'muted'}>جاهز</Body>
           </Pressable>
          </Row>
          <View style={{flexDirection:'row',height:6,borderRadius:radii.pill,overflow:'hidden',backgroundColor:t.control,gap:totalFlowCount>0?2:0}}>
           {pendingCount>0?<View style={{flex:pendingCount,backgroundColor:t.warning}}/>:null}
           {acceptedCount>0?<View style={{flex:acceptedCount,backgroundColor:t.accent}}/>:null}
           {readyCount>0?<View style={{flex:readyCount,backgroundColor:t.success}}/>:null}
          </View>
         </>:<Body size="caption" role="status" color="muted">{summary===null?'تعذّر قراءة أعداد الطلبات.':'جارٍ قراءة أعداد الطلبات…'}</Body>}
        </Stack>
       </View>
       <View style={{width:cardW,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.md,gap:spacing.sm,...elevation.raised}}>
        <Row alignItems="center" justifyContent="space-between">
         <Body emphasis="strong">جاهزية المتجر</Body>
         <Badge tone={readyScore===100?'success':readyScore>=60?'accent':'warning'}>{readyScore}%</Badge>
        </Row>
        <View style={{height:6,borderRadius:radii.pill,backgroundColor:t.control,overflow:'hidden'}}>
         <View style={{width:`${readyScore}%`,height:'100%',borderRadius:radii.pill,backgroundColor:readyScore===100?t.success:readyScore>=60?t.accent:t.warning}}/>
        </View>
        <Row gap="xs" flexWrap="wrap">
         {checks.map(check=><Pressable key={check.key} accessibilityRole="button" accessibilityLabel={check.label} disabled={busy} onPress={check.onPress}
          style={{flexDirection:'row',alignItems:'center',gap:4,paddingHorizontal:spacing.sm,paddingVertical:4,borderRadius:radii.pill,
           backgroundColor:check.ok?t.successSurface:t.warningSurface}}>
          <Feather name={check.ok?'check':'alert-triangle'} size={11} color={check.ok?t.success:t.warning}/>
          <Body size="caption" color={check.ok?'success':'warning'} emphasis="strong">{check.label}</Body>
         </Pressable>)}
        </Row>
       </View>
       <View style={{width:cardW,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.md,gap:spacing.sm,...elevation.raised}}>
        <Row alignItems="center" justifyContent="space-between">
         <Body emphasis="strong">تنبيهات التشغيل</Body>
         <Badge tone={alertCount>0?'warning':'success'}>{alertCount>0?alertCount:'سليم'}</Badge>
        </Row>
        {alertCount===0?<Body size="caption" color="muted">لا توجد عوائق تشغيلية أو تنبيهات مخزون حاليًا.</Body>:
         <Stack gap="xs">
          {stockReview&&stockReview.empty>0?<Body size="caption" color="danger">{`نفد مخزون ${stockReview.empty} أصناف.`}</Body>:null}
          {stockReview&&stockReview.low>0?<Body size="caption" color="warning">{`مخزون ${stockReview.low} أصناف منخفض.`}</Body>:null}
          {intake.actions.filter(a=>a!=='suspended').slice(0,2).map(action=><Body key={action} size="caption" color="warning">{intakeLabels[action]}</Body>)}
         </Stack>}
       </View>
      </ScrollView>
      <Row justifyContent="center" gap="xs">
       {[0,1,2].map(dot=><View key={dot} style={{width:slide===dot?18:6,height:6,borderRadius:3,backgroundColor:slide===dot?t.action:t.border}}/>)}
      </Row>
     </Stack>
     <Stack gap="sm">
      {[0,3,6].map(start=><Row key={start} gap="sm">
       {quickTiles.slice(start,start+3).map(tile=><Pressable key={tile.key} accessibilityRole="button" accessibilityLabel={tile.label} disabled={busy} onPress={tile.onPress}
        style={({pressed})=>({flex:1,minHeight:76,paddingVertical:spacing.sm,paddingHorizontal:spacing.xs,
         borderRadius:radii.card,borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.tint:t.surface,
         alignItems:'center',justifyContent:'center',gap:spacing.xs,...elevation.card})}>
        {tile.badge?<View style={{position:'absolute',top:6,start:6,minWidth:18,height:18,borderRadius:9,paddingHorizontal:4,backgroundColor:t.action,alignItems:'center',justifyContent:'center'}}>
         <Body size="caption" color="onAction" emphasis="strong">{tile.badge}</Body>
        </View>:tile.warn?<View style={{position:'absolute',top:8,start:8,width:8,height:8,borderRadius:4,backgroundColor:t.danger}}/>:null}
        <Feather name={tile.icon} size={20} color={t.text} accessible={false}/>
        <Body size="caption" emphasis="strong">{tile.label}</Body>
       </Pressable>)}
      </Row>)}
     </Stack>
     <StoreOrderAttentionPanel client={client} session={session} storeId={storeId}
      revision={attentionRevision} active busy={busy} onLookup={onOrder}/>
     <Row justifyContent="flex-start">
      <Button compact variant="tonal" expanded={showDetails} onPress={()=>setShowDetails(v=>!v)}>
       {showDetails?'إخفاء التفاصيل والإحصاءات':'المزيد: الإحصاءات وتفاصيل المتجر'}
      </Button>
     </Row>
     {showDetails?<StorePerformance key={storeId} client={client} session={session} storeId={storeId} busy={busy} onOpenStock={openCatalog}
      onOpenOrders={filter=>{if(filter==='all')onOrders();else if(filter==='active')onActiveOrders();else if(filter==='pending')onPendingOrders();else onPastOrders()}}/>:null}
    </Stack>;
   }
   return <>
    <View style={{backgroundColor:bg,borderRadius:radii.card,paddingHorizontal:spacing.lg,paddingVertical:spacing.md,
     borderWidth:isBrand?0:1,borderColor:t.border,...elevation.raised,
     flexDirection:wide?'row':'column',alignItems:wide?'center':'stretch',gap:spacing.md}}>
     <Row alignItems="center" gap="md" flex={1}>
      <View style={{width:42,height:42,borderRadius:radii.control,backgroundColor:isBrand?t.onBrandOverlay:t.surface,alignItems:'center',justifyContent:'center',...elevation.card}}>
       <Feather name={priority.icon} size={20} color={fg}/>
      </View>
      <Stack flex={1} gap="xxs">
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <View style={{paddingHorizontal:spacing.sm,paddingVertical:2,borderRadius:radii.pill,backgroundColor:isBrand?t.onBrandSurface:t.surface}}>
         <Body size="caption" color={isBrand?'onBrand':priority.tone} emphasis="strong">{priority.badge}</Body>
        </View>
        {summary?<Body size="caption" color={sub===t.onBrandMuted?'onBrandSubtle':'muted'}>{formatDate(summary.asOf)}</Body>:null}
       </Row>
       <SectionTitle color={isBrand?'onBrand':'text'}>{priority.title}</SectionTitle>
      </Stack>
     </Row>
     <Stack gap="xs" width={wide?undefined:'100%'}>
      <Pressable accessibilityRole="button" accessibilityLabel={priority.cta} disabled={busy} onPress={priority.onAction}
       style={({pressed})=>({minHeight:42,paddingHorizontal:spacing.lg,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
        flexDirection:'row',gap:spacing.xs,opacity:pressed?0.9:1,...elevation.card,
        backgroundColor:isBrand?t.surface:t.action})}>
       <Body size="caption" emphasis="strong" color={isBrand?'brand':'onAction'}>{priority.cta}</Body>
       <Feather name="arrow-left" size={14} color={isBrand?t.brand:t.onAction}/>
      </Pressable>
      <Row gap="xs" alignItems="center">
       <Pressable accessibilityRole="button" accessibilityLabel="إدارة العروض" disabled={busy} onPress={()=>openCatalog(null)}
        style={({pressed})=>({flex:wide?undefined:1,minHeight:36,paddingHorizontal:spacing.md,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
         backgroundColor:isBrand?(pressed?t.onBrandOverlay:t.onBrandSurface):(pressed?t.control:t.surface)})}>
        <Body size="caption" emphasis="strong" color={isBrand?'onBrand':'text'}>العروض</Body>
       </Pressable>
       <Pressable accessibilityRole="button" accessibilityLabel="معاينة المظهر" disabled={busy} onPress={()=>openSettings('appearance')}
        style={({pressed})=>({flex:wide?undefined:1,minHeight:36,paddingHorizontal:spacing.md,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
         backgroundColor:isBrand?(pressed?t.onBrandOverlay:t.onBrandSurface):(pressed?t.control:t.surface)})}>
        <Body size="caption" emphasis="strong" color={isBrand?'onBrand':'text'}>المظهر</Body>
       </Pressable>
       <Pressable accessibilityRole="button" accessibilityLabel="تحديث أعداد الطلبات" disabled={busy||summary===undefined}
        onPress={onRefreshSummary}
        style={({pressed})=>({width:36,height:36,borderRadius:radii.pill,
         backgroundColor:isBrand?(pressed?t.onBrandOverlay:t.onBrandSurface):(pressed?t.control:t.surface),
         alignItems:'center',justifyContent:'center',opacity:busy||summary===undefined?0.5:1})}>
        <Feather name="refresh-cw" size={14} color={fg}/>
       </Pressable>
      </Row>
     </Stack>
    </View>
    <Stack flexDirection={wide?'row':'column'} gap="md" alignItems="stretch">
     <Stack flex={wide?1.35:undefined} gap="md">
      <View testID="merchant-current-orders" style={{backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.lg,gap:spacing.sm,...elevation.raised}}>
       <Row alignItems="center" justifyContent="space-between" gap="sm">
        <Stack gap="xxs">
         <SectionTitle>مسار الطلبات الحيّ</SectionTitle>
         <Body size="caption" color="muted">{summary?`${totalFlowCount} طلب نشط في الدورة الحالية`:'جارٍ قراءة أعداد الطلبات…'}</Body>
        </Stack>
        <Button compact variant="ghost" disabled={busy} onPress={onOrders}>الكل</Button>
       </Row>
       {summary?<>
        <View style={{flexDirection:'row',height:8,borderRadius:radii.pill,overflow:'hidden',backgroundColor:t.control,gap:totalFlowCount>0?2:0}}>
         {pendingCount>0?<View style={{flex:pendingCount,backgroundColor:t.warning}}/>:null}
         {acceptedCount>0?<View style={{flex:acceptedCount,backgroundColor:t.accent}}/>:null}
         {readyCount>0?<View style={{flex:readyCount,backgroundColor:t.success}}/>:null}
        </View>
        <Row gap="sm" flexWrap="wrap">
         <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${pendingCount} طلبات بانتظار القبول`} disabled={busy} onPress={onPendingOrders}
          style={({pressed})=>({flex:1,minWidth:96,padding:spacing.md,borderRadius:radii.medium,borderWidth:1,borderColor:pendingCount>0?t.warningSurface:t.border,backgroundColor:pressed?t.control:pendingCount>0?t.warningSurface:t.canvas,gap:2,...elevation.card})}>
          <Row alignItems="center" justifyContent="space-between">
           <Body size="caption" color={pendingCount>0?'warning':'muted'} emphasis="strong">انتظار</Body>
           <Body size="caption" color="muted">{share(pendingCount)}%</Body>
          </Row>
          <Title color={pendingCount>0?'warning':'text'}>{pendingCount}</Title>
         </Pressable>
         <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${acceptedCount} طلبات قيد التحضير`} disabled={busy} onPress={onActiveOrders}
          style={({pressed})=>({flex:1,minWidth:96,padding:spacing.md,borderRadius:radii.medium,borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.control:acceptedCount>0?t.tint:t.canvas,gap:2,...elevation.card})}>
          <Row alignItems="center" justifyContent="space-between">
           <Body size="caption" color={acceptedCount>0?'accent':'muted'} emphasis="strong">تحضير</Body>
           <Body size="caption" color="muted">{share(acceptedCount)}%</Body>
          </Row>
          <Title color={acceptedCount>0?'accent':'text'}>{acceptedCount}</Title>
         </Pressable>
         <Pressable accessibilityRole="button" accessibilityLabel={`عرض ${readyCount} طلبات جاهزة للتسليم`} disabled={busy} onPress={onActiveOrders}
          style={({pressed})=>({flex:1,minWidth:96,padding:spacing.md,borderRadius:radii.medium,borderWidth:1,borderColor:readyCount>0?t.successSurface:t.border,backgroundColor:pressed?t.control:readyCount>0?t.successSurface:t.canvas,gap:2,...elevation.card})}>
          <Row alignItems="center" justifyContent="space-between">
           <Body size="caption" color={readyCount>0?'success':'muted'} emphasis="strong">جاهز</Body>
           <Body size="caption" color="muted">{share(readyCount)}%</Body>
          </Row>
          <Title color={readyCount>0?'success':'text'}>{readyCount}</Title>
         </Pressable>
        </Row>
       </>:<Body role="status" color="muted">{summary===null?'تعذّر قراءة أعداد الطلبات. حدّث للمحاولة مجددًا.':'جارٍ قراءة أعداد الطلبات…'}</Body>}
      </View>
      <StoreOrderAttentionPanel client={client} session={session} storeId={storeId}
       revision={attentionRevision} active busy={busy} onLookup={onOrder}/>
     </Stack>
     <Stack flex={wide?1:undefined} gap="md">
      <View style={{backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.lg,gap:spacing.sm,...elevation.raised}}>
       <Row alignItems="center" justifyContent="space-between" gap="sm">
        <Stack gap="xxs">
         <SectionTitle>جاهزية المتجر</SectionTitle>
         <Body size="caption" color="muted">{readyScore===100?'كل الإعدادات الأساسية مكتملة':'اضغط أي عنصر لإكماله'}</Body>
        </Stack>
        <Badge tone={readyScore===100?'success':readyScore>=50?'accent':'warning'}>{readyScore}%</Badge>
       </Row>
       <View style={{height:8,borderRadius:radii.pill,backgroundColor:t.control,overflow:'hidden'}}>
        <View style={{width:`${readyScore}%`,height:'100%',borderRadius:radii.pill,backgroundColor:readyScore===100?t.success:readyScore>=50?t.accent:t.warning}}/>
       </View>
       <Row gap="xs" flexWrap="wrap">
        {checks.map(check=><Pressable key={check.key} accessibilityRole="button" accessibilityLabel={check.label} disabled={busy} onPress={check.onPress}
         style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:6,paddingHorizontal:spacing.md,paddingVertical:spacing.xs,
          borderRadius:radii.pill,borderWidth:1,borderColor:check.ok?t.successSurface:t.warningSurface,
          backgroundColor:pressed?t.control:check.ok?t.successSurface:t.warningSurface})}>
         <Feather name={check.ok?'check':'alert-triangle'} size={13} color={check.ok?t.success:t.warning}/>
         <Body size="caption" color={check.ok?'success':'warning'} emphasis="strong">{check.label}</Body>
        </Pressable>)}
       </Row>
       {readiness&&profile?.stage==='published'?<Body size="caption" color="muted">
        {readiness.marketplace===true?'الظهور في السوق مفعّل':readiness.marketplace===false?'الظهور في السوق غير مفعّل':'لم يُحدد إذن الظهور في السوق'}
       </Body>:null}
      </View>
      {(()=>{
       const tasks:{key:string;label:string;detail:string;count?:number;tone:'warning'|'danger'|'accent';icon:'inbox'|'alert-circle'|'trending-down'|'sliders';action:()=>void}[]=[];
       if(stockReview&&stockReview.empty>0)tasks.push({key:'empty-stock',label:'أصناف نفد مخزونها',detail:'حدّث الكمية لتعود للبيع',count:stockReview.empty,tone:'danger',icon:'alert-circle',action:()=>openCatalog('empty')});
       if(stockReview&&stockReview.low>0)tasks.push({key:'low-stock',label:'أصناف منخفضة المخزون',detail:'راجع الرصيد قبل نفاده',count:stockReview.low,tone:'warning',icon:'trending-down',action:()=>openCatalog('low')});
       for(const action of intake.actions){
        if(action==='suspended')continue;
        tasks.push({key:`intake-${action}`,label:intakeLabels[action],
         detail:action==='offers'||action==='stock'||action==='orderability'?'إدارة العروض والمخزون':intakeLinks[action],
         tone:'warning',icon:'sliders',action:()=>openIntake(action)});
       }
       if(tasks.length===0)return null;
       return <View testID="merchant-open-tasks" style={{backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,overflow:'hidden',...elevation.raised}}>
        <Row alignItems="center" justifyContent="space-between" gap="sm" padding="md">
         <Body emphasis="strong">تنبيهات التشغيل</Body>
         <Badge tone="accent">{tasks.length}</Badge>
        </Row>
        {tasks.map(task=><Pressable key={task.key} accessibilityRole="button" accessibilityLabel={task.label} disabled={busy}
         onPress={task.action} style={({pressed})=>({minHeight:54,paddingVertical:spacing.sm,paddingHorizontal:spacing.md,
          borderTopWidth:1,borderTopColor:t.border,backgroundColor:pressed?t.tint:'transparent',
          flexDirection:'row',alignItems:'center',gap:spacing.sm})}>
         <View style={{width:34,height:34,borderRadius:radii.control,alignItems:'center',justifyContent:'center',
          backgroundColor:task.tone==='danger'?t.dangerSurface:task.tone==='warning'?t.warningSurface:t.tint}}>
          <Feather name={task.icon} size={16} color={task.tone==='danger'?t.danger:task.tone==='warning'?t.warning:t.accent}/>
         </View>
         <Stack flex={1} gap="xxs">
          <Body size="caption" emphasis="strong">{task.label}</Body>
          <Body size="caption" color="muted">{task.detail}</Body>
         </Stack>
         {task.count!==undefined?<Badge tone={task.tone}>{task.count}</Badge>:null}
         <Feather name="chevron-left" size={16} color={t.muted}/>
        </Pressable>)}
       </View>;
      })()}
     </Stack>
    </Stack>
   </>;
  })()}
  <Row justifyContent="flex-start">
   <Button compact variant="tonal" expanded={showDetails} onPress={()=>setShowDetails(v=>!v)}>
    {showDetails?'إخفاء التفاصيل والإحصاءات':'المزيد: الإحصاءات وتفاصيل المتجر'}
   </Button>
  </Row>
  {showDetails?<Card gap="sm">
   <SectionTitle>واجهة المتجر</SectionTitle>
   <Body color="muted">افتح إعدادات المظهر لمعاينة واجهة العميل وتعديل المسودة وإرسالها للمراجعة.</Body>
   <Button variant="secondary" disabled={busy} onPress={()=>openSettings('appearance')}>معاينة مظهر المتجر</Button>
  </Card>:null}
  {showDetails?<Card testID="merchant-intake-status" padding="lg" gap="md">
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
  {showDetails?<Card testID="merchant-stock-review" padding="lg" gap="sm">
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
