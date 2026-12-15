import { Button, SectionTitle, Field, Body, Stack } from '@bthwani/ui-expo/components';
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
 const submitted=profile.stage==='submitted';
 const published=profile.stage==='published';
 const locked=submitted||published;
 const complete=fields.every(([key])=>profile[key].trim());
 return <Stack gap="md">
  <SectionTitle align="right">{published?'المتجر منشور':submitted?'بانتظار المراجعة':'تعديل المسودة'}</SectionTitle>
  <Body align="right">{published?'المتجر منشور ومتاح للعملاء.':submitted?'المتجر غير منشور. اسحب الطلب لتعديل بياناته.':'يمكنك حفظ بيانات جزئية. أكمل الحقول الأربعة قبل إرسال المسودة للمراجعة.'}</Body>
  {fields.map(([key,label,limit])=><Stack key={key} gap="xs">
   <Body align="right">{label}</Body>
   <Field align="right" aria-label={label} value={profile[key]} maxLength={limit}
    disabled={busy||locked} onChangeText={value=>change({...profile,[key]:value})}/>
  </Stack>)}
  {published?null:submitted?
   <Button disabled={busy} onPress={()=>save({...profile,stage:'draft'})}>سحب طلب المراجعة</Button>:
   <>
    <Button disabled={busy||!profile.name.trim()} onPress={()=>save(profile)}>حفظ التعديلات</Button>
    <Button variant="primary" disabled={busy||!complete} onPress={()=>save({...profile,stage:'submitted'})}>إرسال للمراجعة</Button>
   </>}
 </Stack>;
}
