import {useRef,useState} from 'react';
import {formatMoney,type Offer,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,ItemTitle,Row,SearchField,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import Feather from '@expo/vector-icons/Feather';

export function MarketplaceProductSearch({api,stores,busy,onOpen}:{
 api:ReturnType<typeof productClient>;
 stores:PublishedStore[];
 busy:boolean;
 onOpen:(storeId:number)=>void;
}){
 const theme=useDesignTheme();
 const [term,setTerm]=useState('');
 const [results,setResults]=useState<Offer[]|null>(null);
 const [offset,setOffset]=useState(0);
 const [loading,setLoading]=useState(false);
 const [error,setError]=useState('');
 const generation=useRef(0);
 const storeById=new Map(stores.map(store=>[store.id,store]));

 async function run(nextOffset=0){
  const q=term.trim();
  if(!q||loading||busy)return;
  const current=++generation.current;
  setLoading(true);setError('');
  try{
   const items=await api.searchMarketplaceOffers(q,nextOffset);
   if(current!==generation.current)return;
   setResults(items);setOffset(nextOffset);
  }catch{
   if(current===generation.current){setResults(null);setError('تعذّر البحث عن المنتجات الآن. أعد المحاولة.')}
  }finally{
   if(current===generation.current)setLoading(false);
  }
 }

 return <Card testID="marketplace-product-search" padding="md" gap="md">
  <SearchField accessibilityLabel="البحث عن منتج في جميع المتاجر" placeholder="اسم المنتج أو الوحدة أو التصنيف" value={term}
   onChangeText={value=>{setTerm(value);setError('')}}/>
  <Row gap="sm" flexWrap="wrap">
   <Button compact variant="primary" disabled={busy||loading||!term.trim()} onPress={()=>void run(0)}>
    {loading?'جارٍ البحث…':'بحث في كل المتاجر'}
   </Button>
  </Row>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {results!==null&&!results.length?<EmptyState align="center" icon={<Feather name="search" size={22} color={theme.accent}/>}
   title="لا توجد منتجات مطابقة في المتاجر المشاركة."
   description="جرّب كلمة أخرى أو ابحث بالباركود."/>:null}
  {results&&results.length>0?<Stack gap="sm">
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
      <Button compact variant="tonal" disabled={busy} onPress={()=>onOpen(item.storeId)}>فتح المتجر</Button>
     </Row>
    </Stack>;
   })}
   <Row gap="sm" flexWrap="wrap">
    {offset>0?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(Math.max(0,offset-24))}>النتائج السابقة</Button>:null}
    {results.length===24&&offset+24<=1000?<Button compact variant="secondary" disabled={loading||busy} onPress={()=>void run(offset+24)}>النتائج التالية</Button>:null}
   </Row>
  </Stack>:null}
 </Card>;
}
