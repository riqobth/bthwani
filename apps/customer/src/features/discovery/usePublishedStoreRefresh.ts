import {ServiceError,type PublishedStore,type productClient} from '@bthwani/api-client';
import {useEffect,useState} from 'react';
import {AppState,Platform} from 'react-native';

type Client=ReturnType<typeof productClient>;
type Scope={api:Client;shop:string;refresh:number};

// Keep the loaded catalogue and checkout draft mounted while checking Store
// availability. A failed or withdrawn Store is removed by the read owner.
export function usePublishedStoreRefresh(api:Client,shop:string|undefined,refresh:number,enabled:boolean,
 onStore:(store:PublishedStore)=>void,onFailure:(notFound:boolean)=>void){
 const [checking,setChecking]=useState<Scope>();
 useEffect(()=>{
  if(!enabled||!shop||!/^[1-9][0-9]*$/.test(shop)||!Number.isSafeInteger(Number(shop)))return;
  let live=true,active=true,generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  const scope={api,shop,refresh};
  function cancel(){if(timer!==undefined)clearTimeout(timer);timer=undefined}
  async function load(){
   if(!live||!active)return;
   cancel();
   const current=++generation;
   setChecking(scope);
   try{
    const store=await api.publicStore(Number(shop));
    if(!live||!active||current!==generation)return;
    onStore(store);setChecking(undefined);
    timer=setTimeout(()=>void load(),30000);
   }catch(error){
    if(!live||!active||current!==generation)return;
    setChecking(undefined);onFailure(error instanceof ServiceError&&error.status===404);
   }
  }
  function visibility(next:boolean){
   if(active===next)return;
   active=next;generation++;cancel();
   if(active)void load();
   else setChecking(scope);
  }
  if(Platform.OS==='web'){
   active=!document.hidden;
   if(active)timer=setTimeout(()=>void load(),30000);else setChecking(scope);
   const changed=()=>visibility(!document.hidden);
   const focused=()=>{if(!document.hidden){if(active)void load();else visibility(true)}};
   document.addEventListener('visibilitychange',changed);window.addEventListener('focus',focused);
   return ()=>{live=false;generation++;cancel();document.removeEventListener('visibilitychange',changed);window.removeEventListener('focus',focused)};
  }
  active=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  if(active)timer=setTimeout(()=>void load(),30000);else setChecking(scope);
  const subscription=AppState.addEventListener('change',state=>visibility(state==='active'));
  return ()=>{live=false;generation++;cancel();subscription.remove()};
 },[api,shop,refresh,enabled,onStore,onFailure]);
 return !!checking&&checking.api===api&&checking.shop===shop&&checking.refresh===refresh;
}
