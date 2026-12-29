import {useEffect,useState} from 'react';
import type {productClient} from '@bthwani/api-client';

export type PublishedBusinessContact={contactOnly:boolean;phone:string|null;whatsapp:string|null};

export function useStoreBusinessContact(api:ReturnType<typeof productClient>|undefined,id:number){
 const [retry,setRetry]=useState(0);
 const [read,setRead]=useState<{api:typeof api;id:number;contact:PublishedBusinessContact|null}>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry refreshes the published contact.
 useEffect(()=>{
  if(!api)return;
  let live=true;
  void api.publicStoreBusinessContact(id).then(contact=>{
   if(live)setRead({api,id,contact});
  },()=>{if(live)setRead({api,id,contact:null})});
  return ()=>{live=false};
 },[api,id,retry]);
 // Keep an already verified view mounted while an explicit refresh is in flight.
 const current=read&&read.api===api&&read.id===id?read.contact:undefined;
 return {contact:current,retry:()=>setRetry(n=>n+1)};
}
