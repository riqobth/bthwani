import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {ServiceError} from '@bthwani/api-client';
import type {DraftProfile,Order,productClient,Session,StoreAvailability} from '@bthwani/api-client';
import {StorePerformance} from './StorePerformance';
import {Badge,Banner,Body,Button,Card,EmptyState,MetricTile,Row,SectionTitle,SkeletonCard,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {MerchantOverviewIntro} from './MerchantOverviewIntro';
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
};
const intakeLinks:Record<Exclude<IntakeAction,'review'>,string>={
 details:'فتح بيانات المتجر',operations:'إعداد استقبال الطلبات',hours:'مراجعة ساعات العمل',delivery:'إعداد طرق الخدمة والمناطق',
};

export function MerchantOverview({wide,activity,orders,summary,onRefreshSummary,busy,onOrders,onActiveOrders,onPendingOrders,onOrder,client,session,storeId,profile,availability,onSettings,onRefreshIntake,onOpenStock,onCatalogDenied}:{
 wide:boolean;activity:string;orders:Order[]|'unavailable'|null;busy:boolean;onOrders:()=>void;onOrder:(id:number)=>void;
 summary:Awaited<ReturnType<ReturnType<typeof productClient>['storeOrderSummary']>>|null|undefined;onRefreshSummary:()=>void;onActiveOrders:()=>void;onPendingOrders:()=>void;
 client:ReturnType<typeof productClient>;session:Session;storeId:number;profile:DraftProfile|null;availability:StoreAvailability|null;
 onSettings:(section:StoreSettingsSection)=>void;onRefreshIntake:()=>void;onOpenStock:(id:number|StockReviewFilter)=>Promise<boolean>;onCatalogDenied:()=>void;
}){
 const t=useDesignTheme();
 const formatDate=useProductDateTime();
 const intake=storeIntakeStatus(profile,availability);
 const bakery=/مخبز|مخابز|أفران|فرن/.test(activity);
 const rows=Array.isArray(orders)?orders:[];
 const pendingCount=summary?.pending??0;
 const activeCount=summary?summary.accepted+summary.ready:0;
 const [stockRevision,setStockRevision]=useState(0);
 const [stockRead,setStockRead]=useState<{client:typeof client;session:Session;storeId:number;revision:number;counts:ReturnType<typeof stockReviewCounts>|null;receivedAt?:string}>();
 useEffect(()=>{
  let live=true;
  const publish=(counts:ReturnType<typeof stockReviewCounts>|null)=>{
   if(live)setStockRead({client,session,storeId,revision:stockRevision,counts,receivedAt:counts?new Date().toISOString():undefined});
  };
  void client.items(session,storeId).then(items=>publish(stockReviewCounts(items)),error=>{
   if(live&&error instanceof ServiceError&&[401,403,404].includes(error.status))onCatalogDenied();
   publish(null);
  });
  return ()=>{live=false};
 },[client,session,storeId,stockRevision,onCatalogDenied]);
 const currentStock=stockRead?.client===client&&stockRead.session===session&&stockRead.storeId===storeId&&stockRead.revision===stockRevision?stockRead:undefined;
 const stockReview=currentStock?.counts;
 function openStock(target:number|StockReviewFilter){
  void onOpenStock(target).then(opened=>{if(!opened)setStockRevision(n=>n+1)});
 }
 return <Stack gap="lg">
  <MerchantOverviewIntro wide={wide} bakery={bakery}/>
  <Card testID="merchant-intake-status" padding="lg" gap="md">
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <Stack flex={1}><SectionTitle>حالة استقبال الطلبات</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy} onPress={onRefreshIntake}>تحديث حالة الاستقبال</Button>
   </Row>
   {intake===null?<Body role="status" color="muted">تعذّر التحقق من إعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.</Body>:
    intake.length===0?<Body role="status" color="success">تسمح إعدادات الاستقبال الحالية بطلبات جديدة.</Body>:
    intake.map(action=><Stack key={action} gap="xs">
     <Body role="status" color="warning">{intakeLabels[action]}</Body>
     {action==='operations'&&availability?.pauseReason?<Body color="muted">{availability.pauseReason}</Body>:null}
     {action!=='review'?<Button compact variant="ghost" disabled={busy}
      onPress={()=>onSettings(action)}>{intakeLinks[action]}</Button>:null}
    </Stack>)}
   <Body size="caption" color="muted">حسب آخر قراءة للإعدادات. تُراجع صلاحية الأصناف والدفع وموقع العميل عند تأكيد الطلب.</Body>
  </Card>
  <Card testID="merchant-current-orders" padding="lg" gap="md">
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <Stack flex={1}><SectionTitle>الطلبات الحالية</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy} onPress={onRefreshSummary}>تحديث أعداد الطلبات</Button>
   </Row>
   {summary?<><Row gap="md" flexWrap="wrap">
    <MetricTile label="بانتظار القبول" value={pendingCount} tone={pendingCount>0?'warning':'neutral'}/>
    <MetricTile label="قيد التجهيز والتسليم" value={activeCount} tone={activeCount>0?'accent':'neutral'}/>
   </Row>
   <Body size="caption" color="muted">جميع طلبات المتجر الحالية · {formatDate(summary.asOf)}</Body>
   <Row gap="sm" flexWrap="wrap">
    {pendingCount>0?<Button variant="secondary" disabled={busy} onPress={onPendingOrders}>عرض الطلبات بانتظار القبول</Button>:null}
    <Button variant="secondary" disabled={busy} onPress={onActiveOrders}>عرض الطلبات الحالية</Button>
   </Row></>:
    <Body role="status" color="muted">{summary===null?'تعذّر قراءة أعداد الطلبات. حدّث للمحاولة مجددًا.':'جارٍ قراءة أعداد الطلبات…'}</Body>}
  </Card>
  <StorePerformance key={storeId} client={client} session={session} storeId={storeId} busy={busy} onOpenStock={openStock}/>
  <Card testID="merchant-stock-review" padding="lg" gap="sm">
   <SectionTitle>مراجعة المخزون</SectionTitle>
   {stockReview===undefined?<Body role="status" color="muted">جارٍ قراءة إشارات المخزون…</Body>:
    stockReview===null?<Body role="status" color="warning">تعذّر قراءة إشارات المخزون الحالية.</Body>:<>
    {currentStock?.receivedAt?<Body size="caption" color="muted">وقت استلام قراءة المخزون · {formatDate(currentStock.receivedAt)}</Body>:null}
    {stockReview.empty+stockReview.low===0?<Body role="status" color="muted">لا توجد عروض تحتاج مراجعة المخزون حسب آخر قراءة.</Body>:null}
    {stockReview.empty>0?<Stack gap="xs">
     <Body role="status" color="warning">نفد مخزون {stockReview.empty} عروض حسب آخر قراءة.</Body>
     <Button variant="secondary" disabled={busy} onPress={()=>openStock('empty')}>عرض الأصناف النافدة</Button>
    </Stack>:null}
    {stockReview.low>0?<Stack gap="xs">
     <Body role="status" color="warning">مخزون {stockReview.low} عروض منخفض حسب آخر قراءة.</Body>
     <Button variant="secondary" disabled={busy} onPress={()=>openStock('low')}>عرض الأصناف منخفضة المخزون</Button>
    </Stack>:null}
   </>}
   <Button compact variant="ghost" disabled={busy||stockReview===undefined} onPress={()=>setStockRevision(n=>n+1)}>تحديث إشارات المخزون</Button>
  </Card>
  <Card>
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
  </Card>
 </Stack>;
}
