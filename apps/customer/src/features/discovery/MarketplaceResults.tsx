import {useEffect,useState} from 'react';
import {type ActiveServiceArea,type PublishedStore} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Row,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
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

export function MarketplaceResults({allStores,stores,serviceAreas,carts,query,busy,filters,onFilters,onQuery,onOpen,onRefresh,refreshing,browseOnly,filtersOpen,onToggleFilters}:{
 filtersOpen:boolean;onToggleFilters:()=>void;browseOnly:boolean;onRefresh:()=>void;refreshing:boolean;allStores:PublishedStore[];filters:StoreFilters;onFilters:(filters:StoreFilters)=>void;
 stores:PublishedStore[];serviceAreas:ActiveServiceArea[];carts:StoreCarts;query:string;busy:boolean;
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
   {!stores.length?<Stack background="surface" radius="card" padding="xl" gap="sm">
    <ItemTitle align="center">لا توجد متاجر مطابقة.</ItemTitle>
    {query?<Button variant="ghost" onPress={()=>onQuery('')}>مسح البحث</Button>:null}
   </Stack>:null}
   <View style={{flexDirection:wide?'row':'column',flexWrap:'wrap',gap:12}}>
    {result.items.map(store=>{
     const cartItemsCount=Object.keys(carts[store.id]??{}).length;
     return <Stack key={store.id} testID={`market-store-${store.id}`} radius="card"
     background="surface" borderWidth={1} borderColor="border" gap="sm"
     {...(wide?{width:'24%'}:{width:'100%'})}>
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
        {acceptsOrders(store)?<Body size="caption" color="success" background="successSurface" radius="small" padding="xs" emphasis="strong">مفتوح للطلبات</Body>:null}
        {store.pickupEnabled?<Body size="caption" color="muted" background="control" radius="small" padding="xs">استلام</Body>:null}
        {supportsDelivery(store)?<Body size="caption" color="muted" background="control" radius="small" padding="xs">توصيل</Body>:null}
        {cartItemsCount>0?<Body size="caption" color="accent" background="tint" radius="small" padding="xs" emphasis="strong">{`في السلة (${cartItemsCount})`}</Body>:null}
       </Row>
      </Stack>
     </View>
     <Stack padding="sm" gap="sm">
      {!acceptsOrders(store)?<Body color="warning">{!store.acceptingOrders?'مغلق مؤقتًا':store.scheduleEnabled&&!store.openNow?'خارج ساعات العمل المحددة':'لا توجد طريقة خدمة متاحة'}</Body>:null}
      <Button compact variant="tonal" disabled={busy} onPress={()=>onOpen(store.id)}>تصفّح المتجر</Button>
     </Stack>
    </Stack>;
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
