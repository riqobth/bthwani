import {useEffect,useState,type ReactNode} from 'react';
import {AppState,Platform} from 'react-native';
import type {Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '../../components/primitives';
import {readOrderSafety,type SafetyReader} from './order-safety-batch';

type Reader=SafetyReader;
type State='checking'|'clear'|'held'|'error';
type Read={client:Reader;session:Session;id:number;revision:string;attempt:number;state:State};
const listeners=new Set<()=>void>();
let stopListening:(()=>void)|undefined;
function subscribe(refresh:()=>void){
 listeners.add(refresh);
 if(!stopListening){
  const notify=()=>{for(const listener of listeners)listener()};
  const sub=AppState.addEventListener('change',s=>{if(s==='active')notify()});
  const timer=setInterval(()=>{if(AppState.currentState==='active')notify()},30000);
  const browserWindow=Platform.OS==='web'&&typeof window!=='undefined'?window:undefined;
  browserWindow?.addEventListener('focus',notify);
  stopListening=()=>{sub.remove();clearInterval(timer);browserWindow?.removeEventListener('focus',notify)};
 }
 return ()=>{listeners.delete(refresh);if(!listeners.size){stopListening?.();stopListening=undefined}};
}
export function useOrderSafety(client:Reader|undefined,session:Session,id:number,revision:string,enabled=true){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<Read>();
 const matches=read?.client===client&&read?.session===session&&read?.id===id&&read?.revision===revision;
 const state:State=!enabled||!client?'clear':matches?read.state:'checking';
 const refreshing=enabled&&!!client&&matches&&read.attempt!==attempt;
 useEffect(()=>{
  if(!enabled||!client)return;
  let live=true;
  void readOrderSafety(client,session,id).then(value=>{
   if(live)setRead({client,session,id,revision,attempt,state:value.active?'held':'clear'});
  },()=>{if(live)setRead({client,session,id,revision,attempt,state:'error'})});
  return ()=>{live=false};
 },[client,session,id,revision,attempt,enabled]);
 useEffect(()=>{
  if(!enabled||!client)return;
  const refresh=()=>setAttempt(n=>n+1);
  return subscribe(refresh);
 },[client,enabled]);
 return {state,refreshing,retry:()=>setAttempt(n=>n+1)};
}
export function OrderSafetyNotice({state,retry}:{state:State;retry:()=>void}){
 if(state==='clear')return null;
 return <Stack gap="xs">
  <Body role="status" color={state==='held'?'warning':'muted'}>{state==='held'?
   'أُوقف تنفيذ الطلب مؤقتًا لمراجعة السلامة. تواصل مع الدعم قبل متابعة التنفيذ.':
   state==='error'?'تعذّر التحقق من سلامة الطلب. تحقق من الاتصال وأعد المحاولة.':'جارٍ التحقق من حالة الطلب…'}</Body>
  {state!=='checking'?<Button compact variant="ghost" onPress={retry}>تحديث حالة السلامة</Button>:null}
 </Stack>;
}
export function OrderSafetyGate({client,session,id,revision,enabled=true,children,whenHeld}:{
 client:Reader;session:Session;id:number;revision:string;enabled?:boolean;children:ReactNode;whenHeld?:ReactNode
}){
 const {state,retry}=useOrderSafety(client,session,id,revision,enabled);
 return <><OrderSafetyNotice state={state} retry={retry}/>{state==='clear'?children:state==='held'?whenHeld:null}</>;
}
