import {useState} from 'react';
import {Banner,Body,Button,Stack} from '@bthwani/ui-expo/components';
import type {BranchPickupPreview as Preview,Session,StoreBranchInput,productClient} from '@bthwani/api-client';

export function BranchPickupPreview({client,session,storeId,branchId,draft,disabled}:{
 client:ReturnType<typeof productClient>;session:Session;storeId:number;branchId:string;draft:StoreBranchInput;disabled:boolean;
}){
 const [pending,setPending]=useState(false);
 const [result,setResult]=useState<{key:string;value:Preview}|{key:string;failed:true}>();
 const key=JSON.stringify([storeId,branchId,draft]);
 const current=result?.key===key?result:undefined;
 async function preview(){
  if(disabled||pending)return;
  setPending(true);
  try{
   const value=await client.previewBranchPickup(session,storeId,{branchId,serviceAreaId:draft.serviceAreaId,
    enabled:draft.enabled,pickupPublic:!!draft.pickupPublic});
   setResult({key,value});
  }catch{setResult({key,failed:true})}
  finally{setPending(false)}
 }
 return <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm" testID="branch-pickup-preview">
  <Body color="muted">عاين ظهور عنوان الفرع للاستلام بعد الحفظ. لا تضمن المعاينة توفر المخزون أو قبول الطلب.</Body>
  <Button variant="secondary" disabled={disabled||pending} onPress={()=>void preview()}>{pending?'جارٍ إعداد المعاينة':'معاينة ظهور الفرع'}</Button>
  {current&&'failed' in current?<Banner tone="warning" role="alert">تعذّرت المعاينة. أعد المحاولة.</Banner>:null}
  {current&&'value' in current?(current.value.revision!==draft.revision?
   <Body role="alert" color="warning">تغيّر الفرع المحفوظ. حدّث قائمة الفروع.</Body>:
   <Stack gap="xs">
    <Body role="status">الظهور المحفوظ {current.value.savedListed?'متاح':'غير متاح'}</Body>
    <Body>الظهور المقترح {current.value.proposedListed?'متاح':'غير متاح'}</Body>
    {!current.value.storePublished?<Body color="warning">المتجر غير منشور.</Body>:null}
    {!current.value.pickupEnabled?<Body color="warning">الاستلام غير مفعّل للمتجر.</Body>:null}
    {!current.value.areaActive?<Body color="warning">منطقة الفرع غير نشطة.</Body>:null}
    {!draft.enabled?<Body color="muted">الفرع غير مفعّل.</Body>:null}
    {!draft.pickupPublic?<Body color="muted">عنوان الفرع خاص.</Body>:null}
   </Stack>):null}
 </Stack>;
}
