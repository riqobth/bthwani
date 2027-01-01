import {OfferComparisonPanel,comparisonKey,type ComparisonSelection} from './OfferComparisonPanel';
import {discoveryOfferDetails} from './discovery-offer';
import {ProductThumbnail,useSearchProductImages} from './SearchProductImages';
import {useRef,useState} from 'react';
import type {DiscoveryOffer,PublishedStore,productClient} from '@bthwani/api-client';
import {Banner,Body,Button,EmptyState,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import type {Offer} from '@bthwani/api-client';
import {draftQuantity,type StoreCarts} from '../../cart/cart';
import {acceptsOrders} from '../stores/store-search';

type SearchResults={offset:number;items:DiscoveryOffer[]};
type ProductSearchPage={key:string}&({status:'loading'|'error';offset:number;previous?:SearchResults}|({status:'ready'}&SearchResults));

export function useDiscoveryProductSearch(api:ReturnType<typeof productClient>){
 const [term,setTerm]=useState('');
 const [category,setCategory]=useState<{id:number;name:string}|null>(null);
 const [page,setPage]=useState<ProductSearchPage>();
 const generation=useRef(0);
 const valid=category!==null||(term.trim().length>0&&[...term.trim()].length<=120);

 function change(value:string){
  if(value===term&&category===null)return;
  generation.current++;
  setTerm(value);setCategory(null);setPage(undefined);
 }

 async function run(nextOffset=0,categoryId:number|null=category?.id??null,searchTerm=term){
  if(categoryId===null&&(!searchTerm.trim()||[...searchTerm.trim()].length>120))return;
  const current=++generation.current;
  const key=JSON.stringify([categoryId,categoryId===null?searchTerm.trim():null]);
  const previous=page?.key===key?(page.status==='ready'?{offset:page.offset,items:page.items}:page.previous):undefined;
  setPage({key,status:'loading',offset:nextOffset,previous});
  try{
   const items=categoryId===null?await api.searchDiscoveryOffers(searchTerm.trim(),nextOffset):await api.browseDiscoveryCategoryOffers(categoryId,nextOffset);
   if(current===generation.current)setPage({key,status:'ready',offset:nextOffset,items});
  }catch{
   if(current===generation.current)setPage({key,status:'error',offset:nextOffset,previous});
  }
 }
 function submit(value=term){
  if(page?.status==='loading')return;
  const same=value===term;
  void run(page?.status==='error'&&same?page.offset:0,same?category?.id??null:null,value);
 }
 function openCategory(id:number,name:string){
  setTerm('');setCategory({id,name});void run(0,id);
 }
 return {term,category,page,valid,change,run,submit,openCategory};
}

export function DiscoveryProductSearch({api,search,stores,busy,onOpen,onBarcode,carts,onChangeOffer,cartReady}:{
 api:ReturnType<typeof productClient>;
 search:ReturnType<typeof useDiscoveryProductSearch>;
 stores:PublishedStore[];
 busy:boolean;
 onOpen:(storeId:number,itemId:number,measured:boolean)=>void;
 onBarcode?:()=>void;
 carts:StoreCarts;cartReady:boolean;onChangeOffer:(offer:Offer,delta:1|-1)=>boolean;
}){
 const theme=useDesignTheme();
 const [selected,setSelected]=useState<ComparisonSelection[]>([]);
 const [cartFeedback,setCartFeedback]=useState<{ok:boolean;title:string}>();
 function changeCart(offer:Offer,delta:1|-1){
  const ok=onChangeOffer(offer,delta);
  setCartFeedback({ok,title:offer.title});
 }
 function toggle(item:ComparisonSelection){
  setSelected(previous=>previous.some(x=>comparisonKey(x)===comparisonKey(item))?
   previous.filter(x=>comparisonKey(x)!==comparisonKey(item)):previous.length<3?[...previous,item]:previous);
 }
 const {term,category,page,valid,change,run}=search;
 const loading=page?.status==='loading';
 const displayed=page?.status==='ready'?page:page?.previous;
 const results=displayed?.items??[];
 const images=useSearchProductImages(api,results.map(item=>({storeId:item.storeId,id:discoveryOfferDetails(item).id})));
 const offset=displayed?.offset??0;
 const storeById=new Map(stores.map(store=>[store.id,store]));

 return <Stack testID="discovery-product-search" gap="md">
  {category?<Row gap="sm" alignItems="center"><Body emphasis="strong">{category.name}</Body>
   <Button compact variant="ghost" onPress={()=>change('')}>مسح التصنيف</Button></Row>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button compact variant="primary" disabled={busy||loading||!valid} onPress={()=>search.submit()}>
    {loading?'جارٍ البحث…':'بحث في كل المتاجر'}
   </Button>
  </Row>
  {term.trim()&&!valid?<Body color="warning">اختصر عبارة البحث إلى 120 حرفًا أو أقل.</Body>:null}
  {page?.status==='error'?<Banner tone="warning" role="alert">
   تعذّر البحث عن المنتجات الآن. أعد المحاولة.
   <Button compact variant="secondary" disabled={busy} onPress={()=>void run(page.offset)}>إعادة محاولة البحث</Button>
  </Banner>:null}
  {page?.status==='ready'&&!results.length?<Stack gap="sm"><EmptyState align="center" icon={<Feather name="search" size={22} color={theme.accent}/>}
   title={offset>0?'لا توجد نتائج إضافية.':'لا توجد منتجات مطابقة في المتاجر المشاركة.'}
   description={offset>0?undefined:onBarcode?'جرّب كلمة أخرى أو ابحث بالباركود.':'جرّب كلمة أخرى.'}/>
   {offset===0&&onBarcode?<Button variant="tonal" onPress={onBarcode}>البحث بالباركود</Button>:null}
   {offset===0?<Stack gap="xs">
    <Body color="muted">تحتاج توصيل غرض تملكه؟ يمكنك إنشاء طلب مستقل في وصل لي.</Body>
    <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{parcels:'1'}})}>فتح وصل لي</Button>
   </Stack>:null}
  </Stack>:null}
  <OfferComparisonPanel api={api} selected={selected} onRemove={toggle} onOpen={onOpen}/>
  {cartFeedback?<Stack gap="xs">
   <Body role="status" color={cartFeedback.ok?'success':'warning'}>
    {cartFeedback.ok?`تم تحديث كمية ${cartFeedback.title} في السلة.`:'تعذّر تحديث السلة. راجع السعر والكمية أو افتح تفاصيل المنتج.'}
   </Body>
   {cartFeedback.ok?<Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{cart:'1'}})}>عرض السلة</Button>:null}
  </Stack>:null}
  {results.length>0?<Stack gap="sm">
   <Body role="status" color="muted">{`عرض ${results.length} نتيجة${offset>0?` (بدءًا من ${offset+1})`:''}`}</Body>
   {results.map(item=>{
    const store=storeById.get(item.storeId);
    const details=discoveryOfferDetails(item);
    const choice:ComparisonSelection={storeId:item.storeId,itemId:details.id,title:item.title,
     storeName:store?.name??`متجر #${item.storeId}`,measured:details.measured};
    const chosen=selected.some(x=>comparisonKey(x)===comparisonKey(choice));
    const line=carts[item.storeId]?.[details.id];
    const quantity=line?draftQuantity(line):0;
    const canAdd=!busy&&cartReady&&!!store&&acceptsOrders(store)&&!details.measured&&
     !('itemId' in item)&&item.orderingHoursOpen!==false&&quantity!==null&&
     quantity<Math.min(item.purchaseLimit??10000,10000);
    return <Stack key={details.id} borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
     <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
      <ProductThumbnail key={images?.get(details.id)??'placeholder'} uri={images?.get(details.id)} title={item.title}/>
      <Stack flex={1} gap="xs">
       <ItemTitle>{item.title}</ItemTitle>
       <Body color="muted">{`${store?.name??`متجر #${item.storeId}`} · ${details.unit}`}</Body>
      </Stack>
      <Body emphasis="strong">{details.price}</Body>
     </Row>
     <Row alignItems="center" gap="xs" flexWrap="wrap">
      {!('itemId' in item)&&store?<Row alignItems="center" gap="xs">
       {quantity!==null&&quantity>0?<Button compact variant="secondary" disabled={busy||!cartReady}
        aria-label={`تقليل كمية ${item.title}`} onPress={()=>changeCart(item,-1)}>−</Button>:null}
       {quantity!==null&&quantity>0?<Body>{quantity}</Body>:null}
       <Button compact variant="primary" disabled={!canAdd} aria-label={`إضافة ${item.title} للسلة`}
        onPress={()=>changeCart(item,1)}>{quantity?'＋':'أضف للسلة'}</Button>
      </Row>:null}
      <Button compact variant="tonal" aria-label={`عرض تفاصيل ${item.title}`} disabled={busy}
       onPress={()=>onOpen(item.storeId,details.id,details.measured)}>عرض التفاصيل</Button>
      <Button compact variant="ghost" selected={chosen} disabled={busy||(!chosen&&selected.length>=3)}
       aria-label={`${chosen?'إزالة':'إضافة'} ${item.title} للمقارنة`} onPress={()=>toggle(choice)}>
       {chosen?'محدد للمقارنة':'للمقارنة'}
      </Button>
     </Row>
    </Stack>;
   })}
  </Stack>:null}
  {(offset>0||results.length===24)?<Row gap="sm" flexWrap="wrap">
    {offset>0?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(Math.max(0,offset-24))}>النتائج السابقة</Button>:null}
    {results.length===24&&offset+24<=1000?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(offset+24)}>النتائج التالية</Button>:null}
  </Row>:null}
  {results.length===24&&offset+24>1000?<Body color="muted">للوصول إلى نتائج أدق، أضف كلمة إلى البحث.</Body>:null}
 </Stack>;
}
