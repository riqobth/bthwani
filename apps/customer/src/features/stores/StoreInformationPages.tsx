import {useEffect,useState} from 'react';
import type {productClient,StorePage,StorePageKind} from '@bthwani/api-client';
import {Banner,Body,Button,Row,Stack} from '@bthwani/ui/components';
import {storePageLabels,StorePageContent} from '@bthwani/ui/store-page-content';

export function StoreInformationPages({api,storeId}:{api:ReturnType<typeof productClient>;storeId:number}) {
 const [rows,setRows]=useState<StorePage[]|null>(null);
 const [failed,setFailed]=useState(false);
 const [retry,setRetry]=useState(0);
 const [selected,setSelected]=useState<StorePageKind|null>(null);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the public read.
 useEffect(()=>{
  let live=true;setRows(null);setFailed(false);setSelected(null);
  void api.publicStorePages(storeId).then(v=>{if(live)setRows(v)},()=>{if(live)setFailed(true)});
  return ()=>{live=false};
 },[api,storeId,retry]);
 if(failed)return <Banner tone="warning" role="status">تعذر تحميل معلومات المتجر.
  <Button onPress={()=>setRetry(n=>n+1)}>إعادة تحميل المعلومات</Button></Banner>;
 if(!rows?.length)return null;
 const page=rows.find(p=>p.kind===selected);
 return <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="md" gap="sm">
  <Body emphasis="strong">معلومات المتجر وسياساته</Body>
  <Row gap="xs" flexWrap="wrap">{rows.map(p=><Button key={p.kind} compact selected={selected===p.kind}
   variant={selected===p.kind?'tonal':'secondary'} onPress={()=>setSelected(selected===p.kind?null:p.kind)}>
   {storePageLabels[p.kind]}</Button>)}</Row>
  {page?<StorePageContent key={`${page.kind}:${page.revision}`} page={page}/>:null}
 </Stack>;
}
