import type { MerchantAgreementVersion } from '@bthwani/api-client';
import { Badge,Banner,Body,Button,Card,EmptyState,Row,SectionTitle,Stack } from '@bthwani/ui/components';
import { useState } from 'react';
import type {AgreementFailure} from './useMerchantFinance';

function dateLabel(value:string){
 return new Intl.DateTimeFormat('ar',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Aden'}).format(new Date(value));
}
export function AgreementPanel({versions,failure,busy,onLoad,onConsent}:{
 versions:MerchantAgreementVersion[]|null;failure:AgreementFailure|null;busy:boolean;onLoad:()=>void;onConsent:(versionId:string)=>void
}){
 const [confirm,setConfirm]=useState<string|null>(null);
 return <Card testID="merchant-agreements" gap="md" padding="lg">
  <Stack flexDirection="row" alignItems="center" gap="sm">
   <Stack flex={1} gap="xs">
    <SectionTitle>اتفاقيات المتجر</SectionTitle>
    <Body color="muted">يوافق مالك المتجر على النسخ التجريبية. تراجع المالية النسخة وتجدولها بشكل مستقل.</Body>
   </Stack>
   <Button compact disabled={busy} onPress={()=>{setConfirm(null);onLoad()}}>{failure?'إعادة المحاولة':'تحديث الاتفاقيات'}</Button>
  </Stack>
  {failure?<Banner tone="warning" role="alert">{failure==='denied'?'لم تعد مخولًا لعرض اتفاقيات هذا المتجر. تحقق من صلاحية الملكية.':'تعذر تحميل الاتفاقيات. أعد المحاولة للتحقق.'}</Banner>:
   versions===null?<Body color="muted">جارٍ تحميل الاتفاقيات…</Body>:null}
  {versions?.length===0?<EmptyState title="لا توجد اتفاقيات متاحة لهذا المتجر."/>:null}
  {versions?.map(v=><Card key={v.versionId} gap="md" padding="md">
   <Stack gap="xs">
    <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
     <Body emphasis="strong">عمولة { (v.commissionBps/100).toFixed(2) }% من إجمالي الطلب</Body>
     <Badge tone={v.consented?'success':'warning'}>{v.consented?'الموافقة مسجلة':'بانتظار موافقة التاجر'}</Badge>
    </Row>
    <Body color="muted">{v.reviewed?'راجعتها المالية':'بانتظار مراجعة المالية'} · {v.scheduled?'مجدولة للسريان':'غير مجدولة للسريان'}</Body>
    {Date.parse(v.effectiveUntil)<=Date.now()?<Badge tone="warning">انتهت فترة النسخة</Badge>:null}
   </Stack>
   <Stack flexDirection="row" flexWrap="wrap" gap="lg">
    <Stack gap="xs"><Body color="muted">العملة</Body><Body emphasis="strong">{v.currency}</Body></Stack>
    <Stack gap="xs"><Body color="muted">التحصيل والدفع</Body><Body>{v.collector==='store'?'المتجر · استلام شخصي':'المنصة'} · {v.paymentMode==='choice'?'اختيار العميل بين المحفظة والنقد والدفع المختلط':v.paymentMode==='cash'?'النقد عند الاستلام':v.paymentMode==='mixed'?'المحفظة والنقد عند الاستلام':'المحفظة'}</Body></Stack>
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
