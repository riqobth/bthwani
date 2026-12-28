import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {useCallback,useEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';

type Client=ReturnType<typeof productClient>;
type Summary=Awaited<ReturnType<Client['storeOrderSummary']>>;

// The summary is independent of the order board's filter, cursor and lookup.
export function useStoreOrderSummary(client:Client|null,session:Session|null,storeId:number|undefined,enabled:boolean,
 isCurrentScope:()=>boolean,onDenied:(error:ServiceError)=>void){
 const [revision,setRevision]=useState(0);
 const [read,setRead]=useState<{client:Client;session:Session;storeId:number;revision:number;value:Summary|null;current:()=>boolean}>();
 const scopeRef=useRef(isCurrentScope);
 const deniedRef=useRef(onDenied);
 scopeRef.current=isCurrentScope;
 deniedRef.current=onDenied;
 const refresh=useCallback(()=>setRevision(n=>n+1),[]);
 useEffect(()=>{
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')refresh()});
  return ()=>subscription.remove();
 },[refresh]);
 useEffect(()=>{
  let active=true;
  if(!enabled||!client||!session||storeId===undefined)return ()=>{active=false};
  const scope={client,session,storeId};
  const current=scopeRef.current;
  let timer:ReturnType<typeof setTimeout>|undefined;
  const publish=(value:Summary|null)=>{if(active&&current())setRead({client,session,storeId,revision,value,current})};
  async function load(){
   try{publish(await scope.client.storeOrderSummary(scope.session,scope.storeId))}catch(error){
    if(active&&current()&&error instanceof ServiceError&&[401,403,404].includes(error.status)){
     deniedRef.current(error); return;
    }
    publish(null);
   }
   if(active&&current())timer=setTimeout(()=>void load(),30000);
  }
  void load();
  return ()=>{active=false;clearTimeout(timer)};
 },[client,session,storeId,revision,enabled]);
 const current=enabled&&read?.client===client&&read.session===session&&read.storeId===storeId&&
  read.revision===revision&&read.current()?read.value:undefined;
 return {summary:current,revision,refresh};
}
