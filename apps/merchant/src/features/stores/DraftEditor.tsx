import { Badge, Banner, Button, Card, SectionTitle, Field, Body, Row, Stack } from '@bthwani/ui-expo/components';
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
 return <Card gap="lg">
  <Stack gap="xs">
   <Row gap="xs" alignItems="center" justifyContent="space-between" flexWrap="wrap">
    <SectionTitle>بيانات المتجر</SectionTitle>
    <Badge tone={published?'success':submitted?'warning':'neutral'}>{published?'منشور':submitted?'بانتظار المراجعة':'مسودة'}</Badge>
   </Row>
   <Banner tone={published?'success':submitted?'warning':'info'}>
    {published?'منشور · بيانات المتجر للعرض فقط':submitted?'بانتظار المراجعة · اسحب الطلب لتعديل البيانات.':'مسودة · أكمل الحقول الأربعة قبل الإرسال للمراجعة.'}
   </Banner>
  </Stack>
  {!locked?<AddressLocation disabled={busy} onApply={address=>change({...profile,address})}/>:null}
  <Stack flexDirection={width>=850?'row':'column'} flexWrap="wrap" gap="md">
   {fields.map(([key,label,limit])=><Stack key={key} gap="xs" {...(width>=850?{width:'48%'}:{})}>
    <Body emphasis="strong">{label}</Body>
    {locked?<Stack background="control" radius="control" padding="md">
     <Body color={profile[key]?'text':'muted'}>{profile[key]||'غير محدد'}</Body>
    </Stack>:<Field aria-label={label} value={profile[key]} maxLength={limit}
     disabled={busy} onChangeText={value=>change({...profile,[key]:value})}/>}
   </Stack>)}
  </Stack>
  {published?null:submitted?
   <Button disabled={busy} onPress={()=>save({...profile,stage:'draft'})}>سحب طلب المراجعة</Button>:
   <Stack flexDirection="row" flexWrap="wrap" gap="sm">
    <Button disabled={busy||!profile.name.trim()} onPress={()=>save(profile)}>حفظ التعديلات</Button>
    <Button variant="primary" disabled={busy||!complete} onPress={()=>save({...profile,stage:'submitted'})}>إرسال للمراجعة</Button>
   </Stack>}
 </Card>;
}
