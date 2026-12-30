import {useState} from 'react';
import type {productClient,Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {RecordedRatingAppeal} from '../../support/RecordedRatingAppeal';

type Client=ReturnType<typeof productClient>;
type Read=Awaited<ReturnType<Client['captainDeliveryRating']>>;
export function MissionDeliveryRating({client,session,id}:{client:Client;session:Session;id:number}){
 const [read,setRead]=useState<{client:Client;session:Session;id:number;value:Read|null;failed:boolean}>();
 const [busy,setBusy]=useState(false);
 const current=read?.client===client&&read.session===session&&read.id===id?read:undefined;
 async function load(){
  if(busy)return;
  setBusy(true);
  try{setRead({client,session,id,value:await client.captainDeliveryRating(session,id),failed:false})}
  catch{setRead(previous=>({client,session,id,failed:true,
   value:previous?.client===client&&previous.session===session&&previous.id===id?previous.value:null}))}
  finally{setBusy(false)}
 }
 return <Stack gap="xs">
  {current?.value?.score===null?<Body color="muted">لم يقيّم العميل التوصيل بعد</Body>:null}
  {current?.value?.score!=null?<RecordedRatingAppeal key={id} kind="delivery"
   id={id} score={current.value.score} client={client} session={session}/>:null}
  {current?.failed?<Body role="alert" color="warning">تعذّر تحديث تقييم التوصيل.</Body>:null}
  <Button compact variant="ghost" disabled={busy} onPress={()=>void load()}>{current?'تحديث تقييم التوصيل':'عرض تقييم التوصيل'}</Button>
 </Stack>;
}
