import {useEffect,useState} from 'react';
import {formatMoney,type PublicBundle,type productClient} from '@bthwani/api-client';
import {StoreBundleSurface} from '@bthwani/ui-expo/store-sections';
import {Banner,Body,Button,ItemTitle,Stack} from '@bthwani/ui-expo/components';

export function StoreBundles({api,storeId,disabled,onAdd}:{api:ReturnType<typeof productClient>;storeId:number;disabled:boolean;onAdd:(bundle:PublicBundle)=>boolean}){
 const [rows,setRows]=useState<PublicBundle[]|null>(null);
 const [error,setError]=useState(false),[busy,setBusy]=useState(false),[retry,setRetry]=useState(0),[more,setMore]=useState(false);
 const [message,setMessage]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the public read.
 useEffect(()=>{
  let live=true;
  setRows(null);setError(false);setMessage('');
  void api.publicBundleRecipes(storeId).then(v=>{if(live){setRows(v);setMore(v.length===24)}},()=>{if(live)setError(true)});
  return ()=>{live=false};
 },[api,storeId,retry]);
 async function next(){
  const after=rows?.at(-1)?.id;
  if(!after||busy)return;
  setBusy(true);setError(false);
  try{const page=await api.publicBundleRecipes(storeId,after);setRows(old=>[...(old??[]),...page]);setMore(page.length===24);}
  catch{setError(true)}
  finally{setBusy(false)}
 }
 if(rows?.length===0&&!error)return null;
 return <Stack gap="sm">
  <ItemTitle>حزم المتجر</ItemTitle>
  {error?<Stack gap="xs"><Body role="alert">تعذّر تحميل الحزم.</Body>
   <Button variant="secondary" onPress={()=>setRetry(n=>n+1)}>إعادة تحميل الحزم</Button></Stack>:null}
  {rows?.map(bundle=>{
   const currency=bundle.components[0]?.offer.currency;
   if(!currency)return null;
   const total=Number(bundle.components.reduce((sum,c)=>sum+BigInt(c.quantity)*BigInt(c.offer.priceMinor),0n));
   return <StoreBundleSurface key={bundle.id} name={bundle.name}>
    {bundle.components.map(c=><Body key={c.offer.id}>{c.offer.title} · {c.offer.unit} × {c.quantity} · {formatMoney(c.offer.priceMinor,c.offer.currency)}</Body>)}
    <Body emphasis="strong">إجمالي الحزمة · {formatMoney(total,currency)}</Body>
    <Body color="muted">التوفر تقديري من المخزون المركزي ويُراجع عند الطلب.</Body>
    <Button disabled={disabled} onPress={()=>setMessage(onAdd(bundle)?'أُضيفت مكونات الحزمة للسلة.':'تعذّرت الإضافة. راجع كميات السلة وأسعارها.')}>إضافة حزمة {bundle.name}</Button>
   </StoreBundleSurface>;
  })}
  {more?<Button variant="secondary" disabled={busy} onPress={()=>void next()}>تحميل حزم إضافية</Button>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Stack>;
}
