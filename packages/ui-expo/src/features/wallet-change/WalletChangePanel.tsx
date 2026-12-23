import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {ServiceError,isNonNilUuid,type productClient,type Session,type SyntheticProvider} from '@bthwani/api-client';
import {Body,Button,Field,SectionTitle,Stack} from '../../components';

type Client=ReturnType<typeof productClient>;
type Receipt=Awaited<ReturnType<Client['customerWalletChange']>>;
type Intent={requestId:string;provider:SyntheticProvider;walletReference:string};
type Props={client:Client;session:Session;scope:string;walletOwner?:'customer'|'merchant'|'captain'};
type ByProvider<T>=Partial<Record<SyntheticProvider,T>>;
const providers=['synthetic-a','synthetic-b'] as const;
const deviceOnly={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const web=Platform.OS==='web';
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),value=>value.charCodeAt(0).toString(16).padStart(4,'0')).join('');
const labels:Record<Receipt['status'],string>={
 pending:'بانتظار تحقق فريق المالية',approved:'اعتُمد التغيير',rejected:'رُفض التغيير',
};
const providerLabel=(p:SyntheticProvider)=>p==='synthetic-a'?'المزود التجريبي A':'المزود التجريبي B';
function keyFor(scope:string,provider:SyntheticProvider,role:NonNullable<Props['walletOwner']>){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return `${role==='customer'?'bthwani.wallet-change.v1':role==='merchant'?'bthwani.merchant-wallet-change.v1':'bthwani.captain-wallet-change.v1'}.${scope}.${provider}.${environment}`;
}
function readIntent(key:string,provider:SyntheticProvider):Intent|undefined{
 const raw=web?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,deviceOnly);
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!value||typeof value!=='object')throw new Error('Invalid wallet checkpoint');
 const v=value as Partial<Intent>;
 if(!isNonNilUuid(v.requestId)||v.provider!==provider||!isNonNilUuid(v.walletReference))
  throw new Error('Invalid wallet checkpoint');
 return {requestId:v.requestId,provider,walletReference:v.walletReference};
}
function saveIntent(key:string,intent:Intent|undefined){
 if(web){
  if(intent)globalThis.sessionStorage.setItem(key,JSON.stringify(intent));
  else globalThis.sessionStorage.removeItem(key);
 }else SecureStore.setItem(key,intent?JSON.stringify(intent):'',deviceOnly);
}

export function WalletChangePanel({client,session,scope,walletOwner:role='customer'}:Props){
 const [provider,setProvider]=useState<SyntheticProvider>('synthetic-a');
 const [wallet,setWallet]=useState('');
 const [intents,setIntents]=useState<ByProvider<Intent>>({});
 const [receipts,setReceipts]=useState<ByProvider<Receipt>>({});
 const [error,setError]=useState('');
 const [ready,setReady]=useState(false);
 const [busy,setBusy]=useState(false);
 const [confirmed,setConfirmed]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const active=useRef(false),running=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt retries restoration and server readback.
 useEffect(()=>{
  let current=true;
  active.current=true;setReady(false);setBusy(true);setError('');
  async function restore(){
   try{
    const saved:ByProvider<Intent>={};
    for(const p of providers){
     const intent=readIntent(keyFor(scope,p,role),p);
     if(intent)saved[p]=intent;
    }
    const [rows,...lookups]=await Promise.all([
     (role==='merchant'?client.merchantWalletChanges(session):role==='captain'?client.captainWalletChanges(session):client.customerWalletChanges(session)),
     ...providers.map(async p=>{
      const intent=saved[p];
      if(!intent)return undefined;
      try{return await (role==='merchant'?client.merchantWalletChange(session,intent.requestId):role==='captain'?client.captainWalletChange(session,intent.requestId):client.customerWalletChange(session,intent.requestId));}
      catch(cause){if(cause instanceof ServiceError&&cause.status===404)return undefined;throw cause;}
     }),
    ]);
    if(!current)return;
    const found:ByProvider<Receipt>={};
    lookups.forEach((receipt,i)=>{
     const p=providers[i];
     if(p&&receipt){
      if(receipt.provider!==p||receipt.walletReference!==saved[p]?.walletReference)
       throw new Error('Conflicting wallet checkpoint');
      // A durable lookup resolves this local command. The provider's latest
      // server result takes precedence over an older local receipt.
      saveIntent(keyFor(scope,p,role),undefined);
      delete saved[p];found[p]=receipt;
     }
    });
    for(const row of rows){
     const p=row.provider;
     const local=found[p];
     if(saved[p]?.requestId===row.requestId&&saved[p]?.walletReference===row.walletReference){
      saveIntent(keyFor(scope,p,role),undefined);delete saved[p];
     }
     // A later by-ID read can observe a terminal transition after the list
     // snapshot. Never regress that same request to pending.
     found[p]=local?.requestId===row.requestId&&local.status!=='pending'&&row.status==='pending'?local:row;
    }
    setIntents(saved);setReceipts(found);setReady(true);
   }catch{
    if(current)setError('تعذّر تحميل طلبات المحافظ أو استعادة الطلب المحفوظ. أعد المحاولة.');
   }finally{if(current)setBusy(false);}
  }
  void restore();
  return ()=>{current=false;active.current=false;};
 },[scope,attempt,client,session,role]);

 const intent=intents[provider];
 const receipt=receipts[provider];
 async function refresh(){
  setAttempt(n=>n+1);
 }
 async function submit(){
  if(running.current||!ready)return;
  const ref=wallet.trim().toLowerCase();
  if(!intent&&(!isNonNilUuid(ref)||!confirmed)){
   setError('أدخل مرجع محفظة تجريبية صحيحًا وأكد طلب المراجعة.');return;
  }
  const command=intent??{requestId:uuid.v4(),provider,walletReference:ref};
  let notRecorded=!intent;
  running.current=true;setBusy(true);setError('');
  try{
   if(!intent){
    saveIntent(keyFor(scope,provider,role),command);
    setIntents(old=>({...old,[provider]:command}));
   }
   let result:Receipt;
   if(intent){
    try{result=await (role==='merchant'?client.merchantWalletChange(session,command.requestId):role==='captain'?client.captainWalletChange(session,command.requestId):client.customerWalletChange(session,command.requestId));}
    catch(cause){
     if(!(cause instanceof ServiceError)||cause.status!==404)throw cause;
     notRecorded=true;
     result=await (role==='merchant'?client.requestMerchantWalletChange(session,command):role==='captain'?client.requestCaptainWalletChange(session,command):client.requestWalletChange(session,command));
    }
   }else result=await (role==='merchant'?client.requestMerchantWalletChange(session,command):role==='captain'?client.requestCaptainWalletChange(session,command):client.requestWalletChange(session,command));
   if(!active.current)return;
   setReceipts(old=>({...old,[provider]:result}));
   try{
    saveIntent(keyFor(scope,provider,role),undefined);
    setIntents(old=>({...old,[provider]:undefined}));
   }catch{setError('سُجّل الطلب وتعذّر إزالة النسخة المحفوظة. حدّث الحالة للتحقق.');}
  }catch(cause){
   if(!active.current)return;
   if(notRecorded&&cause instanceof ServiceError&&[400,409].includes(cause.status)){
    try{
     saveIntent(keyFor(scope,provider,role),undefined);
     setIntents(old=>({...old,[provider]:undefined}));setConfirmed(false);
    }catch{setError('تعذّر إزالة الطلب المحفوظ من الجهاز.');return;}
    setError(cause.status===409?'يوجد تعارض مع طلب أو محفظة أخرى. حدّث الطلبات قبل المحاولة.':'بيانات طلب التغيير غير صالحة.');
   }else setError('لم تتضح نتيجة الطلب. تحقق من الطلب نفسه قبل إعادة المحاولة.');
  }finally{running.current=false;if(active.current)setBusy(false);}
 }
 function startNew(){
  setReceipts(old=>({...old,[provider]:undefined}));
  setWallet('');setConfirmed(false);setError('');
 }
 return <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
  <SectionTitle>طلب تغيير محفظة الدفع التجريبية</SectionTitle>
  <Body color="muted">يبقى اعتماد محفظتك الحالية حتى يتحقق فريق المالية من ملكية المحفظة الجديدة ويعتمد الطلب.</Body>
  <Stack gap="xs">
   <Body>المزود التجريبي</Body>
   {providers.map(p=><Button key={p} selected={provider===p} disabled={busy} onPress={()=>{
    setProvider(p);setWallet('');setConfirmed(false);setError('');
   }}>{providerLabel(p)}</Button>)}
  </Stack>
  {error?<Body role="alert" color="warning">{error}</Body>:null}
  {!ready&&!busy?<Button onPress={()=>void refresh()}>إعادة تحميل الطلبات</Button>:null}
  {receipt&&<>
   <Body role="status">{labels[receipt.status]}</Body>
   <Body>مرجع الطلب {receipt.requestId}</Body>
   <Body>مرجع المحفظة {receipt.walletReference}</Body>
   {receipt.reason?<Body>ملاحظة المراجعة {receipt.reason}</Body>:null}
   {receipt.version!==null?<Body>نسخة الاعتماد {receipt.version}</Body>:null}
   {receipt.reviewedAt?<Body>وقت المراجعة {new Date(receipt.reviewedAt).toLocaleString('ar')}</Body>:null}
   <Button disabled={busy} onPress={()=>void refresh()}>تحديث الحالة</Button>
   {receipt.status!=='pending'&&!intent?<Button disabled={busy} onPress={startNew}>بدء طلب جديد</Button>:null}
  </>}
  {intent?<>
   <Body color="muted">طلب محلي لم تتضح نتيجته</Body>
   <Body>مرجع الطلب {intent.requestId}</Body>
   <Body>مرجع المحفظة {intent.walletReference}</Body>
   <Button variant="primary" disabled={busy||!ready} onPress={()=>void submit()}>التحقق من الطلب نفسه</Button>
  </>:!receipt&&ready?<>
   <Field label="مرجع المحفظة الجديدة" value={wallet} onChangeText={value=>{setWallet(value);setConfirmed(false);}}
    maxLength={36} autoCapitalize="none" autoCorrect={false} disabled={busy}/>
   <Button selected={confirmed} disabled={busy} onPress={()=>setConfirmed(v=>!v)}>أؤكد طلب مراجعة هذه المحفظة</Button>
   <Button variant="primary" disabled={busy||!confirmed} onPress={()=>void submit()}>{busy?'جارٍ الإرسال…':'إرسال طلب المراجعة'}</Button>
  </>:!receipt?<Body role="status">جارٍ تحميل الطلبات…</Body>:null}
  {intent&&!receipt&&error?<Button disabled={busy} onPress={()=>void refresh()}>تحديث الطلبات</Button>:null}
 </Stack>;
}
