import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Typography} from 'antd';
import type {PublishedStore,productClient} from '@bthwani/api-client';

export function StoreDiscoveryLocationRead({client,id}:{client:ReturnType<typeof productClient>;id:number}){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{client:typeof client;id:number;attempt:number;store:PublishedStore|null}>();
 const current=read?.client===client&&read.id===id&&read.attempt===attempt?read:undefined;
 useEffect(()=>{
  let live=true;
  void client.publicStore(id).then(store=>{if(live)setRead({client,id,attempt,store})},
   ()=>{if(live)setRead({client,id,attempt,store:null})});
  return ()=>{live=false};
 },[client,id,attempt]);
 return <Card size="small" title="موقع المتجر المنشور"><Space orientation="vertical">
  {!current?<Typography.Text role="status">جارٍ تحميل الموقع…</Typography.Text>:current.store===null?
   <Alert type="warning" title="تعذّر قراءة موقع المتجر المنشور."/>:<>
    <Typography.Text>{current.store.city} · {current.store.address}</Typography.Text>
    <Typography.Text>{current.store.discoveryLocation?
     `النقطة العامة · ${current.store.discoveryLocation.latitude}, ${current.store.discoveryLocation.longitude}`:
     'لا توجد نقطة عامة منشورة.'}</Typography.Text>
   </>}
  <Button onClick={()=>setAttempt(n=>n+1)}>تحديث الموقع المنشور</Button>
 </Space></Card>;
}
