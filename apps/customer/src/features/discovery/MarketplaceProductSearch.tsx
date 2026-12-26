import {useEffect,useRef,useState} from 'react';
import {formatMoney,type Offer,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,ItemTitle,Row,SearchField,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';
import {Image} from 'expo-image';
import {router} from 'expo-router';
import {View} from 'react-native';

type SearchResults={offset:number;items:Offer[]};
type ProductSearchPage={status:'loading'|'error';offset:number;previous?:SearchResults}|({status:'ready'}&SearchResults);

function ProductThumbnail({uri,title}:{uri?:string;title:string}){
 const t=useDesignTheme();
 const [failed,setFailed]=useState(false);
 return uri&&!failed?<Image source={{uri}} accessibilityLabel={title} contentFit="cover" cachePolicy="none"
  onError={()=>setFailed(true)} style={{width:64,height:64,borderRadius:14}}/>:
  <View style={{width:64,height:64,alignItems:'center',justifyContent:'center',borderRadius:14,backgroundColor:t.tint}}>
   <Feather name="package" size={24} color={t.accent}/>
  </View>;
}

// The catalogue owns image eligibility. Group the visible results by Store
// and bound concurrent requests when a search spans many Stores.
function useSearchProductImages(api:ReturnType<typeof productClient>,items:Offer[]){
 const scope=items.map(item=>`${item.storeId}:${item.id}`).join(',');
 const [read,setRead]=useState<{api:typeof api;scope:string;images:Map<number,string>}>();
 useEffect(()=>{
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   const groups=new Map<number,number[]>();
   for(const pair of scope.split(',')){
    const [store,item]=pair.split(':').map(Number);
    if(!store||!item)continue;
    groups.set(store,[...(groups.get(store)??[]),item]);
   }
   const queue=[...groups],images=new Map<number,string>();
   async function worker(){
    while(live&&queue.length){
     const group=queue.shift();
     if(!group)return;
     try{
      const rows=await api.publicCatalogImages(group[0],group[1]);
      for(const row of rows)images.set(row.itemId,row.uri);
      if(live)setRead({api,scope,images:new Map(images)});
     }catch{/* A missing image must not block product search. */}
    }
   }
   await Promise.all(Array.from({length:Math.min(4,queue.length)},()=>worker()));
   if(live){setRead({api,scope,images});timer=setTimeout(()=>void load(),60000)}
  }
  if(scope)void load();
  return ()=>{live=false;clearTimeout(timer)};
 },[api,scope]);
 return read?.api===api&&read.scope===scope?read.images:undefined;
}

export function useMarketplaceProductSearch(api:ReturnType<typeof productClient>){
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

 async function run(nextOffset=0,categoryId=category?.id){
  if(categoryId===undefined&&!valid)return;
  const current=++generation.current;
  const previous=page?.status==='ready'?{offset:page.offset,items:page.items}:page?.previous;
  setPage({status:'loading',offset:nextOffset,previous});
  try{
   const items=categoryId===undefined?await api.searchMarketplaceOffers(term.trim(),nextOffset):await api.browseMarketplaceCategoryOffers(categoryId,nextOffset);
   if(current===generation.current)setPage({status:'ready',offset:nextOffset,items});
  }catch{
   if(current===generation.current)setPage({status:'error',offset:nextOffset,previous});
  }
 }
 function openCategory(id:number,name:string){
  setTerm('');setCategory({id,name});void run(0,id);
 }
 return {term,category,page,valid,change,run,openCategory};
}

export function MarketplaceProductSearch({api,search,stores,busy,onOpen}:{
 api:ReturnType<typeof productClient>;
 search:ReturnType<typeof useMarketplaceProductSearch>;
 stores:PublishedStore[];
 busy:boolean;
 onOpen:(storeId:number,itemId:number)=>void;
}){
 const theme=useDesignTheme();
 const {term,category,page,valid,change,run}=search;
 const loading=page?.status==='loading';
 const displayed=page?.status==='ready'?page:page?.previous;
 const results=displayed?.items??[];
 const images=useSearchProductImages(api,results);
 const offset=displayed?.offset??0;
 const storeById=new Map(stores.map(store=>[store.id,store]));

 return <Card testID="marketplace-product-search" padding="md" gap="md">
  {category?<Row gap="sm" alignItems="center"><Body emphasis="strong">{category.name}</Body>
   <Button compact variant="ghost" onPress={()=>change('')}>مسح التصنيف</Button></Row>:null}
  <SearchField accessibilityLabel="البحث عن منتج في جميع المتاجر" placeholder="اسم المنتج أو الوحدة أو التصنيف" value={term}
   clearLabel="مسح البحث عن المنتجات" onChangeText={change}/>
  <Row gap="sm" flexWrap="wrap">
   <Button compact variant="primary" disabled={busy||loading||!valid} onPress={()=>void run(page?.status==='error'?offset:0)}>
    {loading?'جارٍ البحث…':'بحث في كل المتاجر'}
   </Button>
  </Row>
  {term.trim()&&!valid?<Body color="warning">اختصر عبارة البحث إلى 120 حرفًا أو أقل.</Body>:null}
  {page?.status==='error'?<Banner tone="warning" role="alert">
   تعذّر البحث عن المنتجات الآن. أعد المحاولة.
   {page.previous?<Button compact variant="secondary" disabled={busy} onPress={()=>void run(page.offset)}>إعادة محاولة الصفحة</Button>:null}
  </Banner>:null}
  {page?.status==='ready'&&!results.length?<Stack gap="sm"><EmptyState align="center" icon={<Feather name="search" size={22} color={theme.accent}/>}
   title={offset>0?'لا توجد نتائج إضافية.':'لا توجد منتجات مطابقة في المتاجر المشاركة.'}
   description={offset>0?undefined:'جرّب كلمة أخرى أو ابحث بالباركود.'}/>
   {offset===0?<Stack gap="xs">
    <Body color="muted">تحتاج توصيل غرض تملكه؟ يمكنك إنشاء طلب مستقل في وصل لي.</Body>
    <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{parcels:'1'}})}>فتح وصل لي</Button>
   </Stack>:null}
  </Stack>:null}
  {results.length>0?<Stack gap="sm">
   <Body role="status" color="muted">{`عرض ${results.length} نتيجة${offset>0?` (بدءًا من ${offset+1})`:''}`}</Body>
   {results.map(item=>{
    const store=storeById.get(item.storeId);
    return <Stack key={item.id} borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
     <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
      <ProductThumbnail key={images?.get(item.id)??'placeholder'} uri={images?.get(item.id)} title={item.title}/>
      <Stack flex={1} gap="xs">
       <ItemTitle>{item.title}</ItemTitle>
       <Body color="muted">{`${store?.name??`متجر #${item.storeId}`} · ${item.unit}`}</Body>
      </Stack>
      <Body emphasis="strong">{formatMoney(item.priceMinor,item.currency)}</Body>
     </Row>
     <Row alignItems="center" gap="xs" flexWrap="wrap">
      <Badge tone={item.stockQty>0?'success':'warning'}>{item.stockQty>0?`متاح (${item.stockQty})`:'نفد المخزون'}</Badge>
      <Button compact variant="tonal" aria-label={`عرض تفاصيل ${item.title}`} disabled={busy}
       onPress={()=>onOpen(item.storeId,item.id)}>عرض التفاصيل</Button>
     </Row>
    </Stack>;
   })}
  </Stack>:null}
  {(offset>0||results.length===24)?<Row gap="sm" flexWrap="wrap">
    {offset>0?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(Math.max(0,offset-24))}>النتائج السابقة</Button>:null}
    {results.length===24&&offset+24<=1000?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(offset+24)}>النتائج التالية</Button>:null}
  </Row>:null}
  {results.length===24&&offset+24>1000?<Body color="muted">للوصول إلى نتائج أدق، أضف كلمة إلى البحث.</Body>:null}
 </Card>;
}
