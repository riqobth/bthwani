import {type ActiveServiceArea,type PublishedStore} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Row,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';
import {Image,Pressable,View,useWindowDimensions} from 'react-native';
import {type StoreCarts} from '../cart/cart';
import {acceptsOrders,supportsDelivery,type StoreFilters} from './store-search';

const illustration=require('../../../assets/market-illustration.png');
type Icon=React.ComponentProps<typeof Feather>['name'];
function activityIcon(activity:string):Icon{
 if(/مخبز|مخابز|حلويات|فرن/.test(activity))return 'coffee';
 if(/مطعم|مأكولات/.test(activity))return 'shopping-bag';
 if(/خضار|فواكه/.test(activity))return 'sun';
 if(/سوبر|بقالة|ماركت/.test(activity))return 'shopping-cart';
 if(/صيدلية/.test(activity))return 'plus-circle';
 return 'grid';
}

export function MarketplaceResults({allStores,stores,serviceAreas,carts,query,busy,filters,onFilters,onQuery,onOpen,onRefresh,refreshing}:{
 onRefresh:()=>void;refreshing:boolean;allStores:PublishedStore[];filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];carts:StoreCarts;query:string;busy:boolean;
 onQuery:(value:string)=>void;onOpen:(id:number)=>void;
}){
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const t=useDesignTheme();
 const categories=[...new Set(allStores.map(s=>s.activity).filter(Boolean))];
 const methodLabel=filters.method==='pickup'?'استلام':filters.method==='delivery'?'توصيل':'';
 const selectedArea=serviceAreas.find(a=>a.serviceAreaId===filters.serviceAreaId);
 const areaLabel=selectedArea?`${selectedArea.cityName} — ${selectedArea.serviceAreaName}`:filters.serviceAreaId!==undefined?'منطقة الخدمة المختارة غير ظاهرة حاليًا':'';
 const filterSummary=[methodLabel,filters.acceptingNow?'يستقبل الطلبات الآن':'',areaLabel,filters.activity].filter(Boolean).join(' · ');
 return <Stack gap="lg">
  <View style={{overflow:'hidden',borderRadius:20,backgroundColor:t.surface,flexDirection:wide?'row':'column'}}>
   <Stack flex={1} padding={wide?'xxl':'lg'} gap="sm">
    <Body color="accent" emphasis="strong">سوق بثواني</Body>
    <Title>اكتشف متاجرك القريبة</Title>
    <Body color="muted">تصفح المتاجر والمنتجات واختر الاستلام أو التوصيل حسب المتاح.</Body>
   </Stack>
   <Image source={illustration} accessibilityLabel="صورة توضيحية للمخبوزات" resizeMode="cover"
    style={{width:wide?'42%':'100%',height:wide?180:120}}/>
  </View>
  <Stack gap="sm">
   <SectionTitle>البحث في المتاجر</SectionTitle>
   <Field aria-label="البحث في المتاجر" placeholder="اسم المتجر، رقمه، المدينة أو النشاط" value={query} onChangeText={onQuery}/>
  </Stack>
  {categories.length>0?<Stack gap="sm">
   <SectionTitle>الأقسام</SectionTitle>
   <Row gap="sm" flexWrap="wrap">
    {['',...categories].map(category=>{
     const selected=(filters.activity??'')===category;
     return <Pressable key={category||'all'} accessibilityRole="button" accessibilityState={{selected}}
      onPress={()=>onFilters({...filters,activity:category||undefined})}
      style={{backgroundColor:selected?t.tint:t.surface,borderColor:selected?t.accent:t.border,borderWidth:1,
       borderRadius:14,padding:12,minWidth:88,alignItems:'center',gap:6}}>
      <Feather name={activityIcon(category)} size={23} color={t.accent}/>
      <Body align="center" color={selected?'accent':'text'} emphasis={selected?'strong':undefined}>{category||'الكل'}</Body>
     </Pressable>
    })}
   </Row>
  </Stack>:null}
  <Stack gap="sm">
   <Body emphasis="strong">تصفية حسب الخدمة</Body>
   <Row gap="sm" flexWrap="wrap">
    {(['pickup','delivery'] as const).map(method=>{
     const selected=filters.method===method;
     return <Button key={method} compact selected={selected} variant={selected?'tonal':'secondary'}
      onPress={()=>onFilters({...filters,method:selected?undefined:method})}>
      {method==='pickup'?'يدعم الاستلام':'يدعم التوصيل'}
     </Button>;
    })}
    <Button compact selected={!!filters.acceptingNow} variant={filters.acceptingNow?'tonal':'secondary'}
     onPress={()=>onFilters({...filters,acceptingNow:!filters.acceptingNow})}>يستقبل الطلبات الآن</Button>
   </Row>
   {serviceAreas.length>0?<Row gap="sm" flexWrap="wrap">
    {serviceAreas.map(area=>{
     const selected=filters.serviceAreaId===area.serviceAreaId;
     return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'tonal':'ghost'}
      onPress={()=>onFilters({...filters,serviceAreaId:selected?undefined:area.serviceAreaId})}>
      {`${area.cityName} — ${area.serviceAreaName}`}
     </Button>
    })}
   </Row>:null}
   {filterSummary?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="status" color="muted">{filterSummary} ({stores.length})</Body>
    <Button compact variant="ghost" onPress={()=>onFilters({})}>إلغاء التصفية</Button>
   </Row>:null}
  </Stack>
  <Stack gap="md">
   <Row alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>المتاجر المتاحة</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy||refreshing} onPress={onRefresh}>تحديث المتاجر</Button>
   </Row>
   {!stores.length?<Stack background="surface" radius="card" padding="xl" gap="sm">
    <ItemTitle align="center">لا توجد متاجر مطابقة.</ItemTitle>
    {query?<Button variant="ghost" onPress={()=>onQuery('')}>مسح البحث</Button>:null}
   </Stack>:null}
   <View style={{flexDirection:wide?'row':'column',flexWrap:'wrap',gap:12}}>
    {stores.map(store=><Stack key={store.id} testID={`market-store-${store.id}`} padding="lg" radius="card"
     background="surface" borderWidth={1} borderColor="border" gap="md" {...(wide?{flex:1,minWidth:280,flexBasis:300}:{})}>
     <Row alignItems="center" gap="sm">
      <View style={{backgroundColor:t.tint,borderRadius:14,padding:12}}>
       <Feather name={activityIcon(store.activity)} size={25} color={t.accent}/>
      </View>
      <Stack flex={1} gap="xs">
       <ItemTitle>{store.name}</ItemTitle>
       <Body color="muted">{store.city} · {store.activity}</Body>
      </Stack>
     </Row>
     <Row gap="xs" flexWrap="wrap">
      {store.pickupEnabled?<Body color="accent" background="tint" radius="small" padding="xs">استلام من المتجر</Body>:null}
      {supportsDelivery(store)?<Body color="accent" background="tint" radius="small" padding="xs">توصيل</Body>:null}
     </Row>
     {supportsDelivery(store)?<Body color="muted">مناطق التوصيل: {store.serviceAreas.map(a=>`${a.cityName} — ${a.serviceAreaName}`).join(' · ')}</Body>:null}
     {!store.pickupEnabled&&!supportsDelivery(store)?<Body color="warning">لا توجد مناطق توصيل متاحة حاليًا.</Body>:null}
     {!acceptsOrders(store)?<Stack background="warningSurface" radius="small" padding="sm" gap="xs">
      <Body color="warning" emphasis="strong">{!store.acceptingOrders?'مغلق مؤقتًا':store.scheduleEnabled&&!store.openNow?'خارج ساعات العمل المحددة':'لا توجد طريقة خدمة متاحة'}</Body>
      {!store.acceptingOrders&&store.pauseReason?<Body color="muted">{store.pauseReason}</Body>:null}
     </Stack>:null}
     {Object.keys(carts[store.id]??{}).length?<Body color="accent">سلة محفوظة أثناء التصفح: {Object.keys(carts[store.id]??{}).length} أصناف</Body>:null}
     <Button variant="tonal" disabled={busy} onPress={()=>onOpen(store.id)}>تصفّح المتجر</Button>
    </Stack>)}
   </View>
  </Stack>
 </Stack>;
}
