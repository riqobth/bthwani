import { Button, SectionTitle, Field, Body, Stack } from '@bthwani/ui-expo/components';
import { AddressLocation } from '@bthwani/ui-expo/address-location';
import {useWindowDimensions} from 'react-native';
import type { DraftProfile } from '@bthwani/api-client';

const fields = [
 ['name','اسم المتجر',100],
 ['activity','النشاط التجاري',80],
 ['city','المدينة',80],
 ['address','العنوان',240]
] as const;

type Props = {
 profile: DraftProfile;
 busy: boolean;
 change: (profile: DraftProfile)=>void;
 save: (profile: DraftProfile)=>void;
};

export function DraftEditor({profile,busy,change,save}:Props){
 const {width}=useWindowDimensions();
 const submitted=profile.stage==='submitted';
 const published=profile.stage==='published';
 const locked=submitted||published;
 const complete=fields.every(([key])=>profile[key].trim());
 return <Stack gap="lg" padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border">
  <Stack gap="xs">
   <SectionTitle align="right">بيانات المتجر</SectionTitle>
   <Body align="right" color={published?'success':submitted?'warning':'muted'}>
    {published?'منشور · بيانات المتجر للعرض فقط':submitted?'بانتظار المراجعة · اسحب الطلب لتعديل البيانات.':'مسودة · أكمل الحقول الأربعة قبل الإرسال للمراجعة.'}
   </Body>
  </Stack>
  {!locked?<AddressLocation disabled={busy} onApply={address=>change({...profile,address})}/>:null}
  <Stack flexDirection={width>=850?'row':'column'} flexWrap="wrap" gap="md">
   {fields.map(([key,label,limit])=><Stack key={key} gap="xs" {...(width>=850?{width:'48%'}:{})}>
    <Body align="right" emphasis="strong">{label}</Body>
    {locked?<Stack background="control" radius="control" padding="md">
     <Body align="right" color={profile[key]?'text':'muted'}>{profile[key]||'غير محدد'}</Body>
    </Stack>:<Field align="right" aria-label={label} value={profile[key]} maxLength={limit}
     disabled={busy} onChangeText={value=>change({...profile,[key]:value})}/>}
   </Stack>)}
  </Stack>
  {published?null:submitted?
   <Button disabled={busy} onPress={()=>save({...profile,stage:'draft'})}>سحب طلب المراجعة</Button>:
   <Stack flexDirection="row" flexWrap="wrap" gap="sm">
    <Button disabled={busy||!profile.name.trim()} onPress={()=>save(profile)}>حفظ التعديلات</Button>
    <Button variant="primary" disabled={busy||!complete} onPress={()=>save({...profile,stage:'submitted'})}>إرسال للمراجعة</Button>
   </Stack>}
 </Stack>;
}
