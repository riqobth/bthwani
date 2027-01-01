import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {Text,View} from 'react-native';
import {Body,Button,Stack} from '../../components/primitives';
import {useDesignTheme} from '../../theme/provider';
import {currentPreparationEstimate,preparationEstimateLabel,type PreparationEstimateRead,type StorePreparationEstimate as PreparationEstimateValue} from './preparation-estimate';

type Reader={publicStorePreparationEstimate:(storeId:number)=>Promise<PreparationEstimateValue|null>};

export function StorePreparationEstimate({client,storeId,hero=false}:{client:Reader;storeId:number;hero?:boolean}){
 const theme=useDesignTheme();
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
 if(hero){
  const text=current?.kind==='ready'&&current.value?.minutes!=null
   ?`الطلب يستغرق ${current.value.minutes} دقيقة`
   :current?.kind==='failed'
    ?'تعذّر تحميل وقت التجهيز'
    :'متاح للطلب الآن';
  return <View style={{flexDirection:'row',alignItems:'center',gap:8}}>
   <Feather name="clock" size={20} color={theme.text} accessible={false}/>
   <Text numberOfLines={1} style={{color:theme.text,fontSize:15,fontWeight:'700'}}>{text}</Text>
  </View>;
 }
 if(!current)return null;
 if(current.kind==='failed')return <Stack gap="xs">
  <Body role="status" color="muted">تعذّر تحميل تقدير وقت التجهيز.</Body>
  <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التقدير</Button>
 </Stack>;
 return current.value?.minutes!=null?<Body color="muted">{preparationEstimateLabel(current.value.minutes)}</Body>:null;
}
