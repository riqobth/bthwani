import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError} from '@bthwani/api-client';
import {notificationReadFailure} from './notification-read-failure';
export {notificationReadFailure} from './notification-read-failure';

type Result<T>={kind:'ready';value:T}|{kind:'unavailable';denied:boolean};
type Snapshot<T>={read:()=>Promise<T>;revision:string|number;result:Result<T>};

// Private notification metadata is reauthorized when the app resumes and
// while it remains visible. An obsolete read can never restore it.
export function useNotificationRead<T>(read:()=>Promise<T>,revision:string|number=0,enabled=true):Result<T>|undefined{
 const [snapshot,setSnapshot]=useState<Snapshot<T>>();
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function cancel(){if(timer!==undefined)clearTimeout(timer);timer=undefined}
  async function load(){
   const current=++generation;
   cancel();
   let retry=true;
   try{
    const value=await read();
    if(live&&active&&current===generation)setSnapshot({read,revision,result:{kind:'ready',value}});
   }catch(error){
    if(live&&active&&current===generation){
     const failure=notificationReadFailure(error instanceof ServiceError?error.status:undefined);
     setSnapshot({read,revision,result:{kind:'unavailable',denied:failure==='scope-denied'}});
     retry=failure==='retry';
    }
   }
   if(live&&active&&current===generation&&retry)timer=setTimeout(()=>void load(),12000);
  }
  setSnapshot(undefined);
  if(!enabled)return;
  const subscription=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;cancel();setSnapshot(undefined);
   if(active)void load();
  });
  if(active)void load();
  return ()=>{live=false;generation++;cancel();subscription.remove()};
 },[read,revision,enabled]);
 return enabled&&snapshot?.read===read&&snapshot.revision===revision?snapshot.result:undefined;
}
