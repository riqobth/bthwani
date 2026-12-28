import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {useDeviceActionVerification} from '@bthwani/ui/device-action';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui/components';
import {formatMoney,isNonNilUuid,parseMoneyInput,ServiceError,type CaptainTipContext,type CaptainTipKind,type ProductClient,type Session} from '@bthwani/api-client';

type Pending={requestId:string;amountMinor:number;currency:string};
const native=Platform.OS!=='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=native?Array.from(JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]),
 c=>(c.codePointAt(0)??0).toString(16).padStart(6,'0')).join(''):'';
function slot(scope:string,kind:CaptainTipKind,id:number){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(id)||id<1)throw new Error('Invalid tip scope');
 const key=`bthwani.tip.v1.${scope}.${kind}.${id}.${environment}`;
 return {
  read():Pending|undefined{
   const raw=native?SecureStore.getItem(key,options):globalThis.localStorage.getItem(key);
   if(!raw)return undefined;
   const p=JSON.parse(raw) as Pending;
   if(!isNonNilUuid(p.requestId)||!Number.isSafeInteger(p.amountMinor)||p.amountMinor<1||!/^[A-Z]{3}$/.test(p.currency))throw new Error('Invalid tip checkpoint');
   return p;
  },
  write(p:Pending){const raw=JSON.stringify(p);if(native)SecureStore.setItem(key,raw,options);else globalThis.localStorage.setItem(key,raw)},
  clear(){if(native)SecureStore.setItem(key,'',options);else globalThis.localStorage.removeItem(key)},
 };
}

export function CustomerCaptainTip({client,session,scope,kind,id}:{
 client:ProductClient;session:Session;scope:string;kind:CaptainTipKind;id:number
}){
 const verify=useDeviceActionVerification();
 const [context,setContext]=useState<CaptainTipContext>();
 const [pending,setPending]=useState<Pending>();
 const [open,setOpen]=useState(false);
 const [amount,setAmount]=useState('');
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const writing=useRef(false);
 const generation=useRef(0);
 const storage=useCallback(()=>slot(scope,kind,id),[scope,kind,id]);
 const read=useCallback(async()=>{
  const attempt=++generation.current;
  setBusy(true);setMessage('');
  try{
   const result=await client.customerCaptainTip(session,kind,id);
   if(attempt!==generation.current||client.context(session)!==scope)return;
   setContext(result);
   if(result.tip){storage().clear();setPending(undefined)}
  }catch{
   if(attempt===generation.current){setContext(undefined);setMessage('تعذّر التحقق من حالة الإكرامية. أعد المحاولة.')}
  }finally{if(attempt===generation.current)setBusy(false)}
 },[client,session,kind,id,scope,storage]);
 useEffect(()=>{
  try{
   const saved=storage().read();
   if(saved){setPending(saved);setOpen(true);void read()}
  }catch{setOpen(true);setMessage('تعذّر قراءة مرجع الإكرامية المحفوظ. أعد التحقق قبل الإرسال.')}
  return ()=>{generation.current++};
 },[read,storage]);
 async function submit(){
  if(writing.current||!context||context.tip)return;
  const minor=pending?.amountMinor??parseMoneyInput(amount,context.currency);
  if(!minor||minor<1)return;
  writing.current=true;setBusy(true);setMessage('');
  try{
   if(!await verify()){setMessage('لم يكتمل تحقق الجهاز. لم تُرسل الإكرامية.');return}
   const saved=storage().read();
   const command=pending??saved??{requestId:uuid.v4(),amountMinor:minor,currency:context.currency};
   if(command.currency!==context.currency)throw new Error('Currency changed');
   storage().write(command);setPending(command);
   const result=await client.giveCustomerCaptainTip(session,kind,id,command.requestId,command.amountMinor,command.currency);
   if(client.context(session)!==scope)return;
   storage().clear();setPending(undefined);setContext(result);setAmount('');setMessage('سُجّلت الإكرامية.');
  }catch(error){
   // Read the authoritative receipt after any uncertain result before allowing a new amount.
   try{
    const result=await client.customerCaptainTip(session,kind,id);
    if(client.context(session)!==scope)return;
    setContext(result);
    if(result.tip){storage().clear();setPending(undefined);setMessage('تأكد تسجيل الإكرامية.')}
    else if(error instanceof ServiceError&&[400,409].includes(error.status)){
     storage().clear();setPending(undefined);setMessage('لم تُسجّل الإكرامية. تحقق من الرصيد والمبلغ ثم حاول مجددًا.');
    }else setMessage('لم يتأكد الإرسال. أعد محاولة الإكرامية نفسها.');
   }catch{setMessage('لم يتأكد الإرسال. أعد التحقق قبل المحاولة.')}
  }finally{writing.current=false;setBusy(false)}
 }
 const minor=context?parseMoneyInput(amount,context.currency):null;
 if(!open)return <Button compact variant="ghost" onPress={()=>{setOpen(true);void read()}}>إكرامية الكابتن</Button>;
 return <Card gap="sm">
  <Body emphasis="strong">إكرامية الكابتن</Body>
  {message?<Banner tone={context?.tip?'success':'warning'} role="status">{message}</Banner>:null}
  {context?.tip?<Body>{`الإكرامية المسجلة: ${formatMoney(context.tip.amountMinor,context.tip.currency)}`}</Body>:
   context? <Stack gap="sm">
    <Body color="muted">اختيارية، وتُخصم من رصيد بثواني بعد التأكيد.</Body>
    {pending?<Body>{`الإكرامية قيد التحقق: ${formatMoney(pending.amountMinor,pending.currency)}`}</Body>:
     <Field label={`مبلغ الإكرامية (${context.currency})`} keyboardType="decimal-pad" value={amount} onChangeText={setAmount} disabled={busy}/>}
    <Button disabled={busy||(!pending&&!minor)} onPress={()=>void submit()}>
     {pending?'إعادة محاولة الإكرامية نفسها':minor?`تأكيد إكرامية ${formatMoney(minor,context.currency)}`:'تأكيد الإكرامية'}
    </Button>
   </Stack>:null}
  {!context||pending?<Button variant="secondary" disabled={busy} onPress={()=>void read()}>التحقق من الإكرامية</Button>:null}
  {!pending?<Button variant="ghost" disabled={busy} onPress={()=>setOpen(false)}>إغلاق</Button>:null}
 </Card>;
}
