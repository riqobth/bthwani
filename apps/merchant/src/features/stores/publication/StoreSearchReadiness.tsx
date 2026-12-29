import {useEffect,useState} from 'react';
import type {productClient} from '@bthwani/api-client';
import {Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';
import type {StoreSettingsSection} from '../../dashboard/StoreSettingsNavigation';

type Client=ReturnType<typeof productClient>;
type Result={title:string;description:string;about:boolean;english:boolean;logo:boolean;cover:boolean;indexable:boolean};

export function StoreSearchReadiness({client,storeId,onRepair}:{client:Client;storeId:number;onRepair:(section:StoreSettingsSection)=>void}) {
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{client:Client;storeId:number;attempt:number;result:Result|null}>();
 const current=read?.client===client&&read.storeId===storeId&&read.attempt===attempt?read:undefined;
 useEffect(()=>{
  let live=true;
  void Promise.all([client.publicStore(storeId),client.publicStorePages(storeId),client.publicStoreMedia([storeId])])
   .then(([store,pages,media])=>{
    const metadata=store.searchMetadata;
    if(!metadata)throw new Error('Missing public metadata');
    const about=pages.find(page=>page.kind==='about');
    const images=media.find(row=>row.storeId===storeId);
    if(live)setRead({client,storeId,attempt,result:{title:metadata.title,description:metadata.description,
     about:!!about,english:!!about?.english,logo:!!images?.logo,cover:!!images?.cover,indexable:metadata.robots==='index,follow'}});
   }).catch(()=>{if(live)setRead({client,storeId,attempt,result:null})});
  return ()=>{live=false};
 },[client,storeId,attempt]);
 const result=current?.result;
 return <Card testID="store-search-readiness" gap="md">
  <SectionTitle>جاهزية الظهور في البحث</SectionTitle>
  <Body color="muted">تعرض هذه القائمة بيانات الصفحة المنشورة. لا تضمن ترتيبًا في نتائج البحث.</Body>
  {!current?<Body role="status">جارٍ التحقق من الصفحة المنشورة…</Body>:!result?<>
   <Body role="alert" color="warning">تعذر التحقق من جاهزية الصفحة.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>
  </>:<>
   <Stack gap="xs">
    <Body emphasis="strong">العنوان · متاح</Body><Body>{result.title}</Body>
    <Body color="muted">يُشتق من اسم المتجر المعتمد.</Body>
   </Stack>
   <Stack gap="xs">
    <Body emphasis="strong">الوصف · {result.about?'وصف المتجر منشور':'وصف افتراضي'}</Body>
    <Body>{result.description}</Body>
    <Button compact variant="ghost" onPress={()=>onRepair('pages')}>تحرير صفحة نبذة عن المتجر</Button>
   </Stack>
   <Stack gap="xs">
    <Body emphasis="strong">اللغات · {result.english?'العربية والإنجليزية في النبذة':'العربية متاحة أو مطلوبة'}</Body>
    <Button compact variant="ghost" onPress={()=>onRepair('pages')}>مراجعة لغات النبذة</Button>
   </Stack>
   <Stack gap="xs">
    <Body emphasis="strong">الصور · {result.logo&&result.cover?'الشعار والغلاف منشوران':'صور اختيارية غير مكتملة'}</Body>
    <Body color="muted">{result.logo?'الشعار منشور':'الشعار غير منشور'} · {result.cover?'الغلاف منشور':'الغلاف غير منشور'}</Body>
    <Button compact variant="ghost" onPress={()=>onRepair('appearance')}>إدارة الصور</Button>
   </Stack>
   <Stack gap="xs">
    <Body emphasis="strong">الفهرسة الخارجية · {result.indexable?'مسموحة':'غير مسموحة'}</Body>
    <Button compact variant="ghost" onPress={()=>onRepair('details')}>إدارة إذن الفهرسة</Button>
   </Stack>
  </>}
 </Card>;
}
