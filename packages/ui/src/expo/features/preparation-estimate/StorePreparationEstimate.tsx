import {useEffect,useState} from 'react';
import {Body,Button,Stack} from '../../components/primitives';
import {currentPreparationEstimate,preparationEstimateLabel,type PreparationEstimateRead,type StorePreparationEstimate as PreparationEstimateValue} from './preparation-estimate';

type Reader={publicStorePreparationEstimate:(storeId:number)=>Promise<PreparationEstimateValue|null>};

export function StorePreparationEstimate({client,storeId}:{client:Reader;storeId:number}){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<PreparationEstimateRead>();
 const current=currentPreparationEstimate(read,client,storeId,attempt);
 useEffect(()=>{
  let active=true;
  void client.publicStorePreparationEstimate(storeId).then(value=>{
   if(active)setRead({client,storeId,attempt,kind:'ready',value});
  },()=>{
   if(active)setRead({client,storeId,attempt,kind:'failed'});
  });
  return ()=>{active=false};
 },[client,storeId,attempt]);
 if(!current)return null;
 if(current.kind==='failed')return <Stack gap="xs">
  <Body role="status" color="muted">تعذّر تحميل تقدير وقت التجهيز.</Body>
  <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التقدير</Button>
 </Stack>;
 return current.value?.minutes!=null?<Body color="muted">{preparationEstimateLabel(current.value.minutes)}</Body>:null;
}
