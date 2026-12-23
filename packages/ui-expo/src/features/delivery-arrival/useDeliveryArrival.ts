import {useCallback,useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type DeliveryArrival,type DeliveryArrivalActor,type productClient,type Session} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
type Read={client:Client;session:Session;id:number;actor:DeliveryArrivalActor;version:number;value:DeliveryArrival|null;at:number;failed:boolean};
export function useDeliveryArrival(client:Client,session:Session,id:number,actor:DeliveryArrivalActor) {
 const [read,setRead]=useState<Read>();
 const [version,setVersion]=useState(0);
 const [now,setNow]=useState(()=>Date.now());
 const refresh=useCallback(()=>setVersion(v=>v+1),[]);
  const current=read?.client===client&&read.session===session&&read.id===id&&read.actor===actor&&read.version===version?read:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: A refresh explicitly restarts the scoped read.
 useEffect(()=>{
  void version;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function poll(){
   const attempt=++generation;
   try {
    const value=await client.deliveryArrival(session,id,actor);
    if(live&&active&&attempt===generation)setRead({client,session,id,actor,version,value,at:Date.now(),failed:false});
   }catch(error){
    if(live&&active&&attempt===generation)setRead({client,session,id,actor,version,value:null,at:Date.now(),failed:!(error instanceof ServiceError&&error.status===404)});
   }finally{
    if(live&&active&&attempt===generation)timer=setTimeout(()=>void poll(),12000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   setRead(undefined);
   if(timer!==undefined)clearTimeout(timer);
   if(active)void poll();
  });
  if(active)void poll();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,id,actor,version]);
 useEffect(()=>{
  if(!current?.value)return;
  const timer=setInterval(()=>setNow(Date.now()),1000);
  return ()=>clearInterval(timer);
 },[current?.value]);
 const elapsed=current?Math.max(0,now-current.at):0;
 const serverTime=current?.value?Date.parse(current.value.serverNow)+elapsed:0;
 const seconds=current?.value?Math.max(0,Math.ceil((Date.parse(current.value.deadlineAt)-serverTime)/1000)):0;
 return {arrival:current?.value,failed:current?.failed??false,loading:current===undefined,seconds,refresh};
}
export function arrivalCountdown(seconds:number) {
 return Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0');
}
