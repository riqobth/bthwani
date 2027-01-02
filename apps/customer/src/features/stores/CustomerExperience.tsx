import {useReducer,useState} from 'react';
import {ScrollView,useWindowDimensions,View} from 'react-native';
import {createCatalogPreview,updateCatalogPreview} from '@bthwani/ui/catalog-preview';
import {Body,BrandIconAction,Button,Card,Field,Row,SectionTitle,Title} from '@bthwani/ui/components';
import Feather from '@expo/vector-icons/Feather';
import {StorefrontHeader,StorefrontSurface} from '@bthwani/ui/storefront-header';
import {StoreCategoryNavigation,type StoreOfferCollection} from '@bthwani/ui/storefront-categories';
import {StorefrontRatingButton,StorefrontRatingDialog} from '@bthwani/ui/storefront-rating';
import {useDesignTheme} from '@bthwani/ui/theme';
import {DiscoveryBanner} from '../discovery/content/DiscoveryBanner';
import {DiscoveryHero} from '../discovery/DiscoveryHero';
import {StoreSections,StoreSectionSample} from '@bthwani/ui/store-sections';
import {StoreOverview} from '@bthwani/ui/storefront-overview';
import {defaultStoreAppearance} from '@bthwani/api-client';
import {useDesignPreview} from '@bthwani/ui/theme';
import {formatMoney,type Offer,type PublishedStore} from '@bthwani/api-client';
import {CustomerNavigation,CustomerMobileNavigation,type CustomerPage} from '../home/CustomerNavigation';
import {editLine,reviewCart,type Cart} from '../cart/cart';
import {CustomerAccountLinks,type AccountDestination} from '../account/CustomerAccountLinks';
import {OfferCard} from '@bthwani/ui/offer-card';

const offers:Offer[]=[
 {id:1,storeId:1,title:'خبز طازج',unit:'قطعة',priceMinor:250, currency:'YER',centralPickup:true,pickupBranchIds:[]},
 {id:2,storeId:1,title:'حليب',unit:'عبوة',priceMinor:450,currency:'YER',centralPickup:true,pickupBranchIds:[]},
];
const pages:CustomerPage[]=['home','browse','favorites','orders','cart','account'];
function initialPage():string{
 const q=new URLSearchParams(window.location.search);
 return q.has('previewStore')?'browse':q.has('support')?'support':q.has('parcels')?'parcels':q.has('rides')?'rides':q.has('cart')?'cart':q.has('orders')?'orders':q.has('favorites')?'favorites':q.has('account')?'account':q.has('browse')?'browse':'home';
}
/** Synthetic catalog only. No customer session, checkout, or network client is mounted. */
export function CustomerExperience(){
 const [start]=useState(initialPage);
 const [state,dispatch]=useReducer(updateCatalogPreview,undefined,()=>createCatalogPreview(start));
 const preview=useDesignPreview();
 const [inspected,setInspected]=useState<Offer|null>(null);
 const [accountPanel,setAccountPanel]=useState<AccountDestination|null>(null);
 const [location,setLocation]=useState(false);
 const [locationFromAccount,setLocationFromAccount]=useState(false);
 const [store,setStore]=useState(()=>new URLSearchParams(window.location.search).has('previewStore'));
 const [panel,setPanel]=useState<'search'|'cart'|'share'|'rating'|null>(null);
 const [query,setQuery]=useState('');
 const [storeSaved,setStoreSaved]=useState(false);
 const [savedItems,setSavedItems]=useState<number[]>([]);
 const [collection,setCollection]=useState<StoreOfferCollection>('all');
 const theme=useDesignTheme();
 const previewStore:PublishedStore={id:1,categoryId:null,name:preview?.storeName??'مخبز التجربة',city:'عدن',address:'شارع تجريبي',activity:'مخبوزات',acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:false,storeDeliveryEnabled:false,platformDeliveryEnabled:false,scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:[[],[],[],[],[],[],[]],serviceAreas:[]};
 const {width}=useWindowDimensions();
 const page=pages.includes(state.screen as CustomerPage)?state.screen as CustomerPage:'home';
 const extra:Record<string,string>={support:'الدعم',notifications:'إشعارات الطلبات',parcels:'وصل لي',rides:'الرحلات',location:'موقع التصفح',shopping:'الشراء من المواقع العالمية',subscriptions:'الاشتراكات'};
 const cart=offers.reduce<Cart>((c,o)=>editLine(c,o,String(state.quantities[o.id]??0)),{});
 const review=reviewCart(cart,offers);
 function navigate(next:CustomerPage){setAccountPanel(null);setInspected(null);setStore(false);setPanel(null);setQuery('');setCollection('all');dispatch({type:'navigate',screen:next})}
 function quantity(o:Offer,n:number){dispatch({type:'quantity',id:o.id,quantity:n,available:10000})}
 return <View style={{flex:1}}>
  <ScrollView contentContainerStyle={{padding:16,gap:16}}>
   {!store?<CustomerNavigation page={page} cartCount={review.lines.length} onNavigate={navigate}
    accountSectionOpen={!!accountPanel} onAccountBack={()=>accountPanel?setAccountPanel(null):navigate('home')}
    locationLabel={location?'عدن · منطقة التجربة':'اختر الموقع'}
    onOpenLocation={()=>{setLocationFromAccount(page==='account');setStore(false);dispatch({type:'navigate',screen:'location'})}}
    onOpenUtility={destination=>{setStore(false);dispatch({type:'navigate',screen:destination})}}/>:null}
   <Body color="muted">تجربة ببيانات اصطناعية · لا يمكن إنشاء طلب فعلي</Body>
   {state.screen==='location'?<Card gap="sm"><Title>موقع التصفح</Title>
    <Body color="muted">بيانات اصطناعية للتجربة.</Body>
    <Button selected={location} onPress={()=>{setLocation(true);navigate(locationFromAccount?'account':'browse')}}>عدن · منطقة التجربة</Button>
    <Button variant="ghost" onPress={()=>{setLocation(false);navigate(locationFromAccount?'account':'browse')}}>إلغاء تحديد الموقع</Button>
    <Button variant="secondary" onPress={()=>navigate(locationFromAccount?'account':'home')}>إغلاق اختيار الموقع</Button>
   </Card>:extra[state.screen]?<Card><Title>{extra[state.screen]}</Title><Body color="muted">لا توجد بيانات شخصية في التجربة.</Body>
    <Button variant="ghost" onPress={()=>navigate('account')}>العودة إلى إدارة الحساب</Button></Card>:null}
   {!extra[state.screen]&&(page==='home'||page==='browse'||page==='favorites')&&!store?<>
    {page==='home'?(preview?.banner?null:<DiscoveryHero onBrowse={()=>navigate('browse')}/>):<Title>{page==='favorites'?'المفضلة':'المتاجر'}</Title>}
    {page==='home'&&preview?.banner?<DiscoveryBanner banner={preview.banner} onOpen={()=>{
     const destination=preview.banner?.destination;
     if(destination?.kind==='store'){setStore(true);dispatch({type:'navigate',screen:'browse'})}
     else if(destination?.kind==='browse')navigate('browse');
     else if(destination?.kind==='reservations')dispatch({type:'navigate',screen:'home'});
     else dispatch({type:'navigate',screen:destination?.kind??'home'});
    }}/>:null}
    {page!=='favorites'||state.favorites.includes(1)?<Card gap="sm">
     <SectionTitle>مخبز التجربة</SectionTitle><Body color="muted">مخبوزات</Body>
     <Row gap="sm" flexWrap="wrap"><Button onPress={()=>{setStore(true);dispatch({type:'navigate',screen:'browse'})}}>زيارة المتجر</Button>
      <Button variant="ghost" onPress={()=>dispatch({type:'favorite',id:1})}>{state.favorites.includes(1)?'إزالة من المفضلة':'إضافة للمفضلة'}</Button></Row>
    </Card>:<Body>لا توجد متاجر مفضلة.</Body>}
   </>:null}
   {inspected?<Card gap="sm"><SectionTitle>{inspected.title}</SectionTitle>
    <Body>{inspected.unit} · {formatMoney(inspected.priceMinor,inspected.currency)}</Body>
    <Button onPress={()=>setInspected(null)}>إغلاق التفاصيل</Button>
   </Card>:null}
   {store?<>
    <StorefrontSurface shopping appearance={preview?.store??defaultStoreAppearance}>
     <StorefrontHeader shopping name={previewStore.name} subtitle={`${previewStore.activity} · ${previewStore.city}`} appearance={preview?.store??defaultStoreAppearance}
      backLabel="العودة إلى المتاجر" onBack={()=>navigate('browse')} busy={false} cartCount={review.lines.length}
      onSearch={()=>setPanel(panel==='search'?null:'search')} onCart={()=>setPanel(panel==='cart'?null:'cart')} onAccount={()=>navigate('account')}
      shareAction={<BrandIconAction label="مشاركة المتجر" icon={<Feather name="upload" size={21} color={theme.onBrand}/>} onPress={()=>setPanel('share')}/>}/>
     <StoreOverview shopping store={previewStore}>
      <StorefrontRatingButton count={0} total={0} compact onPress={()=>setPanel('rating')}/>
      <Button compact variant="secondary" selected={storeSaved} onPress={()=>setStoreSaved(v=>!v)}>{storeSaved?'إزالة من المفضلة':'حفظ في المفضلة'}</Button>
     </StoreOverview>
    </StorefrontSurface>
    {panel==='search'?<Field label="عبارة بحث منتجات المتجر" value={query} onChangeText={setQuery}/>:null}
    {panel==='share'?<Body role="status">مشاركة الروابط غير مفعّلة في المعاينة.</Body>:null}
    {panel==='rating'?<StorefrontRatingDialog rating={{count:0,total:0,counts:[0,0,0,0,0]}} onClose={()=>setPanel(null)}/>:null}
    {panel==='cart'?<Card gap="sm"><SectionTitle>سلة المتجر</SectionTitle>
     {review.lines.length?review.items.map(i=><Body key={i.itemId}>{i.expected.title} × {i.quantity}</Body>):<Body>السلة فارغة.</Body>}
     <Button onPress={()=>setPanel(null)}>إغلاق الفاتورة</Button></Card>:null}
    <StoreCategoryNavigation collection={collection} categoryId={null} categories={[]} imageUri={()=>''}
     onCollection={v=>{setCollection(v);setQuery('')}} onCategory={()=>{setCollection('all');setQuery('')}}/>
    {collection==='popular'?<Body role="status">بيانات الأكثر طلبًا غير متاحة في المعاينة.</Body>:null}
    {collection==='favorites'&&!savedItems.length?<Body role="status">لا توجد منتجات مفضلة في المعاينة.</Body>:null}
    {offers.filter(o=>collection!=='popular'&&(collection!=='favorites'||savedItems.includes(o.id))&&(!query||o.title.includes(query))).map(o=><OfferCard storefront key={o.id} item={o} line={cart[o.id]} issue={review.errors[o.id]} busy={false} locked={false} limitReached={false}
     favorite={savedItems.includes(o.id)} onFavorite={()=>setSavedItems(ids=>ids.includes(o.id)?ids.filter(id=>id!==o.id):[...ids,o.id])}
     onChange={delta=>quantity(o,(state.quantities[o.id]??0)+delta)}
     onEdit={raw=>{if(/^\d+$/.test(raw))quantity(o,Number(raw))}}
     onReview={()=>{}} onRemove={()=>quantity(o,0)} onInspect={()=>setInspected(o)}/>)}
    <StoreSections appearance={preview?.store} content={{campaigns:<StoreSectionSample section="campaigns"/>,bundles:<StoreSectionSample section="bundles" onAddBundle={()=>{const first=offers[0];if(first)quantity(first,(state.quantities[first.id]??0)+1);}}/>}}/>
   </>:null}
   {page==='cart'?<Card gap="md">
    <Title>السلة</Title>
    {review.lines.length?review.items.map(i=><Row key={i.itemId} gap="sm"><Body>{i.expected.title} × {i.quantity}</Body>
     <Button compact onPress={()=>{const offer=offers.find(o=>o.id===i.itemId);if(offer)quantity(offer,0);}}>إزالة</Button></Row>):<Body>السلة فارغة.</Body>}
    {review.total!==null&&review.currency?<SectionTitle>الإجمالي {formatMoney(review.total,review.currency)}</SectionTitle>:null}
    <Button onPress={()=>{setStore(true);dispatch({type:'navigate',screen:'browse'})}}>متابعة التسوق</Button>
   </Card>:null}
   {page==='orders'?<Card><Title>طلباتي</Title><Body color="muted">لا توجد طلبات بعد.</Body></Card>:null}
   {page==='account'?(accountPanel?<Card gap="sm">
    <Title>{accountPanel==='wallet'?'المحفظة':accountPanel==='addresses'?'العناوين':accountPanel==='appearance'?'مظهر التطبيق':accountPanel==='security'?'الأمان والإشعارات':accountPanel==='subscriptions'?'الاشتراكات':'الدعم'}</Title>
    <Body color="muted">{accountPanel==='appearance'?'يمكن تغيير وضع المعاينة من إعدادات المشغّل.':'لا توجد بيانات شخصية في التجربة.'}</Body>
   </Card>:<CustomerAccountLinks appearanceContent={<Body color="muted">يمكن تغيير وضع المعاينة من إعدادات المشغّل.</Body>}
    onOpen={destination=>{
     if(destination==='orders'||destination==='subscriptions'||destination==='favorites')navigate(destination);
     else if(destination==='support'||destination==='parcels'||destination==='rides'||destination==='shopping')
      dispatch({type:'navigate',screen:destination});
     else setAccountPanel(destination);
    }}/>):null}
  </ScrollView>
  {width<850&&!store?<CustomerMobileNavigation page={page} cartCount={review.lines.length} onNavigate={navigate}/>:null}
 </View>;
}
