// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import { type ActiveServiceArea,type PublishedStore } from '@bthwani/api-client';
import { Body,Button,Field,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { type StoreCarts } from '../cart/cart';
import { supportsDelivery,type StoreFilters } from './store-search';

export function MarketplaceResults({stores,serviceAreas,carts,query,busy,filters,onFilters,onQuery,onOpen}:{
 filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];carts:StoreCarts;query:string;busy:boolean;
 onQuery:(value:string)=>void;onOpen:(id:number)=>void;
}){
 const methodLabel=filters.method==='pickup'?'استلام':filters.method==='delivery'?'توصيل':'';
 const selectedArea=serviceAreas.find(area=>area.serviceAreaId===filters.serviceAreaId);
 const areaLabel=selectedArea?`${selectedArea.cityName} — ${selectedArea.serviceAreaName}`:filters.serviceAreaId!==undefined?'منطقة الخدمة المختارة غير ظاهرة حاليًا':'';
 const filterSummary=[methodLabel,filters.acceptingNow?'يستقبل الطلبات الآن':'',areaLabel].filter(Boolean).join(' · ');
 return <Stack gap="lg">
  <Stack gap="xs">
   <SectionTitle>اكتشف المتاجر</SectionTitle>
   <Field aria-label="البحث في المتاجر" placeholder="اسم المتجر، رقمه، المدينة أو النشاط" value={query} onChangeText={onQuery}/>
   <Row gap="sm" flexWrap="wrap">
    {(['pickup','delivery'] as const).map(method=>{
     const selected=filters.method===method;
     return <Button key={method} selected={selected} variant={selected?'primary':'secondary'}
      onPress={()=>onFilters(selected?{acceptingNow:!!filters.acceptingNow,...(filters.serviceAreaId!==undefined?{serviceAreaId:filters.serviceAreaId}:{})}:{...filters,method})}>
      {method==='pickup'?'يدعم الاستلام':'يدعم التوصيل'}
     </Button>;
    })}
    <Button selected={!!filters.acceptingNow} variant={filters.acceptingNow?'primary':'secondary'}
     onPress={()=>onFilters({...filters,acceptingNow:!filters.acceptingNow})}>يستقبل الطلبات الآن</Button>
   </Row>
   {serviceAreas.length?<Row gap="sm" flexWrap="wrap">
    {serviceAreas.map(area=>{
     const selected=filters.serviceAreaId===area.serviceAreaId;
     return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'primary':'secondary'}
      onPress={()=>onFilters(selected?{method:filters.method,acceptingNow:!!filters.acceptingNow}:{...filters,serviceAreaId:area.serviceAreaId})}>
      {`${area.cityName} — ${area.serviceAreaName}`}
     </Button>;
    })}
   </Row>:null}
   {filterSummary?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="status" color="muted">{filterSummary} ({stores.length})</Body>
    <Button variant="ghost" onPress={()=>onFilters({})}>إلغاء التصفية</Button>
   </Row>:null}
  </Stack>
  {!stores.length?<Stack background="surface" radius="card" padding="xxl" gap="sm">
   <ItemTitle align="center">لا توجد متاجر مطابقة.</ItemTitle>
   {query?<Button variant="ghost" onPress={()=>onQuery('')}>مسح البحث</Button>:null}
  </Stack>:null}
  {stores.map(store=><Stack key={store.id} testID={`market-store-${store.id}`} padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border" gap="md">
   <Stack gap="xs">
    <ItemTitle>{store.name}</ItemTitle>
    <Body color="muted">{store.city} · {store.activity}</Body>
    {supportsDelivery(store)?<Body color="muted">مناطق التوصيل: {store.serviceAreas.map(area=>`${area.cityName} — ${area.serviceAreaName}`).join(' · ')}</Body>:null}
   </Stack>
   <Row gap="xs" flexWrap="wrap">
    {store.pickupEnabled?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">استلام من المتجر</Body>:null}
    {supportsDelivery(store)?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">توصيل</Body>:null}
   </Row>
   {!store.pickupEnabled&&!supportsDelivery(store)?<Body color="warning">لا توجد مناطق توصيل متاحة حاليًا.</Body>:null}
   {!store.acceptingOrders?<Stack background="warningSurface" radius="small" padding="sm" gap="xs">
    <Body color="warning" emphasis="strong">مغلق مؤقتًا</Body>
    {store.pauseReason?<Body color="muted">{store.pauseReason}</Body>:null}
   </Stack>:store.scheduleEnabled&&!store.openNow?<Stack background="warningSurface" radius="small" padding="sm" gap="xs">
    <Body color="warning" emphasis="strong">خارج ساعات العمل المحددة</Body>
    <Body color="muted">ساعات المتجر حسب توقيت عدن</Body>
   </Stack>:null}
   {Object.keys(carts[store.id]??{}).length?<Body color="onHighlight" background="highlight" radius="small" padding="sm" emphasis="strong">سلة محفوظة أثناء التصفح: {Object.keys(carts[store.id]??{}).length} أصناف</Body>:null}
   <Button variant="tonal" disabled={busy} onPress={()=>onOpen(store.id)}>تصفّح المتجر</Button>
  </Stack>)}
 </Stack>;
}
