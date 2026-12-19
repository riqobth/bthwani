import {useState} from 'react';
import {useWindowDimensions} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {Button,Body,Row,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import type {Commit} from '@bthwani/ui-expo/delivery-board';
export function AvailabilityControl({minutes,revision,busy,commit}:{minutes:number;revision:string;busy:boolean;commit:Commit}){
 const [choosing,setChoosing]=useState(false);
 const t=useDesignTheme();
 const narrow=useWindowDimensions().width<500;
 function update(duration:number){
  setChoosing(false);
  commit(async(api,s)=>{
   await api.setAvailability(s,{revision,minutes:duration});
   return duration?'تم تحديث فترة التوفر.':'تم إيقاف العروض الجديدة.';
  },'تغيّر التوفر. راجع الحالة المحدّثة ثم أعد المحاولة.');
 }
 return <Stack padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border" gap="md">
  <Stack flexDirection={narrow?"column":"row"} alignItems={narrow?"stretch":"center"} gap="md">
   <Feather name={minutes?'radio':'pause-circle'} size={26} color={minutes?t.success:t.muted}/>
   <Stack flex={narrow?undefined:1} gap="xs">
    <Body emphasis="strong" color={minutes?'success':'text'}>{minutes?'متاح لاستقبال العروض':'استقبال العروض متوقف'}</Body>
    <Body color="muted">{minutes?'الوقت المتبقي '+minutes+' دقيقة':'يمكنك تحديد مدة لاستقبال عروض جديدة.'}</Body>
   </Stack>
   <Button compact variant={minutes?'secondary':'primary'} expanded={!minutes?choosing:undefined} disabled={busy} onPress={()=>minutes?update(0):setChoosing(!choosing)}>{minutes?'إيقاف':'تفعيل التوفر'}</Button>
  </Stack>
  {choosing&&!minutes?<Stack borderTopWidth={1} borderColor="border" padding="sm" gap="sm">
   <Body emphasis="strong">مدة استقبال العروض</Body>
   <Row gap="sm" flexWrap="wrap">
    <Button variant="primary" disabled={busy} onPress={()=>update(15)}>15 دقيقة</Button>
    <Button disabled={busy} onPress={()=>update(60)}>ساعة واحدة</Button>
    <Button variant="ghost" onPress={()=>setChoosing(false)}>إلغاء</Button>
   </Row>
  </Stack>:null}
  <Body color="muted">تستمر المهام المقبولة عند إيقاف العروض.</Body>
 </Stack>;
}
