import {useState} from 'react';
import {Banner,Body,Button,Field,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {ActiveServiceArea,Session,StoreAreaPreview as Preview,productClient} from '@bthwani/api-client';

export function StoreAreaPreview({client,session,storeId,revision,areas,selected}:{
 client:ReturnType<typeof productClient>;session:Session;storeId:number;revision:string;
 areas:ActiveServiceArea[];selected:number[];
}){
 const [search,setSearch]=useState('');
 const [area,setArea]=useState<number>();
 const [pending,setPending]=useState(false);
 const [result,setResult]=useState<{key:string;value:Preview}|{key:string;failed:true}>();
 const matches=areas.filter(a=>(a.cityName+' '+a.serviceAreaName).includes(search.trim())).slice(0,20);
 const chosen=areas.find(a=>a.serviceAreaId===area);
 const key=JSON.stringify([storeId,revision,area,selected]);
 const current=result?.key===key?result:undefined;
 async function preview(){
  if(!chosen||pending)return;
  setPending(true);
  try{
   const value=await client.previewStoreArea(session,storeId,{serviceAreaId:chosen.serviceAreaId,serviceAreaIds:selected});
   setResult({key,value});
  }catch{setResult({key,failed:true})}
  finally{setPending(false)}
 }
 return <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm" testID="store-area-preview">
  <SectionTitle>معاينة تغطية منطقة</SectionTitle>
  <Body color="muted">اختر منطقة لمقارنة التغطية المحفوظة والمقترحة. التغطية وحدها لا تضمن قبول التوصيل.</Body>
  <Field aria-label="البحث عن منطقة للمعاينة" value={search} onChangeText={setSearch} placeholder="ابحث بالمدينة أو المنطقة"/>
  <Row gap="sm" flexWrap="wrap">{matches.map(a=><Button key={a.serviceAreaId} compact selected={area===a.serviceAreaId}
   onPress={()=>setArea(a.serviceAreaId)}>{a.cityName} — {a.serviceAreaName}</Button>)}</Row>
  {!matches.length?<Body color="muted">لا توجد مناطق مطابقة.</Body>:null}
  {chosen?<Body>المنطقة المختارة {chosen.cityName} — {chosen.serviceAreaName}</Body>:null}
  <Button variant="secondary" disabled={!chosen||pending} onPress={()=>void preview()}>{pending?'جارٍ إعداد المعاينة':'معاينة التغطية'}</Button>
  {current&&'failed' in current?<Banner tone="warning" role="alert">تعذّرت المعاينة. أعد المحاولة.</Banner>:null}
  {current&&'value' in current?(current.value.revision!==revision?
   <Body role="alert" color="warning">تغيّرت بيانات المتجر. حدّثها قبل الاعتماد على المعاينة.</Body>:
   <Stack gap="xs">
    <Body role="status">التغطية المحفوظة {current.value.savedCovered?'متاحة':'غير متاحة'}</Body>
    <Body>التغطية المقترحة {current.value.proposedCovered?'متاحة':'غير متاحة'}</Body>
    {!current.value.areaActive?<Body color="warning">المنطقة لم تعد نشطة.</Body>:null}
    {!current.value.proposalValid?<Body color="warning">تتضمن التعديلات مناطق لم تعد نشطة. حدّث القائمة قبل الحفظ.</Body>:null}
   </Stack>):null}
 </Stack>;
}
