import {Image,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import type {DraftProfile,Order,productClient,Session,StoreAvailability} from '@bthwani/api-client';
import {StorePerformance} from './StorePerformance';
import {Badge,Banner,Body,Button,Card,EmptyState,MetricTile,Row,SectionTitle,SkeletonCard,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {storeIntakeStatus,type IntakeAction} from './store-intake-status';
import type {StoreSettingsSection} from './StoreSettingsNavigation';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;
const tones={pending:'warning',accepted:'accent',ready:'accent',completed:'success',cancelled:'neutral',rejected:'danger'} as const;
const bakeryImage=require('../../../assets/bakery-dashboard.png');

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

export function MerchantOverview({wide,activity,orders,busy,onOrders,onOrder,client,session,storeId,profile,availability,onSettings,onRefreshIntake}:{
 wide:boolean;activity:string;orders:Order[]|'unavailable'|null;busy:boolean;onOrders:()=>void;onOrder:(id:number)=>void;
 client:ReturnType<typeof productClient>;session:Session;storeId:number;profile:DraftProfile|null;availability:StoreAvailability|null;
 onSettings:(section:StoreSettingsSection)=>void;onRefreshIntake:()=>void
}){
 const t=useDesignTheme();
 const intake=storeIntakeStatus(profile,availability);
 const bakery=/مخبز|مخابز|أفران|فرن/.test(activity);
 const rows=Array.isArray(orders)?orders:[];
 const pendingCount=rows.filter(o=>o.status==='pending').length;
 const activeCount=rows.filter(o=>o.status==='accepted'||o.status==='ready').length;
 return <Stack gap="lg">
  <View style={{backgroundColor:t.surface,borderRadius:18,overflow:'hidden',flexDirection:wide?'row':'column'}}>
   <Stack flex={1} padding="lg" gap="xs">
    <Title>نظرة عامة</Title>
    <Body emphasis="strong">مرحباً بك في بثواني للتجار</Body>
    <Body color="muted">تابع طلبات متجرك من هنا.</Body>
   </Stack>
   {bakery?<Image source={bakeryImage} resizeMode="cover" accessibilityLabel="صورة توضيحية لمخبز"
    style={{width:wide?'42%':'100%',height:wide?144:90}}/>:null}
  </View>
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
  {Array.isArray(orders)?<Row gap="md" flexWrap="wrap">
   <MetricTile label="بانتظار القبول" value={pendingCount} tone={pendingCount>0?'warning':'neutral'}/>
   <MetricTile label="قيد التجهيز" value={activeCount} tone={activeCount>0?'accent':'neutral'}/>
   <MetricTile label="إجمالي المعروض" value={rows.length} tone="neutral"/>
  </Row>:null}
  <StorePerformance key={storeId} client={client} session={session} storeId={storeId}/>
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
