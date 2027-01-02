import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {Pressable,View} from 'react-native';
import {radii,spacing} from '@bthwani/design-system';
import type {productClient} from '@bthwani/api-client';
import {Badge,Body,Button,Card,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import type {StoreSettingsSection} from '../../dashboard/StoreSettingsNavigation';

type Client=ReturnType<typeof productClient>;
type Result={title:string;description:string;about:boolean;english:boolean;logo:boolean;cover:boolean;indexable:boolean};

export function StoreSearchReadiness({client,storeId,onRepair}:{client:Client;storeId:number;onRepair:(section:StoreSettingsSection)=>void}) {
 const t=useDesignTheme();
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
 const items=result?[
  {key:'title',label:'العنوان',ok:true,badge:'متاح',detail:result.title,sub:'يُشتق من اسم المتجر المعتمد.'},
  {key:'desc',label:'الوصف',ok:result.about,badge:result.about?'منشور':'افتراضي',detail:result.description,action:'تحرير صفحة نبذة عن المتجر',section:'pages' as const},
  {key:'lang',label:'اللغات',ok:result.english,badge:result.english?'عربي وإنجليزي':'عربي فقط',detail:result.english?'العربية والإنجليزية في النبذة':'العربية متاحة أو مطلوبة',action:'مراجعة لغات النبذة',section:'pages' as const},
  {key:'images',label:'الصور',ok:result.logo&&result.cover,badge:result.logo&&result.cover?'مكتملة':'ناقصة',detail:`${result.logo?'الشعار منشور':'الشعار غير منشور'} · ${result.cover?'الغلاف منشور':'الغلاف غير منشور'}`,action:'إدارة الصور',section:'appearance' as const},
  {key:'index',label:'الفهرسة الخارجية',ok:result.indexable,badge:result.indexable?'مسموحة':'متوقفة',detail:result.indexable?'الصفحة قابلة للفهرسة من محركات البحث':'الصفحة غير مسموحة للفهرسة',action:'إدارة إذن الفهرسة',section:'details' as const},
 ]:[];
 return <Card testID="store-search-readiness" gap="sm" padding="md">
  <Stack gap="xxs">
   <Row alignItems="center" justifyContent="space-between" gap="xs">
    <Body emphasis="strong">جاهزية الظهور في البحث</Body>
    {result?<Badge tone={items.every(i=>i.ok)?'success':'accent'}>{`${items.filter(i=>i.ok).length}/${items.length}`}</Badge>:null}
   </Row>
   <Body size="caption" color="muted">تعرض هذه القائمة بيانات الصفحة المنشورة. لا تضمن ترتيبًا في نتائج البحث.</Body>
  </Stack>
  {!current?<Body size="caption" role="status" color="muted">جارٍ التحقق من الصفحة المنشورة…</Body>:!result?<>
   <Body size="caption" role="alert" color="warning">تعذر التحقق من جاهزية الصفحة.</Body>
   <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>
  </>:
   <Stack gap="xs">
    {items.map(item=>item.section?
     <Pressable key={item.key} accessibilityRole="button" accessibilityLabel={item.action}
      onPress={()=>onRepair(item.section)}
      style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:spacing.sm,
       paddingVertical:spacing.sm,paddingHorizontal:spacing.md,borderRadius:radii.medium,
       borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.control:t.canvas})}>
      <Feather name={item.ok?'check-circle':'alert-circle'} size={18} color={item.ok?t.success:t.warning} accessible={false}/>
      <Stack flex={1} gap="xxs">
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <Body size="caption" emphasis="strong">{item.label}</Body>
        <Badge tone={item.ok?'success':'warning'}>{item.badge}</Badge>
       </Row>
       <Body size="caption" color="muted">{item.detail}</Body>
      </Stack>
      <Feather name="chevron-left" size={16} color={t.muted} accessible={false}/>
     </Pressable>:
     <View key={item.key} style={{flexDirection:'row',alignItems:'center',gap:spacing.sm,
      paddingVertical:spacing.sm,paddingHorizontal:spacing.md,borderRadius:radii.medium,
      borderWidth:1,borderColor:t.border,backgroundColor:t.canvas}}>
      <Feather name="check-circle" size={18} color={t.success} accessible={false}/>
      <Stack flex={1} gap="xxs">
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <Body size="caption" emphasis="strong">{item.label}</Body>
        <Badge tone="success">{item.badge}</Badge>
       </Row>
       <Body size="caption">{item.detail}</Body>
       {item.sub?<Body size="caption" color="muted">{item.sub}</Body>:null}
      </Stack>
     </View>)}
   </Stack>}
 </Card>;
}
