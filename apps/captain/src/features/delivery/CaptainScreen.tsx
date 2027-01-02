import {PwaInstall} from '@bthwani/ui/pwa';
import {WalletChangePanel} from '@bthwani/ui/wallet-change';
import {AccountAppearanceRow} from '@bthwani/ui/device-appearance';
import {useCallback,useEffect,useState} from 'react';
import {router,useGlobalSearchParams,usePathname} from 'expo-router';
import {reconcileTracking,stopTrackingForLogout} from './navigation/live-location';
import {useWindowDimensions,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '@bthwani/ui/theme';
import {AvailabilityControl} from '../availability/AvailabilityControl';
import {AccountMenuRow,Body,Button,Card,EmptyState,SectionTitle,Stack} from '@bthwani/ui/components';
import type {CaptainCodCustodySummary,CaptainMissionHistoryPage,CaptainTask,CaptainParcel,CaptainRide,Session} from '@bthwani/api-client';
import {DeliveryBoard,type Send,type Commit} from '@bthwani/ui/delivery-board';
import {Mission} from './missions/Mission';
import {TaskLocation} from './navigation/TaskLocation';
import {CaptainServicePanel} from './CaptainServicePanel';
import {offerSecondsLeft,prioritizeMissions} from './missions/mission-priority';
import {CaptainNavigation,CaptainHeading,CaptainTabBar,type CaptainPage,type CaptainService,captainPageAllowed} from './CaptainNavigation';
import {MissionHistory} from './missions/MissionHistory';
import {CodCustodyPanel} from '../finance/CodCustodyPanel';
import {CaptainEarningsPanel} from '../finance/CaptainEarningsPanel';
import {PayoutPanel,captainPayoutWorkflow} from '@bthwani/ui/payout';
import {CaptainRidesPanel} from '../mobility/CaptainRidesPanel';
import {CaptainAppealsPanel} from '../support/CaptainAppealsPanel';
import {CaptainShiftsCard} from '../shifts/CaptainShiftsCard';
import {LocationFreshnessBanner} from '../shifts/LocationFreshnessBanner';
import {CaptainShoppingGroups} from '../shopping/CaptainShoppingGroups';
import {CaptainParcelsPanel} from '../logistics/CaptainParcelsPanel';
import {VehiclePanel} from '../fleet/VehiclePanel';
import {MaintenanceDueNotice} from '../fleet/MaintenanceDueNotice';
import {matchesOffer,selectionReady,useAssignmentSelection,VehicleConfirmation} from '../fleet/AssignmentBinding';

type AvailabilityState={status:'ready';revision:string;start:number;expires:number}|{status:'error'};
type TasksState={status:'ready';tasks:CaptainTask[]}|{status:'error'};
type DispatchBoard={kind:'mission';availability:AvailabilityState;tasksState:TasksState};
type Board=DispatchBoard|{kind:'earnings';earnings:Awaited<ReturnType<ReturnType<typeof import('@bthwani/api-client').productClient>['captainEarnings']>>}|{kind:'account'}|{kind:'shopping'}|{kind:'history';page:CaptainMissionHistoryPage}|{kind:'cod';summary:CaptainCodCustodySummary}|{kind:'vehicle'}|{kind:'rides';rides:CaptainRide[]}|{kind:'parcels';parcels:CaptainParcel[]};
type AccountSection='wallet'|'shifts'|'appeals'|'security'|'service';
function Dispatch({board,send,busy,commit,session,client,refreshBoard,onReminder}:{board:DispatchBoard;send:Send;busy:boolean;commit:Commit;session:Session;
 refreshBoard:()=>void;client:ReturnType<typeof import('@bthwani/api-client').productClient>;onReminder:()=>void}){
 const taskList=board.tasksState.status==='ready'?board.tasksState.tasks:[];
 const availabilityReady=board.availability.status==='ready'?board.availability:undefined;
 const expires=availabilityReady?.expires??0;
 const start=availabilityReady?.start??0;
 const [now,setNow]=useState(()=>performance.now());
 useEffect(()=>{
  if(!availabilityReady)return;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function tick(){
   const current=performance.now();
   setNow(current);
   if(current<expires)timer=setTimeout(tick,Math.min(1000,Math.ceil(expires-current)));
  }
  tick();
  return ()=>{if(timer!==undefined)clearTimeout(timer)};
 },[availabilityReady,expires]);
 const minutes=availabilityReady?Math.max(0,Math.ceil((expires-now)/60000)):0;
 const secondsLeft=(task:CaptainTask)=>offerSecondsLeft(task,start,expires,now);
 const tasks=board.tasksState.status==='ready'?prioritizeMissions(taskList,start,expires,now):[];
 const active=tasks.filter(t=>t.stage!=='offered'),offers=tasks.filter(t=>t.stage==='offered');
 const [showOffers,setShowOffers]=useState(false);
 const {selection,refresh}=useAssignmentSelection(client,session,taskList);
 const sendWithVehicle: Send = (orderId, input) => {
  if (input.action !== 'claim') return send(orderId, input);
  const offer=offers.find(task=>task.orderId===orderId);
  if(!offer||!matchesOffer(selection,offer))return;
  const binding=selection.status==='ready'?selection.binding:undefined;
  send(orderId, {...input, ...(binding ?? {})});
 };
 const wide=useWindowDimensions().width>=1100;
 const theme=useDesignTheme();
 const availability=availabilityReady
  ?<AvailabilityControl minutes={minutes} revision={availabilityReady.revision} busy={busy} commit={commit}/>
  :<Card gap="xs"><Body role="alert" color="warning">تعذّر التحقق من حالة التوفر الآن. أعد التحديث قبل تغيير استقبال العروض.</Body></Card>;
 return <Stack gap="lg">
  <LocationFreshnessBanner client={client} session={session}/>
  {board.tasksState.status==='error'?<Card gap="sm">
   <SectionTitle>المهمة الحالية</SectionTitle>
   <Body role="alert" color="warning">تعذّر تحميل المهام والعروض الآن. اضغط «تحديث الآن» لإعادة المحاولة.</Body>
  </Card>:null}
  {board.tasksState.status==='ready'&&!active.length&&!offers.length?availability:null}
  {board.tasksState.status==='ready'&&!active.length&&!offers.length?<TaskLocation/>:null}
  {board.tasksState.status==='ready'&&!active.length&&!offers.length?
   <EmptyState icon={<Feather name="inbox" size={24} color={theme.accent}/>} title="لا توجد مهام أو عروض الآن"
    description={!availabilityReady?'تعذّر التحقق من فترة الاستقبال. اضغط «تحديث الآن».':minutes?'ستظهر العروض عند توفرها خلال فترة الاستقبال.':'فعّل التوفر عندما تكون مستعدًا لاستقبال العروض.'}/>:null}
  {active.length||offers.length?<Stack flexDirection={wide?'row':'column'} gap="lg">
   {active.length?<Stack flex={wide?1:undefined} gap="md">
    <SectionTitle>المهمة الحالية</SectionTitle>
    {active.map(task=><Mission client={client} seconds={secondsLeft(task)} key={task.orderId} task={task} send={send} busy={busy} session={session} refreshBoard={refreshBoard}/>)}
   </Stack>:null}
   {offers.length?<View style={{flex:wide?0.7:undefined,minWidth:0}}>
    <Stack gap="md">
     {active.length?<Button variant="secondary" expanded={showOffers} onPress={()=>setShowOffers(v=>!v)}>
      {showOffers?'إخفاء العروض':`العروض المتاحة (${offers.length})`}</Button>:<SectionTitle>العروض المتاحة</SectionTitle>}
     {(!active.length||showOffers)?<>
     <VehicleConfirmation selection={selection} refresh={refresh}/>
     {offers.map(task=><Mission client={client} seconds={secondsLeft(task)} key={task.orderId} task={task} send={sendWithVehicle} busy={busy} session={session}
      claimBlocked={active.length>0} vehicleBlocked={!selectionReady(selection)} staleVehicle={selection.status==='ready'&&!matchesOffer(selection,task)}/>)}
     </>:null}
    </Stack>
   </View>:null}
  </Stack>:null}
  {board.tasksState.status==='error'||active.length||offers.length?availability:null}
  <MaintenanceDueNotice client={client} session={session} onOpen={onReminder}/>
 </Stack>;
}
export default function Captain(){
 const [service,setService]=useState<CaptainService>();
 const [openReminder,setOpenReminder]=useState(false);
 const [accountSection,setAccountSection]=useState<AccountSection|null>(null);
 const reconcileBoardTracking=useCallback((rows:Board[],session:Session)=>{
  const board=rows.find(row=>row.kind==='mission');
  if(board?.tasksState.status!=='ready')return;
  const ids=board.tasksState.tasks.filter(task=>task.stage==='authorized'||task.stage==='picked_up').map(task=>task.orderId);
  void reconcileTracking(ids,session.mode==='native'?session.token:undefined).catch(()=>{});
 },[]);
 const pathname=usePathname();
 const pathPage=pathname.split('/').filter(Boolean)[0];
 const {page:queryPage}=useGlobalSearchParams<{page?:string}>();
 const rawPage=queryPage??pathPage;
 const page:CaptainPage=rawPage==='history'||rawPage==='vehicle'||rawPage==='account'||rawPage==='rides'||rawPage==='parcels'||rawPage==='shopping'||rawPage==='cod'||rawPage==='earnings'||rawPage==='payout'?rawPage:'mission';
 const setPage=useCallback((next:CaptainPage)=>{
  setOpenReminder(false);setAccountSection(null);
  router.setParams({page:next==='mission'?undefined:next});
 },[]);
 useEffect(()=>{
  if(service && !captainPageAllowed(page,service))
   router.setParams({page:service==='passenger'?'rides':service==='unassigned'?'account':undefined});
 },[page,service]);
 const load=useCallback(async(client:import('@bthwani/ui/delivery-board').Client,session:Session)=>{
  const current=await client.availability(session);
  if(!captainPageAllowed(page,current.service))return [];
  if(page==='shopping')return [{kind:'shopping' as const}];
  if(page==='payout')return [{kind:'account' as const}];
  if(page==='account')return [{kind:'account' as const}];
  if(page==='rides')return [{kind:'rides' as const,rides:await client.captainRides(session)}];
  if(page==='parcels')return [{kind:'parcels' as const,parcels:await client.captainParcels(session)}];
  if(page==='earnings')return [{kind:'earnings' as const,earnings:await client.captainEarnings(session)}];
  if(page==='cod')return [{kind:'cod' as const,summary:await client.captainCodCustody(session)}];
  if(page==='history')return [{kind:'history' as const,page:await client.captainMissionHistory(session)}];
  if(page==='vehicle')return [{kind:'vehicle' as const}];
  const start=performance.now();
  const [availabilityRes,tasksRes]=await Promise.allSettled([client.availability(session),client.captainTasks(session)]);
  if(availabilityRes.status==='rejected'&&tasksRes.status==='rejected')throw tasksRes.reason;
  const availability:AvailabilityState=availabilityRes.status==='fulfilled'
   ?{status:'ready',start,revision:availabilityRes.value.revision,expires:start+availabilityRes.value.remainingSeconds*1000}
   :{status:'error'};
  const tasksState:TasksState=tasksRes.status==='fulfilled'
   ?{status:'ready',tasks:tasksRes.value}
   :{status:'error'};
  return [{kind:'mission' as const,availability,tasksState}];
 },[page]);
 const wide=useWindowDimensions().width>=840;
 const nav=<CaptainNavigation page={page} onPage={setPage} service={service}/>;
 return <DeliveryBoard<Board> compactRefresh showAccountSecurity={page==='account'&&accountSection==='security'} showRefresh={page!=='account'} showLogout={!accountSection}
  authFooter={<Button variant="secondary" onPress={()=>router.push('/join')}>الانضمام ككابتن جديد</Button>}
  enrollmentRole="captain" beforeLogout={stopTrackingForLogout} onBoardRead={reconcileBoardTracking} onLogout={()=>setAccountSection(null)} title="مهام التوصيل" subtitle="مهامك وعروض التوصيل" empty="لا توجد مهام متاحة حاليًا."
  workspaceHeader={(client,session,scope)=><CaptainServiceReader key={`${scope??'signed-out'}:${page}`} client={client} session={session} onService={setService}>
   <Stack gap="lg">{!wide&&page!=='account'?nav:null}
   <CaptainHeading page={page} accountSectionOpen={!!accountSection} onAccountBack={()=>accountSection?setAccountSection(null):setPage('mission')}/>
   {page!=='account'?<PwaInstall label="تثبيت بثواني للكابتن"/>:null}</Stack></CaptainServiceReader>}
  workspaceSidebar={wide?<View style={{width:230}}>{nav}</View>:undefined}
  workspaceFooter={!wide?<CaptainTabBar page={page} onPage={setPage} service={service}/>:undefined}
  workspacePage={page!=='account'} workspaceAccount={page==='account'}
  load={load}
  render={(rows,send,busy,commit,reader)=>page==='payout'?(reader.scope?<PayoutPanel key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} workflow={captainPayoutWorkflow}/>:null):page==='account'?
   <CaptainAccountEntry key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}
    section={accountSection} onSection={setAccountSection}/>:page==='history'?rows.map(board=>board.kind==='history'?
   <MissionHistory key="history" client={reader.client} session={reader.session} initialPage={board.page}/>:null):
   page==='earnings'?rows.map(board=>board.kind==='earnings'?<CaptainEarningsPanel key={reader.scope??"earnings"} earnings={board.earnings} client={reader.client} session={reader.session}/>:null):
   page==='cod'?rows.map(board=>board.kind==='cod'?<CodCustodyPanel key="cod" client={reader.client} session={reader.session} initialSummary={board.summary}/>:null):
   page==='rides'?rows.map(board=>board.kind==='rides'?<CaptainRidesPanel key="rides" rides={board.rides} busy={busy} commit={commit} client={reader.client} session={reader.session}/>:null):
   page==='shopping'?(reader.scope?<CaptainShoppingGroups key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>:null):
   page==='parcels'?rows.map(board=>board.kind==='parcels'?<CaptainParcelsPanel key="parcels" parcels={board.parcels} busy={busy} commit={commit} client={reader.client} session={reader.session}/>:null):
   page==='vehicle'?rows.map(board=>board.kind==='vehicle'?
   <VehiclePanel key="vehicle" client={reader.client} session={reader.session} initialOpenReminder={openReminder}/>:null):
   page==='mission'?rows.map(board=>board.kind==='mission'?
    <Dispatch key="dispatch" board={board} send={send} busy={busy} commit={commit} session={reader.session} client={reader.client} refreshBoard={reader.refresh}
     onReminder={()=>{setPage('vehicle');setOpenReminder(true)}}/>:null):null}/>;
}

function CaptainServiceReader({client,session,onService,children}:{
 client:import('@bthwani/ui/delivery-board').Client;session:Session|undefined;
 onService:(value:CaptainService|undefined)=>void;children:React.ReactNode;
}){
 useEffect(()=>{
  let current=true;
  onService(undefined);
  if(session)void client.availability(session).then(value=>{if(current)onService(value.service)}).catch(()=>{});
  return ()=>{current=false};
 },[client,session,onService]);
 return <>{children}</>;
}

function CaptainAccountEntry({client,session,scope,section,onSection}:{
 client:import('@bthwani/ui/delivery-board').Client;session:Session;scope:string|undefined;
 section:AccountSection|null;onSection:(section:AccountSection|null)=>void;
}){
 if(section)return <Stack gap="md">
  {section==='service'?<CaptainServicePanel client={client} session={session}/>:null}
  {section==='wallet'&&scope?<WalletChangePanel key={scope} walletOwner="captain" scope={scope} client={client} session={session}/>:null}
  {section==='shifts'?<CaptainShiftsCard client={client} session={session}/>:null}
  {section==='appeals'?<CaptainAppealsPanel client={client} session={session}/>:null}
  {section==='security'?<SectionTitle>الأمان والإشعارات</SectionTitle>:null}
 </Stack>;
 return <Stack gap="sm">
  <AccountMenuRow icon="briefcase" label="نشاط الكابتن" onPress={()=>onSection('service')}/>
  <AccountMenuRow icon="credit-card" label="تغيير محفظة الدفع" onPress={()=>onSection('wallet')} disabled={!scope}/>
  <AccountMenuRow icon="clock" label="مناوبات العمل" onPress={()=>onSection('shifts')}/>
  <AccountMenuRow icon="message-square" label="الاعتراضات على القرارات والتقييمات" onPress={()=>onSection('appeals')}/>
  <AccountAppearanceRow/>
  <AccountMenuRow icon="shield" label="الأمان والإشعارات" onPress={()=>onSection('security')}/>
 </Stack>;
}
