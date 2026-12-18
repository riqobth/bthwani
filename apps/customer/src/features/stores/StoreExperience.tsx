import { CartReview,type CheckoutChoice } from "../checkout/CartReview";
// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import { type CustomerAddress,type Offer,type PublishedStore } from '@bthwani/api-client';
import { controlMetrics } from '@bthwani/design-tokens';
import { Body,Button,Field,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useState,type ReactNode } from 'react';
import { View } from 'react-native';

import { draftQuantity,reviewCart,type Cart,type DraftLine } from '../cart/cart';
import { searchStoreOffers } from "../discovery/offer-search";
import { supportsDelivery } from "../discovery/store-search";

const weekdays=['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'];

function StoreHours({hours}:{hours:PublishedStore['weeklyHours']}){
 const [expanded,setExpanded]=useState(false);
 return <Stack gap="xs">
  <Button variant="ghost" expanded={expanded} onPress={()=>setExpanded(value=>!value)}>ساعات العمل الأسبوعية</Button>
  {expanded?<Stack gap="sm" padding="sm">
   <Body color="muted">بتوقيت عدن · تُعرض كل فترة ضمن يوم بدايتها.</Body>
   {hours.every(day=>day.length===0)?<Body>لم تُحدَّد فترات عمل.</Body>:null}
   {hours.map((day,index)=>day.length>0?<Stack key={weekdays[index]} gap="xs" padding="xs" borderTopWidth={1} borderColor="border">
    <Body emphasis="strong">{weekdays[index]}</Body>
    {[...day].sort((a,b)=>a.opensAt.localeCompare(b.opensAt,'en')).map(({opensAt,closesAt})=>{
     const endsTomorrow=closesAt==='24:00'||closesAt<opensAt;
     const closingTime=closesAt==='24:00'?'00:00':closesAt;
     const period=opensAt==='00:00'&&closesAt==='24:00'?'طوال اليوم':`من ${opensAt} إلى ${closingTime}${endsTomorrow?' من اليوم التالي':''}`;
     return <Body key={`${opensAt}-${closesAt}`}>{period}</Body>;
    })}
   </Stack>:null)}
  </Stack>:null}
 </Stack>;
}

type Review=ReturnType<typeof reviewCart>;
type OfferCardProps={
 item:Offer;line:DraftLine|undefined;issue:Review['errors'][number]|undefined;busy:boolean;
 locked:boolean;limitReached:boolean;onChange:(delta:number)=>void;onEdit:(raw:string)=>void;onReview:()=>void;onRemove:()=>void;
};
function OfferCard({item,line,issue,busy,locked,limitReached,onChange,onEdit,onReview,onRemove}:OfferCardProps){
 const quantity=line?draftQuantity(line):0;
 const max=Math.min(item.stockQty,10000);
 return <Stack testID={'market-offer-'+item.id} padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border" gap="md">
  <Stack gap="xs">
   <ItemTitle>{item.title}</ItemTitle>
   <Body emphasis="strong" color="accent">{item.priceMinor} {item.currency} / {item.unit} · {item.pickupStock?.length?'أكبر كمية في موقع واحد':'المتاح'} {item.stockQty}</Body>
  </Stack>
  <Stack gap="xs">
   <Row radius="panel" background="tint" padding="xs" alignItems="center" gap="sm">
    <Button compact variant="tonal" aria-label={'إضافة '+item.title} disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'} onPress={()=>onChange(1)}>+</Button>
    <View style={{flex:1,minWidth:controlMetrics.quantityInputMinWidth,flexBasis:0}}>
     <Field aria-label={'كمية '+item.title} align="center" direction="ltr" keyboardType="numeric"
      value={line?.raw??'0'} disabled={busy||locked||issue==='changed'||limitReached} onChangeText={onEdit}/>
    </View>
    <Button compact variant="tonal" aria-label={'إنقاص '+item.title} disabled={busy||locked||quantity===null||quantity===0||issue==='changed'} onPress={()=>onChange(-1)}>−</Button>
   </Row>
   {issue==='quantity'?<Body role="alert" color="danger">أدخل عددًا صحيحًا من 1 إلى {max}، أو صفرًا لإزالة الصنف.</Body>:null}
   {issue==='changed'?<Stack gap="sm" background="warningSurface" radius="control" padding="md">
    <Body role="alert" color="warning">تغير العرض. السابق: {line!.expected.title} · {line!.expected.priceMinor} {line!.expected.currency} / {line!.expected.unit}. راجع بيانات العرض أعلاه.</Body>
    <Button disabled={busy||locked} onPress={onReview}>اعتماد العرض الحالي — {item.title}</Button>
   </Stack>:null}
  </Stack>
  {line?<Button compact variant="danger" disabled={busy||locked} onPress={onRemove}>إزالة {item.title} من السلة</Button>:null}
 </Stack>;
}

// Enatega CartItem uses a quantity-change scale response. Adapt the same
// interaction to the authoritative reviewed total with no timeout, no change
// to its text/amount, and system reduced-motion support.
export function StoreExperience({store,offers,cart,review,busy,locked,signedIn,savedAddresses,onChange,onEdit,onReview,onRemove,onClear,onCheckout,favoriteControl,ratingControl}:{
 favoriteControl?:ReactNode;ratingControl?:ReactNode;store:PublishedStore;offers:Offer[];cart:Cart;review:Review;busy:boolean;locked:boolean;signedIn:boolean;savedAddresses:CustomerAddress[];
 onChange:(item:Offer,delta:number)=>void;onEdit:(item:Offer,raw:string)=>void;
 onReview:(item:Offer)=>void;onRemove:(id:number)=>void;onClear:()=>void;onCheckout:(choice:CheckoutChoice)=>void;
}){
 const [query,setQuery]=useState('');
 const visible=searchStoreOffers(offers,query);
 return <Stack gap="lg">
  <Stack radius="panel" background="surface" padding="xl" gap="xs">
   <SectionTitle>{store.name}</SectionTitle>
   {favoriteControl}
   {ratingControl}
   <Body color="muted">{store.city} · {store.address}</Body>
   {supportsDelivery(store)?<Body color="muted">مناطق التوصيل: {store.serviceAreas.map(area=>`${area.cityName} — ${area.serviceAreaName}`).join(' · ')}</Body>:null}
   <Row gap="xs" flexWrap="wrap">
    {store.pickupEnabled?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">استلام من المتجر</Body>:null}
    {supportsDelivery(store)?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">توصيل</Body>:null}
   </Row>
   {!store.pickupEnabled&&!supportsDelivery(store)?<Body color="warning">لا توجد مناطق توصيل متاحة حاليًا.</Body>:null}
   {store.scheduleEnabled?<StoreHours hours={store.weeklyHours}/>:null}
  </Stack>
  {!store.acceptingOrders?<Stack background="warningSurface" radius="card" padding="lg" gap="xs" borderWidth={1} borderColor="border">
   <Body role="alert" color="warning" emphasis="strong">المتجر لا يستقبل طلبات جديدة حاليًا</Body>
   {store.pauseReason?<Body color="muted">{store.pauseReason}</Body>:null}
  </Stack>:store.scheduleEnabled&&!store.openNow?<Stack background="warningSurface" radius="card" padding="lg" gap="xs" borderWidth={1} borderColor="border">
   <Body role="alert" color="warning" emphasis="strong">المتجر خارج ساعات العمل المحددة حاليًا</Body>
  </Stack>:null}
  {!offers.length?<Stack background="surface" radius="card" padding="xl"><Body align="center">لا توجد منتجات متاحة حاليًا.</Body></Stack>:<Stack gap="md">
   <ItemTitle>المنتجات المتاحة</ItemTitle>
   <Field label="البحث في منتجات المتجر" value={query} onChangeText={setQuery} placeholder="اسم المنتج أو الوحدة أو الرقم"/>
   {query?<Row gap="sm" alignItems="center" flexWrap="wrap">
    <Body role="status" color="muted">النتائج {visible.length} من {offers.length}</Body>
    <Button variant="ghost" onPress={()=>setQuery('')}>مسح بحث المنتجات</Button>
   </Row>:null}
   {!visible.length?<Body role="status">لا توجد منتجات مطابقة للبحث.</Body>:null}
   {visible.map(item=><OfferCard key={item.id} item={item} line={cart[item.id]} issue={review.errors[item.id]}
    busy={busy} locked={locked} limitReached={!cart[item.id]&&review.lines.length>=50}
    onChange={delta=>onChange(item,delta)} onEdit={raw=>onEdit(item,raw)} onReview={()=>onReview(item)} onRemove={()=>onRemove(item.id)}/>)}
  </Stack>}
  {review.lines.length?<CartReview key={store.id} review={review} offers={offers} busy={busy} locked={locked} signedIn={signedIn} store={store} savedAddresses={savedAddresses} onRemove={onRemove} onClear={onClear} onCheckout={onCheckout}/>:null}
 </Stack>;
}
