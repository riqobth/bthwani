import {StoreBundles} from './StoreBundles';
import type {PublicBundle} from '@bthwani/api-client';
import {StoreMarketingCampaigns} from '../discovery/MarketingCampaigns';
import {OfferCard} from '@bthwani/ui-expo/offer-card';
import {StoreHeader} from '@bthwani/ui-expo/store-header';
import {formatMoney,formatComparisonPrice,type StoreAppearance} from '@bthwani/api-client';
import { CartReview,type CheckoutChoice } from "../checkout/CartReview";
// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import { type CustomerAddress,type Offer,type PublishedStore,type Session,type productClient } from '@bthwani/api-client';
import { controlMetrics } from '@bthwani/design-tokens';
import { Badge,Body,Button,Field,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useEffect,useMemo,useRef,useState,type ReactNode } from 'react';
import { Image,Modal,Platform,Pressable,ScrollView,StyleSheet,View,useWindowDimensions } from 'react-native';
import { Image as ExpoImage } from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

import { draftQuantity,reviewCart,type Cart } from '../cart/cart';
import { browseStoreOffers,filterProductCategory,storeProductCategories,type OfferOrder } from "../discovery/offer-search";
import { supportsDelivery } from "../discovery/store-search";
import { NextOpening } from './NextOpening';

const bakeryIllustration=require('../../../assets/market-illustration.png');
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

// Enatega CartItem uses a quantity-change scale response. Adapt the same
// interaction to the authoritative reviewed total with no timeout, no change
// to its text/amount, and system reduced-motion support.
export function StoreExperience({api,session,scope,store,offers,cartOffers,complete,onNextPage,onRequestAll,cart,review,busy,locked,signedIn,savedAddresses,onChange,onEdit,onReview,onRemove,onClear,onCheckout,onAddBundle,favoriteControl,ratingControl}:{
 api:ReturnType<typeof productClient>;session?:Session;scope?:string;favoriteControl?:ReactNode;ratingControl?:ReactNode;store:PublishedStore;offers:Offer[];cartOffers:Offer[];complete:boolean;onNextPage:()=>Promise<boolean>;onRequestAll:()=>Promise<boolean>;cart:Cart;review:ReturnType<typeof reviewCart>;busy:boolean;locked:boolean;signedIn:boolean;savedAddresses:CustomerAddress[];
 onAddBundle:(bundle:PublicBundle)=>boolean;
 onChange:(item:Offer,delta:number)=>void;onEdit:(item:Offer,raw:string)=>void;
 onReview:(item:Offer)=>void;onRemove:(id:number)=>void;onClear:()=>void;onCheckout:(choice:CheckoutChoice)=>void;
}){
 const [query,setQuery]=useState('');
 const [order,setOrder]=useState<OfferOrder>('original');
 const [orderOpen,setOrderOpen]=useState(false);
 const [categoriesOpen,setCategoriesOpen]=useState(false);
 const [categoriesBusy,setCategoriesBusy]=useState(false);
 const [categoriesFailed,setCategoriesFailed]=useState(false);
 const [categoryId,setCategoryId]=useState<number|null>(null);
 const [requestedPage,setRequestedPage]=useState(0);
 const [inspectedId,setInspectedId]=useState<number|null>(null);
 const [failedModalImage,setFailedModalImage]=useState<string>();
 const [searchResult,setSearchResult]=useState<{storeId:number;query:string;rows:Offer[]}|null>(null);
 const inspectedOffer=inspectedId!==null?(offers.find(o=>o.id===inspectedId)??searchResult?.rows.find(o=>o.id===inspectedId)):undefined;
 const [pageBusy,setPageBusy]=useState(false);
 const [pageFailed,setPageFailed]=useState(false);
 const inspectedLine=inspectedOffer?cart[inspectedOffer.id]:undefined;
 const inspectedQty=inspectedLine?draftQuantity(inspectedLine):0;
 const inspectedMax=inspectedOffer?Math.min(inspectedOffer.stockQty,10000):0;
 const inspectedIssue=inspectedOffer?review.errors[inspectedOffer.id]:undefined;
 const inspectedLimitReached=inspectedOffer?!cart[inspectedOffer.id]&&review.lines.length>=50:false;
 useEffect(()=>{
  if(Platform.OS!=='web'||!inspectedOffer)return;
  const onKeyDown=(event:KeyboardEvent)=>{
   if(event.key==='Escape'){event.preventDefault();setInspectedId(null);}
  };
  document.addEventListener('keydown',onKeyDown);
  return ()=>document.removeEventListener('keydown',onKeyDown);
 },[inspectedOffer]);
 const [appearance,setAppearance]=useState<{id:number;value:StoreAppearance}|null>();
 const [appearanceRetry,setAppearanceRetry]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: appearanceRetry explicitly retries the appearance read.
 useEffect(()=>{
  let active=true;
  void api.publicStoreAppearance(store.id).then(value=>{if(active)setAppearance({id:store.id,value})},()=>{if(active)setAppearance(null)});
  return ()=>{active=false};
 },[api,store.id,appearanceRetry]);

 const [images,setImages]=useState<{itemId:number;uri:string}[]>([]);
 const inspectedUri=inspectedOffer?images.find(image=>image.itemId===inspectedOffer.id)?.uri:undefined;
 const {width}=useWindowDimensions();
 const wide=width>=1100;
 const theme=useDesignTheme();
 const cartSectionRef=useRef<any>(null);
 const cartItemCount=review.items.reduce((sum,item)=>sum+item.quantity,0);
 const cartHasErrors=Object.keys(review.errors).length>0||review.mixed||review.tooMany;
 const cartCurrency=review.items[0]?.expected.currency;
 const cartSubtotal=review.items.reduce((sum,item)=>sum+item.expected.priceMinor*item.quantity,0);
 const mixedCurrencies=review.mixed;
 function scrollToCart(){
  const node=cartSectionRef.current as {scrollIntoView?:(options?:ScrollIntoViewOptions)=>void}|null;
  if(node&&typeof node.scrollIntoView==='function')node.scrollIntoView({behavior:'smooth',block:'start'});
 }
 const cartPanel=review.lines.length?<CartReview key={store.id} api={api} session={session} scope={scope} review={review} offers={cartOffers} busy={busy} locked={locked} signedIn={signedIn} store={store} savedAddresses={savedAddresses} onRemove={onRemove} onClear={onClear} onCheckout={onCheckout}/>:null;
 const [searchFailed,setSearchFailed]=useState<{storeId:number;query:string}|null>(null);
 const [searchRetry,setSearchRetry]=useState(0);
 const normalizedQuery=query.trim();
 // biome-ignore lint/correctness/useExhaustiveDependencies: searchRetry explicitly repeats the failed read.
 useEffect(()=>{
  let live=true;
  if(!normalizedQuery)return ()=>{live=false};
  const timer=setTimeout(()=>{
   void api.searchStoreOffers(store.id,normalizedQuery).then(rows=>{
    if(live){setSearchResult({storeId:store.id,query:normalizedQuery,rows});setSearchFailed(null)}
   },()=>{if(live)setSearchFailed({storeId:store.id,query:normalizedQuery})});
  },250);
  return ()=>{live=false;clearTimeout(timer)};
 },[api,store.id,normalizedQuery,searchRetry]);
 const currentSearch=searchResult?.storeId===store.id&&searchResult.query===normalizedQuery?searchResult:null;
 const failedSearch=searchFailed?.storeId===store.id&&searchFailed.query===normalizedQuery;
 const results=useMemo(()=>{
  const matching=normalizedQuery?(currentSearch?.rows??[]):offers;
  return browseStoreOffers(filterProductCategory(matching,categoryId),'',order,requestedPage);
 },[offers,normalizedQuery,currentSearch,order,requestedPage,categoryId]);
 const productCategories=useMemo(()=>storeProductCategories(offers),[offers]);
 const visibleImageIds=results.items.map(item=>item.id).join(',');
 useEffect(()=>{
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function loadImages(){
   try{const rows=await api.publicCatalogImages(store.id,visibleImageIds.split(',').map(Number));if(live)setImages(rows);}
   catch{if(live)setImages([]);}
   if(live)timer=setTimeout(()=>void loadImages(),60000);
  }
  setImages([]);
  if(visibleImageIds)void loadImages();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[api,store.id,visibleImageIds]);
 function search(value:string){setQuery([...value].slice(0,120).join(''));setRequestedPage(0)}
 async function openCategories(){
  if(categoriesBusy)return;
  if(categoriesOpen&&!categoriesFailed){setCategoriesOpen(false);return}
  setCategoriesOpen(true);setCategoriesFailed(false);
  if(complete)return;
  setCategoriesBusy(true);
  try{if(!await onRequestAll())setCategoriesFailed(true)}
  catch{setCategoriesFailed(true)}
  finally{setCategoriesBusy(false)}
 }
 function selectCategory(id:number|null){setCategoryId(id);setRequestedPage(0)}
 async function nextPage(){
  if(pageBusy)return;
  if(results.page+1<results.pages){setRequestedPage(results.page+1);return}
  setPageBusy(true);setPageFailed(false);
  try{if(await onNextPage())setRequestedPage(results.page+1);else if(!complete)setPageFailed(true)}
  finally{setPageBusy(false)}
 }
 async function changeOrder(value:OfferOrder){
  if(pageBusy)return;
  setOrderOpen(false);setPageFailed(false);
  if(value!=='original'&&!complete){
   setPageBusy(true);
   try{if(!await onRequestAll()){setPageFailed(true);return}}finally{setPageBusy(false)}
  }
  setOrder(value);setRequestedPage(0);
 }
 return <Stack gap="lg">
  <Stack radius="panel" background="surface" padding="lg" gap="md" borderWidth={1} borderColor="border">
   <Stack flexDirection={wide?'row':'column'} gap="md" {...(wide?{alignItems:'center'}:{})}>
    <Stack flex={1} gap="sm">
     {appearance?.id===store.id?<StoreHeader name={store.name} subtitle={store.activity+' · '+store.city}
      appearance={appearance.value}/>:<Stack gap="xs"><SectionTitle>{store.name}</SectionTitle>
       <Body color="muted">{store.activity} · {store.city}</Body>
       {appearance===null?<Button variant="ghost" onPress={()=>setAppearanceRetry(n=>n+1)}>إعادة تحميل المظهر</Button>:null}
      </Stack>}
     <Body color="muted">{store.address}</Body>
     {supportsDelivery(store)?<Body color="muted">مناطق التوصيل: {store.serviceAreas.map(area=>`${area.cityName} — ${area.serviceAreaName}`).join(' · ')}</Body>:null}
     <Row gap="xs" flexWrap="wrap">
      {store.pickupEnabled?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">استلام من المتجر</Body>:null}
      {supportsDelivery(store)?<Body color="accent" background="tint" radius="small" padding="xs" emphasis="strong">توصيل</Body>:null}
     </Row>
    </Stack>
    {/مخبز|مخابز|فرن|أفران/.test(store.activity)?<Image source={bakeryIllustration} resizeMode="cover"
     accessibilityLabel="صورة توضيحية للمخبوزات" style={{width:wide?260:'100%',height:110,borderRadius:14}}/>:null}
   </Stack>
   <Row flexWrap="wrap" gap="sm">{favoriteControl}{ratingControl}</Row>
   {!store.pickupEnabled&&!supportsDelivery(store)?<Body color="warning">لا توجد مناطق توصيل متاحة حاليًا.</Body>:null}
   {store.scheduleEnabled?<StoreHours hours={store.weeklyHours}/>:null}
  </Stack>
  <StoreMarketingCampaigns api={api} storeId={store.id}/>
  {!store.acceptingOrders?<Stack background="warningSurface" radius="card" padding="lg" gap="xs" borderWidth={1} borderColor="border">
   <Body role="alert" color="warning" emphasis="strong">المتجر لا يستقبل طلبات جديدة حاليًا</Body>
   {store.pauseReason?<Body color="muted">{store.pauseReason}</Body>:null}
  </Stack>:store.scheduleEnabled&&!store.openNow?<Stack background="warningSurface" radius="card" padding="lg" gap="xs" borderWidth={1} borderColor="border">
   <Body role="alert" color="warning" emphasis="strong">المتجر خارج ساعات العمل المحددة حاليًا</Body>
   <NextOpening instant={store.nextOpeningAt}/>
  </Stack>:null}
  <Stack flexDirection={wide?'row':'column'} gap="lg">
   <Stack {...(wide?{flex:1}:{})} gap="md">
    {!wide&&review.lines.length>0?<Stack testID="store-cart-summary-bar" background="tint" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
     <Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="sm">
      <Row alignItems="center" gap="xs" flexWrap="wrap">
       <Badge tone="accent">{`${cartItemCount} صنف في السلة`}</Badge>
       {cartHasErrors?<Badge tone="warning">تحتاج السلة إلى مراجعة</Badge>:!mixedCurrencies&&cartCurrency?<Body emphasis="strong" color="accent">{formatMoney(cartSubtotal,cartCurrency)}</Body>:null}
      </Row>
      <Button compact variant="primary" onPress={scrollToCart}>مراجعة السلة</Button>
     </Row>
    </Stack>:null}
    <StoreBundles api={api} storeId={store.id} disabled={busy||locked} onAdd={onAddBundle}/>
    <Row alignItems="center" gap="sm">
     <Stack flex={1}><ItemTitle>المنتجات المتاحة</ItemTitle></Stack>
     <Body color="muted">{results.count} منتج</Body>
    </Row>
    <Field aria-label="البحث في منتجات المتجر" value={query} onChangeText={search} placeholder="اسم المنتج أو الوحدة أو الرقم أو الباركود"/>
    {query?<Row gap="sm" alignItems="center" flexWrap="wrap">
     <Body role="status" color="muted">{currentSearch?`النتائج ${results.count} من ${offers.length}`:'البحث في المنتجات'}</Body>
     <Button variant="ghost" onPress={()=>search('')}>مسح بحث المنتجات</Button>
    </Row>:null}
    <Row alignItems="center" gap="sm" flexWrap="wrap">
     <Button variant="secondary" expanded={categoriesOpen} disabled={categoriesBusy} onPress={()=>void openCategories()}>تصفح حسب التصنيف</Button>
     <Button variant="secondary" expanded={orderOpen} onPress={()=>setOrderOpen(v=>!v)}>ترتيب المنتجات</Button>
     {order!=='original'?<Body size="caption" color="accent" background="tint" radius="small" padding="xs" emphasis="strong">
      {{original:'الترتيب الأصلي',name:'حسب الاسم',price:'الأقل سعرًا لكل عملة',comparison:'سعر المقارنة حسب الوحدة والعملة'}[order]}
     </Body>:null}
    </Row>
    {categoriesOpen?<Stack gap="sm">
     {categoriesBusy?<Body role="status" color="muted">جارٍ تحميل التصنيفات…</Body>:categoriesFailed?
      <Stack gap="xs"><Body role="alert" color="warning">تعذر تحميل التصنيفات.</Body>
       <Button variant="secondary" onPress={()=>void openCategories()}>إعادة تحميل التصنيفات</Button></Stack>:
      <Row gap="xs" flexWrap="wrap">
       <Button compact selected={categoryId===null} variant={categoryId===null?'tonal':'ghost'} onPress={()=>selectCategory(null)}>كل المنتجات</Button>
       {productCategories.categories.map(c=><Button key={c.id} compact selected={categoryId===c.id}
        variant={categoryId===c.id?'tonal':'ghost'} onPress={()=>selectCategory(c.id)}>{c.nameAr}</Button>)}
       {productCategories.uncategorized?<Button compact selected={categoryId===0} variant={categoryId===0?'tonal':'ghost'} onPress={()=>selectCategory(0)}>بدون تصنيف</Button>:null}
      </Row>}
    </Stack>:null}
    {categoryId!==null&&!categoriesOpen?<Button variant="ghost" onPress={()=>selectCategory(null)}>مسح تصنيف المنتجات</Button>:null}
    {orderOpen?<Row gap="xs" flexWrap="wrap">
     {([['original','الترتيب الأصلي'],['name','حسب الاسم'],['price','الأقل سعرًا لكل عملة'],['comparison','سعر المقارنة حسب الوحدة والعملة']] as const).map(([value,label])=>
      <Button key={value} compact selected={order===value} variant={order===value?'tonal':'ghost'} onPress={()=>{
       void changeOrder(value);
      }}>{label}</Button>)}
    </Row>:null}
    {normalizedQuery&&failedSearch?<Stack background="surface" radius="card" padding="lg">
     <Body role="alert" color="warning">تعذر البحث حاليًا.</Body>
     <Button variant="secondary" onPress={()=>{setSearchFailed(null);setSearchResult(null);setSearchRetry(n=>n+1)}}>إعادة البحث</Button>
    </Stack>:normalizedQuery&&!currentSearch?<Body role="status" color="muted">جارٍ البحث…</Body>:!results.count?<Stack background="surface" radius="card" padding="lg">
     <Body role="status" color="muted">{offers.length?'لا توجد منتجات مطابقة للبحث.':'لا توجد منتجات متاحة حاليًا.'}</Body>
    </Stack>:null}
    <View style={{flexDirection:'row',flexWrap:'wrap',gap:12}}>
     {results.items.map(item=><View key={item.id} style={wide?{width:'32%',minWidth:200,maxWidth:380}:{width:'100%'}}>
      <OfferCard item={item} imageUri={images.find(image=>image.itemId===item.id)?.uri} line={cart[item.id]} issue={review.errors[item.id]}
       busy={busy} locked={locked} limitReached={!cart[item.id]&&review.lines.length>=50}
       onChange={delta=>onChange(item,delta)} onEdit={raw=>onEdit(item,raw)} onReview={()=>onReview(item)} onRemove={()=>onRemove(item.id)} onInspect={()=>{setFailedModalImage(undefined);setInspectedId(item.id)}}/>
     </View>)}
    </View>
    {pageFailed?<Body role="alert" color="warning">تعذر تحديث المنتجات. أعد المحاولة.</Body>:null}
    {results.pages>1||(!normalizedQuery&&!complete)?<Row gap="sm" alignItems="center" flexWrap="wrap">
     <Button variant="ghost" disabled={results.page===0} onPress={()=>setRequestedPage(results.page-1)}>الصفحة السابقة للمنتجات</Button>
     <Body role="status">صفحة {results.page+1}{complete||normalizedQuery?' من '+results.pages:''}</Body>
     <Button variant="ghost" disabled={pageBusy||((complete||!!normalizedQuery)&&results.page+1>=results.pages)} onPress={()=>void nextPage()}>الصفحة التالية للمنتجات</Button>
    </Row>:null}
   </Stack>
   {wide?<View style={{width:360}}>
    {cartPanel??<Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="sm">
     <SectionTitle>سلة المتجر</SectionTitle>
     <Body color="muted">أضف المنتجات لتظهر هنا وتتمكن من مراجعة طلبك.</Body>
    </Stack>}
   </View>:<View ref={cartSectionRef}>{cartPanel}</View>}
  </Stack>
  {inspectedOffer?<Modal visible transparent animationType="fade" onRequestClose={()=>setInspectedId(null)}>
   <View style={{flex:1,justifyContent:'center',alignItems:'center',padding:16,backgroundColor:theme.overlay}}>
    <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>setInspectedId(null)}/>
    <ScrollView style={{width:'100%',maxWidth:520,maxHeight:'90%'}} contentContainerStyle={{paddingVertical:8}}>
     <Stack background="surface" radius="panel" borderWidth={1} borderColor="border" padding="lg" gap="md">
      {inspectedUri&&failedModalImage!==inspectedUri?<ExpoImage source={{uri:inspectedUri}} accessibilityLabel={inspectedOffer.title}
       onError={()=>setFailedModalImage(inspectedUri)} contentFit="cover" cachePolicy="none" style={{width:'100%',height:220,borderRadius:14}}/>:
       <View style={{height:160,borderRadius:14,backgroundColor:theme.tint,alignItems:'center',justifyContent:'center'}}>
        <Feather name="package" size={44} color={theme.accent}/>
       </View>}
      <Stack gap="xs">
       <SectionTitle>{inspectedOffer.title}</SectionTitle>
       <Body color="muted">{inspectedOffer.unit}</Body>
       <Body emphasis="strong" color="accent">{formatMoney(inspectedOffer.priceMinor,inspectedOffer.currency)}</Body>
       {inspectedOffer.comparisonPrice?<Body color="muted">{formatComparisonPrice(inspectedOffer.comparisonPrice,inspectedOffer.currency)}</Body>:null}
       <Body color="muted">{inspectedOffer.pickupStock?.length?'أكبر كمية في موقع واحد':'المتاح'} {inspectedOffer.stockQty}</Body>
      </Stack>
      {inspectedOffer.pickupStock?.length?<Stack gap="xs" borderTopWidth={1} borderColor="border" padding="sm">
       <Body emphasis="strong">التوفر في فروع الاستلام</Body>
       {inspectedOffer.pickupStock.map(ps=>{
        const branchName=store.pickupLocations?.find(l=>l.branchId===ps.branchId)?.name??ps.branchId;
        return <Body key={ps.branchId} color="muted">{`${branchName}: ${ps.stockQty}`}</Body>;
       })}
      </Stack>:null}
      <Row radius="panel" background="tint" padding="xs" alignItems="center" gap="sm">
       <Button compact touchTarget variant="tonal" aria-label={`إضافة ${inspectedOffer.title} من التفاصيل`} disabled={busy||locked||inspectedQty===null||inspectedQty>=inspectedMax||inspectedLimitReached||inspectedIssue==='changed'} onPress={()=>onChange(inspectedOffer,1)}>+</Button>
       <View style={{flex:1,alignItems:'center'}}>
        <Body emphasis="strong">{String(inspectedQty??0)}</Body>
       </View>
       <Button compact touchTarget variant="tonal" aria-label={`إنقاص ${inspectedOffer.title} من التفاصيل`} disabled={busy||locked||inspectedQty===null||inspectedQty===0||inspectedIssue==='changed'} onPress={()=>onChange(inspectedOffer,-1)}>−</Button>
      </Row>
      {inspectedLine?<Button variant="danger" disabled={busy||locked} onPress={()=>onRemove(inspectedOffer.id)}>إزالة من السلة</Button>:null}
      <Button variant="secondary" onPress={()=>setInspectedId(null)}>إغلاق التفاصيل</Button>
     </Stack>
    </ScrollView>
   </View>
  </Modal>:null}
 </Stack>;
}
