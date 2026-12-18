import {Image,View,useWindowDimensions} from 'react-native';
import type {Order} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;
const bakeryImage=require('../../../assets/bakery-dashboard.png');

export function MerchantOverview({wide,activity,orders,busy,onOrders,onOrder}:{wide:boolean;activity:string;orders:Order[]|'unavailable'|null;busy:boolean;onOrders:()=>void;onOrder:(id:number)=>void}){
 const t=useDesignTheme();
 const {width,fontScale}=useWindowDimensions();
 const compact=width/Math.max(1,fontScale)<540;
 const bakery=/مخبز|مخابز|أفران|فرن/.test(activity);
 const rows=Array.isArray(orders)?orders:[];
 const counts=[['طلبات الصفحة الحالية',rows.length],['بانتظار القبول',rows.filter(o=>o.status==='pending').length],['قيد التحضير',rows.filter(o=>o.status==='accepted').length]] as const;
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
  {Array.isArray(orders)?compact?
   <Stack testID="merchant-overview-counts" background="surface" radius="control" padding="md" gap="sm">
    {counts.map(([label,count],index)=><Stack key={label} flexDirection="row" alignItems="center" gap="sm"
     borderTopWidth={index?1:0} borderColor="border" padding="sm">
     <Stack flex={1}><Body color="muted">{label}</Body></Stack><SectionTitle>{count}</SectionTitle>
    </Stack>)}
   </Stack>:
   <Stack testID="merchant-overview-counts" flexDirection="row" gap="md">
    {counts.map(([label,count])=><Stack key={label} flex={1} background="surface" radius="control" padding="lg" gap="xs">
     <Body color="muted">{label}</Body><SectionTitle>{count}</SectionTitle>
    </Stack>)}
   </Stack>:null}
  {Array.isArray(orders)&&rows.length>0?<Stack background="surface" radius="control" padding="lg" gap="md">
   <SectionTitle>توزيع طلبات الصفحة</SectionTitle>
   <View style={{height:18,flexDirection:'row',borderRadius:9,overflow:'hidden',backgroundColor:t.control}}>
    {(['pending','accepted','ready','completed','cancelled','rejected'] as const).map((status,index)=>{
     const count=rows.filter(o=>o.status===status).length;
     return count?<View key={status} style={{flex:count,backgroundColor:[t.warning,t.accent,t.success,t.info,t.muted,t.danger][index]}}/>:null;
    })}
   </View>
   <Stack flexDirection="row" flexWrap="wrap" gap="md">
    {(['pending','accepted','ready','completed','cancelled','rejected'] as const).filter(status=>rows.some(o=>o.status===status)).map(status=>
     <Body key={status} color="muted">{labels[status]} · {rows.filter(o=>o.status===status).length}</Body>)}
   </Stack>
  </Stack>:null}
  <Stack background="surface" radius="control" padding="lg" gap="md">
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>آخر الطلبات المعروضة</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy} onPress={onOrders}>عرض جميع الطلبات</Button>
   </Stack>
   {orders==='unavailable'?<Body color="warning">تعذّر قراءة الطلبات الآن.</Body>:
    rows.length===0?<Body color="muted">لا توجد طلبات معروضة لهذا المتجر.</Body>:rows.slice(0,5).map(order=>
     <Stack key={order.id} flexDirection="row" alignItems="center" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
      <Stack flex={1} gap="xs">
       <Body emphasis="strong">طلب رقم {order.id}</Body>
       <Body color="muted">{labels[order.status]} · {order.items.length} أصناف</Body>
      </Stack>
      <Button compact variant="ghost" disabled={busy} onPress={()=>onOrder(order.id)}>عرض الطلب</Button>
     </Stack>)}
  </Stack>
 </Stack>;
}
