import { useEffect, useState } from 'react';
import { Button, ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import type { CaptainTask } from '@bthwani/api-client';
import { DeliveryBoard, type Send, type Commit } from '@bthwani/ui-expo/delivery-board';

import { Mission } from './Mission';

type Board={tasks:CaptainTask[];revision:string;start:number;expires:number};
function Dispatch({board,send,busy,commit}:{board:Board;send:Send;busy:boolean;commit:Commit}){
 const {revision,expires}=board;
 const [now,setNow]=useState(()=>performance.now());
 useEffect(()=>{
  let timer:ReturnType<typeof setTimeout>|undefined;
  function tick(){
   const current=performance.now();
   setNow(current);
   if(current<expires)timer=setTimeout(tick,Math.min(1000,Math.ceil(expires-current)));
  }
  tick();
  return ()=>{if(timer!==undefined)clearTimeout(timer)};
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
 return <Stack gap="md">
  <Stack padding="lg" radius="card" background="tint" gap="sm">
   <ItemTitle align="right">{minutes?'متاح للعروض • المتبقي '+minutes+' دقيقة':'استقبال العروض متوقف'}</ItemTitle>
   <Body align="right">تستمر المهام المقبولة بعد إيقاف العروض أو انتهاء المدة.</Body>
   {minutes?<Button disabled={busy} onPress={()=>update(0)}>إيقاف العروض</Button>:<>
    <Button disabled={busy} variant="primary" onPress={()=>update(15)}>استقبال العروض لمدة 15 دقيقة</Button>
    <Button disabled={busy} onPress={()=>update(60)}>استقبال العروض لمدة ساعة</Button>
   </>}
  </Stack>
  {!tasks.length?<Body align="right">لا توجد مهام متاحة حاليًا.</Body>:null}
  {tasks.map(task=><Mission seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy}/>)}
 </Stack>;
}

export default function Captain(){
 return <DeliveryBoard<Board> enrollmentRole="captain" title="مهام التوصيل" subtitle="مهامك وعروض التوصيل المتاحة من بثواني والمتاجر المنتسب إليها." empty="لا توجد مهام متاحة حاليًا."
  load={async(client,session)=>{
   // Apply server durations to a monotonic request start, not the device wall clock.
   const start=performance.now();
   const [window,tasks]=await Promise.all([client.availability(session),client.captainTasks(session)]);
   return [{tasks,start,revision:window.revision,expires:start+window.remainingSeconds*1000}];
  }}
  render={(rows,send,busy,commit)=>rows.map(board=>
   <Dispatch key="dispatch" board={board} send={send} busy={busy} commit={commit}/>)}/>;
}
