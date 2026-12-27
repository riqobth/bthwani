import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import type {Session} from '@bthwani/api-client';
import type { ProductClient as Client } from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {LiveLocationMap} from './LiveLocationMap';

type Point={latitude:number;longitude:number;updatedAt:string};
export function LiveDeliveryLocation({client,session,id}:{client:Client;session:Session;id:number}){
 const formatDate=useProductDateTime();
 const [open,setOpen]=useState(false);
 const [read,setRead]=useState<{client:Client;session:Session;id:number;point?:Point;status:string}>();
 const current=read?.client===client&&read.session===session&&read.id===id?read:undefined;
 const point=current?.point,status=current?.status;
 useEffect(()=>{
  if(!open){setRead(undefined);return;}
  let live=true,active=AppState.currentState==='active',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  let expiry:ReturnType<typeof setTimeout>|undefined;
  function publish(point?:Point,status=''){
   if(expiry!==undefined)clearTimeout(expiry);
   setRead({client,session,id,point,status});
  }
  async function refresh(){
   const attempt=++generation;
   try{
    const result=await client.customerLiveLocation(session,id);
    if(!live||!active||attempt!==generation)return;
    const age=Date.now()-Date.parse(result.updatedAt);
    if(age>=90000||age < -5000){publish(undefined,'الموقع غير متاح حاليًا.');}
    else{
     publish(result);
     expiry=setTimeout(()=>publish(undefined,'الموقع غير متاح حاليًا.'),90000-Math.max(0,age));
    }
   }catch{
    if(live&&active&&attempt===generation)publish(undefined,'الموقع غير متاح حاليًا.');
   }finally{
    if(live&&active&&attempt===generation)timer=setTimeout(()=>void refresh(),15000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void refresh();else publish();
  });
  if(active)void refresh();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer);if(expiry!==undefined)clearTimeout(expiry)};
 },[open,client,session,id]);
 return <Card gap="sm">
  <Button variant="secondary" onPress={()=>setOpen(v=>!v)}>{open?'إغلاق تتبع الموقع':'عرض موقع الكابتن'}</Button>
  {open&&status?<Banner tone="info" role="status">{status}</Banner>:null}
  {open&&point?<>
   <Badge tone="success">{`آخر تحديث ${formatDate(point.updatedAt)}`}</Badge>
   <LiveLocationMap coordinate={point}/>
   <Body color="muted">{point.latitude.toFixed(5)}, {point.longitude.toFixed(5)}</Body>
  </>:null}
 </Card>;
}
