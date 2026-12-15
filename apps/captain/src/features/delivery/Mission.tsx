import { colors } from '@bthwani/design-tokens';
import { useState } from 'react';
import { Button, ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import type { CaptainTask } from '@bthwani/api-client';
import type { Send } from '@bthwani/ui-expo/delivery-board';

export function Mission({task,send,busy,seconds}:{task:CaptainTask;send:Send;busy:boolean;seconds:number}){
 const [show,setShow]=useState(false);
 const {stage,revision,orderId}=task;
 return <Stack background={colors.surfaceRaised} radius={18} padding="4" gap="3">
  <Body align="right" color={colors.textAccent} fontWeight="700">{stage==='offered'?'فرصة توصيل':'مهمتي'}</Body>
  <ItemTitle align="right">طلب رقم {orderId} · متجر رقم {task.storeId}</ItemTitle>
  {stage==='offered'?<Body align="right">متبقي للقبول {seconds} ثانية</Body>:null}
  {stage==='offered'?<Button background={colors.actionPrimary} color={colors.textOnAction} disabled={busy}
   onPress={()=>send(orderId,{action:'claim',revision})}>قبول المهمة</Button>:null}
  {stage==='assigned'?<Body align="right">انتظر إذن المتجر قبل استلام الطلب.</Body>:null}
  {stage==='authorized'?<Button disabled={busy} onPress={()=>send(orderId,{action:'pickup',revision})}>استلمت الطلب من المتجر</Button>:null}
  {stage==='picked_up'?<>
   <Body align="right">سلّم الطلب للعميل ثم أظهر له الرمز ليؤكد الاستلام من حسابه.</Body>
   {show?<ItemTitle align="center" direction="ltr" letterSpacing={4}>{task.handoffCode}</ItemTitle>:null}
   <Button disabled={busy} onPress={()=>setShow(!show)}>{show?'إخفاء الرمز':'عرض رمز التسليم'}</Button>
  </>:null}
 </Stack>;
}
