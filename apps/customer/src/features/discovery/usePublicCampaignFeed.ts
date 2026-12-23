import {useEffect,useState} from 'react';
import {AppState} from 'react-native';

// A feed belongs to its reader. Never expose another Store's previous result.
export function usePublicCampaignFeed<T extends {endsAt:string}>(read:()=>Promise<T[]>,refresh=0):T[]{
 const [snapshot,setSnapshot]=useState<{read:typeof read;rows:T[]}>();
 useEffect(()=>{
  void refresh;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function cancelTimer(){if(timer!==undefined)clearTimeout(timer);timer=undefined}
  async function reload(){
   const current=++generation;
   cancelTimer();
   try{
    const rows=await read();
    if(live&&active&&current===generation){
     const now=Date.now();
     const eligible=rows.filter(row=>Date.parse(row.endsAt)>now);
     setSnapshot({read,rows:eligible});
     const expiry=Math.min(...eligible.map(row=>Date.parse(row.endsAt)));
     timer=setTimeout(()=>{
      setSnapshot(previous=>previous?.read===read
       ?{read,rows:previous.rows.filter(row=>Date.parse(row.endsAt)>Date.now())}:previous);
      void reload();
     },Math.min(30000,Math.max(1,expiry-now)));
    }
   }catch{
    if(live&&active&&current===generation)setSnapshot(undefined);
   }finally{
    if(live&&active&&current===generation&&timer===undefined)timer=setTimeout(()=>void reload(),30000);
   }
  }
  setSnapshot(undefined);
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;cancelTimer();setSnapshot(undefined);
   if(active)void reload();
  });
  if(active)void reload();
  return ()=>{live=false;generation++;cancelTimer();sub.remove()};
 },[read,refresh]);
 return snapshot?.read===read?snapshot.rows:[];
}
