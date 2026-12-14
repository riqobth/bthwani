import { useEffect,useMemo,useRef,useState } from 'react';
import { AppState,Platform } from 'react-native';
import { productClient,ServiceError,type Session,type DeliveryInput } from '@bthwani/api-client';
import { readAccount,performEnrollment,type AccountState,type EnrollmentAction,type EnrollmentRole } from '../enrollment/account-enrollment';

export type Client = ReturnType<typeof productClient>;
export type Send = (id:number, input:DeliveryInput)=>void;
export type Commit = (write:(api:Client,session:Session)=>Promise<string>,conflict:string)=>void;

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

export function useDeliveryBoard<T>(role:Extract<EnrollmentRole,'customer'|'captain'>,load:(client:Client,session:Session)=>Promise<T[]>){
 const client=useMemo(connect,[]);
 const [session,setSession]=useState<Session|null>(Platform.OS==='web'?{mode:'browser'}:null);
 const [visible,setVisible]=useState(AppState.currentState!=='background');
 const [email,setEmail]=useState('');
 const [password,setPassword]=useState('');
 const [rows,setRows]=useState<T[]|null>(null);
 const [account,setAccount]=useState<AccountState>(undefined);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [logoutPending,setLogoutPending]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const generation=useRef(0);
 const writing=useRef(false);

 useEffect(()=>{
  if(Platform.OS==='web'){
   document.documentElement.lang='ar';
   document.documentElement.dir='rtl';
  }
  const sub=AppState.addEventListener('change',state=>{
   if(state!=='active'){
    generation.current++;
    setRows(null);setAccount(undefined);setPassword('');setMessage('');
   }
   setVisible(state==='active');
  });
  return ()=>sub.remove();
 },[]);

 useEffect(()=>{
  if(!client||!session||!visible||busy||logoutPending)return;
  const current=++generation.current;
  let timer:ReturnType<typeof setTimeout>;
  async function read(api:Client,s:Session){
   try{
    const profile=await readAccount(api,s);
    if(current!==generation.current)return;
    setAccount(profile);
    if(!profile||(role==='captain'&&profile.captainState!=='active')){
     setRows(null);
    }else{
     const items=await load(api,s);
     if(current!==generation.current)return;
     setRows(items);
    }
   }catch(e){
    if(current!==generation.current)return;
    setRows(null);setAccount(undefined);
    if(e instanceof ServiceError&&e.status===401){
     setSession(null);setMessage('');return;
    }
    setMessage('تعذّر تحديث البيانات. أعد المحاولة.');
    return;
   }
   timer=setTimeout(()=>read(api,s),12000);
  }
  void read(client,session);
  return ()=>{clearTimeout(timer);generation.current++};
 },[client,session,visible,refresh,busy,logoutPending,load,role]);

 async function act(kind:'login'|'register'|'logout'|'delivery'|'order'|'enroll',write?:()=>Promise<string>,receipt=false,conflict=''){
  if(!client||writing.current)return;
  writing.current=true;
  generation.current++;
  setBusy(true);setMessage('');
  try{
   if(kind==='login'||kind==='register'){
    setPassword('');setRows(null);setAccount(undefined);
    setSession(await (kind==='login'?client.login(email.trim(),password):client.register(email.trim(),password)));
   }else if(kind==='logout'&&session){
    setRows(null);setAccount(undefined);setLogoutPending(true);
    await client.logout(session);
    setSession(null);setLogoutPending(false);setEmail('');
   }else if(write){
    const result=await write();setRows(null);
    setMessage(kind==='order'||kind==='enroll'?result:receipt?'تم تأكيد الاستلام.':'تم تحديث حالة التوصيل.');
   }
  }catch(e){
   if(kind==='login')setMessage('تعذّر تسجيل الدخول. تحقّق من البيانات والاتصال.');
   else if(kind==='register')setMessage('تعذّر تأكيد إنشاء الحساب. جرّب تسجيل الدخول أولًا قبل إعادة التسجيل.');
   else if(kind==='enroll'){setAccount(undefined);setRows(null);setMessage('تعذّر تأكيد الطلب. حدّث حالة الحساب قبل إعادة المحاولة.');}
   else if(kind==='logout')setMessage('لم يتأكد تسجيل الخروج. أعد المحاولة.');
   else if(kind==='order'&&e instanceof ServiceError&&[400,404,409].includes(e.status)){
    setRows(null);setMessage(conflict);
   }else if(e instanceof ServiceError&&e.status===409){
    setMessage(receipt?'تحقّق من الرمز وحالة الطلب وانتظر ثلاث ثوانٍ قبل المحاولة.':'تغيّرت الحالة أو لم تتحقق شروط التوصيل. تأكّد من الدفع وجاهزية الطلب.');
   }else{
    setRows(null);setMessage('تعذّر تأكيد النتيجة. راجع الحالة المحدّثة قبل تكرار الإجراء.');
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
 function refreshNow(){setMessage('');setRows(null);setRefresh(n=>n+1)}
 return {client,session,visible,email,setEmail,password,setPassword,rows,account,message,busy,logoutPending,
  act,enroll,commit,send,refreshNow};
}
