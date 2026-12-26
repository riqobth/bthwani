import {StoreSections,StoreSectionSample} from '@bthwani/ui-expo/store-sections';
import {StorefrontHeader,StorefrontSurface} from '@bthwani/ui-expo/storefront-header';
import {StoreOverview} from '@bthwani/ui-expo/storefront-overview';
import {StorefrontRatingButton,StorefrontRatingDialog} from '@bthwani/ui-expo/storefront-rating';
import {StoreCategoryNavigation,type StoreOfferCollection} from '@bthwani/ui-expo/storefront-categories';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import type {GTINAccess} from './GTINLookup';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,type Offer,type StoreAppearance,type PublishedStore,type PublicStoreMedia,type StoreMediaKind} from '@bthwani/api-client';
import {Body,BrandIconAction,Button,Card,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {OfferCard} from '@bthwani/ui-expo/offer-card';
import {createExperience,updateExperience} from '@bthwani/experience';

/** Preview the current form values with the same product card used by Customer. */
export function CatalogExperience({item,onClose,store,imageAccess}:{item:Offer;onClose:()=>void;imageAccess?:GTINAccess;store?:{name:string;appearance:StoreAppearance;published?:StoreAppearance;
 snapshot?:PublishedStore;media?:PublicStoreMedia;rating?:{count:number;total:number;counts:number[]};mediaImageUri?:(id:number,kind:StoreMediaKind,digest:string)=>string}}){
 const [details,setDetails]=useState(false);
 const [baseline,setBaseline]=useState(false);
 const [panel,setPanel]=useState<'search'|'cart'|'account'|'share'|'rating'|null>(null);
 const [query,setQuery]=useState('');
 const [favorite,setFavorite]=useState(false);
 const [storeFavorite,setStoreFavorite]=useState(false);
 const [collection,setCollection]=useState<StoreOfferCollection>('all');
 const [imageUri,setImageUri]=useState<string>();
 useEffect(()=>{
  let live=true;
  setImageUri(undefined);
  if(imageAccess)void (async()=>{
   try{
    const image=await imageAccess.client.storePrivateItemImage(imageAccess.session,item.storeId,item.id);
    if(live&&image.base64)setImageUri('data:image/jpeg;base64,'+image.base64);
   }catch{
    try{const images=await imageAccess.client.publicCatalogImages(item.storeId,[item.id]);if(live)setImageUri(images[0]?.uri)}catch{}
   }
  })();
  return ()=>{live=false};
 },[imageAccess,item.storeId,item.id]);
 const theme=useDesignTheme();
 const appearance=baseline&&store?.published?store.published:store?.appearance;
 const [session,setSession]=useState(()=>createExperience('product'));
 const quantity=session.quantities[item.id]??0;
 function change(n:number){
  setSession(s=>updateExperience(s,{type:'quantity',id:item.id,quantity:n,available:item.stockQty}));
 }
 function resetPreview(){
  setSession(createExperience('product'));setDetails(false);setPanel(null);setQuery('');
  setFavorite(false);setStoreFavorite(false);setCollection('all');
 }
 const total=BigInt(quantity)*BigInt(item.priceMinor);
 return <Modal visible transparent={false} onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}>
   <Stack testID="catalog-experience" gap="md">
    {store?<StorefrontSurface shopping appearance={appearance??store.appearance}>
     <StorefrontHeader shopping coverUri={store.media?.cover&&store.mediaImageUri&&store.snapshot?store.mediaImageUri(store.snapshot.id,'cover',store.media.cover.digest):undefined}
      coverAlt={store.media?.cover?.alt} name={store.name} subtitle={store.snapshot?`${store.snapshot.activity} · ${store.snapshot.city}`:'واجهة المتجر'}
      appearance={appearance??store.appearance} logoUri={store.media?.logo&&store.mediaImageUri&&store.snapshot?store.mediaImageUri(store.snapshot.id,'logo',store.media.logo.digest):undefined}
      logoAlt={store.media?.logo?.alt} cartCount={quantity} backLabel="العودة من المعاينة" onBack={onClose} busy={false}
      onSearch={()=>setPanel(panel==='search'?null:'search')} onCart={()=>setPanel(panel==='cart'?null:'cart')} onAccount={()=>setPanel('account')}
      shareAction={<BrandIconAction label="مشاركة المتجر" icon={<Feather name="upload" size={21} color={theme.onBrand}/>} onPress={()=>setPanel('share')}/>}/>
     {store.snapshot?<StoreOverview shopping store={store.snapshot} media={store.media} mediaImageUri={store.mediaImageUri}>
      {store.rating?<StorefrontRatingButton {...store.rating} compact onPress={()=>setPanel('rating')}/>:null}
      <Button compact variant="secondary" selected={storeFavorite} onPress={()=>setStoreFavorite(v=>!v)}>{storeFavorite?'إزالة من المفضلة':'حفظ في المفضلة'}</Button>
     </StoreOverview>:null}
    </StorefrontSurface>:null}
    {store&&!store.snapshot?<Body color="muted">بيانات المتجر المنشورة غير متاحة للمعاينة.</Body>:null}
    {panel==='search'?<Field label="عبارة بحث منتجات المتجر" value={query} onChangeText={v=>{setQuery(v);setCollection('all')}}/>:null}
    {panel==='account'||panel==='share'?<Body role="status">{panel==='account'?'الحساب غير متاح في المعاينة.':'مشاركة الروابط الخارجية غير مفعّلة في المعاينة.'}</Body>:null}
    {panel==='rating'&&store?.rating?<StorefrontRatingDialog rating={store.rating} onClose={()=>setPanel(null)}/>:null}
    {panel==='cart'?<Card gap="sm"><SectionTitle>سلة المتجر</SectionTitle>
     <Body>{quantity?`${item.title} × ${quantity}`:'السلة فارغة.'}</Body><Button onPress={()=>setPanel(null)}>إغلاق الفاتورة</Button>
    </Card>:null}
    {store?.published?<Button variant="secondary" onPress={()=>{setBaseline(v=>!v);resetPreview()}}>{baseline?'عرض المسودة':'مقارنة بالمنشور'}</Button>:null}
    <SectionTitle>{store?'تجربة المتجر':'تجربة المنتج'}</SectionTitle>
    <Body color="muted">تجربة مؤقتة للسعر والكمية دون حجز المخزون.</Body>
    {store?<StoreCategoryNavigation collection={collection} categoryId={null} categories={[]} imageUri={()=>''}
     onCollection={v=>{setCollection(v);setQuery('')}} onCategory={()=>{setCollection('all');setQuery('')}}/>:null}
    {store&&collection==='popular'?<Body role="status">بيانات الأكثر طلبًا غير متاحة في معاينة المنتج.</Body>:
     store&&collection==='favorites'&&!favorite?<Body role="status">لا توجد منتجات مفضلة في المعاينة.</Body>:
     (!query||item.title.includes(query))?<OfferCard storefront={!!store} imageUri={imageUri} item={item} line={quantity?{raw:String(quantity),expected:item}:undefined} issue={undefined}
     favorite={favorite} onFavorite={store?()=>setFavorite(v=>!v):undefined}
     busy={false} locked={false} limitReached={false}
     onChange={delta=>change(quantity+delta)} onEdit={raw=>{if(/^\d+$/.test(raw))change(Number(raw))}}
     onReview={()=>{}} onRemove={()=>change(0)} onInspect={()=>setDetails(v=>!v)}/>:null}
    {store?<StoreSections appearance={appearance??store.appearance} content={{campaigns:<StoreSectionSample section="campaigns"/>,bundles:<StoreSectionSample section="bundles" onAddBundle={()=>change(quantity+1)}/>}}/>:null}
    {details?<Card gap="sm"><Body emphasis="strong">{item.title}</Body><Body>{item.unit} · {formatMoney(item.priceMinor,item.currency)}</Body>
     <Body>المتاح {item.stockQty}</Body><Button onPress={()=>setDetails(false)}>إغلاق التفاصيل</Button></Card>:null}
    <Card gap="sm"><Body emphasis="strong">إجمالي السلة التجريبية</Body>
     <Body>{total<=BigInt(Number.MAX_SAFE_INTEGER)?formatMoney(Number(total),item.currency):'الإجمالي خارج النطاق'}</Body>
    </Card>
    <Button onPress={resetPreview}>إعادة التجربة</Button>
    <Button variant="secondary" onPress={onClose}>إغلاق التجربة</Button>
   </Stack>
  </ScrollView>
 </Modal>;
}
