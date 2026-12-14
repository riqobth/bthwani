import { useEffect, useState } from 'react';
import { Button, H4, Paragraph, YStack } from 'tamagui';
import { type CaptainTask } from '../../../../packages/api-client/src';
import { DeliveryBoard, type Send, type Commit } from '../../../../packages/ui-expo/src/DeliveryBoard';

function Mission({task,send,busy,seconds}:{task:CaptainTask;send:Send;busy:boolean;seconds:number}){
 const [show,setShow]=useState(false);
 const {stage,revision,orderId}=task;
 return <YStack bg="white" rounded={18} p="4" gap="3">
  <Paragraph text="right" color="#12634F" fontWeight="700">{stage==='offered'?'فرصة توصيل':'مهمتي'}</Paragraph>
  <H4 text="right">طلب رقم {orderId} · متجر رقم {task.storeId}</H4>
  {stage==='offered'?<Paragraph text="right">متبقي للقبول {seconds} ثانية</Paragraph>:null}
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
type Board={tasks:CaptainTask[];revision:string;start:number;expires:number};
function Dispatch({board,send,busy,commit}:{board:Board;send:Send;busy:boolean;commit:Commit}){
 const {revision,expires}=board;
 const [now,setNow]=useState(Date.now);
 useEffect(()=>{
  setNow(Date.now());
  if(expires<=Date.now())return;
  const timer=setInterval(()=>setNow(Date.now()),1000);
  return ()=>clearInterval(timer);
 },[expires]);
 const minutes=Math.max(0,Math.ceil((expires-now)/60000));
 const secondsLeft=(task:CaptainTask)=>Math.ceil((Math.min(expires,board.start+(task.offerSeconds??0)*1000)-now)/1000);
 const tasks=board.tasks.filter(t=>t.stage!=='offered'||secondsLeft(t)>0)
  .sort((a,b)=>Number(a.stage==='offered')-Number(b.stage==='offered'));
 function update(duration:number){
  commit(async(api,s)=>{
   await api.setAvailability(s,{revision,minutes:duration});
   return duration?'تم تحديث فترة التوفر.':'تم إيقاف العروض الجديدة.';
  },'تغيّر التوفر. راجع الحالة المحدّثة ثم أعد المحاولة.');
 }
 return <YStack gap="3">
  <YStack p="4" rounded={18} bg="#D8EEE5" gap="2">
   <H4 text="right">{minutes?'متاح للعروض • المتبقي '+minutes+' دقيقة':'استقبال العروض متوقف'}</H4>
   <Paragraph text="right">تستمر المهام المقبولة بعد إيقاف العروض أو انتهاء المدة.</Paragraph>
   {minutes?<Button disabled={busy} onPress={()=>update(0)}>إيقاف العروض</Button>:<>
    <Button disabled={busy} bg="#12634F" color="white" onPress={()=>update(15)}>استقبال العروض لمدة 15 دقيقة</Button>
    <Button disabled={busy} onPress={()=>update(60)}>استقبال العروض لمدة ساعة</Button>
   </>}
  </YStack>
  {!tasks.length?<Paragraph text="right">لا توجد مهام متاحة حاليًا.</Paragraph>:null}
  {tasks.map(task=><Mission seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy}/>)}
 </YStack>;
}

export default function Captain(){
 return <DeliveryBoard<Board> role="captain" title="مهام التوصيل" subtitle="مهامك والطلبات المتاحة من المتاجر المنتسب إليها." empty="لا توجد مهام متاحة حاليًا."
  load={async(client,session)=>{
   const start=Date.now();
   const [window,tasks]=await Promise.all([client.availability(session),client.captainTasks(session)]);
   return [{tasks,start,revision:window.revision,expires:start+window.remainingSeconds*1000}];
  }}
  render={(rows,send,busy,commit)=>rows.map(board=>
   <Dispatch key="dispatch" board={board} send={send} busy={busy} commit={commit}/>)}/>;
}
