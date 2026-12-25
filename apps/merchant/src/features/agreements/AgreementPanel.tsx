import type { MerchantAgreementVersion } from '@bthwani/api-client';
import { Badge,Body,Button,Card,EmptyState,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useState } from 'react';

function dateLabel(value:string){
 return new Intl.DateTimeFormat('ar',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Aden'}).format(new Date(value));
}
export function AgreementPanel({versions,busy,onLoad,onConsent}:{
 versions:MerchantAgreementVersion[]|null;busy:boolean;onLoad:()=>void;onConsent:(versionId:string)=>void
}){
 const [confirm,setConfirm]=useState<string|null>(null);
 return <Card gap="md" padding="lg">
  <Stack flexDirection="row" alignItems="center" gap="sm">
   <Stack flex={1} gap="xs">
    <SectionTitle>اتفاقيات المتجر</SectionTitle>
    <Body color="muted">نسخ تجريبية للتطوير فقط. الموافقة لا تعني التفعيل أو التزامًا ماليًا حقيقيًا.</Body>
   </Stack>
   <Button compact disabled={busy} onPress={()=>{setConfirm(null);onLoad()}}>{versions===null?'عرض الاتفاقيات':'تحديث الاتفاقيات'}</Button>
  </Stack>
  {versions?.length===0?<EmptyState title="لا توجد اتفاقيات متاحة لهذا المتجر."/>:null}
  {versions?.map(v=><Card key={v.versionId} gap="md" padding="md">
   <Stack gap="xs">
    <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
     <Body emphasis="strong">عمولة { (v.commissionBps/100).toFixed(2) }% من إجمالي الطلب</Body>
     <Badge tone={v.consented?'success':'warning'}>{v.consented?'الموافقة مسجلة':'بانتظار موافقة التاجر'}</Badge>
    </Row>
    <Body color="muted">{v.reviewed?'تمت المراجعة':'لم تراجع'} · {v.scheduled?'مجدولة للسريان':'غير مجدولة للسريان'}</Body>
   </Stack>
   <Stack flexDirection="row" flexWrap="wrap" gap="lg">
    <Stack gap="xs"><Body color="muted">العملة</Body><Body emphasis="strong">{v.currency}</Body></Stack>
    <Stack gap="xs"><Body color="muted">التحصيل والدفع</Body><Body>المنصة · {v.paymentMode==='cash'?'النقد عند الاستلام':v.paymentMode==='mixed'?'المحفظة والنقد عند الاستلام':'المحفظة'}</Body></Stack>
    <Stack gap="xs"><Body color="muted">التقريب</Body><Body>حذف كسور الوحدة الصغرى</Body></Stack>
   </Stack>
   <Stack gap="xs">
    <Body color="muted">فترة السريان بتوقيت عدن</Body>
    <Body>من {dateLabel(v.effectiveFrom)}</Body>
    <Body>حتى {dateLabel(v.effectiveUntil)} (غير مشمول)</Body>
    <Body color="muted"> {v.versionId}</Body>
   </Stack>
   {!v.consented&&Date.parse(v.effectiveUntil)>Date.now()?(confirm===v.versionId?<Stack gap="sm" background="control" padding="md" radius="control">
    <Body emphasis="strong">تأكيد الموافقة على هذه النسخة التجريبية</Body>
    <Stack flexDirection="row" flexWrap="wrap" gap="sm">
     <Button variant="primary" disabled={busy} onPress={()=>{setConfirm(null);onConsent(v.versionId)}}>تأكيد الموافقة التجريبية</Button>
     <Button variant="ghost" disabled={busy} onPress={()=>setConfirm(null)}>إلغاء</Button>
    </Stack>
   </Stack>:<Button disabled={busy} onPress={()=>setConfirm(v.versionId)}>الموافقة على هذه النسخة</Button>):null}
  </Card>)}
 </Card>;
}
