import type {PublicStoreDeliveryThresholds,productClient} from '@bthwani/api-client';
import {useEffect,useMemo,useState} from 'react';

export function useDeliveryThresholdReview(api:ReturnType<typeof productClient>|undefined,storeId:number,delivery:boolean,refresh:number){
 const [retry,setRetry]=useState(0);
 const scope=useMemo(()=>delivery&&api?{api,storeId,refresh,retry}:null,[api,storeId,delivery,refresh,retry]);
 const [result,setResult]=useState<{scope:NonNullable<typeof scope>;policy:PublicStoreDeliveryThresholds}|{scope:NonNullable<typeof scope>;failed:true}>();
 useEffect(()=>{
  if(!scope)return;
  let active=true;
  void scope.api.publicStoreDeliveryThresholds(scope.storeId).then(
   policy=>{if(active)setResult({scope,policy})},
   ()=>{if(active)setResult({scope,failed:true})}
  );
  return ()=>{active=false};
 },[scope]);
 return {result:result?.scope===scope?result:undefined,retry:()=>setRetry(n=>n+1)};
}

export function useDeliveryBaseFee(api:ReturnType<typeof productClient>|undefined,areaId:number|undefined,delivery:boolean,refresh:number){
 const [retry,setRetry]=useState(0);
 const scope=useMemo(()=>delivery&&api&&areaId!==undefined?{api,areaId,refresh,retry}:null,[api,areaId,delivery,refresh,retry]);
 const [result,setResult]=useState<{scope:NonNullable<typeof scope>;fee:Awaited<ReturnType<NonNullable<typeof api>['publicDeliveryBaseFee']>>}|{scope:NonNullable<typeof scope>;failed:true}>();
 useEffect(()=>{
  if(!scope)return;
  let active=true;
  void scope.api.publicDeliveryBaseFee(scope.areaId).then(
   fee=>{if(active)setResult({scope,fee})},
   ()=>{if(active)setResult({scope,failed:true})}
  );
  return ()=>{active=false};
 },[scope]);
 return {result:result?.scope===scope?result:undefined,retry:()=>setRetry(n=>n+1)};
}
