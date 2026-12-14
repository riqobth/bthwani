import { Button, H3, Input, Paragraph, YStack } from 'tamagui';
import type { DraftProfile } from '../../../../../packages/api-client/src/index';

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
 return <YStack gap="3">
  <H3 text="right">{published?'المتجر منشور':submitted?'بانتظار المراجعة':'تعديل المسودة'}</H3>
  <Paragraph text="right">{published?'المتجر منشور ومتاح للعملاء.':submitted?'المتجر غير منشور. اسحب الطلب لتعديل بياناته.':'يمكنك حفظ بيانات جزئية. أكمل الحقول الأربعة قبل إرسال المسودة للمراجعة.'}</Paragraph>
  {fields.map(([key,label,limit])=><YStack key={key} gap="1">
   <Paragraph text="right">{label}</Paragraph>
   <Input text="right" aria-label={label} value={profile[key]} maxLength={limit}
    disabled={busy||locked} onChangeText={value=>change({...profile,[key]:value})}/>
  </YStack>)}
  {published?null:submitted?
   <Button disabled={busy} onPress={()=>save({...profile,stage:'draft'})}>سحب طلب المراجعة</Button>:
   <>
    <Button disabled={busy||!profile.name.trim()} onPress={()=>save(profile)}>حفظ التعديلات</Button>
    <Button theme="accent" disabled={busy||!complete} onPress={()=>save({...profile,stage:'submitted'})}>إرسال للمراجعة</Button>
   </>}
 </YStack>;
}
