import {useCallback,useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {publicContentWindow} from './public-content-window';

type TimedPage = {items:{endsAt?:string|null}[]};
type ReadState<P> = {state:'loading'|'failed'}|{state:'ready';page:P};
type Snapshot<P> = {read:()=>Promise<P>;refresh:number;result:ReadState<P>};

function eligiblePage<P extends TimedPage>(page:P):P {
 return {...page,items:publicContentWindow(page.items,Date.now()).items} as P;
}

// Publication can expire or be withdrawn while a reader stays open.
export function usePublicContentPage<P extends TimedPage>(read:()=>Promise<P>,refresh=0):ReadState<P> {
 const [snapshot,setSnapshot]=useState<Snapshot<P>>();
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function cancelTimer(){if(timer!==undefined)clearTimeout(timer);timer=undefined}
  function publish(result:ReadState<P>){setSnapshot({read,refresh,result})}
  async function reload(){
   const current=++generation;
   cancelTimer();
   try{
    const received=await read();
    if(!live||!active||current!==generation)return;
    const window=publicContentWindow(received.items,Date.now());
    const page={...received,items:window.items} as P;
    publish({state:'ready',page});
    timer=setTimeout(()=>{
     setSnapshot(previous=>previous?.read===read&&previous.refresh===refresh&&previous.result.state==='ready'
      ?{read,refresh,result:{state:'ready',page:eligiblePage(previous.result.page)}}:previous);
     void reload();
    },window.refreshAfter);
   }catch{
    if(live&&active&&current===generation){
     publish({state:'failed'});
     timer=setTimeout(()=>void reload(),30000);
    }
   }
  }
  publish({state:'loading'});
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;cancelTimer();publish({state:'loading'});
   if(active)void reload();
  });
  if(active)void reload();
  return ()=>{live=false;generation++;cancelTimer();sub.remove()};
 },[read,refresh]);
 return snapshot?.read===read&&snapshot.refresh===refresh?snapshot.result:{state:'loading'};
}

export function usePublicCampaignFeed<T extends {endsAt:string}>(read:()=>Promise<T[]>,refresh=0):T[]{
 const readPage=useCallback(async()=>({items:await read()}),[read]);
 const result=usePublicContentPage(readPage,refresh);
 return result.state==='ready'?result.page.items:[];
}
