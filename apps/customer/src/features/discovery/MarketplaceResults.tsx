import {MarketplaceBarcode} from './MarketplaceBarcode';
import {MarketplaceProductSearch,type useMarketplaceProductSearch} from './MarketplaceProductSearch';
import {MarketingCampaigns} from './MarketingCampaigns';
import {openMarketplaceBanner} from './MarketplaceBanner';
import {MarketplaceBannerRail} from './MarketplaceBannerRail';
import {DiscoveryHero} from './DiscoveryHero';
import {useMarketplaceFavoritePage} from './FavoriteStores';
import {useState} from 'react';
import type {productClient,ActiveServiceArea,FeaturedMarketingCampaign,MerchandisingBanner,PublishedStore,Session} from '@bthwani/api-client';
import {Badge,Body,Button,EmptyState,ItemTitle,Row,SearchField,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {elevation,radii,spacing} from '@bthwani/design-tokens';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Modal,Platform,Pressable,ScrollView,Text,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import type {StoreCarts} from '../cart/cart';
import {acceptsOrders,browsePublishedStores,supportsDelivery,type StoreFilters,type StoreOrder} from './store-search';

const categoryImages={
 produce:require('../../../assets/category-produce.png'),
 bakery:require('../../../assets/category-bakery.png'),
 restaurant:require('../../../assets/category-restaurant.png'),
 grocery:require('../../../assets/category-grocery.png'),
};
function categoryImage(activity:string){
 if(/مخبز|مخابز|حلويات|فرن/.test(activity))return categoryImages.bakery;
 if(/مطعم|مطاعم|مأكولات/.test(activity))return categoryImages.restaurant;
 if(/خضار|فواكه/.test(activity))return categoryImages.produce;
 if(/سوبر|بقالة|ماركت/.test(activity))return categoryImages.grocery;
 return undefined;
}
type Icon=React.ComponentProps<typeof Feather>['name'];
const services=[
 ['stores','shopping-bag','المتاجر والطلبات','تسوق من المتاجر والمطاعم القريبة',{browse:'1'}],
 ['parcels','package','وصل لي','أرسل غرضًا من نقطة إلى نقطة',{parcels:'1'}],
 ['rides','map','نقل الركاب','اطلب رحلة مستقلة داخل مناطق الخدمة',{rides:'1'}],
] as const;
function activityIcon(activity:string):Icon{
 if(/مخبز|مخابز|حلويات|فرن/.test(activity))return 'coffee';
 if(/مطعم|مطاعم|مأكولات/.test(activity))return 'shopping-bag';
 if(/خضار|فواكه/.test(activity))return 'sun';
 if(/سوبر|بقالة|ماركت/.test(activity))return 'shopping-cart';
 if(/صيدلية/.test(activity))return 'plus-circle';
 return 'grid';
}

// A Store has no verified public logo in the current Store contract. Keep
// activity illustrations in the category picker, where they identify sections.
function StoreAvatar({name,wide}:{name:string;wide:boolean}){
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 const word=name.trim().split(/\s+/).at(-1)??'';
 const initial=Array.from(word.replace(/^ال(?=.)/u,''))[0]??'•';
 return <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
  {...(Platform.OS==='web'?{'aria-hidden':true}:{})}
  style={{width:wide?'100%':86,height:wide?96:76,backgroundColor:t.tint,borderRadius:12,
   alignItems:'center',justifyContent:'center'}}>
  <Text style={[typeStyle('title'),{color:t.accent}]}>{initial}</Text>
 </View>;
}

function CategoryChip({category,selected,onPress,tile=false}:{category:string;selected:boolean;onPress:()=>void;tile?:boolean}){
 const t=useDesignTheme();
 const [focused,setFocused]=useState(false);
 return <Pressable {...(Platform.OS==='web'?{'aria-pressed':selected}:{})} accessibilityRole="button" accessibilityLabel={category||'الكل'} accessibilityState={{selected}}
  onPress={onPress} onFocus={()=>setFocused(true)} onBlur={()=>setFocused(false)}
  style={{backgroundColor:selected?t.tint:t.surface,borderColor:focused?t.focus:selected?t.accent:t.border,borderWidth:1,
   borderRadius:14,padding:12,...(tile?{flexBasis:'30%',flexGrow:1,maxWidth:'33.333%',minHeight:100,justifyContent:'center' as const}:{minWidth:88}),alignItems:'center',gap:6}}>
  {categoryImage(category)?<Image source={categoryImage(category)} contentFit="cover"
   accessibilityLabel="صورة توضيحية للقسم" style={{width:tile?64:56,height:tile?44:38,borderRadius:8}}/>:
   <Feather name={activityIcon(category)} size={tile?30:23} color={t.accent}/>}
  <Body align="center" color={selected?'accent':'text'} emphasis={selected?'strong':undefined}>{category||'الكل'}</Body>
 </Pressable>;
}

export function MarketplaceResults({api,session,scope,allStores,stores,serviceAreas,serviceAreasState='ready',onRetryServiceAreas,banners=[],campaigns=[],carts,query,busy,filters,onFilters,onQuery,onOpen,onOpenCard,productSearch,productSearchOpen,setProductSearchOpen,onOpenProduct,onRefresh,refreshing,browseOnly,filtersOpen,onToggleFilters,order,onOrder,requestedPage,onPage}:{
 api:ReturnType<typeof productClient>;filtersOpen:boolean;onToggleFilters:()=>void;browseOnly:boolean;onRefresh:()=>void;refreshing:boolean;allStores:PublishedStore[];filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 session?:Session;scope?:string;
 order:StoreOrder;onOrder:(order:StoreOrder)=>void;requestedPage:number;onPage:(page:number)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];serviceAreasState?:'loading'|'ready'|'error';onRetryServiceAreas?:()=>void;banners?:MerchandisingBanner[];campaigns?:FeaturedMarketingCampaign[];carts:StoreCarts;query:string;busy:boolean;
 onQuery:(value:string)=>void;onOpen:(id:number,gtin?:string,quantity?:number)=>void;onOpenCard:(id:number)=>void;
 productSearch:ReturnType<typeof useMarketplaceProductSearch>;productSearchOpen:boolean;setProductSearchOpen:(open:boolean)=>void;onOpenProduct:(storeId:number,itemId:number)=>void;
}){
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const [barcodeOpen,setBarcodeOpen]=useState(false);
 const [categoriesOpen,setCategoriesOpen]=useState(false);
 const result=browsePublishedStores(stores,order,requestedPage);
 const favorites=useMarketplaceFavoritePage(api,session,scope,
  barcodeOpen||productSearchOpen?'':result.items.map(store=>store.id).join(','));
 const t=useDesignTheme();
 const categories=[...new Set(allStores.map(s=>s.activity).filter(Boolean))];
 const methodLabel=filters.method==='pickup'?'استلام':filters.method==='delivery'?'توصيل':'';
 const selectedArea=serviceAreas.find(a=>a.serviceAreaId===filters.serviceAreaId);
 const areaLabel=selectedArea?`${selectedArea.cityName} — ${selectedArea.serviceAreaName}`:filters.serviceAreaId!==undefined?(serviceAreasState==='error'?'تعذّر التحقق من منطقة الخدمة المختارة':serviceAreasState==='loading'?'جارٍ التحقق من منطقة الخدمة المختارة...':'منطقة الخدمة المختارة غير ظاهرة حاليًا'):'';
 const filterSummary=[methodLabel,filters.acceptingNow?'يستقبل الطلبات الآن':'',areaLabel,filters.activity].filter(Boolean).join(' · ');
 const searching=query.trim().length>0;
 return <Stack gap="lg">
  <Stack gap="sm">
   <SearchField accessibilityLabel="البحث في المتاجر" placeholder={width<480?'ابحث عن متجر':'اسم المتجر، رقمه، المدينة أو النشاط'} value={query}
    onChangeText={value=>{if(value.trim()){setBarcodeOpen(false);setProductSearchOpen(false)}onQuery(value)}}/>
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <Button compact variant={filtersOpen?'tonal':'secondary'} expanded={filtersOpen} onPress={()=>{setBarcodeOpen(false);setProductSearchOpen(false);onToggleFilters()}}>تصفية</Button>
    <Button compact variant={productSearchOpen?'tonal':'secondary'} expanded={productSearchOpen} onPress={()=>{
     if(filtersOpen)onToggleFilters();
     setBarcodeOpen(false);
     if(!productSearchOpen&&query)onQuery('');
     setProductSearchOpen(!productSearchOpen);
    }}>البحث عن منتج</Button>
    <Button compact variant={barcodeOpen?'tonal':'secondary'} expanded={barcodeOpen} onPress={()=>{
     if(filtersOpen)onToggleFilters();
     setProductSearchOpen(false);
     if(!barcodeOpen&&query)onQuery('');
     setBarcodeOpen(!barcodeOpen);
    }}>البحث بالباركود</Button>
   </Row>
  </Stack>
  {!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen?<DiscoveryHero onBrowse={()=>router.replace({pathname:'/',params:{browse:'1'}})}/>:null}
  {!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen?<MarketingCampaigns api={api} rows={campaigns} marketplace onOpen={onOpen}/>:null}
  {!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen&&banners.length>0?<MarketplaceBannerRail banners={banners} imageUri={api.publicBannerImageUri} onOpen={banner=>openMarketplaceBanner(banner,onOpen)}/>:null}
  {!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen&&banners.length>0?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{bannerOffers:'1'}})}>جميع اللافتات المصوّرة</Button>:null}
  {!browseOnly&&!searching&&!barcodeOpen&&!productSearchOpen&&!filtersOpen?<Stack gap="sm" testID="customer-services-hub">
   <SectionTitle>خدمات بثواني</SectionTitle>
   <View style={{flexDirection:'row',gap:spacing.sm}}>
    {services.map(([key,icon,label,desc,params])=>
      <Pressable key={key} accessibilityRole="button" accessibilityLabel={label}
       onPress={()=>router.replace({pathname:'/',params})}
       style={({pressed})=>({flex:1,minWidth:0,alignItems:wide?'flex-start':'center',gap:spacing.sm,
        padding:wide?spacing.lg:spacing.sm,borderRadius:radii.card,borderWidth:1,borderColor:t.border,
        backgroundColor:pressed?t.tint:t.surface,...elevation.card})}>
       <Stack background="tint" radius="medium" padding="sm" alignItems="center" justifyContent="center">
        <Feather name={icon} size={22} color={t.accent}/>
       </Stack>
       <Stack gap="xxs">
        {wide?<ItemTitle>{label}</ItemTitle>:<Body size="caption" emphasis="strong" align="center">{label}</Body>}
        {wide?<Body size="caption" color="muted">{desc}</Body>:null}
       </Stack>
      </Pressable>
     )}
   </View>
  </Stack>:null}
  {productSearchOpen?<MarketplaceProductSearch api={api} search={productSearch} stores={allStores} busy={busy} onOpen={onOpenProduct}/>:null}
  {barcodeOpen?<MarketplaceBarcode api={api} stores={allStores} onOpen={onOpen} busy={busy}/>:null}
  {!barcodeOpen&&!productSearchOpen?<>
  {!browseOnly&&!searching&&!filtersOpen&&categories.length>0?<Stack gap="sm">
   <Row alignItems="center" justifyContent="space-between" gap="sm">
    <SectionTitle>الأقسام</SectionTitle>
    <Button compact variant="secondary" onPress={()=>setCategoriesOpen(true)}>كل التصنيفات</Button>
   </Row>
   <Row gap="sm" flexWrap="wrap">
    {['',...categories.slice(0,4)].map(category=>{
     const selected=(filters.activity??'')===category;
     return <CategoryChip key={category||'all'} category={category} selected={selected}
      onPress={()=>onFilters({...filters,activity:category||undefined})}/>;
    })}
   </Row>
   <Modal visible={categoriesOpen} transparent animationType="fade" onRequestClose={()=>setCategoriesOpen(false)}>
    <View style={{flex:1,backgroundColor:t.overlay,alignItems:'center',justifyContent:'center',padding:16}}>
     <View accessibilityViewIsModal style={{width:'100%',maxWidth:560,maxHeight:'85%',backgroundColor:t.surface,
      borderRadius:radii.card,padding:16,gap:12}}>
      <Row alignItems="center" justifyContent="space-between" gap="sm">
       <SectionTitle>كل التصنيفات</SectionTitle>
       <Button compact variant="ghost" onPress={()=>setCategoriesOpen(false)}>إغلاق التصنيفات</Button>
      </Row>
      <ScrollView contentContainerStyle={{gap:12}}>
       <Body emphasis="strong">الخدمات</Body>
       <Row gap="sm" flexWrap="wrap">
        {services.map(([key,icon,label,,params])=><Pressable key={key} accessibilityRole="button"
         accessibilityLabel={label}
         onPress={()=>{setCategoriesOpen(false);router.replace({pathname:'/',params})}}
         style={({pressed})=>({flexBasis:'30%',flexGrow:1,maxWidth:'33.333%',minHeight:100,
          alignItems:'center',justifyContent:'center',gap:6,padding:12,borderRadius:14,
          borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.tint:t.surface})}>
         <Feather name={icon} size={30} color={t.accent}/>
         <Body align="center">{label}</Body>
        </Pressable>)}
       </Row>
       <Body emphasis="strong">تصنيفات المتاجر</Body>
       <Row gap="sm" flexWrap="wrap">
        {['',...categories].map(category=><CategoryChip key={category||'all'} category={category} tile
         selected={(filters.activity??'')===category}
         onPress={()=>{onFilters({...filters,activity:category||undefined});setCategoriesOpen(false)}}/>)}
       </Row>
      </ScrollView>
     </View>
    </View>
   </Modal>
  </Stack>:null}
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
   {serviceAreasState==='ready'&&serviceAreas.length>0?<Row gap="sm" flexWrap="wrap">
    {serviceAreas.map(area=>{
     const selected=filters.serviceAreaId===area.serviceAreaId;
     return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'tonal':'ghost'}
      onPress={()=>onFilters({...filters,serviceAreaId:selected?undefined:area.serviceAreaId})}>
      {`${area.cityName} — ${area.serviceAreaName}`}
     </Button>
    })}
   </Row>:null}
  </Stack>:null}
  {filterSummary?<Row alignItems="center" gap="sm" flexWrap="wrap">
   <Body role="status" color="muted">{filterSummary} ({stores.length})</Body>
   <Button compact variant="ghost" onPress={()=>onFilters({})}>إلغاء التصفية</Button>
  </Row>:null}
  <Stack gap="md">
   <Row alignItems="center" gap="sm">
    <Stack flex={1}><SectionTitle>المتاجر المتاحة</SectionTitle></Stack>
    <Button compact variant="ghost" disabled={busy||refreshing} onPress={onRefresh}>تحديث المتاجر</Button>
   </Row>
   <Body role="status" color="muted">{result.count} متجر</Body>
   {favorites.failed?<Row alignItems="center" gap="sm" flexWrap="wrap">
    <Body role="alert" color="warning">لم تتأكد حالة المفضلة.</Body>
    <Button compact variant="secondary" onPress={favorites.retry}>إعادة تحميل المفضلة</Button>
   </Row>:null}
   {result.count>1?<Row gap="sm" flexWrap="wrap">
    {([['original','الترتيب الافتراضي'],['name','حسب الاسم'],['available','المتاح أولاً']] as const).map(([value,label])=>
     <Button key={value} compact selected={order===value} variant={order===value?'tonal':'secondary'}
      onPress={()=>onOrder(value)}>{label}</Button>)}
   </Row>:null}
   {!stores.length?<Stack gap="sm"><EmptyState align="center" icon={<Feather name="search" size={24} color={t.accent}/>}
    title={searching||filterSummary?'لا توجد متاجر مطابقة للبحث أو التصفية الحالية.':'لا توجد متاجر معروضة حاليًا.'}
    description={searching||filterSummary?'يمكنك مسح البحث أو إزالة التصفية لعرض جميع المتاجر المتاحة.':'أعد تحديث القائمة أو تحقق من الفئات والخدمات الأخرى.'}
    action={searching||filterSummary?<Button compact variant="tonal" onPress={()=>{if(searching)onQuery('');if(filterSummary)onFilters({})}}>مسح البحث والتصفية</Button>:<Button compact variant="secondary" disabled={busy||refreshing} onPress={onRefresh}>تحديث المتاجر</Button>}/>
    {searching?<Stack gap="xs">
     <Body color="muted">هل تريد إرسال غرض تملكه؟ يمكنك إنشاء طلب توصيل مستقل ومراجعة سعره قبل الموافقة.</Body>
     <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{parcels:'1'}})}>فتح وصل لي</Button>
    </Stack>:null}
   </Stack>:null}
   <View style={{flexDirection:wide?'row':'column',flexWrap:'wrap',gap:12}}>
    {result.items.map(store=>{
     const cartItemsCount=Object.keys(carts[store.id]??{}).length;
     const saved=favorites.saved?.has(store.id);
     return <View key={store.id} testID={`market-store-${store.id}`}
      style={{width:wide?'24%':'100%',borderRadius:18,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,gap:8,...elevation.card}}>
     <View style={{flexDirection:wide?'column':'row',gap:8,overflow:'hidden'}}>
      <StoreAvatar name={store.name} wide={wide}/>
      <Stack flex={1} padding="sm" gap="xs">
       <View style={{alignSelf:'flex-start'}}>
        <Body color="accent" background="tint" radius="small" padding="xs">{store.activity}</Body>
       </View>
       <ItemTitle>{store.name}</ItemTitle>
       <Body color="muted">{store.address ? `${store.city} · ${store.address}` : store.city}</Body>
       <Row gap="xs" flexWrap="wrap">
        {acceptsOrders(store)?<Badge tone="success">مفتوح للطلبات</Badge>:null}
        {store.rating&&store.rating.count>0?<Badge tone="neutral">{`★ ${(store.rating.total/store.rating.count).toFixed(1)} (${store.rating.count})`}</Badge>:null}
        {store.pickupEnabled?<Badge tone="neutral">استلام</Badge>:null}
        {supportsDelivery(store)?<Badge tone="neutral">توصيل</Badge>:null}
        {cartItemsCount>0?<Badge tone="accent">{`في السلة (${cartItemsCount})`}</Badge>:null}
       </Row>
      </Stack>
     </View>
     <Stack padding="sm" gap="sm">
      {!acceptsOrders(store)?<Body color="warning">{!store.acceptingOrders?'مغلق مؤقتًا':store.scheduleEnabled&&!store.openNow?'خارج ساعات العمل المحددة':'لا توجد طريقة خدمة متاحة'}</Body>:null}
      <Row gap="xs" flexWrap="wrap">
       <Button compact touchTarget flex={1} variant="tonal" disabled={busy} onPress={()=>onOpenCard(store.id)}>تصفّح المتجر</Button>
       {saved!==undefined?<Button compact touchTarget selected={saved} variant={saved?'tonal':'secondary'}
        aria-label={saved?`إزالة ${store.name} من المفضلة`:`حفظ ${store.name} في المفضلة`}
        disabled={busy||favorites.isPending(store.id)} onPress={()=>void favorites.toggle(store.id)}>
        {favorites.isPending(store.id)?'جارٍ التحديث…':saved?'محفوظ':'حفظ'}
       </Button>:null}
      </Row>
     </Stack>
    </View>;
    })}
   </View>
   {result.pages>1?<Row alignItems="center" gap="sm">
    <Button compact variant="secondary" disabled={result.page===0} onPress={()=>onPage(result.page-1)}>الصفحة السابقة للمتاجر</Button>
    <Body role="status">صفحة {result.page+1} من {result.pages}</Body>
    <Button compact variant="secondary" disabled={result.page===result.pages-1} onPress={()=>onPage(result.page+1)}>الصفحة التالية للمتاجر</Button>
   </Row>:null}
  </Stack>
  </>:null}
 </Stack>;
}
