import {Field,Stack} from '@bthwani/ui/components';
import type {ProductContent} from '@bthwani/api-client';

export function ProductContentFields({value,onChange,disabled=false}:{value:ProductContent;onChange:(v:ProductContent)=>void;disabled?:boolean}){
 return <Stack gap="sm">
  <Field label="اسم المنتج بالإنجليزية (اختياري)" value={value.nameEn} maxLength={120} disabled={disabled}
   onChangeText={nameEn=>onChange({...value,nameEn})}/>
  <Field label="وصف المنتج بالعربية (اختياري)" value={value.descriptionAr} multiline numberOfLines={3} maxLength={2000}
   disabled={disabled} onChangeText={descriptionAr=>onChange({...value,descriptionAr})}/>
  <Field label="وصف المنتج بالإنجليزية (اختياري)" value={value.descriptionEn} multiline numberOfLines={3} maxLength={2000}
   disabled={disabled} onChangeText={descriptionEn=>onChange({...value,descriptionEn})}/>
 </Stack>;
}
