import { useState } from 'react';
import { Button,H3,Paragraph,YStack } from 'tamagui';
import type { MerchantAgreementVersion } from '@bthwani/api-client';

export function AgreementPanel({versions,busy,onLoad,onConsent}:{
 versions:MerchantAgreementVersion[]|null;busy:boolean;onLoad:()=>void;onConsent:(versionId:string)=>void
}){
 const [confirm,setConfirm]=useState<string|null>(null);
 return <YStack gap="3" borderWidth={1} borderColor="border-color" rounded="4" p="3">
  <H3 text="right">الاتفاقيات التجريبية</H3>
  <Paragraph text="right">للتطوير فقط. الموافقة لا تعني المراجعة أو التفعيل أو التزامًا ماليًا حقيقيًا.</Paragraph>
  <Button disabled={busy} onPress={()=>{setConfirm(null);onLoad()}}>عرض الاتفاقيات</Button>
  {versions?.length===0?<Paragraph text="right">لا توجد اتفاقيات متاحة.</Paragraph>:null}
  {versions?.map(v=><YStack key={v.versionId} gap="2" borderWidth={1} borderColor="border-color" rounded="3" p="3">
   <Paragraph text="right">النسخة: {v.versionId}</Paragraph>
   <Paragraph text="right">العمولة: {(v.commissionBps/100).toFixed(2)}% من إجمالي الطلب — {v.currency}</Paragraph>
   <Paragraph text="right">التحصيل: المنصة؛ الدفع: المحفظة؛ التقريب: حذف كسور الوحدة النقدية الصغرى.</Paragraph>
   <Paragraph text="right">من {v.effectiveFrom} إلى {v.effectiveUntil} (نهاية غير مشمولة)</Paragraph>
   <Paragraph text="right">{v.consented?'تم تسجيل الموافقة':'بانتظار موافقة التاجر'} · {v.reviewed?'تمت المراجعة':'لم تراجع'} · {v.scheduled?'مجدولة للسريان':'غير مفعلة'}</Paragraph>
   {!v.consented&&Date.parse(v.effectiveUntil)>Date.now()?(confirm===v.versionId?<YStack gap="2">
    <Paragraph text="right">تأكيد الموافقة على هذه النسخة التجريبية بالضبط.</Paragraph>
    <Button theme="accent" disabled={busy} onPress={()=>{setConfirm(null);onConsent(v.versionId)}}>تأكيد الموافقة التجريبية</Button>
    <Button disabled={busy} onPress={()=>setConfirm(null)}>إلغاء</Button>
   </YStack>:<Button disabled={busy} onPress={()=>setConfirm(v.versionId)}>الموافقة على هذه النسخة</Button>):null}
  </YStack>)}
 </YStack>;
}
