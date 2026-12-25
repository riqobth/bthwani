import {PwaInstall} from '@bthwani/ui-expo/pwa';
import {WalletChangePanel} from '@bthwani/ui-expo/wallet-change';
import {useCallback,useEffect,useState} from 'react';
import {router,useGlobalSearchParams,usePathname} from 'expo-router';
import {reconcileTracking,stopTrackingForLogout} from './live-location';
import {useWindowDimensions,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {AvailabilityControl} from '../availability/AvailabilityControl';
import {Body,Button,Card,EmptyState,MetricTile,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {CaptainCodCustodySummary,CaptainMissionHistoryPage,CaptainTask,CaptainVehicle,CaptainParcel,CaptainRide,Session} from '@bthwani/api-client';
import {DeliveryBoard,type Send,type Commit} from '@bthwani/ui-expo/delivery-board';
import {Mission} from './Mission';
import {offerSecondsLeft,prioritizeMissions} from './mission-priority';
import {CaptainNavigation,CaptainHeading,CaptainTabBar,type CaptainPage} from './CaptainNavigation';
import {MissionHistory} from './MissionHistory';
import {CodCustodyPanel} from './CodCustodyPanel';
import {CaptainEarningsPanel} from './CaptainEarningsPanel';
import {PayoutPanel,captainPayoutWorkflow} from '@bthwani/ui-expo/payout';
import {CaptainRidesPanel} from '../mobility/CaptainRidesPanel';
import {CaptainShoppingGroups} from '../shopping/CaptainShoppingGroups';
import {CaptainParcelsPanel} from '../logistics/CaptainParcelsPanel';
import {VehiclePanel} from '../fleet/VehiclePanel';
import {VehicleRegistryPanel} from '../fleet/VehicleRegistryPanel';
import {MaintenanceDueNotice} from '../fleet/MaintenanceDueNotice';
import {matchesOffer,selectionReady,useAssignmentSelection,VehicleConfirmation} from '../fleet/assignmentBinding';

type DispatchBoard={kind:'mission';tasks:CaptainTask[];revision:string;start:number;expires:number};
type Board=DispatchBoard|{kind:'earnings';earnings:Awaited<ReturnType<ReturnType<typeof import('@bthwani/api-client').productClient>['captainEarnings']>>}|{kind:'account'}|{kind:'shopping'}|{kind:'history';page:CaptainMissionHistoryPage}|{kind:'cod';summary:CaptainCodCustodySummary}|{kind:'vehicle';vehicle:CaptainVehicle|null}|{kind:'rides';rides:CaptainRide[]}|{kind:'parcels';parcels:CaptainParcel[]};
function Dispatch({board,send,busy,commit,session,client,onReminder}:{board:DispatchBoard;send:Send;busy:boolean;commit:Commit;session:Session;
 client:ReturnType<typeof import('@bthwani/api-client').productClient>;onReminder:()=>void}){
 useEffect(()=>{
  void reconcileTracking(board.tasks.filter(t=>t.stage==='authorized'||t.stage==='picked_up').map(t=>t.orderId),session.mode==='native'?session.token:undefined).catch(()=>{});
 },[board.tasks,session]);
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
 const secondsLeft=(task:CaptainTask)=>offerSecondsLeft(task,board.start,expires,now);
 const tasks=prioritizeMissions(board.tasks,board.start,expires,now);
 const active=tasks.filter(t=>t.stage!=='offered'),offers=tasks.filter(t=>t.stage==='offered');
 const {selection,refresh}=useAssignmentSelection(client,session,board.tasks);
 const sendWithVehicle: Send = (orderId, input) => {
  if (input.action !== 'claim') return send(orderId, input);
  const offer=offers.find(task=>task.orderId===orderId);
  if(!offer||!matchesOffer(selection,offer))return;
  const binding=selection.status==='ready'?selection.binding:undefined;
  send(orderId, {...input, ...(binding ?? {})});
 };
 const wide=useWindowDimensions().width>=1100;
 const theme=useDesignTheme();
 return <Stack gap="lg">
  <Row gap="md" flexWrap="wrap">
   <MetricTile label="المهام الجارية" value={active.length} tone={active.length>0?'accent':'neutral'}/>
   <MetricTile label="العروض المتاحة" value={offers.length} tone={offers.length>0?'warning':'neutral'}/>
   <MetricTile label="الوقت المتبقي" value={minutes>0?`${minutes} د`:'متوقف'} tone={minutes>0?'success':'neutral'}/>
  </Row>
  <AvailabilityControl minutes={minutes} revision={board.revision} busy={busy} commit={commit}/>
  <MaintenanceDueNotice client={client} session={session} onOpen={onReminder}/>
  <Stack flexDirection={wide?'row':'column'} gap="lg">
   <Stack flex={1} gap="md">
    <SectionTitle>المهمة الحالية</SectionTitle>
    {active.length?active.map(task=><Mission client={client} seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy} session={session}/>):
     <Card padding="xl" gap="sm">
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
     </Card>}
   </Stack>
   <View style={{flex:wide?0.7:undefined,minWidth:0}}>
    <Stack gap="md">
     <SectionTitle>العروض المتاحة</SectionTitle>
     {offers.length?<VehicleConfirmation selection={selection} refresh={refresh}/>:null}
     {offers.length?offers.map(task=><Mission client={client} seconds={secondsLeft(task)} key={task.orderId} task={task} send={sendWithVehicle} busy={busy} session={session}
      claimBlocked={active.length>0} vehicleBlocked={!selectionReady(selection)} staleVehicle={selection.status==='ready'&&!matchesOffer(selection,task)}/>):
      <EmptyState icon={<Feather name="inbox" size={24} color={theme.accent}/>} title="لا توجد عروض الآن"
       description="تظهر العروض الجديدة عند توفرها أثناء استقبال العروض."/>}
    </Stack>
   </View>
  </Stack>
 </Stack>;
}
export default function Captain(){
 const [openReminder,setOpenReminder]=useState(false);
 const pathname=usePathname();
 const pathPage=pathname.split('/').filter(Boolean)[0];
 const {page:queryPage}=useGlobalSearchParams<{page?:string}>();
 const rawPage=queryPage??pathPage;
 const page:CaptainPage=rawPage==='history'||rawPage==='vehicle'||rawPage==='account'||rawPage==='rides'||rawPage==='parcels'||rawPage==='shopping'||rawPage==='cod'||rawPage==='earnings'||rawPage==='payout'?rawPage:'mission';
 const setPage=useCallback((next:CaptainPage)=>{
  setOpenReminder(false);
  router.setParams({page:next==='mission'?undefined:next});
 },[]);
 const load=useCallback(async(client:import('@bthwani/ui-expo/delivery-board').Client,session:Session)=>{
  if(page==='shopping')return [{kind:'shopping' as const}];
  if(page==='payout')return [{kind:'account' as const}];
  if(page==='account')return [{kind:'account' as const}];
  if(page==='rides')return [{kind:'rides' as const,rides:await client.captainRides(session)}];
  if(page==='parcels')return [{kind:'parcels' as const,parcels:await client.captainParcels(session)}];
  if(page==='earnings')return [{kind:'earnings' as const,earnings:await client.captainEarnings(session)}];
  if(page==='cod')return [{kind:'cod' as const,summary:await client.captainCodCustody(session)}];
  if(page==='history')return [{kind:'history' as const,page:await client.captainMissionHistory(session)}];
  if(page==='vehicle')return [{kind:'vehicle' as const,vehicle:await client.captainVehicle(session)}];
  const start=performance.now();
  const [window,tasks]=await Promise.all([client.availability(session),client.captainTasks(session)]);
  return [{kind:'mission' as const,tasks,start,revision:window.revision,expires:start+window.remainingSeconds*1000}];
 },[page]);
 const wide=useWindowDimensions().width>=840;
 const nav=<CaptainNavigation page={page} onPage={setPage}/>;
 return <DeliveryBoard<Board> compactRefresh showAccountSecurity enrollmentRole="captain" beforeLogout={stopTrackingForLogout} title="مهام التوصيل" subtitle="مهامك وعروض التوصيل" empty="لا توجد مهام متاحة حاليًا."
  workspaceHeader={<Stack gap="lg">{!wide?nav:null}<CaptainHeading page={page}/><PwaInstall label="تثبيت بثواني للكابتن"/></Stack>}
  workspaceSidebar={wide?<View style={{width:230}}>{nav}</View>:undefined}
  workspaceFooter={!wide?<CaptainTabBar page={page} onPage={setPage}/>:undefined}
  workspacePage={page!=='account'} workspaceAccount={page==='account'}
  load={load}
  render={(rows,send,busy,commit,reader)=>page==='payout'?(reader.scope?<PayoutPanel key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} workflow={captainPayoutWorkflow}/>:null):page==='account'?
   <CaptainWalletEntry key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>:page==='history'?rows.map(board=>board.kind==='history'?
   <MissionHistory key="history" client={reader.client} session={reader.session} initialPage={board.page}/>:null):
   page==='earnings'?rows.map(board=>board.kind==='earnings'?<CaptainEarningsPanel key={reader.scope??"earnings"} earnings={board.earnings} client={reader.client} session={reader.session}/>:null):
   page==='cod'?rows.map(board=>board.kind==='cod'?<CodCustodyPanel key="cod" client={reader.client} session={reader.session} initialSummary={board.summary}/>:null):
   page==='rides'?rows.map(board=>board.kind==='rides'?<CaptainRidesPanel key="rides" rides={board.rides} busy={busy} commit={commit} client={reader.client} session={reader.session}/>:null):
   page==='shopping'?(reader.scope?<CaptainShoppingGroups key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>:null):
   page==='parcels'?rows.map(board=>board.kind==='parcels'?<CaptainParcelsPanel key="parcels" parcels={board.parcels} busy={busy} commit={commit} client={reader.client} session={reader.session}/>:null):
   page==='vehicle'?rows.map(board=>board.kind==='vehicle'?
   <Stack key="vehicle" gap="lg"><VehicleRegistryPanel client={reader.client} session={reader.session}/><VehiclePanel client={reader.client} session={reader.session} initialVehicle={board.vehicle}
    initialOpenReminder={openReminder}/></Stack>:null):
   page==='mission'?rows.map(board=>board.kind==='mission'?
    <Dispatch key="dispatch" board={board} send={send} busy={busy} commit={commit} session={reader.session} client={reader.client}
     onReminder={()=>{setPage('vehicle');setOpenReminder(true)}}/>:null):null}/>;
}

function CaptainWalletEntry({client,session,scope}:{client:import('@bthwani/ui-expo/delivery-board').Client;session:Session;scope:string|undefined}){
 const [opened,setOpened]=useState<{client:typeof client;session:Session;scope:string}>();
 function open(){
  const current=client.context(session);
  if(current&&current===scope)setOpened({client,session,scope:current});
 }
 if(opened&&opened.client===client&&opened.session===session&&opened.scope===scope)return <Stack gap="md">
  <Button variant="ghost" onPress={()=>setOpened(undefined)}>إغلاق تغيير المحفظة</Button>
  <WalletChangePanel key={opened.scope} walletOwner="captain" scope={opened.scope} client={opened.client} session={opened.session}/>
 </Stack>;
 return <Card gap="sm">
  <SectionTitle>محفظة الدفع</SectionTitle>
  <Body color="muted">اطلب تغيير المحفظة المعتمدة بعد مراجعة فريق المالية.</Body>
  <Button disabled={!scope} onPress={open}>تغيير محفظة الدفع</Button>
 </Card>;
}
