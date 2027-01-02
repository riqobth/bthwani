import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {StoreSupportReadHistory} from './StoreSupportReadHistory';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {isDefiniteWriteRejection,StoreSupportRequestError,parseIntegerInput,type productClient,type Session,
 type StoreSupportAccessPage,type GrantStoreSupportInput,type RevokeStoreSupportInput} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;storeId:number;blocked:boolean};
type Command={kind:'grant';input:GrantStoreSupportInput}|{kind:'revoke';grantId:number;input:RevokeStoreSupportInput};
function validCommand(v:unknown):v is Command{
 if(!v||typeof v!=='object')return false;
 const c=v as Command;
 const positive=(n:unknown)=>typeof n==='number'&&Number.isSafeInteger(n)&&n>0;
 const uuid=(s:unknown)=>typeof s==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(s)&&s!=='00000000-0000-0000-0000-000000000000';
 if(!c.input||!uuid(c.input.requestId)||typeof c.input.reason!=='string'||!c.input.reason.trim()||c.input.reason.length>240)return false;
 return c.kind==='grant'?positive(c.input.caseId)&&positive(c.input.supportPersonId)&&
  Number.isSafeInteger(c.input.ttlSeconds)&&c.input.ttlSeconds>=60&&c.input.ttlSeconds<=14400:
  c.kind==='revoke'&&positive(c.grantId)&&positive(c.input.expectedRevision);
}
function slotFor({client,session,storeId}:Props){
 const scope=client.context(session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{return createCommandSlot<Command>({prefix:'bthwani.merchant.store-support.v1.',scope,entityKey:storeId,
  storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
  environment:Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''),
  validate:validCommand,requestId:v=>v.input.requestId});}catch{return null}
}
export function StoreSupportPanel(props:Props){
 return <Editor key={`${props.client.context(props.session)}:${props.storeId}`} {...props}/>;
}
function Editor(props:Props){
 const {client,session,storeId,blocked}=props;
 const formatDate=useProductDateTime();
 // biome-ignore lint/correctness/useExhaustiveDependencies: scoped editor remounts when account or Store changes.
 const slot=useMemo(()=>slotFor(props),[]);
 const [open,setOpen]=useState(false),[page,setPage]=useState<StoreSupportAccessPage>();
 const [cursors,setCursors]=useState<{beforeRequest?:number;beforeGrant?:number}>({});
 const [pending,setPending]=useState<Command|'unavailable'|null>(()=>slot?.read()??null);
 const [caseId,setCaseId]=useState<number>(),[worker,setWorker]=useState(''),[ttl,setTtl]=useState(900),[manualCase,setManualCase]=useState('');
 const [reason,setReason]=useState(''),[revoke,setRevoke]=useState<{id:number;revision:number}>();
 const [confirm,setConfirm]=useState(false),[message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [version,setVersion]=useState(0);
 const writing=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Version explicitly refreshes the current page.
 useEffect(()=>{
  if(!open)return;
  let live=true;setPage(undefined);
  void client.listStoreSupportAccess(session,storeId,cursors.beforeRequest,cursors.beforeGrant)
   .then(v=>{if(live)setPage(v)}).catch(()=>{if(live)setMessage('تعذّر تحميل حالات الدعم. أعد المحاولة.')});
  return ()=>{live=false};
 },[client,session,storeId,open,cursors,version]);
 const workerId=parseIntegerInput(worker,1,9007199254740991);
 const validReason=!!reason.trim()&&Array.from(reason.trim()).length<=240&&Array.from(reason).every(c=>{const n=c.charCodeAt(0);return n>=32&&n!==127});
 async function submit(){
  if(writing.current||blocked||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   if(!confirm||!supportsMerchantRequestId()||!validReason)return;
   if(revoke)command={kind:'revoke',grantId:revoke.id,input:{requestId:merchantRequestId(),expectedRevision:revoke.revision,reason:reason.trim()}};
   else if(caseId&&workerId)command={kind:'grant',input:{requestId:merchantRequestId(),caseId,supportPersonId:workerId,ttlSeconds:ttl,reason:reason.trim()}};
   if(!command||!slot.write(command)){setMessage('تعذّر حفظ الطلب للاستعادة.');return}
   setPending(command);
  }
  writing.current=true;setBusy(true);setMessage('');
  try{
   if(command.kind==='grant')await client.grantStoreSupportAccess(session,storeId,command.input);
   else await client.revokeStoreSupportAccess(session,storeId,command.grantId,command.input);
   slot.remove(command.input.requestId);setPending(slot.read());setConfirm(false);setRevoke(undefined);
   setCaseId(undefined);setManualCase('');setWorker('');setReason('');setVersion(v=>v+1);setMessage('تم تسجيل الإجراء.');
  }catch(e){
   if(isDefiniteWriteRejection(e)&&(!pending||(e instanceof StoreSupportRequestError&&e.requestFenced))){slot.remove(command.input.requestId);setPending(slot.read());setConfirm(false);setVersion(v=>v+1);
    setMessage('تعذّر تنفيذ الطلب. راجع الحالة الحالية.');}
   else setMessage('لم تتأكد النتيجة. أعد محاولة الطلب نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm">
  <Stack alignSelf="flex-start">
   <Button compact variant="tonal" expanded={open} onPress={()=>setOpen(v=>!v)}>وصول الدعم المؤقت</Button>
  </Stack>
  {open?<>
   <Body>راجع طلبات موظفي الدعم أو أدخل رقم حالة معروفًا. يشمل الوصول حالة الطلب وأصنافه وكمياتها للمدة المحددة.</Body>
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   {pending?<Button disabled={busy||pending==='unavailable'} onPress={()=>void submit()}>استعادة نتيجة الطلب نفسه</Button>:null}
   <Button compact variant="secondary" disabled={busy} onPress={()=>{setCursors({});setVersion(v=>v+1);setMessage('')}}>تحديث حالات الدعم</Button>
   {page&&!pending?<>
    <Field label="رقم حالة لمنح مباشر" value={manualCase} onChangeText={v=>{setManualCase(v);setCaseId(parseIntegerInput(v,1,9007199254740991)??undefined);setRevoke(undefined);setConfirm(false)}} disabled={busy||blocked||confirm}/>
    {page.requests.map(c=><Button key={c.requestId} variant={caseId===c.caseId?'primary':'secondary'} disabled={busy||blocked}
     onPress={()=>{setCaseId(c.caseId);setManualCase('');setWorker(String(c.supportPersonId));setRevoke(undefined);setConfirm(false);setReason('')}}>{`حالة #${c.caseId} · طلب #${c.orderId} · الدعم #${c.supportPersonId}`}</Button>)}
    {!page.requests.length?<Body>لا توجد طلبات وصول في هذه الصفحة.</Body>:null}
    {page.nextRequestId?<Button compact variant="secondary" onPress={()=>setCursors(v=>({...v,beforeRequest:page.nextRequestId??undefined}))}>طلبات وصول أقدم</Button>:null}
    {page.grants.map(g=><Stack key={g.id} gap="xs" padding="sm" background="surface" radius="card">
     <Body>{`حالة #${g.caseId} · الدعم #${g.supportPersonId} · ${g.state==='active'?'ساري':g.state==='revoked'?'مسحوب':'منتهٍ'}`}</Body>
     <Body>{`متجر #${storeId} · ينتهي ${formatDate(g.expiresAt)}`}</Body>
     <Body>{g.reason}</Body>
     <StoreSupportReadHistory client={client} session={session} storeId={storeId} grantId={g.id}/>
     {g.state==='active'?<Button compact variant="secondary" disabled={busy||blocked} onPress={()=>{setRevoke({id:g.id,revision:g.revision});setCaseId(undefined);setConfirm(false);setReason('')}}>سحب الوصول</Button>:null}
    </Stack>)}
    {page.nextGrantId?<Button variant="secondary" onPress={()=>setCursors(v=>({...v,beforeGrant:page.nextGrantId??undefined}))}>صلاحيات أقدم</Button>:null}
    {caseId&&!revoke?<>
     <Field label="معرّف موظف الدعم" value={worker} onChangeText={setWorker} disabled={confirm||busy}/>
     <Body>مدة الوصول</Body>
     <Stack gap="xs">{[300,900,3600].map(n=><Button key={n} selected={ttl===n} disabled={confirm||busy}
      variant={ttl===n?'primary':'secondary'} onPress={()=>setTtl(n)}>{n===300?'5 دقائق':n===900?'15 دقيقة':'ساعة'}</Button>)}</Stack>
    </>:null}
    {caseId||revoke?<>
     <Field label="سبب الإجراء" value={reason} onChangeText={setReason} disabled={confirm||busy}/>
     {confirm?<><Body>{revoke?'سيُسحب الوصول فورًا.':`ستُمنح صلاحية قراءة حالة الطلب وأصنافه وكمياتها، للحالة #${caseId} للموظف #${workerId} لمدة ${ttl/60} دقيقة في المتجر #${storeId}.`}</Body>
      <Button disabled={busy||blocked} onPress={()=>void submit()}>تأكيد الإجراء</Button>
      <Button compact variant="secondary" onPress={()=>setConfirm(false)}>رجوع</Button></>:
      <Button disabled={busy||blocked||!validReason||(!revoke&&!workerId)||!supportsMerchantRequestId()} onPress={()=>setConfirm(true)}>مراجعة الإجراء</Button>}
    </>:null}
   </>:null}
  </>:null}
 </Stack>;
}
