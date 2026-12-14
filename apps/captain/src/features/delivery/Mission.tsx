import { colors } from '@bthwani/design-tokens';
import { useState } from 'react';
import { Button, H4, Paragraph, YStack } from 'tamagui';
import type { CaptainTask } from '@bthwani/api-client';
import type { Send } from '@bthwani/ui-expo/delivery-board';

export function Mission({task,send,busy,seconds}:{task:CaptainTask;send:Send;busy:boolean;seconds:number}){
 const [show,setShow]=useState(false);
 const {stage,revision,orderId}=task;
 return <YStack bg={colors.surfaceRaised} rounded={18} p="4" gap="3">
  <Paragraph text="right" color={colors.textAccent} fontWeight="700">{stage==='offered'?'فرصة توصيل':'مهمتي'}</Paragraph>
  <H4 text="right">طلب رقم {orderId} · متجر رقم {task.storeId}</H4>
  {stage==='offered'?<Paragraph text="right">متبقي للقبول {seconds} ثانية</Paragraph>:null}
  {stage==='offered'?<Button bg={colors.actionPrimary} color={colors.textOnAction} disabled={busy}
   onPress={()=>send(orderId,{action:'claim',revision})}>قبول المهمة</Button>:null}
  {stage==='assigned'?<Paragraph text="right">انتظر إذن المتجر قبل استلام الطلب.</Paragraph>:null}
  {stage==='authorized'?<Button disabled={busy} onPress={()=>send(orderId,{action:'pickup',revision})}>استلمت الطلب من المتجر</Button>:null}
  {stage==='picked_up'?<>
   <Paragraph text="right">سلّم الطلب للعميل ثم أظهر له الرمز ليؤكد الاستلام من حسابه.</Paragraph>
   {show?<H4 text="center" direction="ltr" letterSpacing={4}>{task.handoffCode}</H4>:null}
   <Button disabled={busy} onPress={()=>setShow(!show)}>{show?'إخفاء الرمز':'عرض رمز التسليم'}</Button>
  </>:null}
 </YStack>;
}
