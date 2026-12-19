import {useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {useWindowDimensions} from 'react-native';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {Button,EmptyState,SectionTitle,Field,Body,Stack,Title} from '@bthwani/ui-expo/components';
import {parseIntegerInput,type StoreCaptain} from '@bthwani/api-client';

type Props={
 captains:StoreCaptain[];
 busy:boolean;
 onSetCaptain:(personId:number,active:boolean)=>Promise<boolean>;
};

export function CaptainsPanel({captains,busy,onSetCaptain}:Props){
 const [personInput,setPersonInput]=useState('');
 const [inputError,setInputError]=useState('');
 const [query,setQuery]=useState('');
 const [confirmation,setConfirmation]=useState<number|null>(null);
 const {width}=useWindowDimensions();
 const theme=useDesignTheme();
 const normalize=(value:string)=>value.replace(/[٠-٩۰-۹]/g,d=>String('٠١٢٣٤٥٦٧٨٩'.includes(d)?d.charCodeAt(0)-0x660:d.charCodeAt(0)-0x6f0)).trim();
 const filtered=captains.filter(c=>String(c.personId).includes(normalize(query)));
 const activeCount=captains.filter(c=>c.active&&c.captainActive).length;
 async function handleAdd(){
  const parsed=parseIntegerInput(personInput,1,Number.MAX_SAFE_INTEGER);
  if(parsed===null){setInputError('أدخل رقم كابتن صحيحًا.');return}
  if(captains.some(c=>c.personId===parsed)){
   setInputError('هذا الكابتن مرتبط بالمتجر بالفعل. استخدم بطاقة الكابتن لإدارة حالته.');return;
  }
  setInputError('');
  if(await onSetCaptain(parsed,true))setPersonInput('');
 }
 async function change(captain:StoreCaptain){
  if(await onSetCaptain(captain.personId,!captain.active))setConfirmation(null);
 }
 return <Stack gap="lg">
  <Stack gap="xs">
   <Title>كباتن المتجر</Title>
   <Body color="muted">إدارة ارتباط الكباتن بهذا المتجر وحالة تفعيلهم عليه.</Body>
  </Stack>
  <Stack flexDirection="row" gap="md">
   {[['المرتبطون',captains.length],['نشطون',activeCount],['غير نشطين',captains.length-activeCount]].map(([label,count])=>
    <Stack key={label} flex={1} background="surface" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
     <Body color="muted">{label}</Body><SectionTitle>{count}</SectionTitle>
    </Stack>)}
  </Stack>
  <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="md">
   <Stack gap="xs">
    <SectionTitle>ربط كابتن بالمتجر</SectionTitle>
    <Body color="muted">أدخل رقم شخص كابتن مسجل ومفعّل لدى الإدارة.</Body>
   </Stack>
   <Stack flexDirection={width>=850?'row':'column'} alignItems={width>=850?'center':'stretch'} gap="sm">
    <Field flex={1} aria-label="رقم الكابتن" placeholder="رقم الكابتن"
     keyboardType="number-pad" value={personInput} disabled={busy} onChangeText={value=>{setPersonInput(value);setInputError('')}}/>
    <Button variant="primary" disabled={busy||!personInput.trim()} onPress={()=>void handleAdd()}>إضافة كابتن للمتجر</Button>
   </Stack>
   {inputError?<Body role="alert" color="danger">{inputError}</Body>:null}
  </Stack>
  <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="md">
   <Stack gap="xs">
    <SectionTitle>الكباتن المرتبطون</SectionTitle>
    <Body color="muted">تفعيل المتجر مستقل عن حالة حساب الكابتن لدى الإدارة.</Body>
   </Stack>
   {captains.length>0?<Field aria-label="البحث برقم الكابتن" placeholder="ابحث برقم الكابتن" value={query} onChangeText={setQuery}/>:null}
   {!captains.length?<EmptyState icon={<Feather name="users" size={24} color={theme.accent}/>} role="status" title="لا يوجد كباتن مرتبطون بهذا المتجر بعد."/>:
    !filtered.length?<EmptyState icon={<Feather name="search" size={24} color={theme.accent}/>} role="status" title="لا توجد نتائج مطابقة."
     action={<Button compact variant="ghost" onPress={()=>setQuery('')}>مسح البحث</Button>}/>:null}
   {filtered.map(captain=><Stack key={captain.personId} gap="md" padding="md" borderWidth={1} borderColor="border" radius="control">
    <Stack flexDirection="row" alignItems="center" gap="sm">
     <Feather name="user" size={22} color={theme.accent}/>
     <Stack flex={1} gap="xs">
      <Body emphasis="strong">{`كابتن رقم ${captain.personId} — ${captain.active?'نشط على المتجر':'موقوف على المتجر'}`}</Body>
      <Body color={captain.active&&captain.captainActive?'success':'muted'}>{captain.captainActive?'حساب الكابتن مفعّل':'حساب الكابتن موقوف من الإدارة'}</Body>
     </Stack>
    </Stack>
    {confirmation===captain.personId?<Stack gap="sm" background="control" padding="md" radius="control">
     <Body>{captain.active?'تأكيد إيقاف ارتباط الكابتن بهذا المتجر؟':'تأكيد تفعيل ارتباط الكابتن بهذا المتجر؟'}</Body>
     <Stack flexDirection="row" flexWrap="wrap" gap="sm">
      <Button variant={captain.active?'danger':'primary'} disabled={busy} onPress={()=>void change(captain)}>تأكيد</Button>
      <Button variant="ghost" disabled={busy} onPress={()=>setConfirmation(null)}>إلغاء</Button>
     </Stack>
    </Stack>:<Button compact variant={captain.active?'ghost':'secondary'} disabled={busy||(!captain.active&&!captain.captainActive)}
     onPress={()=>setConfirmation(captain.personId)}>{captain.active?'إيقاف الكابتن':'تفعيل الكابتن'}</Button>}
   </Stack>)}
  </Stack>
 </Stack>;
}
