import {Button,ItemTitle,Body,Stack} from '@bthwani/ui-expo/components';
import type {Commit} from '@bthwani/ui-expo/delivery-board';
export function AvailabilityControl({minutes,revision,busy,commit}:{minutes:number;revision:string;busy:boolean;commit:Commit}){
 function update(duration:number){
  commit(async(api,s)=>{
   await api.setAvailability(s,{revision,minutes:duration});
   return duration?'تم تحديث فترة التوفر.':'تم إيقاف العروض الجديدة.';
  },'تغيّر التوفر. راجع الحالة المحدّثة ثم أعد المحاولة.');
 }
 return (
  <Stack padding="lg" radius="card" background="tint" gap="sm">
   <ItemTitle align="right">{minutes?'متاح للعروض • المتبقي '+minutes+' دقيقة':'استقبال العروض متوقف'}</ItemTitle>
   <Body align="right">تستمر المهام المقبولة بعد إيقاف العروض أو انتهاء المدة.</Body>
   {minutes?<Button disabled={busy} onPress={()=>update(0)}>إيقاف العروض</Button>:<>
    <Button disabled={busy} variant="primary" onPress={()=>update(15)}>استقبال العروض لمدة 15 دقيقة</Button>
    <Button disabled={busy} onPress={()=>update(60)}>استقبال العروض لمدة ساعة</Button>
   </>}
  </Stack>
 );
}
