import {useEffect,useState} from 'react';
import {ServiceError} from '@bthwani/api-client';

export function usePublicTracking<T extends {expiresAt:string}>(load:(token:string)=>Promise<T>){
 const [result,setResult]=useState<T>();
 const [status,setStatus]=useState<'loading'|'invalid'|'error'>('loading');
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  const changed=()=>{setResult(undefined);setStatus('loading');setAttempt(n=>n+1)};
  window.addEventListener('hashchange',changed);
  return ()=>window.removeEventListener('hashchange',changed);
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Manual refresh and hash changes restart the read.
 useEffect(()=>{
  let live=true,timer:ReturnType<typeof setTimeout>|undefined;
  let delay=15000;
  async function refresh(){
   try{
    const data=await load(window.location.hash.slice(1));
    if(!live)return;
    setResult(data);
    // The server determines validity. A skewed local clock only affects when we recheck.
    const remaining=Date.parse(data.expiresAt)-Date.now();
    delay=remaining>0?Math.max(1000,Math.min(15000,remaining)):15000;
   }catch(e){
    if(!live)return;
    setResult(undefined);
    if(e instanceof ServiceError&&[400,403,404].includes(e.status)){
     setStatus('invalid');return;
    }
    setStatus('error');delay=Math.min(delay*2,60000);
   }
   if(live)timer=setTimeout(()=>void refresh(),delay);
  }
  setResult(undefined);setStatus('loading');void refresh();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[load,attempt]);
 return {result,status,refresh:()=>setAttempt(n=>n+1)};
}
