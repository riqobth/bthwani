import {type productClient,type Session} from '@bthwani/api-client';
import {useCallback,useEffect,useState} from 'react';
import {AppState} from 'react-native';

type Client=ReturnType<typeof productClient>;
type Summary=Awaited<ReturnType<Client['storeOrderSummary']>>;

// The summary is independent of the order board's filter, cursor and lookup.
export function useStoreOrderSummary(client:Client|null,session:Session|null,storeId:number|undefined,
 orders:unknown,enabled:boolean){
 const [revision,setRevision]=useState(0);
 const [read,setRead]=useState<{client:Client;session:Session;storeId:number;orders:unknown;revision:number;value:Summary|null}>();
 const refresh=useCallback(()=>setRevision(n=>n+1),[]);
 useEffect(()=>{
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')refresh()});
  return ()=>subscription.remove();
 },[refresh]);
 useEffect(()=>{
  let active=true;
  if(!enabled||!client||!session||storeId===undefined)return ()=>{active=false};
  const publish=(value:Summary|null)=>{if(active)setRead({client,session,storeId,orders,revision,value})};
  void client.storeOrderSummary(session,storeId).then(publish,()=>publish(null));
  return ()=>{active=false};
 },[client,session,storeId,orders,revision,enabled]);
 const current=enabled&&read?.client===client&&read.session===session&&read.storeId===storeId&&
  read.orders===orders&&read.revision===revision?read.value:undefined;
 return {summary:current,refresh};
}
