import {useEffect,useState} from 'react';
import type {PublicProductCategory,productClient} from '@bthwani/api-client';

export function useProductCategories(api:ReturnType<typeof productClient>,enabled=true){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{api:typeof api;attempt:number;items:PublicProductCategory[]|null}>();
 useEffect(()=>{
  if(!enabled)return;
  let live=true;
  void api.publicProductCategories().then(
   items=>{if(live)setRead({api,attempt,items})},
   ()=>{if(live)setRead({api,attempt,items:null})}
  );
  return ()=>{live=false};
 },[api,attempt,enabled]);
 const value=read?.api===api&&read.attempt===attempt?read.items:undefined;
 return {items:value??[],loading:value===undefined,error:value===null,retry:()=>setAttempt(n=>n+1)};
}
