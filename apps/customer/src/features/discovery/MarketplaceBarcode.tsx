import {canonicalGtin,formatMoney,type Offer,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useState} from 'react';

export function MarketplaceBarcode({api,stores,onOpen,busy}:{
 api:ReturnType<typeof productClient>;stores:PublishedStore[];onOpen:(id:number,gtin?:string)=>void;busy:boolean
}){
 const [raw,setRaw]=useState('');
 const [search,setSearch]=useState<{code:string;after:number}>();
 const [result,setResult]=useState<{key:string;offers:Offer[]}|null>(null);
 const [failed,setFailed]=useState<string|null>(null);
 const [retry,setRetry]=useState(0);
 const code=canonicalGtin(raw);
 const key=search?search.code+':'+search.after:'';
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the current read.
 useEffect(()=>{
  let active=true;
  if(!search)return ()=>{active=false};
  const requestKey=search.code+':'+search.after;
  void api.marketplaceBarcode(search.code,search.after).then(offers=>{
   if(active){setResult({key:requestKey,offers});setFailed(null)}
  },()=>{if(active)setFailed(requestKey)});
  return ()=>{active=false};
 },[api,search,retry]);
 const rows=result?.key===key?result.offers:null;
 return <Stack gap="sm" padding="md" radius="card" background="surface">
  <ItemTitle>البحث بالباركود في السوق</ItemTitle>
  <Body color="muted">قارن عروض الباركود نفسه في المتاجر المشاركة. راجع وحدة البيع والتوصيل قبل الشراء.</Body>
  <Field aria-label="باركود المنتج" value={raw} keyboardType="numeric" onChangeText={value=>{
   setRaw(value.slice(0,20));setSearch(undefined);setResult(null);setFailed(null);
  }} placeholder="أدخل باركود المنتج"/>
  {raw&&!code?<Body color="warning">تحقق من أرقام الباركود ورقم التحقق.</Body>:null}
  <Button disabled={busy||!code} onPress={()=>{
   if(code){setResult(null);setFailed(null);setSearch({code,after:0})}
  }}>البحث عن عروض الباركود</Button>
  {search&&!rows&&failed!==key?<Body role="status">جارٍ البحث عن العروض…</Body>:null}
  {failed===key&&key?<Stack gap="sm"><Body role="alert" color="warning">تعذر البحث عن العروض.</Body>
   <Button variant="secondary" onPress={()=>{setFailed(null);setRetry(n=>n+1)}}>إعادة المحاولة</Button></Stack>:null}
  {rows?.length===0?<Body role="status">لا توجد عروض متاحة لهذا الباركود.</Body>:null}
  {rows?.map(offer=><Stack key={offer.id} gap="xs">
   <Body emphasis="strong">{offer.title}</Body>
   <Body>{stores.find(store=>store.id===offer.storeId)?.name??'متجر '+offer.storeId} · {offer.unit} · {formatMoney(offer.priceMinor,offer.currency)}</Body>
   <Button variant="secondary" disabled={busy} onPress={()=>onOpen(offer.storeId,search?.code)}>فتح المتجر</Button>
  </Stack>)}
  {rows?.length===24?<Button variant="ghost" onPress={()=>setSearch({code:search!.code,after:rows[23]!.id})}>العروض التالية</Button>:null}
  {search&&search.after>0?<Button variant="ghost" onPress={()=>setSearch({code:search.code,after:0})}>العودة للصفحة الأولى</Button>:null}
 </Stack>;
}
