import {useRef,useState} from 'react';
import {formatMoney,type Offer,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,ItemTitle,Row,SearchField,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';

type SearchResults={offset:number;items:Offer[]};
type ProductSearchPage={status:'loading'|'error';offset:number;previous?:SearchResults}|({status:'ready'}&SearchResults);

export function useMarketplaceProductSearch(api:ReturnType<typeof productClient>){
 const [term,setTerm]=useState('');
 const [page,setPage]=useState<ProductSearchPage>();
 const generation=useRef(0);
 const valid=term.trim().length>0&&[...term.trim()].length<=120;

 function change(value:string){
  if(value===term)return;
  generation.current++;
  setTerm(value);setPage(undefined);
 }

 async function run(nextOffset=0){
  if(!valid||page?.status==='loading')return;
  const current=++generation.current;
  const previous=page?.status==='ready'?{offset:page.offset,items:page.items}:page?.previous;
  setPage({status:'loading',offset:nextOffset,previous});
  try{
   const items=await api.searchMarketplaceOffers(term.trim(),nextOffset);
   if(current===generation.current)setPage({status:'ready',offset:nextOffset,items});
  }catch{
   if(current===generation.current)setPage({status:'error',offset:nextOffset,previous});
  }
 }
 return {term,page,valid,change,run};
}

export function MarketplaceProductSearch({search,stores,busy,onOpen}:{
 search:ReturnType<typeof useMarketplaceProductSearch>;
 stores:PublishedStore[];
 busy:boolean;
 onOpen:(storeId:number,itemId:number)=>void;
}){
 const theme=useDesignTheme();
 const {term,page,valid,change,run}=search;
 const loading=page?.status==='loading';
 const displayed=page?.status==='ready'?page:page?.previous;
 const results=displayed?.items??[];
 const offset=displayed?.offset??0;
 const storeById=new Map(stores.map(store=>[store.id,store]));

 return <Card testID="marketplace-product-search" padding="md" gap="md">
  <SearchField accessibilityLabel="البحث عن منتج في جميع المتاجر" placeholder="اسم المنتج أو الوحدة أو التصنيف" value={term}
   clearLabel="مسح البحث عن المنتجات" onChangeText={change}/>
  <Row gap="sm" flexWrap="wrap">
   <Button compact variant="primary" disabled={busy||loading||!valid} onPress={()=>void run(page?.status==='error'?offset:0)}>
    {loading?'جارٍ البحث…':'بحث في كل المتاجر'}
   </Button>
  </Row>
  {term.trim()&&!valid?<Body color="warning">اختصر عبارة البحث إلى 120 حرفًا أو أقل.</Body>:null}
  {page?.status==='error'?<Banner tone="warning">
   <Body role="alert" color="warning">تعذّر البحث عن المنتجات الآن. أعد المحاولة.</Body>
   {page.previous?<Button compact variant="secondary" disabled={busy} onPress={()=>void run(page.offset)}>إعادة محاولة الصفحة</Button>:null}
  </Banner>:null}
  {page?.status==='ready'&&!results.length?<EmptyState align="center" icon={<Feather name="search" size={22} color={theme.accent}/>}
   title={offset>0?'لا توجد نتائج إضافية.':'لا توجد منتجات مطابقة في المتاجر المشاركة.'}
   description={offset>0?undefined:'جرّب كلمة أخرى أو ابحث بالباركود.'}/>:null}
  {results.length>0?<Stack gap="sm">
   <Body role="status" color="muted">{`عرض ${results.length} نتيجة${offset>0?` (بدءًا من ${offset+1})`:''}`}</Body>
   {results.map(item=>{
    const store=storeById.get(item.storeId);
    return <Stack key={item.id} borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
     <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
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
