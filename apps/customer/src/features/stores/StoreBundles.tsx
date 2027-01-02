import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {formatMoney,type PublicBundle,type productClient} from '@bthwani/api-client';
import {StoreBundleSurface} from '@bthwani/ui/store-sections';
import {Banner,Body,Button,ItemTitle,Stack} from '@bthwani/ui/components';

export function StoreBundles({api,storeId,disabled,onAdd}:{api:ReturnType<typeof productClient>;storeId:number;disabled:boolean;onAdd:(bundle:PublicBundle)=>boolean}){
 const [pages,setPages]=useState(1);
 const [retry,setRetry]=useState(0);
 const [snapshot,setSnapshot]=useState<{api:typeof api;storeId:number;rows:PublicBundle[]|null;more:boolean;error:boolean;busy:boolean}>();
 const [message,setMessage]=useState('');
 const current=snapshot?.api===api&&snapshot.storeId===storeId?snapshot:undefined;
 const rows=current?.rows,more=current?.more??false,error=current?.error??false,busy=current?.busy??true;
 useEffect(()=>{
  void retry;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function cancel(){generation++;if(timer!==undefined)clearTimeout(timer);timer=undefined}
  async function reload(){
   cancel();
   const version=generation;
   setSnapshot(old=>old?.api===api&&old.storeId===storeId
    ?{...old,busy:true}:{api,storeId,rows:null,more:false,error:false,busy:true});
   try{
    const result:PublicBundle[]=[];
    let hasMore=false;
    for(let page=0;page<pages;page++){
     const batch=await api.publicBundleRecipes(storeId,result.at(-1)?.id);
     if(!live||!active||version!==generation)return;
     result.push(...batch);hasMore=batch.length===24;
     if(!hasMore)break;
    }
    setSnapshot({api,storeId,rows:result,more:hasMore,error:false,busy:false});
   }catch{
    if(live&&active&&version===generation){
     setSnapshot({api,storeId,rows:null,more:false,error:true,busy:false});
     setMessage('');
    }
   }finally{
    if(live&&active&&version===generation)timer=setTimeout(()=>void reload(),30000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';cancel();
   setSnapshot(undefined);setMessage('');
   if(active)void reload();
  });
  if(active)void reload();
  return ()=>{live=false;cancel();sub.remove()};
 },[api,storeId,pages,retry]);
 async function next(){
  if(!busy&&more)setPages(pages+1);
 }
 if(rows?.length===0&&!error)return null;
 return <Stack gap="sm">
  <ItemTitle>حزم المتجر</ItemTitle>
  {error?<Stack gap="xs"><Body role="alert">تعذّر تحميل الحزم.</Body>
   <Button variant="secondary" onPress={()=>setRetry(n=>n+1)}>إعادة تحميل الحزم</Button></Stack>:null}
  {rows?.map(bundle=>{
   const currency=bundle.components[0]?.offer.currency;
   if(!currency)return null;
   const sameCurrency=bundle.components.every(c=>c.offer.currency===currency);
   const total=sameCurrency?bundle.components.reduce((sum,c)=>sum+BigInt(c.quantity)*BigInt(c.offer.priceMinor),0n):null;
   return <StoreBundleSurface key={bundle.id} name={bundle.name}>
    {bundle.components.map(c=><Body key={c.offer.id}>{c.offer.title} · {c.offer.unit} × {c.quantity} · {formatMoney(c.offer.priceMinor,c.offer.currency)}</Body>)}
    {total!==null?<Body emphasis="strong">إجمالي الحزمة · {formatMoney(total,currency)}</Body>:<Body color="warning">عملات المكونات مختلفة؛ راجع كل صنف قبل الإضافة.</Body>}
    <Body color="muted">التوفر تقديري من المخزون المركزي ويُراجع عند الطلب.</Body>
    <Button disabled={disabled} onPress={()=>setMessage(onAdd(bundle)?'أُضيفت مكونات الحزمة للسلة.':'تعذّرت الإضافة. راجع كميات السلة وأسعارها.')}>إضافة حزمة {bundle.name}</Button>
   </StoreBundleSurface>;
  })}
  {more?<Button variant="secondary" disabled={busy} onPress={()=>void next()}>تحميل حزم إضافية</Button>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Stack>;
}
