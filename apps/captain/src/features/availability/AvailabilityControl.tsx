import {useState} from 'react';
import {View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {radii} from '@bthwani/design-system';
import {Button,Body,Card,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import type {Commit} from '@bthwani/ui/delivery-board';
export function AvailabilityControl({minutes,revision,busy,commit}:{minutes:number;revision:string;busy:boolean;commit:Commit}){
 const [choosing,setChoosing]=useState(false);
 const t=useDesignTheme();
 function update(duration:number){
  setChoosing(false);
  commit(async(api,s)=>{
   await api.setAvailability(s,{revision,minutes:duration});
   return duration?'تم تحديث فترة التوفر.':'تم إيقاف العروض الجديدة.';
  },'تغيّر التوفر. راجع الحالة المحدّثة ثم أعد المحاولة.');
 }
 return <Card padding="md" gap="sm">
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Row alignItems="center" gap="sm" flex={1}>
    <View style={{width:40,height:40,borderRadius:radii.pill,backgroundColor:minutes?t.successSurface:t.control,alignItems:'center',justifyContent:'center'}}>
     <Feather name={minutes?'radio':'pause'} size={18} color={minutes?t.success:t.muted} accessible={false}/>
    </View>
    <Stack gap="xs" flex={1}>
     <Body emphasis="strong" color={minutes?'success':'text'}>{minutes?'متاح لاستقبال العروض':'التوفر متوقف'}</Body>
     <Body size="caption" color="muted">{minutes?`المتبقي ${minutes} دقيقة`:'فعّل التوفر لاستقبال العروض.'}</Body>
    </Stack>
   </Row>
   <Button compact variant={minutes?'secondary':'primary'} expanded={!minutes?choosing:undefined} disabled={busy} onPress={()=>minutes?update(0):setChoosing(!choosing)}>{minutes?'إيقاف':'تفعيل'}</Button>
  </Row>
  {choosing&&!minutes?<Row gap="xs" alignItems="center" flexWrap="wrap" borderTopWidth={1} borderColor="border" padding="xs">
   <Button compact variant="primary" flex={1} disabled={busy} onPress={()=>update(15)}>15 دقيقة</Button>
   <Button compact variant="secondary" flex={1} disabled={busy} onPress={()=>update(60)}>ساعة</Button>
   <Button compact variant="ghost" onPress={()=>setChoosing(false)}>إلغاء</Button>
  </Row>:null}
 </Card>;
}
