import type { MerchantAgreementVersion } from '@bthwani/api-client';
import { Body,Button,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useState } from 'react';

export function AgreementPanel({versions,busy,onLoad,onConsent}:{
 versions:MerchantAgreementVersion[]|null;busy:boolean;onLoad:()=>void;onConsent:(versionId:string)=>void
}){
 const [confirm,setConfirm]=useState<string|null>(null);
 return <Stack gap="md" borderWidth={1} borderColor="border" radius="medium" padding="md">
  <SectionTitle align="right">الاتفاقيات التجريبية</SectionTitle>
  <Body align="right">للتطوير فقط. الموافقة لا تعني المراجعة أو التفعيل أو التزامًا ماليًا حقيقيًا.</Body>
  <Button disabled={busy} onPress={()=>{setConfirm(null);onLoad()}}>عرض الاتفاقيات</Button>
  {versions?.length===0?<Body align="right">لا توجد اتفاقيات متاحة.</Body>:null}
  {versions?.map(v=><Stack key={v.versionId} gap="sm" borderWidth={1} borderColor="border" radius="small" padding="md">
   <Body align="right">النسخة: {v.versionId}</Body>
   <Body align="right">العمولة: {(v.commissionBps/100).toFixed(2)}% من إجمالي الطلب — {v.currency}</Body>
   <Body align="right">التحصيل: المنصة؛ الدفع: المحفظة؛ التقريب: حذف كسور الوحدة النقدية الصغرى.</Body>
   <Body align="right">من {v.effectiveFrom} إلى {v.effectiveUntil} (نهاية غير مشمولة)</Body>
   <Body align="right">{v.consented?'تم تسجيل الموافقة':'بانتظار موافقة التاجر'} · {v.reviewed?'تمت المراجعة':'لم تراجع'} · {v.scheduled?'مجدولة للسريان':'غير مفعلة'}</Body>
   {!v.consented&&Date.parse(v.effectiveUntil)>Date.now()?(confirm===v.versionId?<Stack gap="sm">
    <Body align="right">تأكيد الموافقة على هذه النسخة التجريبية بالضبط.</Body>
    <Button variant="primary" disabled={busy} onPress={()=>{setConfirm(null);onConsent(v.versionId)}}>تأكيد الموافقة التجريبية</Button>
    <Button disabled={busy} onPress={()=>setConfirm(null)}>إلغاء</Button>
   </Stack>:<Button disabled={busy} onPress={()=>setConfirm(v.versionId)}>الموافقة على هذه النسخة</Button>):null}
  </Stack>)}
 </Stack>;
}
