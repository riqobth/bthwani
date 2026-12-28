import {createContext,useCallback,useContext,useEffect,useRef,useState,type ReactNode} from 'react';
import {AppState,Platform} from 'react-native';
import {requireOptionalNativeModule} from 'expo';
import * as SecureStore from 'expo-secure-store';
import {Body,Button,SectionTitle,Stack} from '../../components/primitives';
import {actionVerificationDecision,isCurrentDevicePrompt,type ActionPreference,type DeviceSupport} from '../../../shared/device-privacy/action-verification';

type Verify=()=>Promise<boolean>;
type Settings={
 preference:ActionPreference;support:DeviceSupport;busy:boolean;message:string;
 change:(enabled:boolean)=>Promise<void>;retry:()=>void;
};
// Other applications retain their existing authorization flow.
const VerificationContext=createContext<Verify>(async()=>true);
const SettingsContext=createContext<Settings|null>(null);
const storageKey='bthwani.device-action.customer.v1';
async function authenticator(){
 if(!requireOptionalNativeModule('ExpoLocalAuthentication'))return null;
 return import('expo-local-authentication');
}
async function confirmDevice(message:string){
 try{
  const local=await authenticator();
  if(!local)return false;
  return (await local.authenticateAsync({
   promptMessage:message,cancelLabel:'إلغاء',disableDeviceFallback:false,biometricsSecurityLevel:'strong',
  })).success;
 }catch{return false;}
}

export function CustomerDeviceActionProvider({children}:{children:ReactNode}){
 if(Platform.OS!=='ios'&&Platform.OS!=='android')return <>{children}</>;
 return <NativeActionProvider>{children}</NativeActionProvider>;
}

function NativeActionProvider({children}:{children:ReactNode}){
 const [preference,setPreference]=useState<ActionPreference>('loading');
 const [support,setSupport]=useState<DeviceSupport>('loading');
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [reload,setReload]=useState(0);
 const state=useRef({preference:'loading' as ActionPreference,support:'loading' as DeviceSupport,
  lifecycle:AppState.currentState,pending:false,epoch:0,live:true});

 useEffect(()=>{
  const s=state.current;
  s.live=true;
  const listener=AppState.addEventListener('change',next=>{
   s.lifecycle=next;
   if(next==='background')s.epoch++;
  });
  return ()=>{s.live=false;s.epoch++;listener.remove();};
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries reading the device preference.
 useEffect(()=>{
  let live=true;
  const s=state.current;
  s.preference='loading';s.support='loading';
  setPreference('loading');setSupport('loading');
  void (async()=>{
   try{
    const value=await SecureStore.getItemAsync(storageKey);
    if(value!==null&&value!=='on'&&value!=='off')throw new Error('Invalid preference');
    if(live){s.preference=value==='on'?'on':'off';setPreference(s.preference);}
   }catch{if(live){s.preference='error';setPreference('error');}}
   try{
    const local=await authenticator();
    const available=!!local&&(await local.getEnrolledLevelAsync())!==local.SecurityLevel.NONE;
    if(live){s.support=available?'available':'unavailable';setSupport(s.support);}
   }catch{if(live){s.support='unavailable';setSupport('unavailable');}}
  })();
  return ()=>{live=false;};
 },[reload]);

 const verify=useCallback<Verify>(async()=>{
  const s=state.current;
  const decision=actionVerificationDecision(s.preference,s.support,s.lifecycle==='active',s.pending||!s.live);
  if(decision==='allow')return true;
  if(decision==='blocked')return false;
  s.pending=true;setBusy(true);
  const epoch=s.epoch;
  try{
   const success=await confirmDevice('تحقق من هويتك لتأكيد الطلب');
   return success&&s.live&&isCurrentDevicePrompt(epoch,s.epoch,s.lifecycle==='background');
  }finally{s.pending=false;if(s.live)setBusy(false);}
 },[]);

 const change=useCallback(async(enabled:boolean)=>{
  const s=state.current;
  if(!s.live||s.pending||s.support!=='available'||s.lifecycle!=='active'||
    (s.preference!=='on'&&s.preference!=='off')||(s.preference==='on')===enabled)return;
  s.pending=true;setBusy(true);setMessage('');
  const epoch=s.epoch;
  const background=()=>s.lifecycle==='background';
  try{
   if(!await confirmDevice('تحقق من هويتك لتغيير إعداد الحماية')||!s.live||
      !isCurrentDevicePrompt(epoch,s.epoch,background())){
    if(s.live)setMessage('لم يتغير الإعداد لأن تحقق الجهاز لم يكتمل.');
    return;
   }
   await SecureStore.setItemAsync(storageKey,enabled?'on':'off');
   s.preference=enabled?'on':'off';
   if(s.live){setPreference(s.preference);setMessage(enabled?'تم تفعيل التحقق عند تأكيد الطلب.':'تم إيقاف التحقق عند تأكيد الطلب.');}
  }catch{if(s.live)setMessage('تعذّر حفظ الإعداد. أعد المحاولة.');}
  finally{s.pending=false;if(s.live)setBusy(false);}
 },[]);

 return <VerificationContext.Provider value={verify}>
  <SettingsContext.Provider value={{preference,support,busy,message,change,retry:()=>setReload(n=>n+1)}}>
   {children}
  </SettingsContext.Provider>
 </VerificationContext.Provider>;
}

// A view that unmounts while the operating system prompt is open must not write.
export function useDeviceActionVerification():Verify{
 const verify=useContext(VerificationContext);
 const live=useRef(true);
 useEffect(()=>{live.current=true;return ()=>{live.current=false;};},[]);
 return useCallback(async()=>(await verify())&&live.current,[verify]);
}

export function CustomerDeviceActionSetting(){
 const settings=useContext(SettingsContext);
 if(!settings)return null;
 const {preference,support,busy,message}=settings;
 return <Stack gap="sm">
  <SectionTitle>التحقق عند تأكيد الطلب</SectionTitle>
  <Body color="muted">خيار لهذا الجهاز لتأكيد الطلب والدفع أو الموافقة على عرض السعر بتحقق نظام الجهاز.</Body>
  {preference==='loading'||support==='loading'?<Body role="status">جارٍ قراءة إعداد الجهاز.</Body>:
   preference==='error'?<Button onPress={settings.retry}>إعادة قراءة الإعداد</Button>:
   <>
    {support==='unavailable'?<Body color="muted">تتطلب الميزة قفل شاشة مفعّلًا وإصدارًا يدعم تحقق الجهاز.</Body>:null}
    <Button disabled={busy||support!=='available'} onPress={()=>void settings.change(preference!=='on')}>
     {preference==='on'?'إيقاف التحقق عند تأكيد الطلب':'تفعيل التحقق عند تأكيد الطلب'}
    </Button>
   </>}
  {message?<Body role="status">{message}</Body>:null}
 </Stack>;
}
