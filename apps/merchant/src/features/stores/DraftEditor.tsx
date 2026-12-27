import { Badge, Banner, Button, Card, SectionTitle, Field, Body, Row, Stack } from '@bthwani/ui-expo/components';
import { AddressLocation } from '@bthwani/ui-expo/address-location';
import {useWindowDimensions} from 'react-native';
import {useEffect,useState} from 'react';
import type { DraftProfile,DiscoveryCategory,productClient } from '@bthwani/api-client';

const fields = [
 ['name','اسم المتجر',100],
 ['city','المدينة',80],
 ['address','العنوان',240]
] as const;

type Props = {
 client:ReturnType<typeof productClient>|null;
 profile: DraftProfile;
 busy: boolean;
 change: (profile: DraftProfile)=>void;
 save: (profile: DraftProfile)=>void;
};

export function DraftEditor({client,profile,busy,change,save}:Props){
 const {width}=useWindowDimensions();
 const submitted=profile.stage==='submitted';
 const published=profile.stage==='published';
 const locked=submitted||published;
 const complete=fields.every(([key])=>profile[key].trim())&&profile.categoryId!==null;
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{client:typeof client;attempt:number;items:DiscoveryCategory[]|null}>();
 const categories=read?.client===client&&read.attempt===attempt?read.items:undefined;
 useEffect(()=>{
  if(!client||locked)return;
  let live=true;
  void client.publicDiscoveryCategories().then(items=>{if(live)setRead({client,attempt,items:items.filter(c=>c.destination==='stores')})},
   ()=>{if(live)setRead({client,attempt,items:null})});
  return ()=>{live=false};
 },[client,attempt,locked]);
 return <Card gap="lg">
  <Stack gap="xs">
   <Row gap="xs" alignItems="center" justifyContent="space-between" flexWrap="wrap">
    <SectionTitle>بيانات المتجر</SectionTitle>
    <Badge tone={published?'success':submitted?'warning':'neutral'}>{published?'منشور':submitted?'بانتظار المراجعة':'مسودة'}</Badge>
   </Row>
   <Banner tone={published?'success':submitted?'warning':'info'}>
    {published?'منشور · بيانات المتجر للعرض فقط':submitted?'بانتظار المراجعة · اسحب الطلب لتعديل البيانات.':'مسودة · أكمل بيانات المتجر واختر تصنيفه قبل الإرسال للمراجعة.'}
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
  <Stack gap="xs">
   <Body emphasis="strong">تصنيف المتجر</Body>
   {locked?<Body>{profile.activity||'غير محدد'}</Body>:categories===null?
    <Banner tone="warning">تعذر تحميل التصنيفات.<Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Banner>:
    !categories?<Body role="status">جارٍ تحميل التصنيفات…</Body>:
    categories.map(c=><Button key={c.id} variant="secondary" selected={profile.categoryId===c.id}
     disabled={busy} onPress={()=>change({...profile,categoryId:c.id})}>{c.nameAr}</Button>)}
  </Stack>
  {published?null:submitted?
   <Button disabled={busy} onPress={()=>save({...profile,stage:'draft'})}>سحب طلب المراجعة</Button>:
   <Stack flexDirection="row" flexWrap="wrap" gap="sm">
    <Button disabled={busy||!profile.name.trim()} onPress={()=>save(profile)}>حفظ التعديلات</Button>
    <Button variant="primary" disabled={busy||!complete} onPress={()=>save({...profile,stage:'submitted'})}>إرسال للمراجعة</Button>
   </Stack>}
 </Card>;
}
