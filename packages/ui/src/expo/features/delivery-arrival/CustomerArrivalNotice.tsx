import {useEffect,useRef,useState} from 'react';
import {AppState,Platform,Vibration} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {useAudioPlayer} from 'expo-audio';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card} from '../../components/primitives';
import {arrivalCountdown,useDeliveryArrival} from './useDeliveryArrival';

type Client=ReturnType<typeof productClient>;
const observed=new Set<string>();
export function CustomerArrivalNotice({client,session,id,compact=false,onOpen}:{client:Client;session:Session;id:number;compact?:boolean;onOpen?:()=>void}){
 const {arrival,failed,seconds,refresh}=useDeliveryArrival(client,session,id,'customer');
 const player=useAudioPlayer(require('./arrival-bell.wav'));
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const pending=useRef(false);
 const reminder=seconds<=180;
 const active=!!arrival&&!arrival.acknowledgedAt&&!arrival.resolvedAt&&seconds>0;
 const mode=reminder?arrival?.reminderMode:arrival?.alertMode;
 useEffect(()=>{
  if(!active||!mode||AppState.currentState==='background')return;
  const key=`bthwani.arrival.${id}.${reminder?'reminder':'initial'}`;
  if(observed.has(key))return;
  let live=true;
  void (async()=>{
   try {
    const stored=Platform.OS==='web'?globalThis.localStorage.getItem(key):await SecureStore.getItemAsync(key);
    if(stored||!live||AppState.currentState==='background'||observed.has(key))return;
    if(mode==='sound'){
     await player.seekTo(0);
     if(!live||AppState.currentState==='background'||observed.has(key))return;
    }
    observed.add(key);
    const initial=`bthwani.arrival.${id}.initial`;
    if(reminder)observed.add(initial);
    if(mode==='vibrate')Vibration.vibrate(300);
    if(mode==='sound')player.play();
    if(Platform.OS==='web'){globalThis.localStorage.setItem(key,'1');globalThis.localStorage.setItem(initial,'1')}
    else {await SecureStore.setItemAsync(key,'1');await SecureStore.setItemAsync(initial,'1')}
   }catch{/* Device feedback is optional. The in-app notice remains visible. */}
  })();
  return ()=>{live=false};
 },[active,mode,id,reminder,player]);
 async function acknowledge(){
  if(pending.current)return;
  pending.current=true;setBusy(true);setMessage('');
  try{await client.acknowledgeDeliveryArrival(session,id);refresh()}
  catch(error){setMessage(error instanceof ServiceError&&error.status===409?'تغيرت حالة الوصول. حدّث الطلب.':'تعذّر تأكيد الرد. حدّث الحالة قبل إعادة المحاولة.');refresh()}
  finally{pending.current=false;setBusy(false)}
 }
 if(compact&&(!arrival||arrival.acknowledgedAt||arrival.resolvedAt))return null;
 if(!arrival)return failed?<Body color="muted" role="status">تعذّر تحديث حالة الوصول.</Body>:null;
 return <Card gap="sm">
  <Banner tone="info" role="status">{arrival.acknowledgedAt?'تم إبلاغ الكابتن أنك قادم.':
   arrival.resolvedAt?'تابع رسالة الدعم بشأن الوصول.':'وصل الكابتن إلى نقطة التسليم.'}</Banner>
  {compact?<Body>طلب رقم {id}</Body>:null}
  {!arrival.acknowledgedAt&&!arrival.resolvedAt?<><Body>الانتظار المتبقي {arrivalCountdown(seconds)}</Body>
   <Button disabled={busy} onPress={()=>void acknowledge()}>أنا قادم</Button></>:null}
  {onOpen?<Button variant="ghost" onPress={onOpen}>عرض الطلب</Button>:null}
  {message?<Body role="status">{message}</Body>:null}
 </Card>;
}
