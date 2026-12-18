import { useState } from 'react';
import { Button, ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import type { CaptainTask } from '@bthwani/api-client';
import type { Send } from '@bthwani/ui-expo/delivery-board';

export function Mission({task,send,busy,seconds}:{task:CaptainTask;send:Send;busy:boolean;seconds:number}){
 const [show,setShow]=useState(false);
 const [declining,setDeclining]=useState<string>();
 const {stage,revision,orderId}=task;
 return <Stack background="surface" radius="card" padding="lg" gap="md">
  <Body align="right" color="accent" emphasis="strong">{stage==='offered'?'فرصة توصيل':'مهمتي'}</Body>
  <ItemTitle align="right">طلب رقم {orderId} · متجر رقم {task.storeId}</ItemTitle>
  {task.deliverySource?<Body align="right">جهة التوصيل: {task.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'}</Body>:null}
  {stage==='offered'&&task.deliveryArea?<Body align="right">منطقة التوصيل: {task.deliveryArea.cityName} — {task.deliveryArea.serviceAreaName}</Body>:null}
  {stage==='assigned'||stage==='authorized'?<Stack gap="xs" padding="md" background="canvas" radius="card">
   <Body align="right" emphasis="strong">موقع استلام الطلب</Body>
   {task.pickupLocation?<>
    <Body align="right">{task.pickupLocation.name} · {task.pickupLocation.city}</Body>
    <Body align="right">{task.pickupLocation.address}</Body>
    <Body align="right" color="muted">عنوان المتجر عند بدء المهمة. أكّد نقطة الاستلام مع المتجر.</Body>
   </>:<Body align="right" color="warning">لم يُسجّل عنوان الاستلام لهذه المهمة. أكّد الموقع مع المتجر قبل التوجه.</Body>}
  </Stack>:null}
  {stage!=='offered'&&task.deliveryDestination?<Body align="right">توصيل إلى: {task.deliveryDestination.cityName} — {task.deliveryDestination.serviceAreaName} · {task.deliveryDestination.recipientName} · {task.deliveryDestination.address}</Body>:null}
  {stage==='offered'?<Body align="right">متبقي للقبول {seconds} ثانية</Body>:null}
  {stage==='offered'?<Button variant="primary" disabled={busy}
   onPress={()=>send(orderId,{action:'claim',revision})}>قبول المهمة</Button>:null}
  {stage==='assigned'?<Stack gap="sm">
   <Body align="right">انتظر إذن المتجر قبل استلام الطلب.</Body>
   {declining===revision?<Stack gap="sm">
    <Body align="right">أكّد فقط إذا لم تستلم الطلب. يمكن للعميل طلب كابتن آخر.</Body>
    <Button variant="danger" disabled={busy} onPress={()=>send(orderId,{action:'decline',revision})}>تأكيد ترك المهمة</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setDeclining(undefined)}>رجوع</Button>
   </Stack>:<Button variant="ghost" disabled={busy} onPress={()=>setDeclining(revision)}>لا أستطيع استلام الطلب</Button>}
  </Stack>:null}
  {stage==='authorized'?<Button disabled={busy} onPress={()=>send(orderId,{action:'pickup',revision})}>استلمت الطلب من المتجر</Button>:null}
  {stage==='picked_up'?<>
   <Body align="right">سلّم الطلب للعميل ثم أظهر له الرمز ليؤكد الاستلام من حسابه.</Body>
   {show?<ItemTitle align="center" direction="ltr" emphasis="code">{task.handoffCode}</ItemTitle>:null}
   <Button disabled={busy} onPress={()=>setShow(!show)}>{show?'إخفاء الرمز':'عرض رمز التسليم'}</Button>
  </>:null}
 </Stack>;
}
