import {formatMoney,type PublishedStore,type VariableOffer,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useState} from 'react';
import {hasNextMeasuredPage} from './measured-pagination';

export function MeasuredBarcodeResults({api,code,stores,busy,onOpen}:{
 api:ReturnType<typeof productClient>;code:string;stores:PublishedStore[];busy:boolean;
 onOpen:(id:number,gtin?:string,quantity?:number)=>void;
}){
 const [paging,setPaging]=useState<{code:string;cursors:number[]}>({code,cursors:[0]});
 const cursors=paging.code===code?paging.cursors:[0];
 const after=cursors.at(-1)??0;
 const [rows,setRows]=useState<VariableOffer[]>();
 const [failed,setFailed]=useState(false);
 const [retry,setRetry]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry explicitly repeats the failed read.
 useEffect(()=>{
  let live=true;setRows(undefined);setFailed(false);
  void api.marketplaceVariableBarcode(code,after).then(
   result=>{if(live)setRows(result)},()=>{if(live)setFailed(true)});
  return ()=>{live=false};
 },[api,code,after,retry]);
 if(rows?.length===0&&after===0)return null;
 return <Stack gap="sm">
  {!rows&&!failed?<Body role="status">جارٍ البحث عن عروض القياس…</Body>:null}
  {failed?<Stack gap="xs"><Body role="alert">تعذر تحميل عروض القياس.</Body>
   <Button variant="secondary" onPress={()=>setRetry(n=>n+1)}>إعادة تحميل عروض القياس</Button></Stack>:null}
  {rows?.length===0&&after>0?<Body role="status">لا توجد عروض إضافية لهذه الصفحة.</Body>:null}
  {rows?.map(offer=><Stack key={offer.itemId} gap="xs">
   <Body emphasis="strong">{offer.title}</Body>
   <Body>{stores.find(store=>store.id===offer.storeId)?.name??'متجر '+offer.storeId} · {formatMoney(offer.rateMinor,offer.currency)} لكل 1 {offer.kind==='mass'?'كغ':offer.kind==='volume'?'لتر':'متر'}</Body>
   <Button variant="secondary" disabled={busy} onPress={()=>onOpen(offer.storeId,code)}>مراجعة عرض القياس في المتجر</Button>
  </Stack>)}
  {rows&&hasNextMeasuredPage(rows.length)?<Button variant="ghost" disabled={busy} onPress={()=>{const last=rows.at(-1);if(last)setPaging({code,cursors:[...cursors,last.itemId]})}}>عروض القياس التالية</Button>:null}
  {after>0?<Button variant="ghost" onPress={()=>setPaging({code,cursors:cursors.slice(0,-1)})}>صفحة القياس السابقة</Button>:null}
  {cursors.length>2?<Button variant="ghost" onPress={()=>setPaging({code,cursors:[0]})}>العودة لأول صفحة قياس</Button>:null}
 </Stack>;
}
