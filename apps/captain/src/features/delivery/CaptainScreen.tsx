import {useEffect,useState} from 'react';
import {reconcileTracking,stopTracking} from './live-location';
import {useWindowDimensions,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {AvailabilityControl} from '../availability/AvailabilityControl';
import {Body,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {CaptainTask,Session} from '@bthwani/api-client';
import {DeliveryBoard,type Send,type Commit} from '@bthwani/ui-expo/delivery-board';
import {Mission} from './Mission';
import {CaptainNavigation,CaptainHeading,CaptainTabBar,type CaptainPage} from './CaptainNavigation';

type Board={tasks:CaptainTask[];revision:string;start:number;expires:number};
function Dispatch({board,send,busy,commit,session}:{board:Board;send:Send;busy:boolean;commit:Commit;session:Session}){
 useEffect(()=>{
  void reconcileTracking(board.tasks.filter(t=>t.stage==='authorized'||t.stage==='picked_up').map(t=>t.orderId)).catch(()=>{});
 },[board.tasks]);
 const {expires}=board;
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
 const active=tasks.filter(t=>t.stage!=='offered'),offers=tasks.filter(t=>t.stage==='offered');
 const wide=useWindowDimensions().width>=1100;
 const theme=useDesignTheme();
 return <Stack gap="lg">
  <AvailabilityControl minutes={minutes} revision={board.revision} busy={busy} commit={commit}/>
  <Stack flexDirection={wide?'row':'column'} gap="lg">
   <Stack flex={1} gap="md">
    <SectionTitle>المهمة الحالية</SectionTitle>
    {active.length?active.map(task=><Mission seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy} session={session}/>):
     <Stack background="surface" padding="xl" radius="card" gap="sm">
      <Stack flexDirection="row" alignItems="center" gap="sm" background="tint" radius="medium" padding="md">
       <Feather name="navigation" size={26} color={theme.accent}/>
       <Body color="accent" emphasis="strong">مسار المهمة</Body>
      </Stack>
      <Body emphasis="strong">لا توجد مهمة جارية</Body>
      <Body color="muted">ستظهر تفاصيل الاستلام والتسليم هنا بعد قبول مهمة.</Body>
      <Stack gap="md" padding="md">
       {([['shopping-bag','استلام الطلب من المتجر'],['map-pin','التوجه إلى العميل'],['check-circle','تأكيد التسليم']] as const).map(([icon,label])=>
        <Stack key={icon} flexDirection="row" alignItems="center" gap="md">
         <Feather name={icon} size={22} color={theme.accent}/><Body color="muted">{label}</Body>
        </Stack>)}
      </Stack>
     </Stack>}
   </Stack>
   <View style={{flex:wide?0.7:undefined,minWidth:0}}>
    <Stack gap="md">
     <SectionTitle>العروض المتاحة</SectionTitle>
     {offers.length?offers.map(task=><Mission seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy} session={session}/>):
      <Stack background="surface" padding="lg" radius="card" gap="xs">
       <Body emphasis="strong">لا توجد عروض الآن</Body>
       <Body color="muted">تظهر العروض الجديدة عند توفرها أثناء استقبال العروض.</Body>
      </Stack>}
    </Stack>
   </View>
  </Stack>
 </Stack>;
}
export default function Captain(){
 const [page,setPage]=useState<CaptainPage>('mission');
 const wide=useWindowDimensions().width>=840;
 const nav=<CaptainNavigation page={page} onPage={setPage}/>;
 return <DeliveryBoard<Board> compactRefresh showAccountSecurity enrollmentRole="captain" beforeLogout={stopTracking} title="مهام التوصيل" subtitle="مهامك وعروض التوصيل" empty="لا توجد مهام متاحة حاليًا."
  workspaceHeader={<Stack gap="lg">{!wide?nav:null}<CaptainHeading account={page==='account'}/></Stack>}
  workspaceSidebar={wide?<View style={{width:230}}>{nav}</View>:undefined}
  workspaceFooter={!wide?<CaptainTabBar page={page} onPage={setPage}/>:undefined}
  workspacePage={page==='mission'} workspaceAccount={page==='account'}
  load={async(client,session)=>{
   const start=performance.now();
   const [window,tasks]=await Promise.all([client.availability(session),client.captainTasks(session)]);
   return [{tasks,start,revision:window.revision,expires:start+window.remainingSeconds*1000}];
  }}
  render={(rows,send,busy,commit,reader)=>page==='mission'?rows.map(board=>
   <Dispatch key="dispatch" board={board} send={send} busy={busy} commit={commit} session={reader.session}/>):null}/>;
}
