import {useEffect,useState} from 'react';
import {readCustomerNotificationIndicator} from './customer-notification-indicator';
import {AppState} from 'react-native';
import type {ProductClient,Session} from '@bthwani/api-client';

export function useCustomerNotifications(client:ProductClient,session:Session|undefined,scope:string|undefined){
 const [result,setResult]=useState<{scope:string;client:ProductClient;session:Session;value:Awaited<ReturnType<typeof readCustomerNotificationIndicator>>}>();
 useEffect(()=>{
  if(!session||!scope){setResult(undefined);return}
  const currentSession=session,currentScope=scope;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function poll(){
   const request=++generation;
   try{
    const value=await readCustomerNotificationIndicator(client,currentSession);
    if(live&&active&&request===generation)setResult({scope:currentScope,client,session:currentSession,value});
   }finally{
    if(live&&active&&request===generation)timer=setTimeout(()=>void poll(),30000);
   }
  }
  const subscription=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(!active)setResult(undefined);
   if(timer!==undefined)clearTimeout(timer);
   if(active)void poll();
  });
  if(active)void poll();
  return ()=>{live=false;generation++;subscription.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,scope]);
 return result&&result.scope===scope&&result.client===client&&result.session===session?result.value:undefined;
}
