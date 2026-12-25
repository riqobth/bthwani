import type {SetStoreAvailabilityInput} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui-expo/components';

export type AvailabilityRecoveryAction='check'|'retry'|'retain';
const days=['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'];

export function AvailabilityRecovery({pending,verified,busy,onRecover,onReload}:{
 pending:SetStoreAvailabilityInput|'unavailable'|null;verified:boolean;busy:boolean;
 onRecover:(action:AvailabilityRecoveryAction)=>void;onReload:()=>void;
}){
 if(!pending)return verified?null:<Stack gap="sm">
  <Banner tone="warning">تعذّر قراءة إعدادات الاستقبال الحالية.</Banner>
  <Button disabled={busy} onPress={onReload}>إعادة قراءة إعدادات الاستقبال</Button>
 </Stack>;
 if(pending==='unavailable')return <Banner tone="warning">
  تعذّر قراءة مرجع تغيير الاستقبال المحفوظ على هذا الجهاز. لا يمكن إرسال تغيير جديد بأمان.
 </Banner>;
 return <Stack gap="sm">
  <Banner tone="warning">نتيجة تغيير الاستقبال غير محسومة. تحقق من الإعدادات الحالية قبل المتابعة.</Banner>
  {verified?<Stack gap="xs">
   <Body>التغيير المطلوب · {pending.acceptingOrders?'فتح الاستقبال':'إيقاف الاستقبال'}</Body>
   {pending.pauseReason?<Body>سبب الإيقاف · {pending.pauseReason}</Body>:null}
   <Body>الاستلام · {pending.pickupEnabled?'مفعّل':'متوقف'} · التوصيل · {pending.deliveryEnabled?'مفعّل':'متوقف'}</Body>
   {pending.storeDeliveryEnabled!==undefined?<Body>توصيل المتجر · {pending.storeDeliveryEnabled?'مفعّل':'متوقف'}</Body>:null}
   {pending.platformDeliveryEnabled!==undefined?<Body>توصيل بثواني · {pending.platformDeliveryEnabled?'مفعّل':'متوقف'}</Body>:null}
   {pending.scheduleEnabled!==undefined?<Body>الجدول الأسبوعي · {pending.scheduleEnabled?'مفعّل':'متوقف'}</Body>:null}
   {pending.weeklyHours?.map((periods,index)=><Body key={days[index]} color="muted">
    {days[index]} · {periods.map(p=>p.opensAt+'–'+p.closesAt).join('، ')||'لا توجد فترات'}
   </Body>)}
   {pending.closedDates?<Body>تواريخ الإغلاق · {pending.closedDates.join('، ')||'لا توجد'}</Body>:null}
   {pending.serviceAreaIds?<Body>مناطق الخدمة · {pending.serviceAreaIds.join('، ')||'لا توجد'}</Body>:null}
  </Stack>:null}
  <Button variant="secondary" disabled={busy} onPress={()=>onRecover('check')}>التحقق من التغيير</Button>
  {verified?<>
   <Button disabled={busy} onPress={()=>onRecover('retry')}>إعادة إرسال التغيير نفسه</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>onRecover('retain')}>الاحتفاظ بالإعدادات الحالية وإنهاء المحاولة</Button>
  </>:null}
 </Stack>;
}
