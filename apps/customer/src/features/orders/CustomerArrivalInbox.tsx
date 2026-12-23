import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {CustomerArrivalNotice} from '@bthwani/ui-expo/delivery-arrival';
import type {productClient,Session} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
export function CustomerArrivalInbox({client,session,onOpen}:{client:Client;session:Session;onOpen:(id:number)=>void}){
 const [read,setRead]=useState<{client:Client;session:Session;ids:number[]}>();
 const ids=read?.client===client&&read.session===session?read.ids:[];
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function poll(){
   const attempt=++generation;
   try{
    const found:number[]=[];let before:number|undefined;
    do{
     const page=await client.customerOrderPage(session,'active',before);
     if(!live||!active||attempt!==generation)return;
     for(const order of page.items)if(order.status==='ready'&&order.deliveryStatus==='picked_up')found.push(order.id);
     const last=page.items.at(-1)?.id;
     if(!page.more||last===undefined||before!==undefined&&last>=before)break;
     before=last;
    }while(live&&active);
    if(live&&active&&attempt===generation)setRead({client,session,ids:found});
   }catch{if(live&&active&&attempt===generation)setRead({client,session,ids:[]})}
   finally{if(live&&active&&attempt===generation)timer=setTimeout(()=>void poll(),15000)}
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;setRead(undefined);
   if(timer!==undefined)clearTimeout(timer);if(active)void poll();
  });
  if(active)void poll();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session]);
 return <>{ids.map(id=><CustomerArrivalNotice key={id} client={client} session={session} id={id} compact onOpen={()=>onOpen(id)}/>)}</>;
}
