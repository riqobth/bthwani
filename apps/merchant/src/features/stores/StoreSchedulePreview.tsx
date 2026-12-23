import {useState} from 'react';
import {Banner,Body,Button,Field,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {Session,StoreSchedulePreview as Preview,WeeklyHours,productClient} from '@bthwani/api-client';

function currentAdenMinute(){
 const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{
  timeZone:'Asia/Aden',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23',
 }).formatToParts(new Date()).map(part=>[part.type,part.value]));
 return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}`;
}

function previewInstant(local:string):string|undefined{
 if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(local))return;
 const millis=Date.parse(local+':00+03:00');
 if(!Number.isFinite(millis)||new Date(millis+10800000).toISOString().slice(0,16)!==local)return;
 return new Date(millis).toISOString().replace('.000Z','Z');
}

export function StoreSchedulePreview({client,session,storeId,revision,scheduleEnabled,weeklyHours,closedDates,valid}:{
 client:ReturnType<typeof productClient>;session:Session;storeId:number;revision:string;
 scheduleEnabled:boolean;weeklyHours:WeeklyHours;closedDates:string[];valid:boolean;
}){
 const [local,setLocal]=useState(currentAdenMinute);
 const [pending,setPending]=useState(false);
 const [result,setResult]=useState<{key:string;value:Preview}|{key:string;failed:true}>();
 const instant=previewInstant(local);
 const key=JSON.stringify([storeId,revision,scheduleEnabled,weeklyHours,closedDates,instant]);
 const current=result?.key===key?result:undefined;
 async function preview(){
  if(!instant||!valid||pending)return;
  setPending(true);
  try{
   const value=await client.previewStoreSchedule(session,storeId,{scheduleEnabled,weeklyHours,closedDates,instant});
   setResult({key,value});
  }catch{setResult({key,failed:true})}
  finally{setPending(false)}
 }
 return <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm" testID="store-schedule-preview">
  <SectionTitle>معاينة ساعات العمل</SectionTitle>
  <Body color="muted">قارن الجدول المحفوظ والتعديلات الحالية في وقت محدد بتوقيت عدن. المعاينة لا تحفظ أي تغيير ولا تتحقق من بقية شروط الطلب.</Body>
  <Field aria-label="وقت المعاينة بتوقيت عدن YYYY-MM-DDTHH:MM" value={local} maxLength={16}
   onChangeText={setLocal} placeholder="YYYY-MM-DDTHH:MM"/>
  {!instant?<Body role="alert" color="warning">أدخل تاريخًا ووقتًا صحيحين بتوقيت عدن.</Body>:null}
  <Row><Button variant="secondary" disabled={!instant||!valid||pending} onPress={()=>void preview()}>
   {pending?'جارٍ إعداد المعاينة':'معاينة الجدول'}
  </Button></Row>
  {current&&'failed' in current?<Banner tone="warning" role="alert">تعذّرت المعاينة. أعد المحاولة.</Banner>:null}
  {current&&'value' in current?(current.value.revision!==revision?
   <Body role="alert" color="warning">تغيّر الجدول المحفوظ. حدّث بيانات المتجر قبل الاعتماد على المعاينة.</Body>:
   <Stack gap="xs">
    <Body role="status">الجدول المحفوظ {current.value.savedOpen?'مفتوح':'مغلق'} في هذا الوقت.</Body>
    <Body>الجدول المقترح {current.value.proposedOpen?'مفتوح':'مغلق'} في هذا الوقت.</Body>
   </Stack>):null}
 </Stack>;
}
