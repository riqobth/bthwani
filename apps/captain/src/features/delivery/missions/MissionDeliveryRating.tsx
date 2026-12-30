import {useState} from 'react';
import type {productClient,Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Read=Awaited<ReturnType<Client['captainDeliveryRating']>>;
export function MissionDeliveryRating({client,session,id}:{client:Client;session:Session;id:number}){
 const [read,setRead]=useState<{client:Client;session:Session;id:number;value:Read|null}>();
 const [busy,setBusy]=useState(false);
 const current=read?.client===client&&read.session===session&&read.id===id?read:undefined;
 async function load(){
  if(busy)return;
  setBusy(true);
  try{setRead({client,session,id,value:await client.captainDeliveryRating(session,id)})}
  catch{setRead({client,session,id,value:null})}
  finally{setBusy(false)}
 }
 return <Stack gap="xs">
  {current?.value?<Body color="muted">{current.value.score===null?'لم يقيّم العميل التوصيل بعد':
   `تقييم التوصيل ${current.value.score} من 5`}</Body>:null}
  {current&&current.value===null?<Body role="alert" color="warning">تعذّر تحميل تقييم التوصيل.</Body>:null}
  <Button compact variant="ghost" disabled={busy} onPress={()=>void load()}>{current?'تحديث تقييم التوصيل':'عرض تقييم التوصيل'}</Button>
 </Stack>;
}
