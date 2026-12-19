import {useEffect,useState} from 'react';
import type {ActiveServiceArea,MerchandisingBanner,PublishedStore} from '@bthwani/api-client';
import {Badge,Body,Button,Card,EmptyState,Field,ItemTitle,Row,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {elevation} from '@bthwani/design-tokens';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Image,Platform,Pressable,View,useWindowDimensions} from 'react-native';
import {type StoreCarts} from '../cart/cart';
import {acceptsOrders,browsePublishedStores,supportsDelivery,type StoreFilters,type StoreOrder} from './store-search';

const foodWide=require('../../../assets/market-food-wide.png');
const foodMobile=require('../../../assets/market-food-mobile.png');
const categoryImages={
 produce:require('../../../assets/category-produce.png'),
 bakery:require('../../../assets/category-bakery.png'),
 restaurant:require('../../../assets/category-restaurant.png'),
 grocery:require('../../../assets/category-grocery.png'),
};
function categoryImage(activity:string){
 if(/مخبز|مخابز|حلويات|فرن/.test(activity))return categoryImages.bakery;
 if(/مطعم|مأكولات/.test(activity))return categoryImages.restaurant;
 if(/خضار|فواكه/.test(activity))return categoryImages.produce;
 if(/سوبر|بقالة|ماركت/.test(activity))return categoryImages.grocery;
 return undefined;
}
type Icon=React.ComponentProps<typeof Feather>['name'];
function activityIcon(activity:string):Icon{
 if(/مخبز|مخابز|حلويات|فرن/.test(activity))return 'coffee';
 if(/مطعم|مأكولات/.test(activity))return 'shopping-bag';
 if(/خضار|فواكه/.test(activity))return 'sun';
 if(/سوبر|بقالة|ماركت/.test(activity))return 'shopping-cart';
 if(/صيدلية/.test(activity))return 'plus-circle';
 return 'grid';
}

function CategoryChip({category,selected,onPress}:{category:string;selected:boolean;onPress:()=>void}){
 const t=useDesignTheme();
 const [focused,setFocused]=useState(false);
 return <Pressable {...(Platform.OS==='web'?{'aria-pressed':selected}:{})} accessibilityRole="button" accessibilityState={{selected}}
  onPress={onPress} onFocus={()=>setFocused(true)} onBlur={()=>setFocused(false)}
  style={{backgroundColor:selected?t.tint:t.surface,borderColor:focused?t.focus:selected?t.accent:t.border,borderWidth:1,
   borderRadius:14,padding:12,minWidth:88,alignItems:'center',gap:6}}>
  {categoryImage(category)?<Image source={categoryImage(category)} resizeMode="cover"
   accessibilityLabel="صورة توضيحية للقسم" style={{width:56,height:38,borderRadius:8}}/>:
   <Feather name={activityIcon(category)} size={23} color={t.accent}/>}
  <Body align="center" color={selected?'accent':'text'} emphasis={selected?'strong':undefined}>{category||'الكل'}</Body>
 </Pressable>;
}

export function MarketplaceResults({allStores,stores,serviceAreas,banners=[],carts,query,busy,filters,onFilters,onQuery,onOpen,onRefresh,refreshing,browseOnly,filtersOpen,onToggleFilters}:{
 filtersOpen:boolean;onToggleFilters:()=>void;browseOnly:boolean;onRefresh:()=>void;refreshing:boolean;allStores:PublishedStore[];filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];banners?:MerchandisingBanner[];carts:StoreCarts;query:string;busy:boolean;
 onQuery:(value:string)=>void;onOpen:(id:number)=>void;
}){
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const [order,setOrder]=useState<StoreOrder>('original');
 const scope=JSON.stringify([query,filters,order]);
 const [selection,setSelection]=useState<{scope:string;page:number}>({scope,page:0});
 useEffect(()=>setSelection({scope,page:0}),[scope]);
 const result=browsePublishedStores(stores,order,selection.scope===scope?selection.page:0);
 function changePage(page:number){setSelection({scope,page})}
 const t=useDesignTheme();
 const categories=[...new Set(allStores.map(s=>s.activity).filter(Boolean))];
 const methodLabel=filters.method==='pickup'?'استلام':filters.method==='delivery'?'توصيل':'';
 const selectedArea=serviceAreas.find(a=>a.serviceAreaId===filters.serviceAreaId);
 const areaLabel=selectedArea?`${selectedArea.cityName} — ${selectedArea.serviceAreaName}`:filters.serviceAreaId!==undefined?'منطقة الخدمة المختارة غير ظاهرة حاليًا':'';
 const filterSummary=[methodLabel,filters.acceptingNow?'يستقبل الطلبات الآن':'',areaLabel,filters.activity].filter(Boolean).join(' · ');
 return <Stack gap="lg">
  {!browseOnly?<View style={{overflow:'hidden',borderRadius:20,backgroundColor:t.highlight,flexDirection:'row',minHeight:wide?250:160}}>
   <View style={{width:wide?'45%':'58%',justifyContent:'center'}}>
   <Stack padding={wide?'xl':'sm'} gap="sm">
    {wide?<Title color="brand">اكتشف متاجرك القريبة</Title>:<SectionTitle color="brand">اكتشف متاجرك القريبة</SectionTitle>}
    {wide?<Body color="onHighlight">مقاضي يومية، منتجات طازجة ومتاجر ومطاعم في مكان واحد.</Body>:null}
    <View style={{alignSelf:'flex-start'}}>
     <Button compact variant="primary" onPress={()=>router.replace({pathname:'/',params:{browse:'1'}})}>تسوق الآن</Button>
    </View>
   </Stack>
   </View>
   <Image source={wide?foodWide:foodMobile} resizeMode="cover" accessibilityLabel="صورة توضيحية للمقاضي الطازجة"
    style={{width:wide?'55%':'42%',height:wide?250:165}}/>
  </View>:null}
  {!browseOnly&&banners.length>0?<Stack gap="sm" testID="customer-merchandising-banners">
   {banners.map(banner=>{
    const bg=banner.tone==='highlight'?'highlight':banner.tone==='success'?'successSurface':banner.tone==='info'?'infoSurface':'tint';
    const fg=banner.tone==='highlight'?'onHighlight':banner.tone==='success'?'success':banner.tone==='info'?'info':'accent';
    const go=()=>{
     if(banner.targetRoute==='browse')router.replace({pathname:'/',params:{browse:'1'}});
     else if(banner.targetRoute==='parcels')router.replace({pathname:'/',params:{parcels:'1'}});
     else if(banner.targetRoute==='rides')router.replace({pathname:'/',params:{rides:'1'}});
     else if(banner.targetRoute.startsWith('store:')){
      const id=Number(banner.targetRoute.slice(6));
      if(Number.isSafeInteger(id)&&id>0)onOpen(id);
     }
    };
    return <Stack key={banner.id} background={bg} borderWidth={1} borderColor="border" radius="card" padding="lg" gap="xs">
     <Row alignItems="center" justifyContent="space-between" gap="md" flexWrap="wrap">
      <Stack flex={1} gap="xxs">
       <ItemTitle color={fg}>{banner.title}</ItemTitle>
       {banner.subtitle?<Body color={fg}>{banner.subtitle}</Body>:null}
      </Stack>
      {banner.targetRoute!=='none'?<Button compact variant={banner.tone==='highlight'?'primary':'tonal'} onPress={go}>
       {banner.ctaLabel||'عرض المزيد'}
      </Button>:null}
     </Row>
    </Stack>;
   })}
  </Stack>:null}
  {!browseOnly?<Stack gap="sm" testID="customer-services-hub">
   <SectionTitle>خدمات بثواني</SectionTitle>
   <View style={{flexDirection:wide?'row':'column',gap:12}}>
    {([
     ['stores','shopping-bag','المتاجر والطلبات','تسوق من المتاجر والمطاعم القريبة',{browse:'1'}],
     ['parcels','package','توصيل الطرود','أرسل طردًا من نقطة إلى نقطة',{parcels:'1'}],
     ['rides','map','نقل الركاب','اطلب رحلة مستقلة داخل مناطق الخدمة',{rides:'1'}],
    ] as const).map(([key,icon,label,desc,params])=>
     <Card key={key} flex={wide?1:undefined} padding="md" gap="sm">
      <Pressable accessibilityRole="button" accessibilityLabel={label}
       onPress={()=>router.replace({pathname:'/',params})}
       style={{flexDirection:'row',alignItems:'center',gap:12}}>
       <Stack background="tint" radius="medium" padding="sm" alignItems="center" justifyContent="center">
        <Feather name={icon} size={22} color={t.accent}/>
       </Stack>
       <Stack flex={1} gap="xxs">
        <ItemTitle>{label}</ItemTitle>
        <Body size="caption" color="muted">{desc}</Body>
       </Stack>
       <Feather name="chevron-left" size={18} color={t.muted}/>
      </Pressable>
     </Card>)}
   </View>
  </Stack>:null}
  <Stack gap="sm">
   <Row alignItems="center" gap="sm">
    <View style={{flex:1}}><Field aria-label="البحث في المتاجر" placeholder="اسم المتجر، رقمه، المدينة أو النشاط" value={query} onChangeText={onQuery}/></View>
    <Button compact variant={filtersOpen?'tonal':'secondary'} expanded={filtersOpen} onPress={onToggleFilters}>تصفية</Button>
   </Row>
  </Stack>
  {!browseOnly&&categories.length>0?<Stack gap="sm">
   <SectionTitle>الأقسام</SectionTitle>
   <Row gap="sm" flexWrap="wrap">
    {['',...categories].map(category=>{
     const selected=(filters.activity??'')===category;
     return <CategoryChip key={category||'all'} category={category} selected={selected}
      onPress={()=>onFilters({...filters,activity:category||undefined})}/>;
    })}
   </Row>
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
   {serviceAreas.length===0?<Body color="muted">لا توجد مناطق توصيل معروضة حالياً.</Body>:null}
   {serviceAreas.length>0?<Row gap="sm" flexWrap="wrap">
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
   {result.count>1?<Row gap="sm" flexWrap="wrap">
    {([['original','الترتيب الافتراضي'],['name','حسب الاسم'],['available','المتاح أولاً']] as const).map(([value,label])=>
     <Button key={value} compact selected={order===value} variant={order===value?'tonal':'secondary'}
      onPress={()=>setOrder(value)}>{label}</Button>)}
   </Row>:null}
   {!stores.length?<EmptyState align="center" icon={<Feather name="search" size={24} color={t.accent}/>}
    title="لا توجد متاجر مطابقة." action={query?<Button variant="ghost" onPress={()=>onQuery('')}>مسح البحث</Button>:undefined}/>:null}
   <View style={{flexDirection:wide?'row':'column',flexWrap:'wrap',gap:12}}>
    {result.items.map(store=>{
     const cartItemsCount=Object.keys(carts[store.id]??{}).length;
     return <View key={store.id} testID={`market-store-${store.id}`}
      style={{width:wide?'24%':'100%',borderRadius:18,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,gap:8,...elevation.card}}>
     <View style={{flexDirection:wide?'column':'row',gap:8,overflow:'hidden'}}>
      {categoryImage(store.activity)?<Image source={categoryImage(store.activity)} resizeMode="cover"
       accessibilityLabel={`صورة توضيحية لنشاط ${store.activity}`}
       style={{width:wide?'100%':110,height:wide?110:86,borderRadius:10}}/>:
       <View style={{backgroundColor:t.tint,padding:12,alignSelf:'flex-start',borderRadius:12}}>
        <Feather name={activityIcon(store.activity)} size={25} color={t.accent}/>
       </View>}
      <Stack flex={1} padding="sm" gap="xs">
       <View style={{alignSelf:'flex-start'}}>
        <Body color="accent" background="tint" radius="small" padding="xs">{store.activity}</Body>
       </View>
       <ItemTitle>{store.name}</ItemTitle>
       <Body color="muted">{store.city}</Body>
       <Row gap="xs" flexWrap="wrap">
        {acceptsOrders(store)?<Badge tone="success">مفتوح للطلبات</Badge>:null}
        {store.pickupEnabled?<Badge tone="neutral">استلام</Badge>:null}
        {supportsDelivery(store)?<Badge tone="neutral">توصيل</Badge>:null}
        {cartItemsCount>0?<Badge tone="accent">{`في السلة (${cartItemsCount})`}</Badge>:null}
       </Row>
      </Stack>
     </View>
     <Stack padding="sm" gap="sm">
      {!acceptsOrders(store)?<Body color="warning">{!store.acceptingOrders?'مغلق مؤقتًا':store.scheduleEnabled&&!store.openNow?'خارج ساعات العمل المحددة':'لا توجد طريقة خدمة متاحة'}</Body>:null}
      <Button compact variant="tonal" disabled={busy} onPress={()=>onOpen(store.id)}>تصفّح المتجر</Button>
     </Stack>
    </View>;
    })}
   </View>
   {result.pages>1?<Row alignItems="center" gap="sm">
    <Button compact variant="secondary" disabled={result.page===0} onPress={()=>changePage(result.page-1)}>الصفحة السابقة للمتاجر</Button>
    <Body role="status">صفحة {result.page+1} من {result.pages}</Body>
    <Button compact variant="secondary" disabled={result.page===result.pages-1} onPress={()=>changePage(result.page+1)}>الصفحة التالية للمتاجر</Button>
   </Row>:null}
  </Stack>
 </Stack>;
}
