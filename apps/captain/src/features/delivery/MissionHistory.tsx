import {useEffect,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import type {CaptainMissionHistoryPage,productClient,Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,SectionTitle,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {searchMissionHistoryPage} from './mission-history-search';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

export function MissionHistory({client,session,initialPage}:{client:ReturnType<typeof productClient>;session:Session;initialPage:CaptainMissionHistoryPage}){
 const formatDate=useProductDateTime();
 const theme=useDesignTheme();
 const [query,setQuery]=useState('');
 const [cursors,setCursors]=useState<number[]>([]);
 const [revision,setRevision]=useState(0);
 const before=cursors.at(-1);
 const [read,setRead]=useState<{client:typeof client;session:Session;before?:number;revision:number;page:CaptainMissionHistoryPage|null}>();
 const current=read?.client===client&&read.session===session&&read.before===before&&read.revision===revision?read:undefined;
 useEffect(()=>{
  if(before===undefined&&revision===0)return;
  let live=true;
  const publish=(page:CaptainMissionHistoryPage|null)=>{if(live)setRead({client,session,before,revision,page})};
  void client.captainMissionHistory(session,before).then(publish,()=>publish(null));
  return ()=>{live=false};
 },[client,session,before,revision]);
 const initial=before===undefined&&revision===0;
 const loading=!initial&&!current;
 const page=initial?initialPage:current?.page;
 const visible=page?searchMissionHistoryPage(page.items,query):[];
 const next=page?.more?page.items.at(-1)?.orderId:undefined;
 return <Stack gap="md" testID="captain-mission-history">
  <SectionTitle>المهام المكتملة</SectionTitle>
  {loading?<Stack gap="sm">
   <Body role="status" color="muted">جارٍ تحميل المهام…</Body>
   <SkeletonCard lines={2}/>
  </Stack>:page===null?
   <Banner tone="warning">تعذّر تحميل سجل المهام.</Banner>:page?.items.length===0?
   <Stack background="surface" radius="card" padding="xl" gap="md">
    <Stack background="tint" radius="medium" padding="md" alignSelf="flex-start">
     <Feather name="check-circle" size={30} color={theme.accent}/>
    </Stack>
    <Body emphasis="strong" role="status">لا توجد مهام مكتملة في هذه الصفحة.</Body>
    <Body color="muted">ستظهر مهام التوصيل هنا بعد تأكيد العميل استلام الطلب.</Body>
   </Stack>:null}
  {page?.items.length?<Stack gap="xs">
   <Field label="البحث برقم الطلب أو المتجر في هذه الصفحة" value={query} disabled={loading} onChangeText={setQuery} keyboardType="numeric"/>
   {query?<Button compact variant="ghost" disabled={loading} onPress={()=>setQuery('')}>مسح بحث المهام</Button>:null}
   {query&&!visible.length?<Body role="status">لا توجد مهام مطابقة في هذه الصفحة.</Body>:null}
  </Stack>:null}
  {visible.map(item=><Stack key={item.orderId} background="surface" radius="card" padding="lg" gap="xs">
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Feather name="check-circle" size={22} color={theme.accent}/>
    <Body emphasis="strong">طلب رقم {item.orderId} · متجر رقم {item.storeId}</Body>
   </Stack>
   <Body color="muted">اكتمل في {formatDate(item.completedAt)}</Body>
  </Stack>)}
  <Stack flexDirection="row" flexWrap="wrap" gap="sm">
   {cursors.length?<Button variant="secondary" disabled={loading} onPress={()=>{setQuery('');setCursors(v=>v.slice(0,-1))}}>الصفحة الأحدث</Button>:null}
   {next!==undefined?<Button variant="secondary" disabled={loading} onPress={()=>{setQuery('');setCursors(v=>v.at(-1)===next?v:[...v,next])}}>مهام أقدم</Button>:null}
   <Button variant="ghost" disabled={loading} onPress={()=>{setQuery('');setRevision(v=>v+1)}}>تحديث سجل المهام</Button>
  </Stack>
 </Stack>;
}
