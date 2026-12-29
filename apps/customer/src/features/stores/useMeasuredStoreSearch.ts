import {useEffect,useRef,useState} from 'react';
import type {VariableOffer,productClient} from '@bthwani/api-client';
import {hasNextMeasuredPage} from '../discovery/products/measured-pagination';

type Search={storeId:number;query:string;rows:VariableOffer[];failed:boolean;loading:boolean;more:boolean};

export function useMeasuredStoreSearch(api:ReturnType<typeof productClient>,storeId:number,query:string){
 const [result,setResult]=useState<Search>();
 const [attempt,setAttempt]=useState(0);
 const generation=useRef(0),reading=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt repeats the current search.
 useEffect(()=>{
  const token=++generation.current;
  reading.current=false;
  if(!query)return;
  setResult({storeId,query,rows:[],failed:false,loading:true,more:false});
  const timer=setTimeout(()=>{
   void api.publicVariableOffers(storeId,0,undefined,query).then(rows=>{
    if(generation.current===token)setResult({storeId,query,rows,failed:false,loading:false,more:hasNextMeasuredPage(rows.length)});
   },()=>{
    if(generation.current===token)setResult({storeId,query,rows:[],failed:true,loading:false,more:false});
   });
  },250);
  return ()=>{generation.current++;clearTimeout(timer)};
 },[api,storeId,query,attempt]);
 const current=result?.storeId===storeId&&result.query===query?result:undefined;
 async function loadMore(){
  const last=current?.rows.at(-1);
  if(!current||!last||!current.more||reading.current)return;
  const token=generation.current;
  reading.current=true;
  setResult({...current,loading:true,failed:false});
  try{
   const next=await api.publicVariableOffers(storeId,last.itemId,undefined,query);
   if(generation.current===token)setResult({...current,rows:[...current.rows,...next],loading:false,failed:false,more:hasNextMeasuredPage(next.length)});
  }catch{
   if(generation.current===token)setResult({...current,loading:false,failed:true});
  }finally{if(generation.current===token)reading.current=false}
 }
 return {current,loadMore,retry:()=>setAttempt(n=>n+1)};
}
