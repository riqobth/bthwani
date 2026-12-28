import {StoreSections,StoreSectionSample} from '@bthwani/ui/store-sections';
import {StorePreviewSection} from './StorePreviewSections';
import {StorefrontHeader,StorefrontSurface} from '@bthwani/ui/storefront-header';
import {StoreOverview} from '@bthwani/ui/storefront-overview';
import {StorefrontRatingButton,StorefrontRatingDialog} from '@bthwani/ui/storefront-rating';
import {StoreCategoryNavigation,type StoreOfferCollection} from '@bthwani/ui/storefront-categories';
import {useDesignTheme} from '@bthwani/ui/theme';
import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import type {GTINAccess} from '../identity/GTINLookup';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,type Offer,type PublicBundle,type StoreAppearance,type PublishedStore,type PublicStoreMedia,type StoreMediaKind} from '@bthwani/api-client';
import {Body,BrandIconAction,Button,Card,Field,SectionTitle,Stack} from '@bthwani/ui/components';
import {OfferCard,StorefrontOfferGrid} from '@bthwani/ui/offer-card';
import {createCatalogPreview,updateCatalogPreview} from '@bthwani/ui/catalog-preview';

export type CatalogPreviewOffer=Pick<Offer,'id'|'storeId'|'title'|'unit'|'priceMinor'|'currency'|'comparisonPrice'>&{stockQty:number};

/** Preview the current form values with the same product card used by Customer. */
function PreviewOfferCard({item,imageAccess,...props}:Omit<Parameters<typeof OfferCard>[0],'imageUri'>&{imageAccess?:GTINAccess}){
 const [imageUri,setImageUri]=useState<string>();
 const client=imageAccess?.client,session=imageAccess?.session;
 useEffect(()=>{
  let live=true;
  setImageUri(undefined);
  if(client&&session)void (async()=>{
   try{
    const image=await client.storePrivateItemImage(session,item.storeId,item.id);
    if(live&&image.base64)setImageUri(`data:image/jpeg;base64,${image.base64}`);
   }catch{
    try{const images=await client.publicCatalogImages(item.storeId,[item.id]);if(live)setImageUri(images[0]?.uri)}catch{}
   }
  })();
  return ()=>{live=false};
 },[client,session,item.storeId,item.id]);
 return <OfferCard {...props} item={item} imageUri={imageUri}/>;
}

export function CatalogExperience({item,items,onClose,store,imageAccess}:{item:CatalogPreviewOffer;items?:CatalogPreviewOffer[];onClose:()=>void;imageAccess?:GTINAccess;store?:{name:string;appearance:StoreAppearance;published?:StoreAppearance;
 snapshot?:PublishedStore;media?:PublicStoreMedia;rating?:{count:number;total:number;counts:number[]};mediaImageUri?:(id:number,kind:StoreMediaKind,digest:string)=>string}}){
 const [details,setDetails]=useState<number>();
 const [baseline,setBaseline]=useState(false);
 const [panel,setPanel]=useState<'search'|'cart'|'account'|'share'|'rating'|null>(null);
 const [query,setQuery]=useState('');
 const [favorites,setFavorites]=useState<number[]>([]);
 const [storeFavorite,setStoreFavorite]=useState(false);
 const [collection,setCollection]=useState<StoreOfferCollection>('all');
 const theme=useDesignTheme();
 const appearance=baseline&&store?.published?store.published:store?.appearance;
 const [session,setSession]=useState(()=>createCatalogPreview('product'));
 const offers=items??[item];
 const sampleOffer=offers[0];
 const [limit,setLimit]=useState(12);
 const quantity=(id:number)=>session.quantities[id]??0;
 function change(offer:CatalogPreviewOffer,n:number){
  setSession(s=>updateCatalogPreview(s,{type:'quantity',id:offer.id,quantity:n,available:offer.stockQty}));
 }
 function resetPreview(){
  setSession(createCatalogPreview('product'));setDetails(undefined);setPanel(null);setQuery('');
  setFavorites([]);setStoreFavorite(false);setCollection('all');setLimit(12);
 }
 function addPreviewBundle(bundle:PublicBundle){
  const quantities={...session.quantities};
  for(const {offer,quantity:count} of bundle.components){
   const current=offers.find(item=>item.id===offer.id);
   const next=(quantities[offer.id]??0)+count;
   if(!current||current.priceMinor!==offer.priceMinor||current.currency!==offer.currency||
    current.unit!==offer.unit||next>Math.min(current.stockQty,10000))return false;
   quantities[offer.id]=next;
  }
  setSession(old=>({...old,quantities}));
  return true;
 }
 const cartItems=offers.filter(offer=>quantity(offer.id)>0);
 const currency=cartItems[0]?.currency??item.currency;
 const mixed=cartItems.some(offer=>offer.currency!==currency);
 const total=cartItems.reduce((sum,offer)=>sum+BigInt(quantity(offer.id))*BigInt(offer.priceMinor),0n);
 const filtered=offers.filter(offer=>(collection!=='favorites'||favorites.includes(offer.id))&&
  (!query||offer.title.toLocaleLowerCase().includes(query.toLocaleLowerCase())));
 const inspected=offers.find(offer=>offer.id===details);
 return <Modal visible transparent={false} onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}>
   <Stack testID="catalog-experience" gap="md">
    {store?<StorefrontSurface shopping appearance={appearance??store.appearance}>
     <StorefrontHeader shopping coverUri={store.media?.cover&&store.mediaImageUri&&store.snapshot?store.mediaImageUri(store.snapshot.id,'cover',store.media.cover.digest):undefined}
      coverAlt={store.media?.cover?.alt} name={store.name} subtitle={store.snapshot?`${store.snapshot.activity} · ${store.snapshot.city}`:'واجهة المتجر'}
      appearance={appearance??store.appearance} logoUri={store.media?.logo&&store.mediaImageUri&&store.snapshot?store.mediaImageUri(store.snapshot.id,'logo',store.media.logo.digest):undefined}
      logoAlt={store.media?.logo?.alt} cartCount={cartItems.reduce((sum,offer)=>sum+quantity(offer.id),0)} backLabel="العودة من المعاينة" onBack={onClose} busy={false}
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
     {cartItems.length?cartItems.map(offer=><Body key={offer.id}>{offer.title} × {quantity(offer.id)} · {offer.unit}</Body>):<Body>السلة فارغة.</Body>}<Button onPress={()=>setPanel(null)}>إغلاق الفاتورة</Button>
    </Card>:null}
    {store?.published?<Button variant="secondary" onPress={()=>{setBaseline(v=>!v);resetPreview()}}>{baseline?'عرض المسودة':'مقارنة بالمنشور'}</Button>:null}
    <SectionTitle>{store?'تجربة المتجر':'تجربة المنتج'}</SectionTitle>
    <Body color="muted">تجربة مؤقتة للسعر والكمية دون حجز المخزون.</Body>
    {store?<StoreCategoryNavigation collection={collection} categoryId={null} categories={[]} imageUri={()=>''}
     onCollection={v=>{setCollection(v);setQuery('')}} onCategory={()=>{setCollection('all');setQuery('')}}/>:null}
    <StorefrontOfferGrid>{store&&collection==='popular'?<Body role="status">بيانات الأكثر طلبًا غير متاحة في المعاينة.</Body>:
     filtered.length===0?<Body role="status">{collection==='favorites'&&!query?'لا توجد منتجات مفضلة في المعاينة.':'لا توجد منتجات مطابقة في المعاينة.'}</Body>:
     filtered.slice(0,limit).map(offer=><PreviewOfferCard key={offer.id} storefront={!!store} imageAccess={imageAccess} item={offer}
     line={quantity(offer.id)?{raw:String(quantity(offer.id)),expected:offer}:undefined} issue={undefined}
     favorite={favorites.includes(offer.id)} onFavorite={store?()=>setFavorites(ids=>ids.includes(offer.id)?ids.filter(id=>id!==offer.id):[...ids,offer.id]):undefined}
     busy={false} locked={false} limitReached={false}
     onChange={delta=>change(offer,quantity(offer.id)+delta)} onEdit={raw=>{if(/^\d+$/.test(raw))change(offer,Number(raw))}}
     onReview={()=>{}} onRemove={()=>change(offer,0)} onInspect={()=>setDetails(offer.id)}/>)}</StorefrontOfferGrid>
    {filtered.length>limit?<Button variant="secondary" onPress={()=>setLimit(n=>n+12)}>عرض المزيد من المنتجات</Button>:null}
    {store?<StoreSections appearance={appearance??store.appearance} content={imageAccess?{
     campaigns:<StorePreviewSection section="campaigns" client={imageAccess.client} storeId={item.storeId} onAddBundle={addPreviewBundle}/>,
     bundles:<StorePreviewSection section="bundles" client={imageAccess.client} storeId={item.storeId} onAddBundle={addPreviewBundle}
      sampleTitle={sampleOffer?.title} onSampleBundle={sampleOffer?()=>change(sampleOffer,quantity(sampleOffer.id)+1):undefined}/>
    }:{campaigns:<StoreSectionSample section="campaigns"/>,bundles:<StoreSectionSample section="bundles"/>}}/>:null}
    {inspected?<Card gap="sm"><Body emphasis="strong">{inspected.title}</Body><Body>{inspected.unit} · {formatMoney(inspected.priceMinor,inspected.currency)}</Body>
     <Body>المتاح {inspected.stockQty}</Body><Button onPress={()=>setDetails(undefined)}>إغلاق التفاصيل</Button></Card>:null}
    <Card gap="sm"><Body emphasis="strong">إجمالي السلة التجريبية</Body>
     <Body>{mixed?'تختلف عملات الأصناف':total<=BigInt(Number.MAX_SAFE_INTEGER)?formatMoney(Number(total),currency):'الإجمالي خارج النطاق'}</Body>
    </Card>
    <Button onPress={resetPreview}>إعادة التجربة</Button>
    <Button variant="secondary" onPress={onClose}>إغلاق التجربة</Button>
   </Stack>
  </ScrollView>
 </Modal>;
}
