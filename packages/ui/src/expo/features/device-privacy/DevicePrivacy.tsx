import {createContext,useCallback,useContext,useEffect,useReducer,useRef,useState,type ReactNode} from 'react';
import {AppState,Platform,View} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {requireOptionalNativeModule} from 'expo';
import {Body,Button,SectionTitle,Stack,Title} from '../../components/primitives';
import {useDesignTheme} from '../../theme/provider';
import {initialLockState,isPrivacyBlocked,reduceLockState,type Lifecycle} from '../../../shared/device-privacy/lock-state';

type Role='merchant'|'captain';
type Settings={enabled:boolean;supported:boolean;busy:boolean;message:string;blocked:boolean;loading:boolean;failed:boolean;active:boolean;recoveryError:boolean;
 change:(enabled:boolean)=>void;retry:()=>void;unlock:()=>Promise<void>;recover:(logout:()=>Promise<void>)=>Promise<void>};
const SettingsContext=createContext<Settings|null>(null);
const lifecycle=(state:string|null|undefined):Lifecycle=>
 state==='active'||state==='inactive'||state==='background'?state:'unknown';
const storageKey=(role:Role)=>`bthwani.device-privacy.${role}.v1`;

async function deviceAuthentication(){
 // Older development clients may not contain the native module. Avoid loading
 // the package until the native capability exists.
 if(!requireOptionalNativeModule('ExpoLocalAuthentication'))return null;
 return import('expo-local-authentication');
}

async function deviceConfirmed(){
 try{
  const LocalAuthentication=await deviceAuthentication();
  if(!LocalAuthentication)return false;
  const result=await LocalAuthentication.authenticateAsync({
   promptMessage:'تحقق من هويتك لفتح بثواني',
   cancelLabel:'إلغاء',
   disableDeviceFallback:false,
   biometricsSecurityLevel:'strong',
  });
  return result.success;
 }catch{return false;}
}

export function DevicePrivacyProvider(props:{
 appRole:Role;hasSession:boolean;children:ReactNode;
}){
 if(Platform.OS!=='ios'&&Platform.OS!=='android')return <>{props.children}</>;
 return <NativePrivacyProvider {...props}/>;
}

function NativePrivacyProvider({appRole:role,hasSession,children}:{
 appRole:Role;hasSession:boolean;children:ReactNode;
}){
 const [state,dispatch]=useReducer(reduceLockState,lifecycle(AppState.currentState),initialLockState);
 const [supported,setSupported]=useState(false);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [reload,setReload]=useState(0);
 const pending=useRef(false);
 const epoch=useRef(0);
 const hadSession=useRef(hasSession);
 const recovering=useRef(false);
 const [recoveryError,setRecoveryError]=useState(false);
 const key=storageKey(role);

 useEffect(()=>{
  const sub=AppState.addEventListener('change',next=>{
   const value=lifecycle(next);
   if(value==='background')epoch.current++;
   dispatch({type:'lifecycle',value});
  });
  return ()=>{epoch.current++;sub.remove();};
 },[]);

 // biome-ignore lint/correctness/useExhaustiveDependencies: Reload explicitly retries the device preference read.
 useEffect(()=>{
  let live=true;
  dispatch({type:'loading'});
  async function restore(){
   try{
    const value=await SecureStore.getItemAsync(key);
    if(value!==null&&value!=='on'&&value!=='off')throw new Error('Invalid privacy preference');
    if(live)dispatch({type:'loaded',enabled:value==='on'});
   }catch{if(live)dispatch({type:'load-error'});}
   try{
    const LocalAuthentication=await deviceAuthentication();
    if(!LocalAuthentication){if(live)setSupported(false);return;}
    const level=await LocalAuthentication.getEnrolledLevelAsync();
    if(live)setSupported(level!==LocalAuthentication.SecurityLevel.NONE);
   }catch{if(live)setSupported(false);}
  }
  void restore();
  return ()=>{live=false;};
 },[key,reload]);

 useEffect(()=>{
  if(hadSession.current&&!hasSession){
   dispatch({type:'session-ended'});
   setRecoveryError(false);
   if(recovering.current){
    recovering.current=false;
    // Only remove the lock after the existing session has actually ended.
    void SecureStore.setItemAsync(key,'off').then(()=>{
     dispatch({type:'saved',enabled:false,generation:0});
     setMessage('');
    },()=>{setMessage('تعذّر إيقاف قفل الجهاز. أعد المحاولة من إعدادات الأمان.');});
   }
  }
  hadSession.current=hasSession;
 },[hasSession,key]);

 // Stable identity keeps the automatic prompt tied to state transitions.
 const unlock=useCallback(async()=>{
  if(pending.current||state.lifecycle!=='active'||state.preference!=='on'||state.unlocked)return;
  pending.current=true;
  setBusy(true);
  setMessage('');
  const generation=state.generation;
  dispatch({type:'begin'});
  try{
   const success=await deviceConfirmed();
   dispatch({type:'result',generation,success});
   if(!success)setMessage('لم يكتمل تحقق الجهاز. أعد المحاولة أو سجّل الدخول من جديد.');
  }finally{pending.current=false;setBusy(false);}
 },[state.lifecycle,state.preference,state.unlocked,state.generation]);

 useEffect(()=>{
  if(hasSession&&state.preference==='on'&&!state.unlocked&&state.lifecycle==='active'&&!state.attempted&&!busy){
   void unlock();
  }
  // The reducer fences results across background transitions. A cancelled prompt waits for a user retry.
 },[hasSession,state.preference,state.unlocked,state.lifecycle,state.attempted,busy,unlock]);

 async function change(enabled:boolean){
  if(pending.current||!supported||state.lifecycle!=='active'||state.preference==='loading'||state.preference==='error')return;
  if((state.preference==='on')===enabled)return;
  pending.current=true;
  setBusy(true);
  setMessage('');
  const generation=state.generation;
  const started=epoch.current;
  try{
   if(!await deviceConfirmed()||started!==epoch.current||AppState.currentState==='background'){
    setMessage('لم يتغير الإعداد لأن تحقق الجهاز لم يكتمل.');return;
   }
   await SecureStore.setItemAsync(key,enabled?'on':'off');
   dispatch({type:'saved',enabled,generation});
   setMessage(enabled?'تم تفعيل قفل الجهاز.':'تم إيقاف قفل الجهاز.');
  }catch{setMessage('تعذّر حفظ الإعداد. أعد المحاولة.');}
  finally{pending.current=false;setBusy(false);}
 }

 async function recover(logout:()=>Promise<void>){
  if(pending.current||busy)return;
  pending.current=true;
  setBusy(true);
  setRecoveryError(false);
  recovering.current=true;
  try{
   await logout();
   // The owner changes hasSession only after its normal logout succeeds.
   setRecoveryError(true);
  }catch{setRecoveryError(true);}
  finally{pending.current=false;setBusy(false);}
 }

 const blocked=isPrivacyBlocked(state,hasSession);
 return <SettingsContext.Provider value={{
  enabled:state.preference==='on',supported,busy,message,blocked,
  loading:state.preference==='loading',failed:state.preference==='error',
  active:state.lifecycle==='active',recoveryError,change:enabled=>void change(enabled),
  retry:()=>setReload(n=>n+1),unlock,recover,
 }}>{children}</SettingsContext.Provider>;
}

export function DevicePrivacyGate({children,onRecover}:{children:ReactNode;onRecover:()=>Promise<void>}){
 const settings=useContext(SettingsContext);
 const theme=useDesignTheme();
 if(!settings?.blocked)return <>{children}</>;
 return <View style={{flex:1,backgroundColor:theme.canvas,justifyContent:'center',padding:24}}>
  <Stack gap="lg" maxWidth={480} width="100%" alignSelf="center">
   <Title>التطبيق مقفل</Title>
   <Body>افتحه بتحقق الجهاز لحماية معلومات الحساب.</Body>
   {settings.loading?<Body>جارٍ التحقق من إعداد الجهاز.</Body>:
    settings.failed?<Button onPress={settings.retry}>إعادة قراءة الإعداد</Button>:
    <Button variant="primary" disabled={settings.busy||!settings.active} onPress={()=>void settings.unlock()}>فتح بتحقق الجهاز</Button>}
   {settings.message?<Body role="alert" color="warning">{settings.message}</Body>:null}
   <Body color="muted">يمكنك تسجيل الخروج وإيقاف القفل على هذا الجهاز، ثم الدخول بالطريقة المعتادة.</Body>
   <Button variant="ghost" disabled={settings.busy} onPress={()=>void settings.recover(onRecover)}>تسجيل الخروج وإيقاف القفل</Button>
   {settings.recoveryError?<Body role="alert" color="warning">لم يتأكد تسجيل الخروج. أعد المحاولة.</Body>:null}
  </Stack>
 </View>;
}

export function DevicePrivacySetting(){
 const settings=useContext(SettingsContext);
 if(!settings)return null;
 return <Stack gap="sm">
  <SectionTitle>قفل الجهاز الاختياري</SectionTitle>
  <Body color="muted">يحمي عرض الحساب عند العودة إلى التطبيق على هذا الجهاز.</Body>
  {!settings.supported?<Body color="muted">تتطلب الميزة قفل شاشة مفعّلًا وتحديث التطبيق إلى إصدار يدعم تحقق الجهاز.</Body>:null}
  <Button disabled={!settings.supported||settings.busy} onPress={()=>settings.change(!settings.enabled)}>
   {settings.enabled?'إيقاف قفل الجهاز':'تفعيل قفل الجهاز'}
  </Button>
  {settings.message?<Body role="alert">{settings.message}</Body>:null}
 </Stack>;
}
