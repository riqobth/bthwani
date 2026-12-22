import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {formatMoney,parseMoneyInput,isNonNilUuid,ServiceError,type productClient,type Session,type SyntheticMerchantPayoutInput,type SyntheticMerchantPayoutReceipt,type SyntheticMerchantPayoutDestination,type SyntheticProvider,type WalletBalance} from '@bthwani/api-client';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';

type Client=ReturnType<typeof productClient>;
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
function storageKey(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return `bthwani.merchant-payout.v1.${scope}.${environment}`;
}
function requestKey(base:string,requestId:string){
 return web?`${base}.request.${requestId}`:base;
}
function readFirstCheckpoint(base:string):Checkpoint|undefined{
 // The original browser key remains readable for requests saved before per-request keys.
 const legacy=readIntent(base);
 if(legacy)return {key:base,intent:legacy};
 if(!web)return undefined;
 const prefix=`${base}.request.`,keys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(prefix))keys.push(key);
 }
 for(const key of keys.sort()){
  const intent=readIntent(key);
  if(!intent)continue;
  if(key!==requestKey(base,intent.requestId))throw new Error('Invalid payout checkpoint key');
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
function matches(row:SyntheticMerchantPayoutReceipt,intent:SyntheticMerchantPayoutInput){
 return row.requestId===intent.requestId&&row.provider===intent.provider&&row.currency===intent.currency&&row.amountMinor===intent.amountMinor&&row.bindingVersion===intent.bindingVersion;
}

export function MerchantPayoutPanel({client,session,scope}:{client:Client;session:Session;scope:string}){
 const [rows,setRows]=useState<SyntheticMerchantPayoutReceipt[]>([]);
 const [wallets,setWallets]=useState<WalletBalance[]>([]);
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
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt reloads the account and its saved request.
 useEffect(()=>{
  let live=true;current.current=true;setReady(false);setBusy(true);setError('');
  async function restore(){
   try{
    const base=storageKey(scope);
    const [payouts,balances,targets]=await Promise.all([
     client.merchantPayouts(session),client.merchantWallets(session),client.merchantPayoutDestinations(session),
    ]);
    let saved=readFirstCheckpoint(base);
    const recovered:SyntheticMerchantPayoutReceipt[]=[];
    while(saved&&live){
     let found:SyntheticMerchantPayoutReceipt|undefined;
     try{found=await client.merchantPayout(session,saved.intent.requestId);}
     catch(cause){if(!(cause instanceof ServiceError&&cause.status===404))throw cause;}
     if(!live)return;
     if(!found)break;
     if(!matches(found,saved.intent))throw new Error('Conflicting payout checkpoint');
     recovered.push(found);
     saveIntent(saved.key);
     saved=readFirstCheckpoint(base);
    }
    if(!live)return;
    setCheckpoint(saved);
    setRows([...recovered,...payouts.filter(p=>!recovered.some(r=>r.requestId===p.requestId))]);
    setWallets(balances);setDestinations(targets);setConfirmed(false);
    setProvider(old=>targets.some(t=>t.provider===old)?old:targets[0]?.provider??old);
    setCurrency(old=>balances.some(w=>w.currency===old)?old:balances[0]?.currency??'');
    setReady(true);
   }catch{
    if(live)setError('تعذّر تحميل السحب أو استعادة الطلب المحفوظ. أعد التحقق.');
   }finally{if(live)setBusy(false);}
  }
  void restore();
  return ()=>{live=false;current.current=false;};
 },[client,session,scope,attempt]);
 // A different tab may save or resolve a request while this screen is open.
 useEffect(()=>{
  if(!web)return;
  const base=storageKey(scope);
  const onStorage=(event:StorageEvent)=>{
   if(event.storageArea!==localStorage||
    (event.key!==null&&event.key!==base&&!event.key.startsWith(`${base}.request.`)))return;
   if(running.current)refreshDeferred.current=true;
   else setAttempt(n=>n+1);
  };
  window.addEventListener('storage',onStorage);
  return ()=>window.removeEventListener('storage',onStorage);
 },[scope]);
 function refresh(){setAttempt(n=>n+1);}
 function finishAction(){
  running.current=false;
  if(current.current){
   setBusy(false);
   if(refreshDeferred.current){refreshDeferred.current=false;refresh();}
  }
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
   const base=storageKey(scope);
   if(!intent&&readFirstCheckpoint(base)){refresh();return;}
   key=checkpoint?.key??requestKey(base,command.requestId);
   if(!intent){saveIntent(key,command);setCheckpoint({key,intent:command});}
   let result:SyntheticMerchantPayoutReceipt;
   if(intent){
    try{result=await client.merchantPayout(session,command.requestId);}
    catch(cause){
     if(!(cause instanceof ServiceError&&cause.status===404))throw cause;
     first=false;
     result=await client.requestMerchantPayout(session,command);
    }
   }else result=await client.requestMerchantPayout(session,command);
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
   const result=await client.cancelMerchantPayout(session,command.requestId);
   if(!current.current)return;
   if(result.cancelled){
    saveIntent(key);setCheckpoint(undefined);setAmount('');setConfirmed(false);
    setNotice('أُلغي الطلب المحفوظ. لن يُرسل هذا المرجع مرة أخرى.');
   }else{
    const receipt=await client.merchantPayout(session,command.requestId);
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
   <Body color="muted">يُحجز المبلغ من رصيد حساب التاجر عند الطلب. تراجع المالية الطلب قبل التحويل إلى المحفظة المعتمدة.</Body>
   {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
   {notice?<Body role="status">{notice}</Body>:null}
   {intent?<>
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
    <Body>الرصيد المتاح {formatMoney(available,currency)}</Body>
    <Field label="مبلغ السحب" value={amount} keyboardType="decimal-pad" onChangeText={v=>{setAmount(v);setConfirmed(false);}} disabled={busy}/>
    <Button selected={confirmed} disabled={busy} onPress={()=>setConfirmed(v=>!v)}>أؤكد طلب سحب المبلغ إلى المحفظة المعتمدة</Button>
    <Button variant="primary" disabled={busy||!destination||!confirmed||parsed===null||parsed<=0||parsed>available} onPress={()=>void submit()}>{busy?'جارٍ الإرسال…':'إرسال طلب السحب'}</Button>
   </>:ready?<Body color="muted">لا يوجد رصيد متاح للسحب.</Body>:null}
   <Button disabled={busy} onPress={refresh}>تحديث طلبات السحب</Button>
  </Stack>
  <Stack gap="md">
   <SectionTitle>طلبات السحب</SectionTitle>
   {ready&&!rows.length?<Body color="muted">لا توجد طلبات سحب.</Body>:null}
   {rows.map(row=><Stack key={row.requestId} background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="xs">
    <Body emphasis="strong">{formatMoney(row.amountMinor,row.currency)}</Body>
    <Body role="status">{labels[row.status]}</Body>
    <Body>المرجع {row.requestId}</Body>
    <Body color="muted">{row.provider} · {row.walletReference}</Body>
    {row.reason?<Body>ملاحظة المالية {row.reason}</Body>:null}
   </Stack>)}
  </Stack>
 </Stack>;
}
