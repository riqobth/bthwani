import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import type {Session} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '../../components/primitives';
import {useDesignTheme} from '../../theme/provider';
import {currentOrderPreparationEstimate,preparationEstimateLabel,type OrderPreparationEstimate as PreparationEstimateValue,type OrderPreparationEstimateRead} from './preparation-estimate';

type Reader={orderStorePreparationEstimate:(session:Session,orderId:number)=>Promise<PreparationEstimateValue|null>};

export function OrderPreparationEstimate({client,session,orderId,deferred=false}:{client:Reader;session:Session;orderId:number;deferred?:boolean}){
 const theme=useDesignTheme();
 const [enabled,setEnabled]=useState(!deferred);
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<OrderPreparationEstimateRead>();
 const current=currentOrderPreparationEstimate(read,client,session,orderId,attempt);
 useEffect(()=>{
  if(!enabled)return;
  let active=true;
  void client.orderStorePreparationEstimate(session,orderId).then(value=>{
   if(active)setRead({client,session,orderId,attempt,kind:'ready',value});
  },()=>{
   if(active)setRead({client,session,orderId,attempt,kind:'failed'});
  });
  return ()=>{active=false};
 },[client,session,orderId,attempt,enabled]);
 if(!enabled)return <Button compact variant="ghost" onPress={()=>setEnabled(true)}>عرض تقدير التجهيز المسجل</Button>;
 if(!current)return null;
 if(current.kind==='failed')return <Stack gap="xs">
  <Body size="caption" role="status" color="muted">تعذّر تحميل تقدير وقت التجهيز المسجّل.</Body>
  <Stack alignItems="flex-start"><Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التقدير</Button></Stack>
 </Stack>;
 return current.value?.minutes!=null?<Row alignItems="center" gap="xs" background="tint" radius="control" padding="sm">
  <Feather name="clock" size={16} color={theme.accent} accessible={false}/>
  <Body color="accent" emphasis="strong">{preparationEstimateLabel(current.value.minutes)}</Body>
 </Row>:
  deferred?<Body color="muted">لا يوجد تقدير تجهيز مسجل لهذا الطلب.</Body>:null;
}
