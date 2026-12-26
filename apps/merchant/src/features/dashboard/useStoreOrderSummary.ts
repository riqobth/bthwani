import {type productClient,type Session} from '@bthwani/api-client';
import {useCallback,useEffect,useState} from 'react';
import {AppState} from 'react-native';

type Client=ReturnType<typeof productClient>;
type Summary=Awaited<ReturnType<Client['storeOrderSummary']>>;

// The summary is independent of the order board's filter, cursor and lookup.
export function useStoreOrderSummary(client:Client|null,session:Session|null,storeId:number|undefined,enabled:boolean){
 const [revision,setRevision]=useState(0);
 const [read,setRead]=useState<{client:Client;session:Session;storeId:number;revision:number;value:Summary|null}>();
 const refresh=useCallback(()=>setRevision(n=>n+1),[]);
 useEffect(()=>{
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')refresh()});
  return ()=>subscription.remove();
 },[refresh]);
 useEffect(()=>{
  let active=true;
  if(!enabled||!client||!session||storeId===undefined)return ()=>{active=false};
  const scope={client,session,storeId};
  let timer:ReturnType<typeof setTimeout>|undefined;
  const publish=(value:Summary|null)=>{if(active)setRead({client,session,storeId,revision,value})};
  async function load(){
   try{publish(await scope.client.storeOrderSummary(scope.session,scope.storeId))}catch{publish(null)}
   if(active)timer=setTimeout(()=>void load(),30000);
  }
  void load();
  return ()=>{active=false;clearTimeout(timer)};
 },[client,session,storeId,revision,enabled]);
 const current=enabled&&read?.client===client&&read.session===session&&read.storeId===storeId&&
  read.revision===revision?read.value:undefined;
 return {summary:current,revision,refresh};
}
