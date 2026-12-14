import { useState } from 'react';
import { Button, H4, Paragraph, YStack } from 'tamagui';
import { type CaptainTask } from '../../../../packages/api-client/src';
import { DeliveryBoard, type Send } from '../../../../packages/ui-expo/src/DeliveryBoard';

function Mission({task,send,busy}:{task:CaptainTask;send:Send;busy:boolean}){
 const [show,setShow]=useState(false);
 const {stage,revision,orderId}=task;
 return <YStack bg="white" rounded={18} p="4" gap="3">
  <Paragraph text="right" color="#12634F" fontWeight="700">{stage==='offered'?'فرصة توصيل':'مهمتي'}</Paragraph>
  <H4 text="right">طلب رقم {orderId} · متجر رقم {task.storeId}</H4>
  {stage==='offered'?<Button bg="#12634F" color="white" disabled={busy}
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
export default function Captain(){
 return <DeliveryBoard<CaptainTask> title="مهام التوصيل" subtitle="مهامك والطلبات المتاحة من المتاجر المنتسب إليها." empty="لا توجد مهام متاحة حاليًا."
  load={(client,session)=>client.captainTasks(session)}
  render={(rows,send,busy)=>rows.slice().sort((a,b)=>Number(a.stage==='offered')-Number(b.stage==='offered')).map(task=>
   <Mission key={task.orderId} task={task} send={send} busy={busy}/>)}/>;
}
