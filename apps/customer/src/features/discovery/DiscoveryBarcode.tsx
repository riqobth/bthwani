import {canonicalGtin,formatMoney,parseIntegerInput,parseMoneyInput,type Offer,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Stack} from '@bthwani/ui/components';
import {useEffect,useState} from 'react';
import {lowestBarcodePrices} from './barcode-comparison';
import {MeasuredBarcodeResults} from './MeasuredBarcodeResults';

export function DiscoveryBarcode({api,stores,onOpen,onOpenMeasured,busy}:{
 api:ReturnType<typeof productClient>;stores:PublishedStore[];onOpen:(id:number,gtin?:string,quantity?:number)=>void;onOpenMeasured:(storeId:number,itemId:number)=>void;busy:boolean
}){
 const [raw,setRaw]=useState('');
 const [search,setSearch]=useState<{code:string;after:number}>();
 const [result,setResult]=useState<{key:string;offers:Offer[]}|null>(null);
 const [failed,setFailed]=useState<string|null>(null);
 const [retry,setRetry]=useState(0);
 const [quantity,setQuantity]=useState('1');
 const [currency,setCurrency]=useState<string|null>(null);
 const [budget,setBudget]=useState('');
 const requested=parseIntegerInput(quantity,1,10000);
 const budgetMinor=currency?parseMoneyInput(budget,currency):null;
 const code=canonicalGtin(raw);
 const key=search?search.code+':'+search.after:'';
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the current read.
 useEffect(()=>{
  let active=true;
  if(!search)return ()=>{active=false};
  const requestKey=search.code+':'+search.after;
  void api.discoveryBarcode(search.code,search.after).then(offers=>{
   if(active){setResult({key:requestKey,offers});setFailed(null)}
  },()=>{if(active)setFailed(requestKey)});
  return ()=>{active=false};
 },[api,search,retry]);
 const rows=result?.key===key?result.offers:null;
 const lowest=lowestBarcodePrices(rows??[],requested);
 return <Stack gap="sm" padding="md" radius="card" background="surface">
  <ItemTitle>البحث بالباركود في المتاجر</ItemTitle>
  <Body color="muted">قارن عروض الباركود نفسه في المتاجر المشاركة. راجع وحدة البيع والتوصيل قبل الشراء.</Body>
  <Field autoFocus aria-label="باركود المنتج" value={raw} keyboardType="numeric" onChangeText={value=>{
   setRaw(value.slice(0,20));setSearch(undefined);setResult(null);setFailed(null);setCurrency(null);setBudget('');
  }} placeholder="أدخل باركود المنتج"/>
  {raw&&!code?<Body color="warning">تحقق من أرقام الباركود ورقم التحقق.</Body>:null}
  <Button disabled={busy||!code} onPress={()=>{
   if(code){setResult(null);setFailed(null);setSearch({code,after:0})}
  }}>البحث عن عروض الباركود</Button>
  {search&&!rows&&failed!==key?<Body role="status">جارٍ البحث عن العروض…</Body>:null}
  {failed===key&&key?<Stack gap="sm"><Body role="alert" color="warning">تعذر البحث عن العروض.</Body>
   <Button variant="secondary" onPress={()=>{setFailed(null);setRetry(n=>n+1)}}>إعادة المحاولة</Button></Stack>:null}
  {search?<MeasuredBarcodeResults key={search.code} api={api} code={search.code} stores={stores} busy={busy} onOpen={onOpenMeasured}/>:null}
  {rows?.length===0?<Body role="status">لا توجد عروض متاحة لهذا الباركود.</Body>:null}
  {rows&&rows.length>0?<Stack gap="sm">
   <Field aria-label="الكمية للمقارنة" keyboardType="numeric" value={quantity} onChangeText={setQuantity}/>
   {requested===null?<Body color="warning">أدخل كمية من 1 إلى 10000.</Body>:null}
   <Body color="muted">قارن تكلفة الكمية قبل رسوم التوصيل والخصومات. راجع التوفر والسعر عند فتح المتجر.</Body>
   {lowest.size>0?<Body color="muted">تُقارن أقل الأسعار في هذه الصفحة للعملة ووحدة البيع نفسيهما، مع توفر الكمية.</Body>:null}
   <Body>ميزانية اختيارية بعملة واحدة</Body>
   <Stack flexDirection="row" flexWrap="wrap" gap="xs">
    {[...new Set([...rows.map(row=>row.currency),...(currency?[currency]:[])])].map(code=>
     <Button key={code} compact selected={currency===code} variant={currency===code?'tonal':'secondary'}
      onPress={()=>{if(currency!==code){setCurrency(code);setBudget('')}}}>{code}</Button>)}
    {currency?<Button compact variant="ghost" onPress={()=>{setCurrency(null);setBudget('')}}>إلغاء الميزانية</Button>:null}
   </Stack>
   {currency?<Field aria-label="ميزانية مقارنة الباركود" keyboardType="decimal-pad" value={budget}
    onChangeText={setBudget} placeholder={currency}/>:null}
   {currency&&budget&&budgetMinor===null?<Body color="warning">تحقق من مبلغ الميزانية وعملتها.</Body>:null}
  </Stack>:null}
  {rows?.map(offer=><Stack key={offer.id} gap="xs">
   <Body emphasis="strong">{offer.title}</Body>
   <Body>{stores.find(store=>store.id===offer.storeId)?.name??'متجر '+offer.storeId} · {offer.unit} · {formatMoney(offer.priceMinor,offer.currency)}</Body>
   {lowest.has(offer.id)?<Body color="success">أقل سعر في هذه الصفحة للوحدة والعملة نفسيهما</Body>:null}
   {requested!==null&&requested<=offer.stockQty?<>
    <Body>تكلفة الكمية · {formatMoney(BigInt(offer.priceMinor)*BigInt(requested),offer.currency)}</Body>
    {currency===offer.currency&&budgetMinor!==null?<Body color="muted">
     {BigInt(offer.priceMinor)*BigInt(requested)<=BigInt(budgetMinor)?'ضمن الميزانية':'تتجاوز الميزانية'}
    </Body>:null}
   </>:requested!==null?<Body color="warning">الكمية المطلوبة تتجاوز المتاح المعلن.</Body>:null}
   <Button variant="secondary" disabled={busy||requested===null} onPress={()=>onOpen(offer.storeId,search?.code,requested??undefined)}>فتح المتجر</Button>
  </Stack>)}
  {rows?.length===24&&search?<Button variant="ghost" onPress={()=>{const last=rows[23];if(last)setSearch({code:search.code,after:last.id});}}>العروض التالية</Button>:null}
  {search&&search.after>0?<Button variant="ghost" onPress={()=>setSearch({code:search.code,after:0})}>العودة للصفحة الأولى</Button>:null}
 </Stack>;
}
