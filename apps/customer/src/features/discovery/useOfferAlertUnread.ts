import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import type {ProductClient,Session} from '@bthwani/api-client';

export function useOfferAlertUnread(client:ProductClient,session:Session|undefined,scope:string|undefined){
 const [result,setResult]=useState<{scope:string;count:number}>();
 useEffect(()=>{
  if(!session||!scope){setResult(undefined);return}
  const currentSession=session,currentScope=scope;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function poll(){
   const request=++generation;
   try{
    const [availability,prices]=await Promise.all([client.offerAlerts(currentSession),client.offerPriceAlerts(currentSession)]);
    const items=[...availability,...prices];
    if(live&&active&&request===generation)setResult({scope:currentScope,count:items.filter(x=>x.notified&&!x.read).length});
   }catch{
    if(live&&active&&request===generation)setResult(undefined);
   }finally{
    if(live&&active&&request===generation)timer=setTimeout(()=>void poll(),15000);
   }
  }
  const subscription=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void poll();
  });
  if(active)void poll();
  return ()=>{live=false;generation++;subscription.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,scope]);
 return result&&result.scope===scope?result.count:0;
}
