import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {browserPayoutTabId,PayoutTabUnavailableError,withAbandonedPayoutTab} from '../../../shared/finance/payout-tab';
import {formatMoney,parseMoneyInput,isNonNilUuid,ServiceError,type productClient,type Session,type SyntheticMerchantPayoutInput,type SyntheticMerchantPayoutReceipt,type SyntheticMerchantPayoutDestination,type SyntheticProvider} from '@bthwani/api-client';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '../../components/primitives';

type Client=ReturnType<typeof productClient>;
type PayoutReceipt=Omit<SyntheticMerchantPayoutReceipt,'merchantId'>;
type Balance={currency:string;balanceMinor:number;confirmedMinor?:number;codReservedMinor?:number};
export type PayoutWorkflow={
 role:'merchant'|'captain';
 balances:(client:Client,session:Session)=>Promise<Balance[]>;
 destinations:(client:Client,session:Session)=>Promise<SyntheticMerchantPayoutDestination[]>;
 list:(client:Client,session:Session)=>Promise<PayoutReceipt[]>;
 get:(client:Client,session:Session,id:string)=>Promise<PayoutReceipt>;
 request:(client:Client,session:Session,input:SyntheticMerchantPayoutInput)=>Promise<PayoutReceipt>;
 cancel:(client:Client,session:Session,id:string)=>Promise<{requestId:string;cancelled:boolean}>;
};
type Intent=SyntheticMerchantPayoutInput & {cancelRequested?:true};
type Checkpoint={key:string;intent:Intent};
const providers=['synthetic-a','synthetic-b'] as const;
const labels:Record<SyntheticMerchantPayoutReceipt['status'],string>={
 pending:'بانتظار مراجعة المالية',approved:'معتمد وبانتظار تأكيد المزود',
 confirmed:'تم تأكيد التحويل',failed:'فشل التحويل وأُعيد المبلغ إلى الرصيد المتاح',rejected:'رُفض الطلب وأُعيد المبلغ إلى الرصيد المتاح',
};
const web=Platform.OS==='web';
const deviceOnly={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]),c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
function storageKey(scope:string,role:PayoutWorkflow['role']){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return `bthwani.${role}-payout.v1.${scope}.${environment}`;
}
function requestKey(base:string,requestId:string,tabId:string){
 return web?`${base}.tab.${tabId}.request.${requestId}`:base;
}
function readFirstCheckpoint(base:string,tabId:string):Checkpoint|undefined{
 const legacy=readIntent(base);
 if(!web)return legacy?{key:base,intent:legacy}:undefined;
 // Adopt old browser checkpoints into this tab before removing their old keys.
 const legacyKeys:string[]=[];
 const oldPrefix=`${base}.request.`;
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(oldPrefix))legacyKeys.push(key);
 }
 if(legacy)legacyKeys.unshift(base);
 for(const key of legacyKeys){
  const intent=readIntent(key);
  if(!intent)continue;
  if(key!==base&&key!==`${oldPrefix}${intent.requestId}`)throw new Error('Invalid payout checkpoint key');
  const owned=requestKey(base,intent.requestId,tabId);
  if(!readIntent(owned))saveIntent(owned,intent);
  saveIntent(key);
 }
 const prefix=`${base}.tab.${tabId}.request.`,keys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(prefix))keys.push(key);
 }
 for(const key of keys.sort((a,b)=>a<b?-1:a>b?1:0)){
  const intent=readIntent(key);
  if(!intent)continue;
  if(key!==requestKey(base,intent.requestId,tabId))throw new Error('Invalid payout checkpoint key');
  return {key,intent};
 }
 return undefined;
}
function readIntent(key:string):Intent|undefined{
 const raw=web?globalThis.localStorage.getItem(key):SecureStore.getItem(key,deviceOnly);
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!value||typeof value!=='object')throw new Error('Invalid payout checkpoint');
 const v=value as Partial<Intent>;
 if(!isNonNilUuid(v.requestId)||v.requestId!==v.requestId.toLowerCase()||
  !providers.some(p=>p===v.provider)||typeof v.bindingVersion!=='number'||!Number.isSafeInteger(v.bindingVersion)||v.bindingVersion<0||typeof v.currency!=='string'||!/^[A-Z]{3}$/.test(v.currency)||
  typeof v.amountMinor!=='number'||!Number.isSafeInteger(v.amountMinor)||v.amountMinor<=0||
  (v.cancelRequested!==undefined&&v.cancelRequested!==true))
  throw new Error('Invalid payout checkpoint');
 return {requestId:v.requestId,provider:v.provider as SyntheticProvider,currency:v.currency,amountMinor:v.amountMinor,
  bindingVersion:v.bindingVersion,...(v.cancelRequested?{cancelRequested:true as const}:{})};
}
function saveIntent(key:string,intent?:Intent){
 if(web){
  if(intent)globalThis.localStorage.setItem(key,JSON.stringify(intent));else globalThis.localStorage.removeItem(key);
 }else SecureStore.setItem(key,intent?JSON.stringify(intent):'',deviceOnly);
}
async function recoverAbandonedCheckpoint(base:string,tabId:string):Promise<boolean>{
 if(!web||!navigator.locks)return false;
 const prefix=`${base}.tab.`,keys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(prefix))keys.push(key);
 }
 for(const key of keys.sort((a,b)=>a<b?-1:a>b?1:0)){
  const suffix=key.slice(prefix.length),match=/^([a-f0-9-]{36})\.request\.([a-f0-9-]{36})$/.exec(suffix);
  if(!match||match[1]===tabId||!isNonNilUuid(match[1])||!isNonNilUuid(match[2]))continue;
  const recovered=await withAbandonedPayoutTab(match[1],()=>{
   const intent=readIntent(key);
   if(!intent)return false;
   if(intent.requestId!==match[2])throw new Error('Invalid payout checkpoint key');
   const owned=requestKey(base,intent.requestId,tabId);
   if(!readIntent(owned))saveIntent(owned,intent);
   saveIntent(key);
   return true;
  });
  if(recovered)return true;
 }
 return false;
}
function matches(row:PayoutReceipt,intent:SyntheticMerchantPayoutInput){
 return row.requestId===intent.requestId&&row.provider===intent.provider&&row.currency===intent.currency&&row.amountMinor===intent.amountMinor&&row.bindingVersion===intent.bindingVersion;
}

export function PayoutPanel({client,session,scope,workflow}:{client:Client;session:Session;scope:string;workflow:PayoutWorkflow}){
 const [rows,setRows]=useState<PayoutReceipt[]>([]);
 const [wallets,setWallets]=useState<Balance[]>([]);
 const [destinations,setDestinations]=useState<SyntheticMerchantPayoutDestination[]>([]);
 const [checkpoint,setCheckpoint]=useState<Checkpoint>();
 const intent=checkpoint?.intent;
 const [provider,setProvider]=useState<SyntheticProvider>('synthetic-a');
 const [currency,setCurrency]=useState('');
 const [amount,setAmount]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [ready,setReady]=useState(false),[busy,setBusy]=useState(false);
 const [error,setError]=useState(''),[notice,setNotice]=useState('');
 const [attempt,setAttempt]=useState(0);
 const current=useRef(false),running=useRef(false),refreshDeferred=useRef(false);
 const tab=useRef('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt reloads the account and its saved request.
 useEffect(()=>{
  let live=true;current.current=true;setReady(false);setBusy(true);setError('');
  // Drop the previous authorized projection while checking the current session.
  // Durable checkpoints remain in storage and are recovered only after fresh reads.
  setRows([]);setWallets([]);setDestinations([]);setCheckpoint(undefined);setConfirmed(false);
  async function restore(){
   try{
    const base=storageKey(scope,workflow.role);
    const tabId=web?await browserPayoutTabId():'';
    if(!live)return;
    tab.current=tabId;
    const [payouts,balances,targets]=await Promise.all([
     workflow.list(client,session),workflow.balances(client,session),workflow.destinations(client,session),
    ]);
    let saved=readFirstCheckpoint(base,tabId);
    const recovered:PayoutReceipt[]=[];
    while(saved&&live){
     let found:PayoutReceipt|undefined;
     try{found=await workflow.get(client,session,saved.intent.requestId);}
     catch(cause){if(!(cause instanceof ServiceError&&cause.status===404))throw cause;}
     if(!live)return;
     if(!found)break;
     if(!matches(found,saved.intent))throw new Error('Conflicting payout checkpoint');
     recovered.push(found);
     saveIntent(saved.key);
     saved=readFirstCheckpoint(base,tabId);
    }
    if(!live)return;
    setCheckpoint(saved);
    setRows([...recovered,...payouts.filter(p=>!recovered.some(r=>r.requestId===p.requestId))]);
    setWallets(balances);setDestinations(targets);setConfirmed(false);
    setProvider(old=>targets.some(t=>t.provider===old)?old:targets[0]?.provider??old);
    setCurrency(old=>balances.some(w=>w.currency===old)?old:balances[0]?.currency??'');
    setReady(true);
   }catch(cause){
    if(live)setError(cause instanceof PayoutTabUnavailableError
     ?'يتطلب السحب متصفحًا يدعم عزل علامات التبويب عبر اتصال آمن HTTPS. افتح الصفحة في متصفح مدعوم ثم أعد التحميل.'
     :'تعذّر تحميل السحب أو استعادة الطلب المحفوظ. أعد التحقق.');
   }finally{if(live)setBusy(false);}
  }
  void restore();
  return ()=>{live=false;current.current=false;};
 },[client,session,scope,workflow,attempt]);
 // A different tab may save or resolve a request while this screen is open.
 useEffect(()=>{
  if(!web)return;
  const base=storageKey(scope,workflow.role);
  const onStorage=(event:StorageEvent)=>{
   if(event.storageArea!==localStorage||
    (event.key!==null&&event.key!==base&&!event.key.startsWith(`${base}.request.`)&&
     !event.key.startsWith(`${base}.tab.${tab.current}.request.`)))return;
   if(running.current)refreshDeferred.current=true;
   else setAttempt(n=>n+1);
  };
  window.addEventListener('storage',onStorage);
  return ()=>window.removeEventListener('storage',onStorage);
 },[scope,workflow.role]);
 function refresh(){setAttempt(n=>n+1);}
 function finishAction(){
  running.current=false;
  if(current.current){
   setBusy(false);
   if(refreshDeferred.current){refreshDeferred.current=false;refresh();}
  }
 }
 async function recoverPrevious(){
  if(!ready||running.current||intent)return;
  running.current=true;setBusy(true);setError('');setNotice('');
  try{
   const recovered=await recoverAbandonedCheckpoint(storageKey(scope,workflow.role),tab.current);
   if(!current.current)return;
   if(recovered)refresh();
   else setNotice('لا يوجد طلب محفوظ من علامة تبويب مغلقة للاستعادة.');
  }catch{if(current.current)setError('تعذّرت استعادة الطلب المحفوظ.');}
  finally{finishAction();}
 }
 const destination=destinations.find(d=>d.provider===provider);
 const available=wallets.find(w=>w.currency===currency)?.balanceMinor??0;
 const parsed=parseMoneyInput(amount,currency);
 async function submit(){
  if(!ready||running.current||intent?.cancelRequested)return;
  if(!intent&&(parsed===null||parsed<=0||parsed>available||!destination||!confirmed)){
   setError('أدخل مبلغًا ضمن الرصيد المتاح وأكد طلب السحب.');return;
  }
  const command:SyntheticMerchantPayoutInput=intent?{requestId:intent.requestId,provider:intent.provider,currency:intent.currency,amountMinor:intent.amountMinor,bindingVersion:intent.bindingVersion}:
   {requestId:uuid.v4(),provider,currency,amountMinor:parsed as number,bindingVersion:destination?.bindingVersion as number};
  running.current=true;setBusy(true);setError('');setNotice('');
  let first=!intent;
  let key:string|undefined;
  try{
   const base=storageKey(scope,workflow.role);
   if(!intent&&readFirstCheckpoint(base,tab.current)){refresh();return;}
   key=checkpoint?.key??requestKey(base,command.requestId,tab.current);
   if(!intent){saveIntent(key,command);setCheckpoint({key,intent:command});}
   let result:PayoutReceipt;
   if(intent){
    try{result=await workflow.get(client,session,command.requestId);}
    catch(cause){
     if(!(cause instanceof ServiceError&&cause.status===404))throw cause;
     first=false;
     result=await workflow.request(client,session,command);
    }
   }else result=await workflow.request(client,session,command);
   if(!current.current)return;
   if(!matches(result,command))throw new Error('Conflicting payout result');
   setRows(old=>[result,...old.filter(row=>row.requestId!==result.requestId)]);
   saveIntent(key);setCheckpoint(undefined);setAmount('');setConfirmed(false);
   setNotice('سُجّل طلب السحب. تابع حالته هنا.');
   refresh();
  }catch(cause){
   if(!current.current)return;
   if(first&&cause instanceof ServiceError&&[400,409].includes(cause.status)){
    try{if(key)saveIntent(key);setCheckpoint(undefined);setConfirmed(false);}
    catch{setError('تعذّر حذف الطلب المحفوظ. تحقق من حالته.');return;}
    setError('تعذّر تسجيل الطلب. حدّث الرصيد وراجع المبلغ والوجهة.');refresh();
   }else setError('لم تتضح نتيجة الطلب. تحقق من الطلب المحفوظ قبل إرسال طلب آخر.');
  }finally{finishAction();}
 }
 async function cancel(){
  if(!intent||!checkpoint||!ready||running.current)return;
  const command:Intent={...intent,cancelRequested:true};
  running.current=true;setBusy(true);setError('');setNotice('');
  try{
   const key=checkpoint.key;
   // Keep the cancellation intent across a lost response or a restarted app.
   saveIntent(key,command);setCheckpoint({key,intent:command});
   const result=await workflow.cancel(client,session,command.requestId);
   if(!current.current)return;
   if(result.cancelled){
    saveIntent(key);setCheckpoint(undefined);setAmount('');setConfirmed(false);
    setNotice('أُلغي الطلب المحفوظ. لن يُرسل هذا المرجع مرة أخرى.');
   }else{
    const receipt=await workflow.get(client,session,command.requestId);
    if(!current.current)return;
    if(!matches(receipt,command))throw new Error('Conflicting payout result');
    setRows(old=>[receipt,...old.filter(row=>row.requestId!==receipt.requestId)]);
    saveIntent(key);setCheckpoint(undefined);setAmount('');setConfirmed(false);
    setNotice('كان الطلب مسجلًا بالفعل. تم استرجاع حالته.');
   }
   refresh();
  }catch{
   if(current.current)setError('لم تتضح نتيجة الإلغاء. تحقق من الإلغاء بالمرجع نفسه قبل بدء طلب آخر.');
  }finally{finishAction();}
 }
 return <Stack gap="lg">
  <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
   <SectionTitle>طلب سحب المستحقات التجريبية</SectionTitle>
   <Body color="muted">{workflow.role==='merchant'?'يُحجز المبلغ من رصيد حساب التاجر عند الطلب.':'يُحجز المبلغ من أرباح الكابتن المؤكدة المتاحة عند الطلب.'} تراجع المالية الطلب قبل التحويل إلى المحفظة المعتمدة.</Body>
   {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
   {notice?<Body role="status">{notice}</Body>:null}
   {ready&&intent?<>
    <Body>طلب محفوظ للتحقق · {intent.requestId}</Body>
    <Body>{formatMoney(intent.amountMinor,intent.currency)}</Body>
    {intent.cancelRequested?<Button variant="primary" disabled={busy||!ready} onPress={()=>void cancel()}>التحقق من إلغاء الطلب نفسه</Button>:<>
     <Button variant="primary" disabled={busy||!ready} onPress={()=>void submit()}>التحقق من طلب السحب نفسه</Button>
     <Button disabled={busy||!ready} onPress={()=>void cancel()}>إلغاء الطلب المحفوظ</Button>
    </>}
   </>:ready&&wallets.length>0?<>
    <Body>المزود التجريبي</Body>
    <Stack flexDirection="row" gap="xs">
     {destinations.map(({provider:p})=><Button key={p} selected={p===provider} disabled={busy} onPress={()=>{setProvider(p);setConfirmed(false);}}>{p==='synthetic-a'?'المزود التجريبي A':'المزود التجريبي B'}</Button>)}
    </Stack>
    {destination?<Body>المحفظة المعتمدة {destination.walletReference} · النسخة {destination.bindingVersion}</Body>:<Body color="muted">لا توجد محفظة معتمدة لهذا المزود.</Body>}
    <Body>العملة</Body>
    <Stack flexDirection="row" gap="xs">
     {[...new Set(wallets.map(w=>w.currency))].map(c=><Button key={c} selected={currency===c} disabled={busy} onPress={()=>{setCurrency(c);setAmount('');setConfirmed(false);}}>{c}</Button>)}
    </Stack>
    {workflow.role==='captain'&&wallets.find(w=>w.currency===currency)?<>
     <Body>الأرباح المؤكدة المتبقية {formatMoney(wallets.find(w=>w.currency===currency)?.confirmedMinor??0,currency)}</Body>
     <Body>محجوز للعهدة النقدية {formatMoney(wallets.find(w=>w.currency===currency)?.codReservedMinor??0,currency)}</Body>
    </>:null}
    <Body>الرصيد المتاح {formatMoney(available,currency)}</Body>
    <Field label="مبلغ السحب" value={amount} keyboardType="decimal-pad" onChangeText={v=>{setAmount(v);setConfirmed(false);}} disabled={busy}/>
    <Button selected={confirmed} disabled={busy} onPress={()=>setConfirmed(v=>!v)}>أؤكد طلب سحب المبلغ إلى المحفظة المعتمدة</Button>
    <Button variant="primary" disabled={busy||!destination||!confirmed||parsed===null||parsed<=0||parsed>available} onPress={()=>void submit()}>{busy?'جارٍ الإرسال…':'إرسال طلب السحب'}</Button>
   </>:ready?<Body color="muted">لا يوجد رصيد متاح للسحب.</Body>:null}
   <Button disabled={busy} onPress={refresh}>تحديث طلبات السحب</Button>
   {web&&navigator.locks&&ready&&!intent?<Button disabled={busy} onPress={()=>void recoverPrevious()}>استعادة طلب من علامة تبويب مغلقة</Button>:null}
  </Stack>
  <Stack gap="md">
   <SectionTitle>طلبات السحب</SectionTitle>
   {ready&&!rows.length?<Body color="muted">لا توجد طلبات سحب.</Body>:null}
   {ready&&rows.map(row=><Stack key={row.requestId} background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="xs">
    <Body emphasis="strong">{formatMoney(row.amountMinor,row.currency)}</Body>
    <Body role="status">{labels[row.status]}</Body>
    <Body>المرجع {row.requestId}</Body>
    <Body color="muted">{row.provider} · {row.walletReference} · النسخة {row.bindingVersion}</Body>
    {row.reason?<Body>ملاحظة المالية {row.reason}</Body>:null}
   </Stack>)}
  </Stack>
 </Stack>;
}
