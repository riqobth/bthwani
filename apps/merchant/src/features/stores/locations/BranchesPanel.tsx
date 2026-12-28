import { useState } from 'react';
import { Badge, Banner, Body, Button, Card, EmptyState, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { validDraftText, type ActiveServiceArea, type StoreBranch, type StoreBranchInput, type Session, type productClient } from '@bthwani/api-client';
import {BranchPickupPreview} from './BranchPickupPreview';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';

export type BranchSave = StoreBranch | 'conflict' | 'rejected' | 'unknown';
type Draft = { id:string; data:StoreBranchInput };
type Props = {
 client:ReturnType<typeof productClient>|null;session:Session|null;storeId:number;
 busy:boolean;
 areas:ActiveServiceArea[]|null;
 onRead:()=>Promise<StoreBranch[]|null>;
 onSave:(branchId:string,input:StoreBranchInput)=>Promise<BranchSave>;
 onReloadAreas:()=>void;
};

const newDraft=():Draft=>({id:merchantRequestId(),data:{name:'',address:'',serviceAreaId:0,enabled:false,pickupPublic:false,revision:'0'}});
const editDraft=(row:StoreBranch):Draft=>({id:row.id,data:{name:row.name,address:row.address,serviceAreaId:row.serviceAreaId,enabled:row.enabled,pickupPublic:row.pickupPublic,revision:row.revision}});

export function BranchesPanel({client,session,storeId,busy,areas,onRead,onSave,onReloadAreas}:Props){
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
 return <Card testID="store-branches" gap="md" padding="lg">
  <SectionTitle>فروع المتجر</SectionTitle>
  <Body color="muted">السجل خاص. انشر عنوان فرع فقط إذا كان العملاء يستطيعون الاستلام منه. لا يتغيّر رصيد المخزون بنشر العنوان.</Body>
  <Button disabled={busy} onPress={read}>{rows===undefined?'عرض الفروع':'تحديث الفروع'}</Button>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {rows===null?<Banner tone="warning" role="alert">تعذّر عرض الفروع. أعد المحاولة.</Banner>:null}
  {rows?.length===0?<EmptyState role="status" title="لا توجد فروع مسجلة."/>:null}
  {rows?.map(row=><Card key={row.id} gap="xs" padding="md">
   <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
    <Body emphasis="strong">{row.name}</Body>
    <Badge tone={!row.enabled?'neutral':row.areaActive?'success':'warning'}>{!row.enabled?'الفرع موقوف':row.areaActive?'الفرع مفعّل في السجل':'منطقة الفرع غير نشطة'}</Badge>
   </Row>
   <Body>{row.cityName} — {row.serviceAreaName} · {row.address}</Body>
   {row.pickupPublic?<Body color="muted">{row.enabled&&row.areaActive?'عنوان استلام للنشر عند توفر الاستلام في المتجر':'عنوان الاستلام غير معروض حاليًا'}</Body>:null}
   <Button compact disabled={busy||!!draft} onPress={()=>{setMessage('');setDraft(editDraft(row));}}>تعديل فرع {row.name}</Button>
  </Card>)}
  {rows&&!draft&&rows.length<30?<Button disabled={busy||!supportsMerchantRequestId()} onPress={()=>{setMessage('');setDraft(newDraft());}}>إضافة فرع</Button>:null}
  {draft?<Stack gap="sm">
   <Field aria-label="اسم الفرع" placeholder="اسم الفرع" value={draft.data.name} maxLength={100} disabled={fieldsLocked} onChangeText={name=>update({name})}/>
   <Field aria-label="عنوان الفرع" placeholder="عنوان الفرع" value={draft.data.address} maxLength={240} disabled={fieldsLocked} onChangeText={address=>update({address})}/>
   <Body>منطقة الفرع</Body>
   {areas===null?<Button disabled={busy} onPress={onReloadAreas}>إعادة تحميل مناطق الفرع</Button>:null}
   {areas?.length===0?<Body color="warning">لا توجد مناطق خدمة نشطة.</Body>:null}
   <Row gap="xs" flexWrap="wrap">{areas?.map(area=><Button key={area.serviceAreaId} compact disabled={fieldsLocked} selected={area.serviceAreaId===draft.data.serviceAreaId}
    onPress={()=>update({serviceAreaId:area.serviceAreaId})}>{area.cityName} — {area.serviceAreaName}</Button>)}</Row>
   {sameSite&&!areaAllowed?<Body color="warning">المنطقة المحفوظة غير متاحة للاختيار حاليًا.</Body>:null}
   <Button selected={draft.data.enabled} disabled={fieldsLocked} onPress={()=>update({enabled:!draft.data.enabled})}>تفعيل الفرع في السجل</Button>
   <Button selected={!!draft.data.pickupPublic} disabled={fieldsLocked} onPress={()=>update({pickupPublic:!draft.data.pickupPublic})}>إتاحة العنوان للعملاء للاستلام</Button>
   {client&&session&&data?<BranchPickupPreview client={client} session={session} storeId={storeId}
    branchId={draft.id} draft={data} disabled={fieldsLocked||!canSave}/>:null}
   <Button variant="primary" disabled={busy||(!pending&&!canSave)} onPress={save}>{pending?'إعادة إرسال التعديل نفسه':'حفظ الفرع'}</Button>
   <Button variant="ghost" disabled={busy||!!pending} onPress={()=>{setDraft(undefined);setConflict(false);setMessage('');}}>إلغاء تعديل الفرع</Button>
  </Stack>:null}
 </Card>;
}
