import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {formatMoney,isNonNilUuid,ServiceError,type MerchantPickupCommissionBalance,type MerchantPickupCommissionRequest,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';

const web=Platform.OS==='web';
const deviceOnly={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]),c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
function checkpointKey(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return `bthwani.pickup-commission.v1.${scope}.${environment}`;
}
function readCheckpoint(key:string):MerchantPickupCommissionRequest|undefined{
 const raw=web?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,deviceOnly);
 if(!raw)return undefined;
 const v=JSON.parse(raw) as MerchantPickupCommissionRequest;
 if(!isNonNilUuid(v.requestId)||v.requestId!==v.requestId.toLowerCase()||!/^[A-Z]{3}$/.test(v.currency)||!Number.isSafeInteger(v.amountMinor)||v.amountMinor<=0)
  throw new Error('Invalid checkpoint');
 return v;
}
function saveCheckpoint(key:string,value?:MerchantPickupCommissionRequest){
 if(web){
  if(value)globalThis.sessionStorage.setItem(key,JSON.stringify(value));else globalThis.sessionStorage.removeItem(key);
 }else SecureStore.setItem(key,value?JSON.stringify(value):'',deviceOnly);
}

export function StorePickupCommissionPanel({client,session,scope}:{client:ReturnType<typeof productClient>;session:Session;scope:string}){
 const [balances,setBalances]=useState<MerchantPickupCommissionBalance[]|null>(null);
 const [pending,setPending]=useState<MerchantPickupCommissionRequest>();
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [failed,setFailed]=useState(false);
 const mounted=useRef(false);
 const running=useRef(false);
 const key=checkpointKey(scope);
 async function refresh(){
  try{
   const rows=await client.merchantPickupCommission(session);
   if(mounted.current)setBalances(rows);
  }catch{
   if(mounted.current){setBalances(null);setFailed(true);setMessage('تعذر تحميل عمولة الاستلام. أعد التحديث.');}
  }
 }
 useEffect(()=>{
  mounted.current=true;
  try{setPending(readCheckpoint(key));}catch{setFailed(true);setMessage('تعذر قراءة مرجع التسوية المحفوظ.');}
  void refresh();
  return ()=>{mounted.current=false;};
 // The panel is keyed by the authenticated account scope.
 // eslint-disable-next-line react-hooks/exhaustive-deps
 },[client,session,key]);
 async function remit(row?:MerchantPickupCommissionBalance){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');
  try{
   let intent=readCheckpoint(key);
   if(!intent){
    if(!row)return;
    const amount=Math.min(row.outstandingMinor,row.availableMinor);
    if(amount<=0)return;
    intent={requestId:uuid.v4(),currency:row.currency,amountMinor:amount};
    saveCheckpoint(key,intent);
   }
   if(!mounted.current)return;
   setPending(intent);
   try{
    await client.remitMerchantPickupCommission(session,intent);
    saveCheckpoint(key);
    if(!mounted.current)return;
    setPending(undefined);setMessage('تمت تسوية العمولة.');setFailed(false);
    await refresh();
   }catch(e){
    if(e instanceof ServiceError && [400,409].includes(e.status)){
     saveCheckpoint(key);
     if(!mounted.current)return;
     setPending(undefined);setFailed(true);setMessage('تعذرت التسوية بسبب تغير الرصيد أو المبلغ المستحق.');
     await refresh();
    }else if(mounted.current){
     setFailed(true);setMessage('لم تتأكد نتيجة التسوية. أعد المحاولة بالمرجع نفسه.');
    }
   }
  }catch{
   if(mounted.current){setFailed(true);setMessage('تعذر حفظ مرجع التسوية بأمان.');}
  }finally{
   running.current=false;
   if(mounted.current)setBusy(false);
  }
 }
 return <Card testID="merchant-pickup-commission" padding="lg" gap="md">
  <Stack gap="xs">
   <SectionTitle>عمولة الاستلام النقدي</SectionTitle>
   <Body color="muted">تخص العمولة حساب التاجر عبر جميع متاجره. تُسدد من الرصيد المتاح في العملة نفسها.</Body>
  </Stack>
  {message?<Banner tone={failed?'warning':'success'} role="status">{message}</Banner>:null}
  {pending?<Stack gap="sm">
   <Body>تسوية بانتظار التحقق · {formatMoney(pending.amountMinor,pending.currency)}</Body>
   <Button disabled={busy} onPress={()=>void remit()}>التحقق وإعادة المحاولة</Button>
  </Stack>:null}
  {balances?.map(row=><Stack key={row.currency} gap="xs">
   <Body emphasis="strong">المستحق · {formatMoney(row.outstandingMinor,row.currency)}</Body>
   <Body color="muted">المتاح · {formatMoney(row.availableMinor,row.currency)}</Body>
   {!pending&&row.outstandingMinor>0?<Button disabled={busy||row.availableMinor<=0} onPress={()=>void remit(row)}>
    تسديد {formatMoney(Math.min(row.outstandingMinor,row.availableMinor),row.currency)}
   </Button>:null}
  </Stack>)}
  {balances?.length===0?<Body color="muted">لا توجد عمولات استلام نقدي مسجلة.</Body>:null}
  <Button compact disabled={busy} onPress={()=>void refresh()}>تحديث العمولة</Button>
 </Card>;
}
