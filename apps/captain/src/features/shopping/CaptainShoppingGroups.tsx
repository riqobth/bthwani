import {uuid} from 'expo';
import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,type productClient,type Session,type ShoppingGroup,type ShoppingGroupDeliveryDetails} from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import {Banner,Body,Button,Card,EmptyState,SectionTitle,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {clearShoppingGroupCommand,shoppingGroupCommand} from '@bthwani/ui-expo/shopping-group-command';

type Props={client:ReturnType<typeof productClient>;session:Session;scope:string};
type Action='accept'|'decline'|'acknowledge'|'return';
type Command={purpose:string;action:Action;group:number;request?:number;body:{commandId:string;revision:number}|{
 commandId:string;groupRevision:number;itemRevision:number}};
const labels:Record<string,string>={offered:'عرض بانتظار ردك',accepted:'مجموعة مقبولة',closed:'مغلقة',cancelled:'ملغاة',declined:'مرفوضة',
 at_hub:'في المركز',release_pending:'بانتظار تأكيد استلامك',in_transit:'في عهدتك',return_pending:'بانتظار استلام المركز',delivered:'تم التسليم',
 returned:'عاد للمركز'};
export function CaptainShoppingGroups({client,session,scope}:Props){
 const theme=useDesignTheme();
 const [groups,setGroups]=useState<ShoppingGroup[]>([]),[before,setBefore]=useState<number>(),[next,setNext]=useState<number|null>(null);
 const [details,setDetails]=useState<ShoppingGroupDeliveryDetails>(),[notice,setNotice]=useState('');
 const [loading,setLoading]=useState(true),[failed,setFailed]=useState(false);
 const [busy,setBusy]=useState(false),[pending,setPending]=useState<Command>();
 const live=useRef(true),writing=useRef(false),generation=useRef(0);
 const load=useCallback(async()=>{
  const n=++generation.current;
  setLoading(true);
  try{
   const page=await client.captainShoppingGroups(session,before);
   if(!live.current||n!==generation.current)return;
   setGroups(page.items);setNext(page.next);setDetails(undefined);setFailed(false);
  }catch{
   if(live.current&&n===generation.current){
    setGroups([]);setDetails(undefined);setFailed(true);setNotice('تعذر تحميل مجموعات التسوق. أعد التحقق.');
   }
  }finally{
   if(live.current&&n===generation.current)setLoading(false);
  }
 },[client,session,before]);
 useEffect(()=>{live.current=true;void load();return()=>{live.current=false;generation.current++}},[load]);
 async function send(c:Command,retry=false){
  if(writing.current)return;
  writing.current=true;setBusy(true);setNotice('');
  try{
   if(c.action==='accept'||c.action==='decline'){
    if(!('revision'in c.body))throw new Error('Invalid command');
    await client.respondShoppingGroup(session,c.group,c.body,c.action);
   }else{
    if(!('groupRevision'in c.body)||!c.request)throw new Error('Invalid command');
    await client.captainShoppingGroupItemAction(session,c.group,c.request,c.body,c.action);
   }
   clearShoppingGroupCommand(scope,c.purpose);
   if(live.current){setPending(undefined);setNotice('تم تسجيل العملية.')}
  }catch(e){
   if(!live.current)return;
   if(e instanceof ServiceError&&[400,403,404,409].includes(e.status)&&!(retry&&e.status===403)){
    clearShoppingGroupCommand(scope,c.purpose);setPending(undefined);setNotice('تغيرت صلاحية العملية أو حالة الطلب. راجع الحالة الحالية.');
   }else{setPending(c);setNotice('لم تتأكد نتيجة العملية. أعد محاولة العملية نفسها.')}
  }finally{
   writing.current=false;if(live.current){setBusy(false);await load()}
  }
 }
 function act(action:Action,g:ShoppingGroup,i?:ShoppingGroup['items'][number]){
  if(pending||writing.current)return;
  const purpose=action+'.'+g.id+'.'+(i?.requestId??0)+'.'+g.revision+'.'+(i?.revision??0);
  try{
   const commandId=shoppingGroupCommand(scope,purpose,()=>uuid.v4());
   const body=i?{commandId,groupRevision:g.revision,itemRevision:i.revision}:{commandId,revision:g.revision};
   void send({purpose,action,group:g.id,request:i?.requestId,body});
  }catch{setNotice('تعذر حفظ هوية العملية على الجهاز. أعد التحقق.')}
 }
 async function show(g:number,r:number){
  if(writing.current)return;
  setBusy(true);setNotice('');setDetails(undefined);
  try{const d=await client.captainShoppingGroupItem(session,g,r);if(live.current)setDetails(d)}
  catch{if(live.current)setNotice('تعذر عرض الوجهة. تحقق من أهلية المركبة وحالة الطلب.')}
  finally{if(live.current)setBusy(false)}
 }
 const disabled=busy||!!pending;
 return <Stack gap="md">
  <SectionTitle>مجموعات التسوق المحلي</SectionTitle>
  <Body color="muted">اقبل المجموعة بعد التحقق من المركبة. أكّد استلام كل غرض من المركز قبل عرض وجهته ورمز تسليمه.</Body>
  {notice?<Banner tone={failed||pending?'warning':'info'} role={failed||pending?'alert':'status'}>{notice}</Banner>:null}
  {pending?<Button disabled={busy} onPress={()=>void send(pending,true)}>إعادة محاولة العملية نفسها</Button>:null}
  <Button disabled={busy||loading} onPress={()=>void load()}>تحديث المجموعات</Button>
  {loading?<Stack gap="sm" testID="captain-shopping-loading">
   <Body role="status" color="muted">جارٍ تحميل مجموعات التسوق…</Body>
   <SkeletonCard lines={2}/>
  </Stack>:!failed&&!groups.length?<EmptyState
   icon={<Feather name="package" size={24} color={theme.accent}/>}
   role="status"
   title="لا توجد مجموعات تسوق في هذه الصفحة"
   description="عندما تُسند لك مجموعة تسوق محلي ستظهر هنا لقبولها وتأكيد استلام أغراضها من المركز."/>:null}
  {groups.map(g=><Card key={g.id} gap="sm">
   <Body emphasis="strong">{'مجموعة '+g.id+' · '+labels[g.state]}</Body>
   <Body color="muted">{'المركبة '+g.vehicleId}</Body>
   {g.state==='offered'?<Stack flexDirection="row" gap="sm">
    <Button variant="primary" disabled={disabled} onPress={()=>act('accept',g)}>قبول المجموعة</Button>
    <Button disabled={disabled} onPress={()=>act('decline',g)}>رفض العرض</Button>
   </Stack>:null}
   {g.items.map(i=><Stack key={i.requestId} gap="xs">
    <Body>{'طلب '+i.requestId+' · '+labels[i.state]}</Body>
    {g.state==='accepted'&&i.state==='release_pending'?<Button disabled={disabled} onPress={()=>act('acknowledge',g,i)}>
     تأكيد استلام الغرض من المركز</Button>:null}
    {g.state==='accepted'&&i.state==='in_transit'?<>
     {details?.requestId===i.requestId?<Stack gap="xs">
      <Body>{details.recipientName+' · '+details.city+' · '+details.serviceArea}</Body>
      <Body>{details.address}</Body><Body emphasis="strong">{'رمز التسليم: '+details.proof}</Body>
      <Body color="muted">اعرض الرمز للعميل عند تسليم الغرض ليؤكده في تطبيقه.</Body>
     </Stack>:<Button disabled={disabled} onPress={()=>void show(g.id,i.requestId)}>عرض الوجهة ورمز التسليم</Button>}
     <Button disabled={disabled} onPress={()=>act('return',g,i)}>بدء إعادة الغرض للمركز</Button>
    </>:null}
   </Stack>)}
  </Card>)}
  <Stack flexDirection="row" gap="sm">
   <Button disabled={busy||before===undefined} onPress={()=>setBefore(undefined)}>أحدث المجموعات</Button>
   <Button disabled={busy||!next} onPress={()=>setBefore(next??undefined)}>مجموعات أقدم</Button>
  </Stack>
 </Stack>;
}
