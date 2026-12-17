// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import {useEffect,useRef,useState} from 'react';
import {AccessibilityInfo,Animated,Platform,View} from 'react-native';
import {controlMetrics,motion} from '@bthwani/design-tokens';
import {Body,Button,Field,ItemTitle,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {validDraftText,type ActiveServiceArea,type CustomerAddress,type DeliveryDestinationInput,type DeliverySource,type HandoverMethod,type Offer,type PickupSelection,type PublishedStore} from '@bthwani/api-client';
import {acceptsOrders,supportsDelivery,type StoreFilters} from './store-search';
import {draftQuantity,reviewCart,shortageAtLocation,type Cart,type DraftLine,type StoreCarts} from './cart';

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

export function StoreCartShortcuts({stores,carts,busy,onOpen}:{
 stores:PublishedStore[];carts:StoreCarts;busy:boolean;onOpen:(id:number)=>void;
}){
 const names=new Map(stores.map(store=>[store.id,store.name]));
 const entries=Object.entries(carts).flatMap(([key,cart])=>{
  const id=Number(key),count=Object.keys(cart).length;
  return count?[{id,count,name:names.get(id)??`المتجر رقم ${id}`}]:[];
 });
 return entries.length?<Stack gap="sm" testID="store-cart-shortcuts">
  <SectionTitle align="right">سلال المتاجر</SectionTitle>
  <Body align="right">تتم مراجعة كل سلة وطلبها من متجرها.</Body>
  {entries.map(({id,count,name})=><Row key={id} gap="sm" alignItems="center" flexWrap="wrap">
   <Body align="right">{count} أصناف</Body>
   <Button variant="tonal" disabled={busy} onPress={()=>onOpen(id)}>فتح سلة {name}</Button>
  </Row>)}
 </Stack>:null;
}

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
function useSystemReducedMotion(){
 // Default to no motion until native preference is known.
 const [reduced,setReduced]=useState(true);
 useEffect(()=>{
  if(Platform.OS==='web'){
   const media=window.matchMedia('(prefers-reduced-motion: reduce)');
   const sync=()=>setReduced(media.matches);
   sync();media.addEventListener('change',sync);
   return ()=>media.removeEventListener('change',sync);
  }
  let alive=true;
  let eventSeen=false;
  const subscription=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{eventSeen=true;if(alive)setReduced(value)});
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(alive&&!eventSeen)setReduced(value)}).catch(()=>{});
  return ()=>{alive=false;subscription.remove()};
 },[]);
 return reduced;
}
function ReviewedTotal({total,currency}:{total:number;currency:string|undefined}){
 const [scale]=useState(()=>new Animated.Value(1));
 const reduced=useSystemReducedMotion();
 const previous=useRef(total);
 useEffect(()=>{
  const changed=previous.current!==total;
  previous.current=total;
  scale.stopAnimation();scale.setValue(1);
  if(reduced||!changed)return;
  const config={useNativeDriver:Platform.OS!=='web'};
  const pulse=Animated.sequence([
   Animated.timing(scale,{...config,toValue:motion.feedbackScale,duration:motion.fast}),
   Animated.timing(scale,{...config,toValue:1,duration:motion.standard}),
  ]);
  pulse.start();
  return ()=>pulse.stop();
 },[total,reduced,scale]);
 return <Animated.View style={{alignSelf:'flex-end',transform:[{scale}]}}><SectionTitle>الإجمالي {total} {currency}</SectionTitle></Animated.View>;
}

type CheckoutChoice={handoverMethod?:HandoverMethod;deliverySource?:DeliverySource;deliveryDestination?:DeliveryDestinationInput;pickupSelection?:PickupSelection};

function CartReview({review,offers,busy,locked,signedIn,store,savedAddresses,onRemove,onClear,onCheckout}:{
 review:Review;offers:Offer[];busy:boolean;locked:boolean;signedIn:boolean;store:PublishedStore;savedAddresses:CustomerAddress[];onRemove:(id:number)=>void;onClear:()=>void;onCheckout:(choice:CheckoutChoice)=>void;
}){
 const [confirmClear,setConfirmClear]=useState(false);
 const [handoverMethod,setHandoverMethod]=useState<HandoverMethod>(store.pickupEnabled?'pickup':'delivery');
 const storeDeliveryOk=store.deliveryEnabled&&store.storeDeliveryEnabled;
 const platformDeliveryOk=store.deliveryEnabled&&store.platformDeliveryEnabled;
 const [deliverySource,setDeliverySource]=useState<DeliverySource>();
 const [selectedAreaId,setSelectedAreaId]=useState<number|undefined>(()=>store.serviceAreas.length===1?store.serviceAreas[0]!.serviceAreaId:undefined);
 const [recipientName,setRecipientName]=useState('');
 const [street,setStreet]=useState<{areaId:number;value:string}>();
 const [pickupSelection,setPickupSelection]=useState<PickupSelection>();
 const canOrder=acceptsOrders(store);
 const requiresPickup=review.valid&&review.total===0;
 const pickupBlocked=requiresPickup&&!store.pickupEnabled;
 const supportsDeliveryChoice=!requiresPickup&&supportsDelivery(store);
 const effectiveMethod:HandoverMethod|undefined=supportsDeliveryChoice?(store.pickupEnabled?handoverMethod:'delivery'):(store.pickupEnabled?'pickup':undefined);
 const selectedSourceAvailable=deliverySource==='store'?storeDeliveryOk:platformDeliveryOk;
 const effectiveSource=deliverySource===undefined?
  (platformDeliveryOk?'bthwani':storeDeliveryOk?'store':undefined):
  (selectedSourceAvailable?deliverySource:undefined);
 const effectiveAreaId=store.serviceAreas.some(area=>area.serviceAreaId===selectedAreaId)?selectedAreaId:(store.serviceAreas.length===1?store.serviceAreas[0]!.serviceAreaId:undefined);
 const address=street&&street.areaId===effectiveAreaId?street.value:'';
 useEffect(()=>{
  setStreet(value=>value?.areaId===effectiveAreaId?value:undefined);
 },[effectiveAreaId]);
 if(!review.lines.length)return null;
 const trimmedRecipient=recipientName.trim();
 const trimmedAddress=address.trim();
 const deliveryValid=effectiveSource!==undefined&&effectiveAreaId!==undefined&&
  trimmedRecipient.length>0&&Array.from(trimmedRecipient).length<=100&&validDraftText(trimmedRecipient)&&
  trimmedAddress.length>0&&Array.from(trimmedAddress).length<=240&&validDraftText(trimmedAddress);
 const branches=store.pickupLocations??[];
 const stalePickup=effectiveMethod==='pickup'&&pickupSelection!==undefined&&
  !branches.some(location=>location.branchId===pickupSelection.branchId&&location.revision===pickupSelection.revision);
 const locationShort=review.valid&&shortageAtLocation(review.items,offers,effectiveMethod==='pickup'?pickupSelection?.branchId:undefined);
 const checkoutChoice:CheckoutChoice=effectiveMethod==='delivery'&&effectiveSource!==undefined&&effectiveAreaId!==undefined?
  {handoverMethod:'delivery',deliverySource:effectiveSource,deliveryDestination:{serviceAreaId:effectiveAreaId,address:trimmedAddress,recipientName:trimmedRecipient}}:
  effectiveMethod==='pickup'?{handoverMethod:'pickup',...(pickupSelection===undefined?{}:{pickupSelection})}:{};
 return <Stack background="surface" radius="panel" borderWidth={1} borderColor="border" padding="xl" gap="lg">
  <Stack gap="xs">
   <SectionTitle>سلة المتجر</SectionTitle>
   <Body color="muted">{review.lines.length} أصناف</Body>
  </Stack>
  {review.lines.map(line=><Stack key={line.itemId} testID={'cart-line-'+line.itemId} borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
   <Body emphasis="strong">{line.expected.title} × {line.raw} {line.expected.unit}</Body>
   {review.lineTotals[line.itemId]!==undefined&&!review.overflow?<Body color="muted">
    {`سعر الوحدة \u2066${line.expected.priceMinor} ${line.expected.currency}\u2069 · المجموع \u2066${review.lineTotals[line.itemId]} ${line.expected.currency}\u2069`}
   </Body>:null}
   {review.errors[line.itemId]==='missing'?<>
    <Body role="alert" color="danger">هذا العرض غير متاح الآن.</Body>
    <Button variant="danger" compact disabled={busy||locked} onPress={()=>onRemove(line.itemId)}>إزالة العرض غير المتاح</Button>
   </>:null}
  </Stack>)}
  {review.mixed?<Body role="alert" color="danger">اختر عروضًا بعملة واحدة في الطلب.</Body>:null}
  {review.tooMany?<Body role="alert" color="danger">لا يمكن أن يتجاوز الطلب 50 صنفًا.</Body>:null}
  {review.overflow?<Body role="alert" color="danger">خفّض الكمية لتقليل الإجمالي.</Body>:null}
  <Stack borderTopWidth={1} borderColor="border" gap="md" padding="md">
   {review.valid&&review.total!==null?<ReviewedTotal total={review.total} currency={review.currency}/>:<Body role="alert" color="warning">راجع كميات السلة والعروض قبل التأكيد.</Body>}
   {!store.acceptingOrders?<Body role="alert" color="warning">المتجر لا يستقبل طلبات جديدة حاليًا.</Body>:
    store.scheduleEnabled&&!store.openNow?<Body role="alert" color="warning">تأكيد الطلب متاح خلال ساعات عمل المتجر فقط.</Body>:null}
   {pickupBlocked?<Body role="alert" color="warning">الطلب المجاني يتطلب الاستلام من المتجر، وهو غير متاح حاليًا.</Body>:
    !effectiveMethod?<Body role="alert" color="warning">لا يمكن تأكيد الطلب الآن. لا توجد منطقة توصيل متاحة والاستلام من المتجر متوقف.</Body>:
    requiresPickup?<Body color="success">هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.</Body>:<Body color="muted">تأكيد الطلب يحجز المنتجات. الدفع من المحفظة خطوة منفصلة.</Body>}
   {effectiveMethod==='pickup'&&!supportsDeliveryChoice&&!requiresPickup?<Body>طريقة التسليم: الاستلام من المتجر</Body>:null}
   {supportsDeliveryChoice?<Stack gap="sm" testID="checkout-handover-choice">
    <Body emphasis="strong">طريقة التسليم</Body>
    <Row gap="sm" flexWrap="wrap">
     {platformDeliveryOk?<Button compact selected={effectiveMethod==='delivery'&&effectiveSource==='bthwani'} variant={effectiveMethod==='delivery'&&effectiveSource==='bthwani'?'primary':'secondary'}
      disabled={busy} onPress={()=>{setHandoverMethod('delivery');setDeliverySource('bthwani')}}>كابتن بثواني</Button>:null}
     {storeDeliveryOk?<Button compact selected={effectiveMethod==='delivery'&&effectiveSource==='store'} variant={effectiveMethod==='delivery'&&effectiveSource==='store'?'primary':'secondary'}
      disabled={busy} onPress={()=>{setHandoverMethod('delivery');setDeliverySource('store')}}>كابتن المتجر</Button>:null}
     {store.pickupEnabled?<Button compact selected={effectiveMethod==='pickup'} variant={effectiveMethod==='pickup'?'primary':'secondary'}
      disabled={busy} onPress={()=>setHandoverMethod('pickup')}>الاستلام من المتجر</Button>:null}
    </Row>
    {effectiveMethod==='delivery'?<Stack gap="sm">
     {effectiveSource===undefined?<Body role="alert" color="warning">
      جهة التوصيل المختارة لم تعد متاحة. اختر طريقة تسليم متاحة.
     </Body>:null}
     {signedIn&&savedAddresses.length>0?<Stack gap="xs" testID="checkout-saved-addresses">
      <Body color="muted">العناوين المحفوظة</Body>
      <Row gap="xs" flexWrap="wrap">
       {savedAddresses.map(item=>{
        const eligible=item.serviceAreaActive&&store.serviceAreas.some(a=>a.serviceAreaId===item.serviceAreaId);
        const selected=eligible&&effectiveAreaId===item.serviceAreaId&&trimmedAddress===item.address&&trimmedRecipient===item.recipientName;
        return <Button key={item.id} compact selected={selected} variant={selected?'primary':'secondary'}
         disabled={busy||!eligible}
         onPress={()=>{setSelectedAreaId(item.serviceAreaId);setRecipientName(item.recipientName);setStreet({areaId:item.serviceAreaId,value:item.address})}}>
         {eligible?`${item.label} (${item.serviceAreaName})`:`${item.label} — خارج نطاق المتجر`}
        </Button>;
       })}
      </Row>
     </Stack>:null}
     <Body color="muted">اختر منطقة التوصيل وأدخل بيانات المستلم. عند تغيير المنطقة، اكتب عنوان الشارع من جديد.</Body>
     <Row gap="sm" flexWrap="wrap">
      {store.serviceAreas.map(area=>{
       const selected=effectiveAreaId===area.serviceAreaId;
       return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'tonal':'secondary'}
        disabled={busy} onPress={()=>{
         if(effectiveAreaId!==area.serviceAreaId)setStreet(undefined);
         setSelectedAreaId(area.serviceAreaId);
        }}>
        {`${area.cityName} — ${area.serviceAreaName}`}
       </Button>;
      })}
     </Row>
     <Field align="right" aria-label="اسم المستلم" placeholder="اسم المستلم" maxLength={100} value={recipientName} disabled={busy} onChangeText={setRecipientName}/>
     <Field align="right" aria-label="عنوان التوصيل" placeholder="عنوان التوصيل" maxLength={240} value={address} disabled={busy||effectiveAreaId===undefined} onChangeText={value=>{if(effectiveAreaId!==undefined)setStreet({areaId:effectiveAreaId,value})}}/>
    </Stack>:null}
   </Stack>:null}
   {effectiveMethod==='pickup'&&(branches.length>0||pickupSelection)?<Stack gap="sm" testID="checkout-pickup-branches">
    <Body emphasis="strong" align="right">مكان الاستلام</Body>
    {stalePickup?<Body role="alert" color="warning">تغيّر فرع الاستلام المختار. اختر موقعًا متاحًا قبل التأكيد.</Body>:null}
    <Button compact selected={!pickupSelection} disabled={busy} onPress={()=>setPickupSelection(undefined)}>عنوان المتجر الأصلي</Button>
    {branches.map(location=><Button key={location.branchId} compact disabled={busy}
     selected={pickupSelection?.branchId===location.branchId&&pickupSelection.revision===location.revision}
     onPress={()=>setPickupSelection({branchId:location.branchId,revision:location.revision})}>
     {location.name} · {location.cityName} — {location.serviceAreaName} · {location.address}
    </Button>)}
   </Stack>:null}
   {locationShort&&!stalePickup?<Body role="alert" color="warning">{effectiveMethod==='pickup'&&pickupSelection?'رصيد هذا الفرع لا يكفي لجميع الأصناف. اختر موقعًا آخر أو عدّل السلة.':'الرصيد المركزي لا يكفي لجميع الأصناف. اختر فرع استلام أو عدّل السلة.'}</Body>:null}
   {signedIn?<Button variant="primary" disabled={busy||locked||!review.valid||!canOrder||pickupBlocked||stalePickup||locationShort||(effectiveMethod==='delivery'&&!deliveryValid)} onPress={()=>onCheckout(checkoutChoice)}>تأكيد الطلب</Button>:<Body>سجّل الدخول لإتمام الطلب.</Body>}
  </Stack>
  {confirmClear?<Stack padding="md" radius="control" background="dangerSurface" gap="sm">
   <Body color="danger">سيؤدي إفراغ السلة إلى إزالة جميع الأصناف المختارة لهذا المتجر.</Body>
   <Button variant="danger" disabled={busy||locked} onPress={()=>{setConfirmClear(false);onClear()}}>تأكيد إفراغ السلة</Button>
   <Button disabled={busy} onPress={()=>setConfirmClear(false)}>رجوع</Button>
  </Stack>:<Button compact variant="ghost" disabled={busy||locked} onPress={()=>setConfirmClear(true)}>إفراغ سلة هذا المتجر</Button>}
 </Stack>;
}

export function StoreExperience({store,offers,cart,review,busy,locked,signedIn,savedAddresses,onChange,onEdit,onReview,onRemove,onClear,onCheckout}:{
 store:PublishedStore;offers:Offer[];cart:Cart;review:Review;busy:boolean;locked:boolean;signedIn:boolean;savedAddresses:CustomerAddress[];
 onChange:(item:Offer,delta:number)=>void;onEdit:(item:Offer,raw:string)=>void;
 onReview:(item:Offer)=>void;onRemove:(id:number)=>void;onClear:()=>void;onCheckout:(choice:CheckoutChoice)=>void;
}){
 return <Stack gap="lg">
  <Stack radius="panel" background="surface" padding="xl" gap="xs">
   <SectionTitle>{store.name}</SectionTitle>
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
   {offers.map(item=><OfferCard key={item.id} item={item} line={cart[item.id]} issue={review.errors[item.id]}
    busy={busy} locked={locked} limitReached={!cart[item.id]&&review.lines.length>=50}
    onChange={delta=>onChange(item,delta)} onEdit={raw=>onEdit(item,raw)} onReview={()=>onReview(item)} onRemove={()=>onRemove(item.id)}/>)}
  </Stack>}
  {review.lines.length?<CartReview key={store.id} review={review} offers={offers} busy={busy} locked={locked} signedIn={signedIn} store={store} savedAddresses={savedAddresses} onRemove={onRemove} onClear={onClear} onCheckout={onCheckout}/>:null}
 </Stack>;
}
