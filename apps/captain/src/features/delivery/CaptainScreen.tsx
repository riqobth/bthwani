import { colors } from '@bthwani/design-tokens';
import { useEffect, useState } from 'react';
import { Button, H4, Paragraph, YStack } from 'tamagui';
import { type CaptainTask } from '@bthwani/api-client';
import { DeliveryBoard, type Send, type Commit } from '@bthwani/ui-expo/delivery-board';

import { Mission } from './Mission';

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
  <YStack p="4" rounded={18} bg={colors.surfaceTint} gap="2">
   <H4 text="right">{minutes?'متاح للعروض • المتبقي '+minutes+' دقيقة':'استقبال العروض متوقف'}</H4>
   <Paragraph text="right">تستمر المهام المقبولة بعد إيقاف العروض أو انتهاء المدة.</Paragraph>
   {minutes?<Button disabled={busy} onPress={()=>update(0)}>إيقاف العروض</Button>:<>
    <Button disabled={busy} bg={colors.actionPrimary} color={colors.textOnAction} onPress={()=>update(15)}>استقبال العروض لمدة 15 دقيقة</Button>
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
