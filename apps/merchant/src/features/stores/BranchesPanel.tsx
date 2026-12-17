import { useState } from 'react';
import { Body, Button, Field, Row, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import { validDraftText, type ActiveServiceArea, type StoreBranch, type StoreBranchInput } from '@bthwani/api-client';
import { merchantRequestId, supportsMerchantRequestId } from '../request-id';

export type BranchSave = StoreBranch | 'conflict' | 'rejected' | 'unknown';
type Draft = { id:string; data:StoreBranchInput };
type Props = {
 busy:boolean;
 areas:ActiveServiceArea[]|null;
 onRead:()=>Promise<StoreBranch[]|null>;
 onSave:(branchId:string,input:StoreBranchInput)=>Promise<BranchSave>;
 onReloadAreas:()=>void;
};

const newDraft=():Draft=>({id:merchantRequestId(),data:{name:'',address:'',serviceAreaId:0,enabled:false,pickupPublic:false,revision:'0'}});
const editDraft=(row:StoreBranch):Draft=>({id:row.id,data:{name:row.name,address:row.address,serviceAreaId:row.serviceAreaId,enabled:row.enabled,pickupPublic:row.pickupPublic,revision:row.revision}});

export function BranchesPanel({busy,areas,onRead,onSave,onReloadAreas}:Props){
 const [rows,setRows]=useState<StoreBranch[]|null>();
 const [draft,setDraft]=useState<Draft>();
 const [pending,setPending]=useState<Draft>();
 const [message,setMessage]=useState('');
 const [conflict,setConflict]=useState(false);
 const areaAllowed=!!draft&&areas?.some(area=>area.serviceAreaId===draft.data.serviceAreaId);
 const existing=rows?.find(row=>row.id===draft?.id);
 const sameSite=!!existing&&existing.serviceAreaId===draft?.data.serviceAreaId;
 const fieldsLocked=busy||!!pending||conflict;
 const data=draft&&{...draft.data,name:draft.data.name.trim(),address:draft.data.address.trim()};
 const canSave=!!data&&!conflict&&!!data.name&&!!data.address&&validDraftText(data.name)&&validDraftText(data.address)&&
  (areaAllowed||sameSite&&(!data.enabled||existing.enabled));
 function update(values:Partial<StoreBranchInput>){
  setDraft(value=>value?{...value,data:{...value.data,...values}}:value);
 }
 async function read(){
  if(busy)return;
  const loaded=await onRead();
  setRows(loaded);
  if(loaded){
   if(conflict||pending){setDraft(undefined);setPending(undefined);setConflict(false);}
   setMessage('');
  }
 }
 async function save(){
  if(busy||!draft||!data||(!pending&&!canSave))return;
  const intent=pending??{id:draft.id,data};
  setPending(intent);setMessage('');
  const outcome=await onSave(intent.id,intent.data);
  if(outcome==='unknown'){
   setMessage('لم تتأكد نتيجة الحفظ. أعد إرسال التعديل نفسه أو حدّث قائمة الفروع للتحقق.');
   return;
  }
  setPending(undefined);
  if(outcome==='conflict'){
   setConflict(true);
   setMessage('تغيّرت بيانات الفرع، أو لم تعد منطقته متاحة، أو يوجد فرع في العنوان نفسه. حدّث القائمة.');
   return;
  }
  if(outcome==='rejected'){
   setMessage('تعذر حفظ الفرع. راجع البيانات.');
   return;
  }
  setRows(previous=>[...(previous??[]).filter(row=>row.id!==outcome.id),outcome].sort((a,b)=>a.name.localeCompare(b.name,'ar')));
  setDraft(undefined);
  setMessage('تم حفظ الفرع.');
 }
 return <Stack testID="store-branches" gap="md" borderWidth={1} borderColor="border" radius="panel" padding="md">
  <SectionTitle align="right">فروع المتجر</SectionTitle>
  <Body align="right" color="muted">السجل خاص. انشر عنوان فرع فقط إذا كان العملاء يستطيعون الاستلام منه. لا يتغيّر رصيد المخزون بنشر العنوان.</Body>
  <Button disabled={busy} onPress={read}>{rows===undefined?'عرض الفروع':'تحديث الفروع'}</Button>
  {message?<Body align="right" role="status">{message}</Body>:null}
  {rows===null?<Body role="alert" color="warning" align="right">تعذّر عرض الفروع. أعد المحاولة.</Body>:null}
  {rows?.length===0?<Body align="right">لا توجد فروع مسجلة.</Body>:null}
  {rows?.map(row=><Stack key={row.id} gap="xs" borderTopWidth={1} borderColor="border" padding="sm">
   <Body emphasis="strong" align="right">{row.name}</Body>
   <Body align="right">{row.cityName} — {row.serviceAreaName} · {row.address}</Body>
   <Body align="right" color={row.enabled&&!row.areaActive?'warning':'muted'}>{!row.enabled?'الفرع موقوف':row.areaActive?'الفرع مفعّل في السجل':'منطقة الفرع غير نشطة'}</Body>
   {row.pickupPublic?<Body align="right" color="muted">{row.enabled&&row.areaActive?'عنوان استلام للنشر عند توفر الاستلام في المتجر':'عنوان الاستلام غير معروض حاليًا'}</Body>:null}
   <Button compact disabled={busy||!!draft} onPress={()=>{setMessage('');setDraft(editDraft(row));}}>تعديل فرع {row.name}</Button>
  </Stack>)}
  {rows&&!draft&&rows.length<30?<Button disabled={busy||!supportsMerchantRequestId()} onPress={()=>{setMessage('');setDraft(newDraft());}}>إضافة فرع</Button>:null}
  {draft?<Stack gap="sm">
   <Field aria-label="اسم الفرع" placeholder="اسم الفرع" value={draft.data.name} maxLength={100} disabled={fieldsLocked} onChangeText={name=>update({name})} align="right"/>
   <Field aria-label="عنوان الفرع" placeholder="عنوان الفرع" value={draft.data.address} maxLength={240} disabled={fieldsLocked} onChangeText={address=>update({address})} align="right"/>
   <Body align="right">منطقة الفرع</Body>
   {areas===null?<Button disabled={busy} onPress={onReloadAreas}>إعادة تحميل مناطق الفرع</Button>:null}
   {areas?.length===0?<Body align="right" color="warning">لا توجد مناطق خدمة نشطة.</Body>:null}
   <Row gap="xs" flexWrap="wrap">{areas?.map(area=><Button key={area.serviceAreaId} compact disabled={fieldsLocked} selected={area.serviceAreaId===draft.data.serviceAreaId}
    onPress={()=>update({serviceAreaId:area.serviceAreaId})}>{area.cityName} — {area.serviceAreaName}</Button>)}</Row>
   {sameSite&&!areaAllowed?<Body align="right" color="warning">المنطقة المحفوظة غير متاحة للاختيار حاليًا.</Body>:null}
   <Button selected={draft.data.enabled} disabled={fieldsLocked} onPress={()=>update({enabled:!draft.data.enabled})}>تفعيل الفرع في السجل</Button>
   <Button selected={!!draft.data.pickupPublic} disabled={fieldsLocked} onPress={()=>update({pickupPublic:!draft.data.pickupPublic})}>إتاحة العنوان للعملاء للاستلام</Button>
   <Button variant="primary" disabled={busy||(!pending&&!canSave)} onPress={save}>{pending?'إعادة إرسال التعديل نفسه':'حفظ الفرع'}</Button>
   <Button variant="ghost" disabled={busy||!!pending} onPress={()=>{setDraft(undefined);setConflict(false);setMessage('');}}>إلغاء تعديل الفرع</Button>
  </Stack>:null}
 </Stack>;
}
