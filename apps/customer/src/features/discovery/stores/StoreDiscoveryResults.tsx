import {DiscoveryBarcode} from '../products/DiscoveryBarcode';
import {DiscoveryProductSearch,type useDiscoveryProductSearch} from '../products/DiscoveryProductSearch';
import {DiscoveryProductShelf} from '../products/DiscoveryProductShelf';
import {useProductCategories} from '../useProductCategories';
import {DiscoveryOfferBanners} from '../content/DiscoveryOfferBanners';
import {MarketingCampaigns} from '../content/MarketingCampaigns';
import {GentlePromoPopup} from '../content/GentlePromoPopup';
import {openDiscoveryBanner} from '../content/DiscoveryBanner';
import {DiscoveryBannerRail} from '../content/DiscoveryBannerRail';
import {DiscoveryReelsRail} from '../content/DiscoveryReelsRail';
import {useDiscoveryFavoritePage} from '../favorites/FavoriteStores';
import {useStoreMedia} from '../useStoreMedia';
import {useEffect,useRef,useState} from 'react';
import {categoryIconDigest,isBuiltinProductCategoryIcon,isBuiltinDiscoveryCategoryIcon,type DiscoveryCategoryIcon,type DiscoveryCategory} from '@bthwani/api-client';
import type {productClient,ActiveServiceArea,CityOperatingHours,FeaturedMarketingCampaign,MerchandisingBanner,Offer,PublishedStore,Session} from '@bthwani/api-client';
import {Badge,Body,Button,EmptyState,Row,SearchField,SectionTitle,Stack} from '@bthwani/ui/components';
import {radii} from '@bthwani/design-system';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import Feather from '@expo/vector-icons/Feather';
import {Image} from 'expo-image';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {discoveryCategoryGlyphs} from '../discovery-category-glyphs';
import {router} from 'expo-router';
import {Modal,Platform,Pressable,ScrollView,Text,View,useWindowDimensions} from 'react-native';
import type {StoreCarts} from '../../cart/cart';
import {acceptsOrders,browsePublishedStores,supportsDelivery,type StoreFilters,type StoreOrder} from './store-search';
import {serviceCities} from '../../home/browsing-location';
import {NearbyLocationPicker} from '../locations/NearbyLocationPicker';
import {localSimulation,syntheticLocation} from '@bthwani/ui/local-simulation';
import {addressOrigin,compactDistanceLabel,straightLineKm,type NearbyOrigin} from '../locations/nearby-stores';
import {cityHoursToday} from '../../stores/metadata/city-hours-today';
import {DiscoveryHero} from '../DiscoveryHero';
import {NextOpening} from '../../stores/NextOpening';
const storeReelTargets=['store','product','offer'] as const;

function StoreCardStars({rating}:{rating?:{total:number;count:number}}){
 const t=useDesignTheme();
 const count=rating?.count??0;
 const filled=count>0?Math.max(0,Math.min(5,Math.round(rating!.total/count))):0;
 return <View accessible accessibilityLabel={count>0?`التقييم ${(rating!.total/count).toFixed(1)} من 5، ${count} تقييم`:'لا توجد تقييمات بعد'}
  style={{flexDirection:'row',alignItems:'center',justifyContent:'center',gap:1}}>
  {[1,2,3,4,5].map(star=>(
   <MaterialCommunityIcons key={star} name={star<=filled?'star':'star-outline'} size={12}
    color={star<=filled?t.accent:t.muted} accessible={false}/>
  ))}
 </View>;
}

function StoreAvatar({name,imageUri,imageAlt,size=88}:{name:string;imageUri?:string;imageAlt?:string;size?:number}){
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 const [failed,setFailed]=useState<string>();
 const word=name.trim().split(/\s+/).at(-1)??'';
 const initial=Array.from(word.replace(/^ال(?=.)/u,''))[0]??'•';
 return <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
  {...(Platform.OS==='web'?{'aria-hidden':true}:{})}
  style={{width:size,height:size,backgroundColor:t.tint,borderRadius:14,overflow:'hidden',
   alignItems:'center',justifyContent:'center'}}>
  {imageUri&&failed!==imageUri?<Image source={{uri:imageUri}} accessibilityLabel={imageAlt||name}
   onError={()=>setFailed(imageUri)} contentFit="cover" cachePolicy="none" style={{width:'100%',height:'100%'}}/>:
   <Text style={[typeStyle('title'),{color:t.accent}]}>{initial}</Text>}
 </View>;
}

function CategoryTile({category,onPress,imageUri,tile=false}:{category:{id:number;nameAr:string;icon:DiscoveryCategoryIcon};
 onPress:()=>void;imageUri:(digest:string)=>string;tile?:boolean}){
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 const icon=category.icon;
 const digest=categoryIconDigest(icon);
 const uri=digest?imageUri(digest):null;
 const [failedUri,setFailedUri]=useState<string|null>(null);
 const boxSize=tile?64:56;
 const glyph=uri&&failedUri!==uri?<Image source={{uri}} contentFit="contain" cachePolicy="none"
   onError={()=>setFailedUri(uri)} style={{width:tile?34:26,height:tile?34:26}}/>:
  isBuiltinProductCategoryIcon(icon)?
   <Feather name={icon==='shirt'?'shopping-bag':icon} size={tile?28:22} color={t.accent}/>:
  isBuiltinDiscoveryCategoryIcon(icon)&&!digest?
   <MaterialCommunityIcons name={discoveryCategoryGlyphs[icon as keyof typeof discoveryCategoryGlyphs]} size={tile?30:24} color={t.accent}/>:
   <Feather name="grid" size={tile?28:22} color={t.accent}/>;
 if(tile)return <Pressable accessibilityRole="button" accessibilityLabel={category.nameAr} onPress={onPress}
  style={({pressed})=>({backgroundColor:pressed?t.tint:t.control,borderColor:t.border,borderWidth:1,
   borderRadius:14,padding:10,flexBasis:'30%',flexGrow:1,maxWidth:'33.333%',minHeight:98,justifyContent:'center',
   alignItems:'center',gap:6})}>
  {glyph}
  <Text numberOfLines={2} ellipsizeMode="tail" style={[typeStyle('caption'),{textAlign:'center',color:t.text,fontWeight:'600'}]}>{category.nameAr}</Text>
 </Pressable>;
 return <Pressable accessibilityRole="button" accessibilityLabel={category.nameAr} onPress={onPress}
  style={{width:82,alignItems:'center',gap:5}}>
  {({pressed})=><>
   <View style={{width:boxSize,height:boxSize,borderRadius:16,backgroundColor:pressed?t.tint:t.surface,
    borderColor:t.border,borderWidth:1,alignItems:'center',justifyContent:'center'}}>
    {glyph}
   </View>
   <Text numberOfLines={2} ellipsizeMode="tail" style={[typeStyle('caption'),{textAlign:'center',color:t.text,fontWeight:'600',lineHeight:17,width:'100%'}]}>{category.nameAr}</Text>
  </>}
 </Pressable>;
}

export function StoreDiscoveryResults({searchMode=false,api,session,scope,allStores,stores,serviceAreas,serviceAreasState='ready',onRetryServiceAreas,banners=[],offerBanners=[],offerBannersFailed=false,onRetryOfferBanners,campaigns=[],carts,query,busy,filters,onFilters,onQuery,onOpen,onOpenCard,onOpenCampaign,productSearch,productSearchOpen,setProductSearchOpen,onOpenProduct,onOpenDiscoveryProduct,onChangeOffer,cartReady,onRefresh,refreshing,browseOnly,filtersOpen,onToggleFilters,order,onOrder,nearby,browsingAddressId,browsingAreaId,onNearby,requestedPage,onPage,favoriteOnly,favoriteStatus,onFavoriteOnly,onFavoriteRefresh,onClearFilters}:{
 searchMode?:boolean;api:ReturnType<typeof productClient>;filtersOpen:boolean;onToggleFilters:()=>void;browseOnly:boolean;onRefresh:()=>void;refreshing:boolean;allStores:PublishedStore[];filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 favoriteOnly:boolean;favoriteStatus:'idle'|'loading'|'ready'|'error';onFavoriteOnly:(value:boolean)=>void;onFavoriteRefresh:()=>void;onClearFilters:()=>void;
 session?:Session;scope?:string;
 order:StoreOrder;onOrder:(order:StoreOrder)=>void;nearby:NearbyOrigin|null;browsingAddressId?:number;browsingAreaId?:number;onNearby:(origin:NearbyOrigin|null)=>void;requestedPage:number;onPage:(page:number)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];serviceAreasState?:'loading'|'ready'|'error';onRetryServiceAreas?:()=>void;banners?:MerchandisingBanner[];offerBanners?:MerchandisingBanner[];offerBannersFailed?:boolean;onRetryOfferBanners?:()=>void;campaigns?:FeaturedMarketingCampaign[];carts:StoreCarts;query:string;busy:boolean;
 onQuery:(value:string)=>void;onOpen:(id:number,gtin?:string,quantity?:number)=>void;onOpenCard:(id:number)=>void;onOpenCampaign:(id:number,campaignId:number)=>void;
 productSearch:ReturnType<typeof useDiscoveryProductSearch>;productSearchOpen:boolean;setProductSearchOpen:(open:boolean)=>void;onOpenProduct:(storeId:number,itemId:number,measured:boolean)=>void;
 onChangeOffer:(offer:Offer,delta:1|-1)=>boolean;cartReady:boolean;
 onOpenDiscoveryProduct:(storeId:number,itemId:number,measured:boolean)=>void;
}){
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const [barcodeRequested,setBarcodeOpen]=useState(false);
 const barcodeOpen=searchMode&&barcodeRequested;
 useEffect(()=>{if(!searchMode)setBarcodeOpen(false)},[searchMode]);
 const [categoriesOpen,setCategoriesOpen]=useState(false);
 const showProductShelf=!searchMode&&!browseOnly&&!query.trim()&&!filtersOpen&&!productSearchOpen&&!favoriteOnly;
 const productCategories=useProductCategories(api,showProductShelf);
 const [nearbyOpen,setNearbyOpen]=useState(false);
 const nearbyRequest=useRef(0);
 const [resolvingNearby,setResolvingNearby]=useState(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: invalidate pending reads when their authorization or selected address changes.
 useEffect(()=>{
  setResolvingNearby(false);
  return ()=>{nearbyRequest.current++};
 },[api,session,scope,browsingAddressId,browsingAreaId]);
 function cancelNearbyRequest(){
  nearbyRequest.current++;
  setResolvingNearby(false);
 }
 function changeOrder(next:StoreOrder){
  cancelNearbyRequest();
  onOrder(next);
 }
 async function chooseNearby(){
  cancelNearbyRequest();
  if(nearby){onOrder('nearby');return}
  if(!session||!scope||browsingAddressId===undefined){setNearbyOpen(true);return}
  const request=nearbyRequest.current;
  setResolvingNearby(true);
  let origin:NearbyOrigin|null=null;
  try{
   const addresses=await api.customerAddresses(session);
   const address=addresses.find(item=>item.id===browsingAddressId);
   if(address&&address.serviceAreaId===browsingAreaId)origin=addressOrigin(address,scope);
  }catch{/* The picker offers a retry or device location. */}
  if(request!==nearbyRequest.current)return;
  setResolvingNearby(false);
  if(origin)onNearby(origin);
  else setNearbyOpen(true);
 }

 const result=browsePublishedStores(stores,order,requestedPage,nearby);
 const storeMedia=useStoreMedia(api,result.items.map(store=>store.id),refreshing);
 const favorites=useDiscoveryFavoritePage(api,session,scope,
  barcodeOpen||productSearchOpen?'':result.items.map(store=>store.id).join(','),onFavoriteRefresh);
 const [favoritePrompt,setFavoritePrompt]=useState(false);
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 const [discoveryCategoryAttempt,setDiscoveryCategoryAttempt]=useState(0);
 const [discoveryCategoryRead,setDiscoveryCategoryRead]=useState<{api:typeof api;attempt:number;items:DiscoveryCategory[]|null}>();
 const [cityHours,setCityHours]=useState<CityOperatingHours[]>([]);
 const [hoursClock,setHoursClock]=useState(()=>new Date());
 useEffect(()=>{
  let live=true,loading=false;
  async function refreshHours(){
   if(loading)return;
   loading=true;
   try{const items=await api.listCityOperatingHours();if(live)setCityHours(items)}
   catch{if(live)setCityHours([])}
   finally{loading=false;if(live)setHoursClock(new Date())}
  }
  void refreshHours();
  const timer=setInterval(()=>void refreshHours(),60000);
  return ()=>{live=false;clearInterval(timer)};
 },[api]);
 useEffect(()=>{
  let live=true;
  void api.publicDiscoveryCategories().then(items=>{if(live)setDiscoveryCategoryRead({api,attempt:discoveryCategoryAttempt,items:items.filter(item=>item.destination!=='reservations')})},
   ()=>{if(live)setDiscoveryCategoryRead({api,attempt:discoveryCategoryAttempt,items:null})});
  return ()=>{live=false};
 },[api,discoveryCategoryAttempt]);
 const discoveryCategories=discoveryCategoryRead?.api===api&&discoveryCategoryRead.attempt===discoveryCategoryAttempt?discoveryCategoryRead.items:undefined;
 function openDiscoveryCategory(c:DiscoveryCategory){
  setCategoriesOpen(false);setBarcodeOpen(false);setProductSearchOpen(false);
  if(c.destination==='stores'){
   onFilters({...filters,categoryId:c.id});
   router.replace({pathname:'/',params:{browse:'1'}});
  }else if(c.destination==='parcels')router.replace({pathname:'/',params:{parcels:'1'}});
  else if(c.destination==='rides')router.replace({pathname:'/',params:{rides:'1'}});
  else if(c.destination==='shopping')router.replace({pathname:'/',params:{shopping:'1'}});
 }
 const methodLabel=filters.method==='pickup'?'استلام':filters.method==='delivery'?'توصيل':'';
 const selectedArea=serviceAreas.find(a=>a.serviceAreaId===filters.serviceAreaId);
 const cities=serviceCities(serviceAreas);
 const selectedCity=cities.find(city=>city.cityId===filters.cityId);
 const areaLabel=selectedArea?`${selectedArea.cityName} — ${selectedArea.serviceAreaName}`:filters.serviceAreaId!==undefined?(serviceAreasState==='error'?'تعذّر التحقق من منطقة الخدمة المختارة':serviceAreasState==='loading'?'جارٍ التحقق من منطقة الخدمة المختارة...':'منطقة الخدمة المختارة غير ظاهرة حاليًا'):'';
 const cityLabel=selectedCity?`${selectedCity.cityName} · كل مناطق التوصيل`:filters.cityId!==undefined?'مدينة التوصيل المختارة غير متاحة للتحقق حاليًا':'';
 const filterSummary=[favoriteOnly?'المفضلة':'',methodLabel,filters.acceptingNow?'يستقبل الطلبات الآن':'',areaLabel,cityLabel,discoveryCategories?.find(c=>c.id===filters.categoryId)?.nameAr].filter(Boolean).join(' · ');
 const hasFilters=favoriteOnly||filters.categoryId!==undefined||filters.method!==undefined||filters.acceptingNow===true||filters.serviceAreaId!==undefined||filters.cityId!==undefined;
 const favoriteUnavailable=favoriteOnly&&favoriteStatus!=='ready';
 const publicationOrderAvailable=allStores.some(store=>!!store.publishedAt);
 const searching=query.trim().length>0;
 const openStoreCount=allStores.filter(acceptsOrders).length;
 const featuredStore=result.items.find(store=>storeMedia.rows.some(row=>row.storeId===store.id&&(row.cover||row.logo)))??result.items[0];
 const featuredMedia=featuredStore?storeMedia.rows.find(row=>row.storeId===featuredStore.id):undefined;
 const featuredAsset=featuredMedia?.cover??featuredMedia?.logo;
 const featuredMediaKind=featuredMedia?.cover?'cover':featuredMedia?.logo?'logo':undefined;
 const linkedBanners=banners.filter(banner=>banner.destination.kind!=='none');
 const selectedHoursCityId=selectedArea?.cityId??filters.cityId;
 const activeCityHours=cityHours.find(h=>h.cityId===selectedHoursCityId);
 const todayPeriods=activeCityHours?.scheduleEnabled?cityHoursToday(activeCityHours.weeklyHours,hoursClock):[];
 const cityHoursLabel=activeCityHours?.scheduleEnabled&&todayPeriods.length>0
  ?`أوقات دوام ${activeCityHours.cityName}: ${todayPeriods.map(p=>`${p.opensAt} - ${p.closesAt}`).join('، ')}`
  :activeCityHours?.scheduleEnabled
   ?`${activeCityHours.cityName}: مغلق اليوم`
   :undefined;
 const stripOpen=activeCityHours?.scheduleEnabled?activeCityHours.openNow:openStoreCount>0;
 const stripKnown=!!activeCityHours?.scheduleEnabled||allStores.length>0;
 const availabilityStrip=!searchMode&&!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen?
  <View testID="discovery-availability-strip"
   style={{flexDirection:'row',alignItems:'center',justifyContent:'space-between',gap:8,
    backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:14,paddingHorizontal:12,paddingVertical:8}}>
   <Text numberOfLines={1} style={[typeStyle('caption'),{color:t.text,fontWeight:'600',flexShrink:1}]}>
    {cityHoursLabel
     ??(allStores.length===0
      ?(selectedCity?`دوام ${selectedCity.cityName}: غير محدد بعد`:'أوقات دوام المدينة غير محددة بعد')
      :openStoreCount>0?`متاجر مفتوحة الآن: ${openStoreCount} من ${allStores.length}`:'جميع المتاجر المنشورة مغلقة حاليًا')}
   </Text>
   <View style={{backgroundColor:stripOpen?t.tint:t.control,borderRadius:999,paddingHorizontal:10,paddingVertical:3}}>
    <Text style={[typeStyle('caption'),{color:stripOpen?t.accent:t.muted,fontWeight:'700'}]}>
     {!stripKnown?'غير محدد':stripOpen?'مفتوح':'مغلق'}
    </Text>
   </View>
  </View>:null;
 function returnToStoreSearch(){
  onQuery(productSearch.term);
  setProductSearchOpen(false);
 }
 return <Stack gap="md">
  {availabilityStrip}
  {(searchMode||productSearchOpen)&&!barcodeOpen?<Stack gap="sm" testID="discovery-search-header">
   <View style={{flexDirection:'row',alignItems:'center',gap:8,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:16,paddingHorizontal:8,paddingVertical:6}}>
    <Pressable accessibilityRole="button" accessibilityLabel="العودة من البحث"
     onPress={()=>{onQuery('');setProductSearchOpen(false);if(filtersOpen)onToggleFilters();if(searchMode)router.replace('/')}}
     style={({pressed})=>({width:36,height:36,borderRadius:18,backgroundColor:pressed?t.tint:t.control,alignItems:'center',justifyContent:'center'})}>
     <Feather name="arrow-right" size={18} color={t.text}/>
    </Pressable>
    <View style={{flex:1}}>
     {productSearchOpen?<SearchField key="products" accessibilityLabel="البحث عن منتج في جميع المتاجر"
      placeholder="ابحث عن منتج..." value={productSearch.term} clearLabel="مسح البحث عن المنتجات"
      onChangeText={productSearch.change} onSubmitEditing={value=>{if(!busy)productSearch.submit(value)}}/>:<SearchField key="stores" accessibilityLabel="البحث في المتاجر"
      placeholder="ابحث عن متجر..." value={query}
      onChangeText={value=>{if(value.trim())setBarcodeOpen(false);onQuery(value)}}/>}
    </View>
   </View>
   <View accessibilityRole="tablist" style={{flexDirection:'row',borderBottomWidth:1,borderBottomColor:t.border}}>
    <Pressable accessibilityRole="tab" accessibilityLabel="المتاجر" accessibilityState={{selected:!productSearchOpen&&!filtersOpen}}
     onPress={()=>{if(filtersOpen)onToggleFilters();if(productSearchOpen)returnToStoreSearch()}}
     style={{flex:1,alignItems:'center',paddingVertical:8,borderBottomWidth:2,borderBottomColor:!productSearchOpen&&!filtersOpen?t.accent:'transparent'}}>
     <Text style={[typeStyle('caption'),{color:!productSearchOpen&&!filtersOpen?t.accent:t.muted,fontWeight:!productSearchOpen&&!filtersOpen?'700':'500'}]}>المتاجر</Text>
    </Pressable>
    <Pressable accessibilityRole="tab" accessibilityLabel="المنتجات" accessibilityState={{selected:productSearchOpen}}
     onPress={()=>{
      if(filtersOpen)onToggleFilters();
      setBarcodeOpen(false);
      if(!productSearchOpen){
       if(query){productSearch.change(query);void productSearch.run(0,null,query)}
       onQuery('');
       setProductSearchOpen(true);
      }
     }}
     style={{flex:1,alignItems:'center',paddingVertical:8,borderBottomWidth:2,borderBottomColor:productSearchOpen?t.accent:'transparent'}}>
     <Text style={[typeStyle('caption'),{color:productSearchOpen?t.accent:t.muted,fontWeight:productSearchOpen?'700':'500'}]}>المنتجات</Text>
    </Pressable>
    <Pressable accessibilityRole="tab" accessibilityLabel="تصفية" accessibilityState={{selected:filtersOpen}}
     onPress={()=>{setBarcodeOpen(false);if(productSearchOpen)returnToStoreSearch();onToggleFilters()}}
     style={{flex:1,alignItems:'center',paddingVertical:8,borderBottomWidth:2,borderBottomColor:filtersOpen?t.accent:'transparent'}}>
     <Text style={[typeStyle('caption'),{color:filtersOpen?t.accent:t.muted,fontWeight:filtersOpen?'700':'500'}]}>تصفية</Text>
    </Pressable>
   </View>
  </Stack>:null}
  {favoritePrompt&&!session?<Stack gap="xs">
   <Body color="muted">سجّل الدخول لعرض متاجرك المفضلة.</Body>
   <Button compact variant="secondary" onPress={()=>router.replace({pathname:'/',params:{account:'1'}})}>تسجيل الدخول</Button>
  </Stack>:null}
  {productSearchOpen&&!barcodeOpen?<DiscoveryProductSearch api={api} search={productSearch} stores={allStores} busy={busy}
   carts={carts} cartReady={cartReady} onChangeOffer={onChangeOffer}
   onOpen={onOpenProduct} onBarcode={searchMode?()=>setBarcodeOpen(true):undefined}/>:null}
  {searchMode&&!barcodeOpen&&!productSearchOpen?<Button compact touchTarget variant="ghost" onPress={()=>setBarcodeOpen(true)}>البحث بالباركود</Button>:null}
  {barcodeOpen?<Stack gap="sm"><Button compact touchTarget variant="ghost" onPress={()=>setBarcodeOpen(false)}>العودة إلى البحث</Button>
   <DiscoveryBarcode api={api} stores={allStores} onOpen={onOpen} onOpenMeasured={(storeId,itemId)=>onOpenProduct(storeId,itemId,true)} busy={busy}/></Stack>:null}
  {!barcodeOpen&&!productSearchOpen?<>
  {!searchMode&&!browseOnly&&!searching&&!hasFilters&&!filtersOpen&&!barcodeOpen&&!productSearchOpen&&linkedBanners.length===0&&featuredStore&&featuredAsset&&featuredMediaKind?
   <DiscoveryHero storeName={featuredStore.name}
    imageUri={api.storeMediaImageUri(featuredStore.id,featuredMediaKind,featuredAsset.digest)}
    onOpenStore={()=>onOpenCard(featuredStore.id)}/>:null}
  {!searchMode&&!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen&&linkedBanners.length>0?<Stack gap="xs">
   <DiscoveryBannerRail banners={linkedBanners} imageUri={(id,digest)=>api.publicBannerImageUri(id,digest,'discovery')} onOpen={banner=>openDiscoveryBanner(banner,onOpen)}/>
  </Stack>:null}
  {!browseOnly&&!searching&&!filtersOpen?<Stack gap="xs">
   {discoveryCategories===undefined?<Body role="status">جارٍ تحميل التصنيفات…</Body>:discoveryCategories===null?
    <Button variant="secondary" onPress={()=>setDiscoveryCategoryAttempt(n=>n+1)}>إعادة تحميل التصنيفات</Button>:
    <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:10,paddingVertical:4,alignItems:'flex-start'}}>
     <Pressable accessibilityRole="button" accessibilityLabel="كل التصنيفات" onPress={()=>setCategoriesOpen(true)}
      style={{width:82,alignItems:'center',gap:5}}>
      <View style={{width:56,height:56,borderRadius:16,backgroundColor:t.tint,alignItems:'center',justifyContent:'center'}}>
       <Feather name="grid" size={22} color={t.accent}/>
      </View>
      <Text numberOfLines={2} ellipsizeMode="tail" style={[typeStyle('caption'),{textAlign:'center',color:t.accent,fontWeight:'700',lineHeight:17,width:'100%'}]}>كل التصنيفات</Text>
     </Pressable>
     {discoveryCategories.map(c=><CategoryTile key={c.id} category={c} imageUri={api.categoryIconImageUri} onPress={()=>openDiscoveryCategory(c)}/>)}
    </ScrollView>}
   <Modal visible={categoriesOpen} transparent animationType="fade" onRequestClose={()=>setCategoriesOpen(false)}>
    <View style={{flex:1,backgroundColor:t.overlay,alignItems:'center',justifyContent:'center',padding:16}}>
     <View accessibilityViewIsModal style={{width:'100%',maxWidth:560,maxHeight:'85%',backgroundColor:t.surface,
      borderRadius:radii.card,padding:16,gap:12}}>
      <Row alignItems="center" justifyContent="space-between" gap="sm">
       <SectionTitle>كل التصنيفات</SectionTitle>
       <Button compact variant="ghost" onPress={()=>setCategoriesOpen(false)}>إغلاق التصنيفات</Button>
      </Row>
      <ScrollView contentContainerStyle={{gap:12}}>
       <Row gap="sm" flexWrap="wrap">
        {(discoveryCategories??[]).map(c=><CategoryTile key={c.id} category={c} imageUri={api.categoryIconImageUri} tile onPress={()=>openDiscoveryCategory(c)}/>)}
       </Row>
      </ScrollView>
     </View>
    </View>
   </Modal>
  </Stack>:null}
  {!searchMode&&!browseOnly&&!searching&&!filtersOpen?<>
   {offerBannersFailed&&onRetryOfferBanners?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="alert" color="warning">تعذّر تحميل بنرات عروض التسوق.</Body>
    <Button compact variant="ghost" onPress={onRetryOfferBanners}>إعادة المحاولة</Button>
   </Row>:null}
   {offerBanners.length>0?<Stack gap="xs">
    <GentlePromoPopup campaigns={campaigns} onOpen={onOpenCampaign}/>
    <DiscoveryOfferBanners api={api} banners={offerBanners} onOpen={onOpenCard}
     onCampaigns={campaigns.length?()=>router.push({pathname:'/',params:{campaigns:'1'}}):undefined}/>
   </Stack>:<MarketingCampaigns api={api}
    rows={filters.serviceAreaId!==undefined||filters.cityId!==undefined
     ?campaigns.filter(c=>stores.some(store=>store.id===c.storeId)):campaigns}
    discovery onOpen={onOpenCampaign}/>}
  </>:null}
  {filtersOpen?<Stack gap="sm">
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
   {serviceAreasState==='loading'?<Body role="status" color="muted">جارٍ تحميل مناطق التوصيل...</Body>:null}
   {serviceAreasState==='error'?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="alert" color="warning">تعذّر تحميل مناطق التوصيل. يمكنك متابعة تصفح المتاجر أو إعادة المحاولة.</Body>
    {onRetryServiceAreas?<Button compact variant="secondary" disabled={busy} onPress={onRetryServiceAreas}>إعادة تحميل المناطق</Button>:null}
   </Row>:null}
   {serviceAreasState==='ready'&&serviceAreas.length===0?<Body color="muted">لا توجد مناطق توصيل معروضة حالياً.</Body>:null}
   {serviceAreasState==='ready'&&cities.length>0?<Stack gap="xs">
    <Body emphasis="strong">مدن التوصيل</Body>
    <Row gap="sm" flexWrap="wrap">{cities.map(city=>{
     const selected=filters.cityId===city.cityId;
     return <Button key={city.cityId} compact selected={selected} variant={selected?'tonal':'ghost'}
      onPress={()=>onFilters({...filters,cityId:selected?undefined:city.cityId,serviceAreaId:undefined})}>{city.cityName}</Button>;
    })}</Row>
   </Stack>:null}
   {serviceAreasState==='ready'&&serviceAreas.length>0?<Row gap="sm" flexWrap="wrap">
    {serviceAreas.map(area=>{
     const selected=filters.serviceAreaId===area.serviceAreaId;
     return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'tonal':'ghost'}
      onPress={()=>onFilters({...filters,serviceAreaId:selected?undefined:area.serviceAreaId,cityId:undefined})}>
      {`${area.cityName} — ${area.serviceAreaName}`}
     </Button>
    })}
   </Row>:null}
  </Stack>:null}
  {hasFilters?<Row alignItems="center" gap="sm" flexWrap="wrap">
   <Body role="status" color="muted">{filterSummary||'التصفية الحالية'} ({stores.length})</Body>
   <Button compact variant="ghost" onPress={onClearFilters}>إلغاء التصفية</Button>
  </Row>:null}
  <Stack gap="sm">
   <View accessibilityRole="tablist" style={{flexDirection:'row',borderBottomWidth:1,borderBottomColor:t.border}}>
    {([
     ['all','الكل',!favoriteOnly&&order==='original',()=>{setFavoritePrompt(false);onFavoriteOnly(false);changeOrder('original')}],
     ['nearby','الأقرب',!favoriteOnly&&order==='nearby',()=>{setFavoritePrompt(false);onFavoriteOnly(false);void chooseNearby()}],
     ['recent','الجديدة',!favoriteOnly&&order==='recent',()=>{setFavoritePrompt(false);onFavoriteOnly(false);changeOrder('recent')}],
     ['favorites','المفضلة',favoriteOnly,()=>{cancelNearbyRequest();if(!session||!scope){setFavoritePrompt(true);return}setFavoritePrompt(false);onFavoriteOnly(true)}],
    ] as const).filter(([id])=>id!=='recent'||publicationOrderAvailable||order==='recent').map(([id,label,selected,action])=>(
     <Pressable key={id} accessibilityRole="tab" accessibilityLabel={label} accessibilityState={{selected}}
      onPress={action}
      style={{flex:1,alignItems:'center',paddingVertical:10,borderBottomWidth:2,borderBottomColor:selected?t.accent:'transparent'}}>
      <Text style={[typeStyle('body'),{color:selected?t.accent:t.muted,fontWeight:selected?'700':'500'}]}>{label}</Text>
     </Pressable>
    ))}
   </View>
   {browseOnly||searching||hasFilters?<Row alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>المتاجر المتاحة</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy||refreshing} onPress={onRefresh}>تحديث المتاجر</Button>
   </Row>:null}
   {favoriteUnavailable?favoriteStatus==='error'?<Row gap="sm" alignItems="center" flexWrap="wrap">
    <Body role="alert" color="warning">تعذر تحميل المتاجر المفضلة.</Body>
    <Button compact variant="secondary" onPress={onFavoriteRefresh}>إعادة تحميل قائمة المفضلة</Button>
   </Row>:<Body role="status" color="muted">جارٍ تحميل المتاجر المفضلة…</Body>:
    <Row alignItems="center" justifyContent="space-between" gap="sm">
     <Body role="status" size="caption" color="muted">{result.count} متجر</Body>
     {!nearby?<Button compact variant="ghost" onPress={()=>setNearbyOpen(true)}>إظهار المسافة</Button>:null}
    </Row>}
   {storeMedia.failed?<Row gap="sm" alignItems="center"><Body color="warning">تعذر تحميل صور المتاجر.</Body>
    <Button compact variant="secondary" onPress={storeMedia.retry}>إعادة تحميل الصور</Button></Row>:null}
   {favorites.failed?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="alert" color="warning">لم تتأكد حالة المفضلة.</Body>
    <Button compact variant="secondary" onPress={favorites.retry}>إعادة تحميل المفضلة</Button>
   </Row>:null}
   {!favoriteUnavailable&&(browseOnly||searching||hasFilters)&&(result.count>0||order!=='original')?<ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:8,alignItems:'center'}}>
    {([['original','الترتيب الافتراضي'],['name','حسب الاسم'],['available','المتاح أولاً'],['recent','الأحدث نشرًا'],['nearby','الأقرب']] as const)
     .filter(([value])=>(value!=='recent'||publicationOrderAvailable||order==='recent')&&(value!=='nearby'||allStores.length>0||order==='nearby')).map(([value,label])=>
     <Button key={value} compact selected={order===value} variant={order===value?'tonal':'secondary'}
      onPress={()=>value==='nearby'?void chooseNearby():changeOrder(value)}>{label}</Button>)}
   </ScrollView>:null}
   {resolvingNearby?<Body role="status" color="muted">جارٍ التحقق من عنوان التصفح…</Body>:null}
   {nearby?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body color="muted">المسافة من {nearby.label} · خط مستقيم تقريبي</Body>
    <Button compact variant="secondary" onPress={()=>setNearbyOpen(true)}>تغيير موقع الترتيب</Button>
    <Button compact variant="ghost" onPress={()=>onNearby(null)}>إلغاء موقع الترتيب</Button>
   </Row>:null}
   {nearbyOpen?<NearbyLocationPicker key={scope??'guest'} api={api} session={session} scope={scope} origin={nearby}
    onSelect={origin=>{onNearby(origin);setNearbyOpen(false)}} onStale={()=>onNearby(null)} onClose={()=>setNearbyOpen(false)}/>:null}
   {order==='nearby'&&!allStores.some(store=>store.discoveryLocation)?<Body role="status" color="muted">لا توجد مواقع متاجر منشورة لحساب المسافة حاليًا.</Body>:null}
   {order==='recent'&&!publicationOrderAvailable?<Body role="status" color="muted">وقت النشر غير متاح حاليًا.</Body>:null}
   {!favoriteUnavailable&&!stores.length?<Stack gap="sm"><EmptyState align="center" icon={<Feather name="search" size={24} color={t.accent}/>}
    title={searching||hasFilters?'لا توجد متاجر مطابقة للبحث أو التصفية الحالية.':'لا توجد متاجر معروضة حاليًا.'}
    description={searching||hasFilters?'يمكنك مسح البحث أو إزالة التصفية لعرض جميع المتاجر المتاحة.':'أعد تحديث القائمة أو تحقق من الفئات والخدمات الأخرى.'}
    action={searching||hasFilters?<Button compact variant="tonal" onPress={()=>{if(searching)onQuery('');if(hasFilters)onClearFilters()}}>مسح البحث والتصفية</Button>:<Button compact variant="secondary" disabled={busy||refreshing} onPress={onRefresh}>تحديث المتاجر</Button>}/>
    {searching?<Stack gap="xs">
     <Body color="muted">هل تريد إرسال غرض تملكه؟ يمكنك إنشاء طلب توصيل مستقل ومراجعة سعره قبل الموافقة.</Body>
     <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{parcels:'1'}})}>فتح وصل لي</Button>
    </Stack>:null}
   </Stack>:null}
   <View style={{flexDirection:wide?'row':'column',flexWrap:'wrap',columnGap:12}}>
    {result.items.map(store=>{
     const cartItemsCount=Object.keys(carts[store.id]??{}).length;
     const saved=favorites.saved?.has(store.id);
     const media=storeMedia.rows.find(row=>row.storeId===store.id);
     const logo=media?.logo;
     const primaryImage=logo?api.storeMediaImageUri(store.id,'logo',logo.digest):undefined;
     const primaryAlt=logo?.alt;
     const activeCampaign=campaigns.find(c=>c.storeId===store.id);
     const isOpen=acceptsOrders(store);
     const distancePoint=nearby?.point??(localSimulation?syntheticLocation:undefined);
     const distanceText=distancePoint&&store.discoveryLocation?compactDistanceLabel(straightLineKm(distancePoint,store.discoveryLocation)):undefined;
     return <View key={store.id} testID={`discovery-store-${store.id}`}
      style={{width:wide?(width>=1200?'32%':'49%'):'100%',backgroundColor:t.surface,
       borderWidth:1,borderColor:t.border,borderRadius:radii.card,paddingHorizontal:10,paddingVertical:10,marginBottom:8}}>
      <View style={{flexDirection:'row',alignItems:'stretch',gap:8,minHeight:72}}>
       <View style={{flex:1,minWidth:0,gap:4}}>
        <Pressable accessibilityRole="button" disabled={busy} onPress={()=>onOpenCard(store.id)}
         style={{flexDirection:'row',alignItems:'center',gap:10}}>
         <View style={{width:68,alignItems:'center',gap:3,flexShrink:0}}>
          <StoreAvatar name={store.name} imageAlt={primaryAlt} imageUri={primaryImage} size={58}/>
          {distanceText?<Text numberOfLines={1} style={[typeStyle('caption'),{color:t.text,fontSize:11,fontWeight:'700',textAlign:'center'}]}>{distanceText}</Text>:
           store.discoveryLocation?<Pressable accessibilityRole="button" accessibilityLabel={`حساب المسافة إلى ${store.name}`}
            onPress={()=>setNearbyOpen(true)} hitSlop={4} style={{flexDirection:'row',alignItems:'center',gap:2}}>
            <Feather name="map-pin" size={10} color={t.accent}/>
            <Text numberOfLines={1} style={[typeStyle('caption'),{color:t.accent,fontSize:10,fontWeight:'600'}]}>المسافة</Text>
           </Pressable>:null}
          <StoreCardStars rating={store.rating}/>
         </View>
         <View style={{flex:1,minWidth:0,gap:4}}>
          <Text numberOfLines={1} style={[typeStyle('body'),{color:t.text,fontWeight:'700',fontSize:15}]}>{store.name}</Text>
          <Text numberOfLines={2} style={[typeStyle('caption'),{color:t.muted,fontSize:12}]}>{[store.address,store.city].filter(Boolean).join(' · ')||store.activity}</Text>
          {!isOpen&&store.scheduleEnabled&&store.nextOpeningAt?<NextOpening instant={store.nextOpeningAt}/>:null}
          <Row gap="xs" alignItems="center" flexWrap="wrap">
           {store.pickupEnabled?<Badge tone="neutral">استلام</Badge>:null}
           {supportsDelivery(store)?<Badge tone="neutral">توصيل</Badge>:null}
           {cartItemsCount>0?<Badge tone="accent">{`في السلة (${cartItemsCount})`}</Badge>:null}
           {activeCampaign?<Badge tone="accent">{activeCampaign.title}</Badge>:null}
          </Row>
         </View>
        </Pressable>
       </View>
       <View style={{alignItems:'flex-end',justifyContent:'space-between',gap:6}}>
        <View style={{flexDirection:'row',alignItems:'center',gap:4,backgroundColor:isOpen?t.tint:t.control,borderRadius:999,paddingHorizontal:9,paddingVertical:3}}>
         <View style={{width:6,height:6,borderRadius:3,backgroundColor:isOpen?t.accent:t.muted}}/>
         <Text style={[typeStyle('caption'),{color:isOpen?t.accent:t.muted,fontWeight:'700'}]}>
          {isOpen?'مفتوح':!store.acceptingOrders?'مغلق':store.scheduleEnabled&&!store.openNow?'مغلق':'غير متاح'}
         </Text>
        </View>
        {saved!==undefined?<Pressable accessibilityRole="button" accessibilityState={{selected:saved,disabled:busy||favorites.isPending(store.id)}}
         accessibilityLabel={saved?`إزالة ${store.name} من المفضلة`:`حفظ ${store.name} في المفضلة`}
         disabled={busy||favorites.isPending(store.id)} onPress={()=>void favorites.toggle(store.id)}
         style={{width:34,height:34,borderRadius:17,backgroundColor:t.control,alignItems:'center',justifyContent:'center'}}>
         <Feather name="heart" size={18} color={saved?t.accent:t.muted}/>
        </Pressable>:null}
       </View>
      </View>
     </View>;
    })}
   </View>
   {result.pages>1?<Row alignItems="center" gap="sm">
    <Button compact variant="secondary" disabled={result.page===0} onPress={()=>onPage(result.page-1)}>الصفحة السابقة للمتاجر</Button>
    <Body role="status">صفحة {result.page+1} من {result.pages}</Body>
    <Button compact variant="secondary" disabled={result.page===result.pages-1} onPress={()=>onPage(result.page+1)}>الصفحة التالية للمتاجر</Button>
   </Row>:null}
   {showProductShelf&&!hasFilters?<Stack gap="sm">
    {productCategories.error?<Row gap="sm" alignItems="center" flexWrap="wrap">
     <Body role="alert" color="warning">تعذّر تحميل أقسام المنتجات.</Body>
     <Button compact variant="secondary" onPress={productCategories.retry}>إعادة تحميل الأقسام</Button>
    </Row>:productCategories.loading?<Body role="status" color="muted">جارٍ تحميل أقسام المنتجات…</Body>:
     <DiscoveryProductShelf api={api} categories={productCategories.items} stores={allStores}
      disabled={busy} carts={carts} cartReady={cartReady} onChangeOffer={onChangeOffer}
      onOpen={onOpenDiscoveryProduct} onCategory={category=>{
       productSearch.openCategory(category.id,category.nameAr);
       setProductSearchOpen(true);
      }}/>}
   </Stack>:null}
   {!searchMode&&!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen?<View testID="discovery-reels-section">
    <DiscoveryReelsRail api={api} targetTypes={storeReelTargets} onOpenStore={(storeId)=>onOpen(storeId)}
     onOpenReservationOffer={(storeId,offerId)=>router.replace({pathname:'/',params:{reservations:'1',reservationStoreId:String(storeId),reservationOfferId:String(offerId)}})}/>
   </View>:null}
  </Stack>
  </>:null}
 </Stack>;
}
