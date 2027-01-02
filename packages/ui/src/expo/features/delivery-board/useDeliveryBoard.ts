import { useCallback,useEffect,useMemo,useRef,useState } from 'react';
import { AppState,Platform } from 'react-native';
import { productClient,ServiceError,type ProductClient,type Session,type DeliveryInput } from '@bthwani/api-client';
import { performEnrollment,type AccountState,type EnrollmentAction,type EnrollmentRole } from '../enrollment/account-enrollment';
import { startBoardPolling } from './board-polling';
import { unlinkPushDevice } from '../push-devices/PushDevices';
import { developmentLoginCredentials,nativeDevelopmentSession,useDevelopmentAutoLogin } from '../../development/dev-session';
import {confirmationFeedback} from '../feedback/confirmation';
import {clearOrderConversationDrafts,hasActiveConversationMedia} from '../order-conversation/conversation-memory';

export type Client = ProductClient;
export type Send = (id:number, input:DeliveryInput)=>void;
export type Commit = (write:(api:Client,session:Session)=>Promise<string>,conflict:string)=>void;

const retryMessage='تعذّر تحديث البيانات مؤقتًا. ستُعاد المحاولة تلقائيًا.';

function connect(){
 try{
  if(Platform.OS==='web'){
   if(typeof window==='undefined')return null;
   return productClient(window.location.origin,window.location.origin,'browser');
  }
  const api=process.env.EXPO_PUBLIC_API_URL;
  const identity=process.env.EXPO_PUBLIC_IDENTITY_URL;
  return api&&identity?productClient(api,identity,'native'):null;
 }catch{return null}
}

export function useDeliveryBoard<T>(role:Extract<EnrollmentRole,'customer'|'captain'>,load:(client:Client,session:Session)=>Promise<T[]|import('./board-polling').PartialBoardRead<T>>,beforeLogout?:()=>Promise<void>){
 const client=useMemo(connect,[]);
 const stored=useMemo(()=>nativeDevelopmentSession(role),[role]);
 const automaticCredentials=useMemo(()=>developmentLoginCredentials(role),[role]);
 const initialSession=useMemo(()=>Platform.OS==='web'?{mode:'browser' as const}:stored.read(),[stored]);
 const [session,setSession]=useState<Session|null>(initialSession);
 const [visible,setVisible]=useState(AppState.currentState!=='background');
 const [email,setEmail]=useState('');
 const [password,setPassword]=useState('');
 const [rows,setRows]=useState<T[]|null>(null);
 const [account,setAccount]=useState<AccountState>(undefined);
 const [verifiedContext,setVerifiedContext]=useState<{session:Session;scope:string}>();
 const [message,setMessage]=useState('');
 const [messageTone,setMessageTone]=useState<'success'|'warning'>('warning');
 const [readFailure,setReadFailure]=useState(false);
 const [busy,setBusy]=useState(()=>!!automaticCredentials&&(!initialSession||Platform.OS==='web'));
 const [logoutPending,setLogoutPending]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const generation=useRef(0);
 const writing=useRef(false);
 const showMessage=useCallback((text:string,tone:'success'|'warning'='warning')=>{
  setMessage(text);
  setMessageTone(tone);
  setReadFailure(false);
 },[]);

 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>{
   // OS authentication can temporarily make the app inactive.
   if(state==='inactive')return;
   if(state!=='active'){
    generation.current++;
    if(!hasActiveConversationMedia()){
     setRows(null);setAccount(undefined);setPassword('');showMessage('');
     setVisible(false);
    }
   }else{
    setRefresh(value=>value+1);
    setVisible(true);
   }
  });
  return ()=>sub.remove();
 },[showMessage]);

 const automaticLoginAttempt=useRef(false);
 const rememberAutomaticSession=useCallback((signedIn:Session)=>{stored.remember(signedIn);setSession(signedIn)},[stored]);
 const automaticLoginFailure=useCallback(()=>{if(Platform.OS==='web')setSession(null);showMessage('تعذّر تسجيل الدخول بالحساب التجريبي. تحقّق من اتصال بيئة التطوير.')},[showMessage]);
 useDevelopmentAutoLogin(role,client,session,visible&&!automaticLoginAttempt.current,
  rememberAutomaticSession,setBusy,automaticLoginFailure,Platform.OS==='web');

 // biome-ignore lint/correctness/useExhaustiveDependencies: manual refresh restarts and fences the active polling generation.
 useEffect(()=>{
  if(!client||!session||!visible||busy||logoutPending)return;
  const current=++generation.current;
  const stop=startBoardPolling(client,session,role,load,{
   isCurrent:()=>current===generation.current,
   account:profile=>{
    setAccount(profile);
    const scope=client.context(session);
    setVerifiedContext(previous=>!scope?undefined:previous?.session===session&&previous.scope===scope?previous:{session,scope});
   },
   rows:setRows,
   recovered:()=>{setMessage(value=>value===retryMessage?'':value);setReadFailure(false)},
   failure:(e,retrying)=>{
    if(!retrying){setRows(null);setAccount(undefined)}
    if(e instanceof ServiceError&&e.status===401){
     setVerifiedContext(undefined);stored.remember(null);setSession(null);showMessage('');return;
    }
    showMessage(retrying?retryMessage:'تعذّر تحديث البيانات. أعد المحاولة.');
    setReadFailure(true);
   },
  });
  return ()=>{stop();generation.current++};
 },[client,session,visible,refresh,busy,logoutPending,load,role,stored]);

 async function act(kind:'login'|'register'|'logout'|'delivery'|'order'|'enroll',write?:()=>Promise<string>,receipt=false,conflict=''){
  if(!client||writing.current)return;
  writing.current=true;
  generation.current++;
  setBusy(true);showMessage('');
  try{
   if(kind==='login'||kind==='register'){
    setPassword('');setRows(null);setAccount(undefined);
    const signedIn=await (kind==='login'?client.login(email.trim(),password):client.register(email.trim(),password));
    stored.remember(signedIn);setSession(signedIn);
   }else if(kind==='logout'&&session){
    automaticLoginAttempt.current=true;
    clearOrderConversationDrafts();
    setRows(null);setAccount(undefined);setLogoutPending(true);
    stored.remember(null);
    if(beforeLogout)await beforeLogout();
    await unlinkPushDevice(client,session,role);
    await client.logout(session);
    setSession(null);setLogoutPending(false);setEmail('');
   }else if(write){
    const result=await write();setRows(null);
    if(kind==='delivery')confirmationFeedback();
    showMessage(kind==='order'||kind==='enroll'?result:receipt?'تم تأكيد الاستلام.':'تم تحديث حالة التوصيل.','success');
   }
  }catch(e){
   if(kind==='login')showMessage('تعذّر تسجيل الدخول. تحقّق من البيانات والاتصال.');
   else if(kind==='register')showMessage('تعذّر تأكيد إنشاء الحساب. جرّب تسجيل الدخول أولًا قبل إعادة التسجيل.');
   else if(kind==='enroll'){setAccount(undefined);setRows(null);showMessage('تعذّر تأكيد الطلب. حدّث حالة الحساب قبل إعادة المحاولة.');}
   else if(kind==='logout')showMessage('لم يتأكد تسجيل الخروج. أعد المحاولة.');
   else if(kind==='order'&&e instanceof ServiceError&&[400,404,409].includes(e.status)){
    setRows(null);showMessage(conflict);
   }else if(kind==='delivery'&&role==='captain'&&e instanceof ServiceError&&e.status===422){
    setRows(null);showMessage('لم تعتمد المالية أجر هذه المهمة بعد. حدّث القائمة لاحقًا أو تواصل مع الدعم.');
   }else if(kind==='delivery'&&role==='captain'&&e instanceof ServiceError&&e.status===402){
    setRows(null);showMessage('تغطية العهدة النقدية غير كافية لقبول هذا الطلب. تحقّق من رصيد العهدة ثم أعد المحاولة.');
   }else if(kind==='delivery'&&role==='captain'&&e instanceof ServiceError&&[404,409].includes(e.status)){
    setRows(null);showMessage('تغيّرت حالة المهمة أو لم تعد متاحة. راجع القائمة المحدّثة قبل إعادة المحاولة.');
   }else if(e instanceof ServiceError&&e.status===409){
    showMessage(receipt?'تحقّق من الرمز وحالة الطلب وانتظر ثلاث ثوانٍ قبل المحاولة.':'تغيّرت الحالة أو لم تتحقق شروط التوصيل. تأكّد من الدفع وجاهزية الطلب.');
   }else{
    setRows(null);showMessage('تعذّر تأكيد النتيجة. راجع الحالة المحدّثة قبل تكرار الإجراء.');
   }
  }finally{
   writing.current=false;setBusy(false);
  }
 }
 const enroll=(action:EnrollmentAction)=>{
  if(!client||!session||logoutPending)return;
  void act('enroll',async()=>{setAccount(undefined);setRows(null);await performEnrollment(client,session,role,action);return 'حدّثنا حالة الحساب.';});
 };
 const commit:Commit=(write,conflict)=>{
  if(client&&session&&rows&&client.context(session))void act('order',()=>write(client,session),false,conflict);
 };
 const send:Send=(id,input)=>{
  if(client&&session&&rows&&client.context(session))void act('delivery',()=>client.delivery(session,id,input),input.action==='receive');
 };
 function refreshNow(){showMessage('');setRows(null);setRefresh(n=>n+1)}
 function retryRead(){showMessage('');setRefresh(n=>n+1)}
 return {client,session,verifiedScope:verifiedContext?.session===session?verifiedContext?.scope:undefined,visible,email,setEmail,password,setPassword,rows,account,message,messageTone,readFailure,busy,logoutPending,
  act,enroll,commit,send,refreshNow,retryRead};
}
