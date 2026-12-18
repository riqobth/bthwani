import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import type {Session} from '@bthwani/api-client';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {LiveLocationMap} from './LiveLocationMap';

type Point={latitude:number;longitude:number;updatedAt:string};
export function LiveDeliveryLocation({client,session,id}:{client:Client;session:Session;id:number}){
 const [open,setOpen]=useState(false);
 const [point,setPoint]=useState<Point>();
 const [status,setStatus]=useState('');
 useEffect(()=>{
  if(!open){setPoint(undefined);setStatus('');return;}
  let live=true,active=AppState.currentState==='active',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function refresh(){
   const attempt=++generation;
   try{
    const result=await client.customerLiveLocation(session,id);
    if(!live||!active||attempt!==generation)return;
    if(Date.now()-Date.parse(result.updatedAt)>90000){setPoint(undefined);setStatus('الموقع غير متاح حاليًا.');}
    else{setPoint(result);setStatus('');}
   }catch{
    if(live&&active&&attempt===generation){setPoint(undefined);setStatus('الموقع غير متاح حاليًا.');}
   }finally{
    if(live&&active&&attempt===generation)timer=setTimeout(()=>void refresh(),15000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void refresh();else{setPoint(undefined);setStatus('');}
  });
  if(active)void refresh();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[open,client,session,id]);
 return <Stack gap="sm">
  <Button variant="secondary" onPress={()=>setOpen(v=>!v)}>{open?'إغلاق تتبع الموقع':'عرض موقع الكابتن'}</Button>
  {open&&status?<Body role="status" color="muted">{status}</Body>:null}
  {open&&point?<>
   <Body color="muted">آخر تحديث {new Date(point.updatedAt).toLocaleTimeString('ar')}</Body>
   <LiveLocationMap coordinate={point}/>
   <Body direction="ltr">{point.latitude.toFixed(5)}, {point.longitude.toFixed(5)}</Body>
  </>:null}
 </Stack>;
}
